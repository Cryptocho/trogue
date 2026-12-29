-- Greatsword ability hooks. Combat effects remain in RuleEngine; this module only
-- validates targeting, describes exact targets, and emits rule requests.

local ItemDef = require("src.data.definitions.item")
local WeaponDef = require("src.data.definitions.weapon")
local Coordinates = require("src.core.coordinates")
local Terrain = require("src.core.terrain")
local Occupancy = require("src.core.occupancy")
local tileHasBlocker = Occupancy.tileHasBlocker
local ownerOf = Occupancy.ownerOf

local Greatsword = {}

local function component(world, entityId, componentName)
    if world and world.getComponent then return world:getComponent(entityId, componentName) end
    local storage = world and world.components and world.components[componentName]
    return storage and storage[entityId] or nil
end

local function position(world, entityId)
    return component(world, entityId, "Position")
end

local function sourceId(ctx)
    return ctx.source or ctx.sourceId or ctx.entity
end

local function terrainFor(world, context)
    return context and context.terrain or Terrain.get(world)
end

local function mapSize(terrain)
    return terrain and terrain.width or 0, terrain and terrain.height or 0
end

local function inBounds(terrain, x, y)
    local width, height = mapSize(terrain)
    return type(x) == "number" and type(y) == "number"
        and x % 1 == 0 and y % 1 == 0
        and x >= 1 and x <= width and y >= 1 and y <= height
end

local function isSolid(terrain, x, y)
    return terrain ~= nil and terrain.isSolid ~= nil and terrain:isSolid(x, y) or false
end

local function lineOfSight(terrain, x1, y1, x2, y2)
    return Coordinates.hasLineOfSight(x1, y1, x2, y2, function(x, y)
        return isSolid(terrain, x, y)
    end)
end

local function spatialHash(world)
    if world and world.getSpatialHash then return world:getSpatialHash() end
    return world and world.spatialHash or nil
end

local function entitiesAt(world, x, y)
    local spatial = spatialHash(world)
    if not spatial or not spatial.getAt then return {} end
    return spatial:getAt(x, y) or {}
end

local function isPlayer(world, entityId)
    return component(world, entityId, "Player") ~= nil
end

local function isHostile(world, source, target)
    if target == source then return false end
    if isPlayer(world, source) then return component(world, target, "Actor") ~= nil end
    return component(world, target, "Player") ~= nil
end

local function sortEntityIds(ids)
    table.sort(ids, function(a, b)
        if type(a) == "number" and type(b) == "number" then return a < b end
        return tostring(a) < tostring(b)
    end)
    return ids
end

local function hostileTargetsAt(world, source, x, y)
    local targets = {}
    local seen = {}
    for _, entityId in ipairs(entitiesAt(world, x, y)) do
        local owner = ownerOf(world, entityId)
        if not seen[owner] then
            local stats = component(world, owner, "Stats")
            if stats and stats.current.hp > 0 and isHostile(world, source, owner) then
                seen[owner] = true
                targets[#targets + 1] = owner
            end
        end
    end
    return sortEntityIds(targets)
end

local function tileIsOpen(world, terrain, source, x, y)
    return inBounds(terrain, x, y) and not isSolid(terrain, x, y)
        and not tileHasBlocker(world, source, x, y)
end

local function chebyshevDistance(x1, y1, x2, y2)
    return math.max(math.abs(x2 - x1), math.abs(y2 - y1))
end

local function directionFrom(x1, y1, x2, y2)
    local dx = x2 > x1 and 1 or (x2 < x1 and -1 or 0)
    local dy = y2 > y1 and 1 or (y2 < y1 and -1 or 0)
    return dx, dy
end

local function frontArc(centerX, centerY, dx, dy, terrain)
    local flankX, flankY = -dy, dx
    local tiles = {}
    for _, offset in ipairs({-1, 0, 1}) do
        local x = centerX + flankX * offset
        local y = centerY + flankY * offset
        if inBounds(terrain, x, y) then
            tiles[#tiles + 1] = {x = x, y = y}
        end
    end
    return tiles
end

local function hasHostileInTiles(world, terrain, source, fromX, fromY, tiles)
    for _, tile in ipairs(tiles) do
        if lineOfSight(terrain, fromX, fromY, tile.x, tile.y)
            and #hostileTargetsAt(world, source, tile.x, tile.y) > 0 then
            return true
        end
    end
    return false
end

local function getAbilityId(ctx)
    return ctx.abilityId or (ctx.ability and ctx.ability.id)
end

local function targetCoordinates(ctx, srcPos)
    local x = ctx.targetX
    local y = ctx.targetY
    if x == nil and srcPos then x = srcPos.x end
    if y == nil and srcPos then y = srcPos.y end
    return x, y
end

local function validateBasicAttack(engine, ctx)
    local world = engine.world
    local source = sourceId(ctx)
    local srcPos = position(world, source)
    local tx, ty = targetCoordinates(ctx, srcPos)
    local terrain = terrainFor(world, ctx)
    if not srcPos or not inBounds(terrain, tx, ty) then
        return false, "Target is outside the map"
    end
    if chebyshevDistance(srcPos.x, srcPos.y, tx, ty) ~= 1 then
        return false, "Target must be adjacent"
    end
    if isSolid(terrain, tx, ty) then return false, "Target is blocked" end
    if #hostileTargetsAt(world, source, tx, ty) == 0 then
        return false, "No hostile target there"
    end
    return true
end
local function prepareHeavyCleave(engine, ctx)
    local source = sourceId(ctx)
    local stats = component(engine.world, source, "Stats")
    local sensing = stats and stats.base and stats.base.sensing
        or stats and stats.computed and stats.computed.sensing
        or 0
    local formula = engine.abilities.gs_heavy_cleave.attackMetadata.armorPenPercent
    ctx.armorPenPercent = formula.base + sensing * formula.multiplier
    return true
end

local function validateStepSlash(engine, ctx)
    local world = engine.world
    local source = sourceId(ctx)
    local srcPos = position(world, source)
    local tx, ty = targetCoordinates(ctx, srcPos)
    local terrain = terrainFor(world, ctx)
    if not srcPos or not inBounds(terrain, tx, ty) then
        return false, "Target is outside the map"
    end
    if chebyshevDistance(srcPos.x, srcPos.y, tx, ty) ~= 1 then
        return false, "Target tile must be adjacent"
    end
    if isSolid(terrain, tx, ty) then return false, "Target tile is blocked" end

    local hostiles = hostileTargetsAt(world, source, tx, ty)
    if #hostiles > 0 then return true end
    if tileHasBlocker(world, source, tx, ty) then
        return false, "Target tile is occupied"
    end

    local dx, dy = directionFrom(srcPos.x, srcPos.y, tx, ty)
    local newSourceX, newSourceY = tx, ty
    local strikeCenterX, strikeCenterY = newSourceX + dx, newSourceY + dy
    local tiles = frontArc(strikeCenterX, strikeCenterY, dx, dy, terrain)
    if not hasHostileInTiles(world, terrain, source, newSourceX, newSourceY, tiles) then
        return false, "No hostile target in the slash arc"
    end
    return true
end

local function agility(engine, entityId)
    local stats = component(engine.world, entityId, "Stats")
    return (stats and stats.base and stats.base.agility)
        or (stats and stats.computed and stats.computed.agility)
        or 0
end

local function validateWolfLeap(engine, ctx)
    local world = engine.world
    local source = sourceId(ctx)
    local srcPos = position(world, source)
    local tx, ty = targetCoordinates(ctx, srcPos)
    local terrain = terrainFor(world, ctx)
    if not srcPos or not inBounds(terrain, tx, ty) then
        return false, "Landing tile is outside the map"
    end
    local distance = chebyshevDistance(srcPos.x, srcPos.y, tx, ty)
    local maxRange = agility(engine, source) >= 20 and 3 or 2
    if distance < 1 or distance > maxRange then
        return false, "Landing tile is out of range"
    end
    if not tileIsOpen(world, terrain, source, tx, ty) then
        return false, "Landing tile is blocked"
    end
    if not lineOfSight(terrain, srcPos.x, srcPos.y, tx, ty) then
        return false, "Landing tile is not in line of sight"
    end
    return true
end

local function validateStance(engine, ctx)
    local srcPos = position(engine.world, sourceId(ctx))
    if not srcPos then return false, "Caster has no position" end
    local tx, ty = targetCoordinates(ctx, srcPos)
    if tx ~= srcPos.x or ty ~= srcPos.y then return false, "Stance targets self" end
    return true
end

local function prepareStepSlash(engine, ctx)
    local world = engine.world
    local source = sourceId(ctx)
    local srcPos = position(world, source)
    local tx, ty = targetCoordinates(ctx, srcPos)
    local terrain = terrainFor(world, ctx)
    if not srcPos or not inBounds(terrain, tx, ty)
        or chebyshevDistance(srcPos.x, srcPos.y, tx, ty) ~= 1 then
        return false, "Step tile is no longer valid"
    end
    if #hostileTargetsAt(world, source, tx, ty) > 0 then
        ctx.targetX, ctx.targetY = tx, ty
        return true
    end

    if not tileIsOpen(world, terrain, source, tx, ty) then
        return false, "Step tile is no longer open"
    end
    local dx, dy = directionFrom(srcPos.x, srcPos.y, tx, ty)
    local strikeTiles = frontArc(tx + dx, ty + dy, dx, dy, terrain)
    if not hasHostileInTiles(world, terrain, source, tx, ty, strikeTiles) then
        return false, "No hostile target remains in the slash arc"
    end
    if not engine.relocateEntity then return false, "RuleEngine relocation is unavailable" end
    local moved, reason = engine:relocateEntity(source, tx, ty)
    if moved == false then return false, reason or "Could not step into target tile" end
    ctx.targetX, ctx.targetY = tx + dx, ty + dy
    return true
end

local function prepareWolfLeap(engine, ctx)
    local world = engine.world
    local source = sourceId(ctx)
    local srcPos = position(world, source)
    local tx, ty = targetCoordinates(ctx, srcPos)
    local terrain = terrainFor(world, ctx)
    local maxRange = agility(engine, source) >= 20 and 3 or 2
    if not srcPos or not inBounds(terrain, tx, ty)
        or chebyshevDistance(srcPos.x, srcPos.y, tx, ty) < 1
        or chebyshevDistance(srcPos.x, srcPos.y, tx, ty) > maxRange
        or not tileIsOpen(world, terrain, source, tx, ty)
        or not lineOfSight(terrain, srcPos.x, srcPos.y, tx, ty) then
        return false, "Landing tile is no longer valid"
    end
    if not engine.relocateEntity then return false, "RuleEngine relocation is unavailable" end
    local moved, reason = engine:relocateEntity(source, tx, ty, {skipOpportunityAttack = true})
    if moved == false then return false, reason or "Could not leap to target tile" end
    ctx.targetX, ctx.targetY = tx, ty
    return true
end

local function resolveAreaTargets(engine, ctx, abilityId)
    local world = engine.world
    local source = sourceId(ctx)
    if abilityId == "gs_stance" then return {source} end
    if abilityId == "gs_wolf_leap" then return {} end

    local srcPos = position(world, source)
    if not srcPos then return {} end
    local tx, ty = targetCoordinates(ctx, srcPos)
    local areaOriginX, areaOriginY = srcPos.x, srcPos.y
    local ability = engine.abilities[abilityId]
    if abilityId == "gs_step_slash" and #hostileTargetsAt(world, source, tx, ty) == 0 then
        local dx, dy = directionFrom(srcPos.x, srcPos.y, tx, ty)
        areaOriginX, areaOriginY = tx, ty
        tx, ty = tx + dx, ty + dy
    end
    local terrain = terrainFor(world, ctx)
    local width, height = mapSize(terrain)
    local tiles = ability.effectAreaFunc(areaOriginX, areaOriginY, tx, ty, width, height)
    local targetIds = {}
    local seen = {}

    for _, tile in ipairs(tiles) do
        if lineOfSight(terrain, areaOriginX, areaOriginY, tile.x, tile.y) then
            local ids = hostileTargetsAt(world, source, tile.x, tile.y)
            for _, entityId in ipairs(ids) do
                if not seen[entityId] then
                    seen[entityId] = true
                    targetIds[#targetIds + 1] = entityId
                end
            end
        end
    end
    return targetIds
end

local function currentWeaponHasTags(world, entityId, requiredTags)
    local weapon = component(world, entityId, "Weapon")
    local definition = weapon and WeaponDef.builtin[weapon.weaponId]
    local tags = (weapon and weapon.tags) or (definition and definition.tags) or {}
    local tagSet = {}
    for _, tag in ipairs(tags) do tagSet[tag] = true end
    for _, required in ipairs(requiredTags or {}) do
        if not tagSet[required] then return false end
    end
    return #requiredTags > 0
end

local function armorWeight(engine, entityId)
    local equipment = component(engine.world, entityId, "Equipment")
    local inventory = component(engine.world, entityId, "Inventory")
    if not equipment or not equipment.slots or not inventory or not inventory.items then return "light" end

    for _, slot in ipairs({"armor", "helmet"}) do
        local itemKey = equipment.slots[slot]
        local item = itemKey and inventory.items[itemKey]
        local definition = item and ItemDef.builtin[item.itemId]
        if definition and definition.armorWeight == "heavy" then return "heavy" end
    end
    return "light"
end

local function emit(engine, eventName, data)
    local bus = engine.events or (engine.world and engine.world.eventBus)
    if bus and bus.emit then bus:emit(eventName, data) end
end

local function applyStance(engine, ctx, preserveDuration)
    local source = sourceId(ctx)
    local bonuses = engine.abilities.gs_stance.attackMetadata.armorWeightBonuses
    local weight = armorWeight(engine, source)
    local buffs = component(engine.world, source, "Buffs")
    local activeStance = buffs and buffs.activeBuffs and buffs.activeBuffs.gs_stance_buff
    if activeStance and not preserveDuration then activeStance.greatswordAttackCount = 0 end
    local duration = preserveDuration and activeStance and activeStance.duration
        or engine.abilities.gs_stance.attackMetadata.duration
    local oppositeBuffId = weight == "heavy" and "gs_stance_light_buff" or "gs_stance_heavy_buff"
    if engine.removeBuff then
        engine:removeBuff(source, oppositeBuffId, "stance armor weight changed")
    else
        emit(engine, "BuffRemoveRequest", {
            entity = source,
            target = source,
            buffId = oppositeBuffId,
            reason = "stance armor weight changed",
        })
    end
    emit(engine, "BuffApplyRequest", {
        source = source,
        target = source,
        buffId = "gs_stance_buff",
        duration = duration,
    })
    local bonusBuffId = weight == "heavy" and "gs_stance_heavy_buff" or "gs_stance_light_buff"
    local bonus = bonuses[weight]
    emit(engine, "BuffApplyRequest", {
        source = source,
        target = source,
        buffId = bonusBuffId,
        duration = duration,
        statModifiers = bonus,
    })
end

local function attackSucceeded(outcomes)
    for _, outcome in ipairs(outcomes or {}) do
        if outcome and outcome.hit then return true end
    end
    return false
end

local function targetIdsFromOutcomes(outcomes)
    local targetIds = {}
    for _, outcome in ipairs(outcomes or {}) do
        local target = outcome and (outcome.target or outcome.entity)
        if target ~= nil then targetIds[target] = true end
    end
    return targetIds
end

local function resolveCleaveTargets(engine, ctx, outcomes)
    local world = engine.world
    local source = sourceId(ctx)
    local srcPos = position(world, source)
    if not srcPos then return {} end
    local excluded = targetIdsFromOutcomes(outcomes)
    for _, targetId in ipairs(ctx.targets or {}) do excluded[targetId] = true end
    local facingX, facingY = 0, 0
    for _, outcome in ipairs(outcomes or {}) do
        local target = outcome and (outcome.target or outcome.entity)
        if outcome and outcome.hit and target ~= nil then
            local targetPos = position(world, target)
            if targetPos then
                facingX, facingY = directionFrom(srcPos.x, srcPos.y, targetPos.x, targetPos.y)
                break
            end
        end
    end
    if facingX == 0 and facingY == 0 then
        local tx, ty = targetCoordinates(ctx, srcPos)
        facingX, facingY = directionFrom(srcPos.x, srcPos.y, tx, ty)
    end

    local terrain = terrainFor(world, ctx)
    local candidates = {}
    local seen = {}
    local tiles = {}
    for offsetY = -1, 1 do
        for offsetX = -1, 1 do
            if offsetX ~= 0 or offsetY ~= 0 then
                local forward = offsetX * facingX + offsetY * facingY
                if forward > 0 or (forward == 0 and math.abs(offsetX) + math.abs(offsetY)
                    == math.abs(facingX) + math.abs(facingY)) then
                    tiles[#tiles + 1] = {x = srcPos.x + offsetX, y = srcPos.y + offsetY}
                end
            end
        end
    end
    for _, tile in ipairs(tiles) do
        if inBounds(terrain, tile.x, tile.y)
            and lineOfSight(terrain, srcPos.x, srcPos.y, tile.x, tile.y) then
            for _, entityId in ipairs(hostileTargetsAt(world, source, tile.x, tile.y)) do
                if not excluded[entityId] and not seen[entityId] then
                    seen[entityId] = true
                    candidates[#candidates + 1] = entityId
                end
            end
        end
    end
    return candidates
end

local function onGreatswordAttackComplete(engine, ctx, outcomes)
    if not attackSucceeded(outcomes) then return end
    local source = sourceId(ctx)
    local requirements = engine.abilities.gs_brutal_training.requiresWeaponTags
    if not currentWeaponHasTags(engine.world, source, requirements) then return end

    local buffs = component(engine.world, source, "Buffs")
    local stance = buffs and buffs.activeBuffs and buffs.activeBuffs.gs_stance_buff
    if not stance then return end

    stance.greatswordAttackCount = (stance.greatswordAttackCount or 0) + 1
    if stance.greatswordAttackCount < engine.abilities.gs_stance.attackMetadata.thirdAttackEvery then return end
    stance.greatswordAttackCount = 0

    local targets = resolveCleaveTargets(engine, ctx, outcomes)
    local metadata = engine.abilities.gs_stance.attackMetadata
    for index = 1, math.min(metadata.cleaveTargetLimit, #targets) do
        engine:applyEffect("gs_stance_cleave_damage", source, targets[index], {
            damageScale = metadata.cleaveDamageScale,
            isSecondary = true,
            abilityId = getAbilityId(ctx),
            attackId = ctx.castId,
            castId = ctx.castId,
        })
    end
end

local function applyStepSlashKnockback(engine, ctx, outcome)
    if not outcome or outcome.hit == false or (outcome.newHealth and outcome.newHealth <= 0) then return end
    local metadata = engine.abilities.gs_step_slash.attackMetadata
    local chanceSpec = metadata.knockbackChance
    local source = sourceId(ctx)
    local stats = component(engine.world, source, "Stats")
    local value = stats and stats.base and stats.base[chanceSpec.stat]
        or stats and stats.computed and stats.computed[chanceSpec.stat]
        or 0
    local chance = math.min(chanceSpec.cap, chanceSpec.base + value * chanceSpec.multiplier)
    if math.random() < chance then
        emit(engine, "KnockbackRequest", {
            source = source,
            target = outcome.target or ctx.target,
            distance = metadata.knockbackDistance,
            attackDamage = outcome.actualDamage,
            attackWeaponId = outcome.attackWeaponId,
            abilityId = getAbilityId(ctx),
            attackId = ctx.castId,
            castId = ctx.castId,
        })
    end
end

local function applyHeavyCleaveBleed(engine, ctx, outcome)
    if not outcome or outcome.hit == false or (outcome.newHealth and outcome.newHealth <= 0) then return end
    local metadata = engine.abilities.gs_heavy_cleave.attackMetadata
    local chanceSpec = metadata.bleedChance
    local source = sourceId(ctx)
    local stats = component(engine.world, source, "Stats")
    local sensing = stats and stats.base and stats.base[chanceSpec.stat]
        or stats and stats.computed and stats.computed[chanceSpec.stat]
        or 0
    local chance = math.min(chanceSpec.cap, chanceSpec.base + sensing * chanceSpec.multiplier)
    if math.random() < chance then
        emit(engine, "BuffApplyRequest", {
            source = source,
            target = outcome.target or ctx.target,
            buffId = "bleeding",
            duration = metadata.bleedDuration,
            attackWeaponId = outcome.attackWeaponId, abilityId = getAbilityId(ctx),
            attackId = ctx.castId, castId = ctx.castId,
        })
    end
end

local function learned(world, entityId, abilityId)
    local ability = component(world, entityId, "Ability")
    return ability and ability.abilities and ability.abilities[abilityId] == true
end

local function applyEdgeStack(engine, source)
    if not learned(engine.world, source, "gs_edge")
        or not currentWeaponHasTags(engine.world, source, {"two-handed", "sword"}) then return end
    emit(engine, "BuffApplyRequest", {
        source = source, target = source, buffId = "gs_edge_buff", duration = 6,
    })
end

local function getGreatswordEnergyCost(engine, entityId, abilityId, baseCost)
    local ability = engine.abilities[abilityId]
    if not ability or not ability.attackMetadata or not ability.attackMetadata.greatswordAttack
        or not learned(engine.world, entityId, "gs_edge")
        or not currentWeaponHasTags(engine.world, entityId, {"two-handed", "sword"}) then
        return baseCost
    end

    local buffs = component(engine.world, entityId, "Buffs")
    local edge = buffs and buffs.activeBuffs and buffs.activeBuffs.gs_edge_buff
    if not edge then return baseCost end
    local reduction = math.min(0.15, (edge.stacks or 1) * 0.05)
    return math.max(1, math.floor(baseCost * (1 - reduction)))
end

local function canAdvance(world, terrain, source, x, y, dx, dy)
    return tileIsOpen(world, terrain, source, x + dx, y + dy)
        and Coordinates.canDiagonalMove(x, y, dx, dy, function(px, py)
            return not tileIsOpen(world, terrain, source, px, py)
        end)
end

local function validateAdvance(engine, ctx)
    local world = engine.world
    local source = sourceId(ctx)
    local srcPos = position(world, source)
    local tx, ty = targetCoordinates(ctx, srcPos)
    local terrain = terrainFor(world, ctx)
    local steps = ctx.ability.attackMetadata.advanceTiles
    if not srcPos or not inBounds(terrain, tx, ty) then return false, "目标位置无效" end
    local offsetX, offsetY = tx - srcPos.x, ty - srcPos.y
    local dx, dy = directionFrom(srcPos.x, srcPos.y, tx, ty)
    if offsetX ~= dx * (steps + 1) or offsetY ~= dy * (steps + 1) or (dx == 0 and dy == 0) then
        return false, "需沿直线留出足够的冲锋距离"
    end
    if isSolid(terrain, tx, ty) or #hostileTargetsAt(world, source, tx, ty) == 0 then
        return false, "请选择冲锋方向上的敌人"
    end
    for step = 0, steps - 1 do
        if not canAdvance(world, terrain, source, srcPos.x + step * dx, srcPos.y + step * dy, dx, dy) then
            return false, "冲锋路径被阻挡"
        end
    end
    return true
end

local function prepareCharge(engine, ctx, heavy)
    local world = engine.world
    local source = sourceId(ctx)
    local srcPos = position(world, source)
    local tx, ty = targetCoordinates(ctx, srcPos)
    local dx, dy = directionFrom(srcPos.x, srcPos.y, tx, ty)
    local moved, reason = engine:relocateEntity(source, srcPos.x + dx, srcPos.y + dy, {skipOpportunityAttack = true})
    if moved == false then return false, reason or "冲锋失败" end
    ctx.chargeDirectionX, ctx.chargeDirectionY = dx, dy
    ctx.chargeBuffId = heavy and "gs_heavy_lunge_charge" or "gs_lunge_charge"
    return true
end

local function startCharge(engine, ctx)
    local source = sourceId(ctx)
    local ability = ctx.ability
    local buffId = ctx.chargeBuffId
    if not buffId then return end
    emit(engine, "BuffApplyRequest", {
        source = source, target = source, buffId = buffId,
        duration = -1, permanent = true,
    })
    local buffs = component(engine.world, source, "Buffs")
    local charge = buffs and buffs.activeBuffs and buffs.activeBuffs[buffId]
    if charge then
        charge.turnsRemaining = ability.attackMetadata.chargeTurns
        charge.dx, charge.dy = ctx.chargeDirectionX, ctx.chargeDirectionY
        charge.effectId = ability.id == "gs_heavy_lunge" and "gs_heavy_lunge_damage" or "gs_lunge_damage"
        charge.abilityId = ability.id
        charge.castId = ctx.castId
        charge.storedDamage = 0
    end
end

local function reduceGreatswordCooldowns(engine, entityId, amount)
    local ability = component(engine.world, entityId, "Ability")
    if not ability or not ability.cooldowns then return end
    for abilityId, cooldown in pairs(ability.cooldowns) do
        if abilityId:match("^gs_") and cooldown > 0 then
            ability.cooldowns[abilityId] = math.max(0, cooldown - amount)
            if ability.cooldowns[abilityId] == 0 then ability.cooldowns[abilityId] = nil end
        end
    end
end

local function retreatAfterWolfSlash(engine, ctx)
    if ctx.abilityId ~= "gs_wolf_slash" or not ctx.wolfSlashDirection then return end
    local source = sourceId(ctx)
    local pos = position(engine.world, source)
    if not pos then return end
    local dx, dy = -ctx.wolfSlashDirection.x, -ctx.wolfSlashDirection.y
    local terrain = terrainFor(engine.world, ctx)
    local twoX, twoY = pos.x + dx * 2, pos.y + dy * 2
    local oneX, oneY = pos.x + dx, pos.y + dy
    if tileIsOpen(engine.world, terrain, source, oneX, oneY)
        and tileIsOpen(engine.world, terrain, source, twoX, twoY) then
        engine:relocateEntity(source, twoX, twoY, {skipOpportunityAttack = true})
    elseif tileIsOpen(engine.world, terrain, source, oneX, oneY) then
        engine:relocateEntity(source, oneX, oneY, {skipOpportunityAttack = true})
    end
end

local function onGreatswordAbilityComplete(engine, ctx, outcomes)
    local source = sourceId(ctx)
    local abilityId = getAbilityId(ctx)
    local retreat = false
    local metadata = ctx.ability and ctx.ability.attackMetadata
    if abilityId == "basic_attack" or (metadata and metadata.greatswordAttack) then
        applyEdgeStack(engine, source)
    end

    if abilityId == "gs_stance" then
        applyStance(engine, ctx)
    elseif abilityId == "gs_lunge" or abilityId == "gs_heavy_lunge" then
        startCharge(engine, ctx)
    elseif abilityId == "gs_grip" then
        local buffs = component(engine.world, source, "Buffs")
        if buffs and buffs.activeBuffs and buffs.activeBuffs.gs_grip_buff then
            if engine.removeBuff then engine:removeBuff(source, "gs_grip_buff", "toggle_off")
            else emit(engine, "BuffRemoveRequest", {entity = source, buffId = "gs_grip_buff", reason = "toggle_off"}) end
        else
            emit(engine, "BuffApplyRequest", {
                source = source, target = source, buffId = "gs_grip_buff",
                duration = -1, permanent = true,
            })
        end
    elseif abilityId == "gs_wolf_slash" then
        reduceGreatswordCooldowns(engine, source, 1)
        retreat = true
        for _, outcome in ipairs(outcomes or {}) do
            if outcome.wasCrit then
                emit(engine, "BuffApplyRequest", {
                    source = source, target = source, buffId = "gs_wolf_slash_buff",
                    duration = engine.abilities.gs_wolf_slash.attackMetadata.critBuffDuration,
                })
                break
            end
        end
    end

    onGreatswordAttackComplete(engine, ctx, outcomes)
    if retreat then retreatAfterWolfSlash(engine, ctx) end
end

local function prepareWolfSlash(engine, ctx)
    local source = sourceId(ctx)
    local pos = position(engine.world, source)
    local tx, ty = targetCoordinates(ctx, pos)
    local dx, dy = directionFrom(pos.x, pos.y, tx, ty)
    if dx == 0 and dy == 0 then return false, "Choose a direction" end
    ctx.wolfSlashDirection = {x = dx, y = dy}
    local stats = component(engine.world, sourceId(ctx), "Stats")
    local sensing = stats and stats.base and stats.base.sensing or 0
    local agilityValue = stats and stats.base and stats.base.agility or 0
    local formula = ctx.ability.attackMetadata.critBonusFormula
    ctx.critBonus = formula.base + sensing * formula.sensing + agilityValue * formula.agility
    local moved, reason = engine:relocateEntity(source, pos.x + dx, pos.y + dy)
    if moved == false then return false, reason or "前进一步失败" end
    ctx.targetX, ctx.targetY = tx, ty
    return #hostileTargetsAt(engine.world, source, tx, ty) > 0, "Wolf Slash target moved"
end

local function processChargeTurnEnd(engine)
    local storage = engine.world.components.Buffs or {}
    local ids = {}
    for entityId in pairs(storage) do ids[#ids + 1] = entityId end
    table.sort(ids)
    for _, source in ipairs(ids) do
        local buffs = storage[source]
        local active = buffs and buffs.activeBuffs or {}
        for _, buffId in ipairs({"gs_lunge_charge", "gs_heavy_lunge_charge"}) do
            local charge = active[buffId]
            if charge then
                local stats = component(engine.world, source, "Stats")
                local sourcePos = position(engine.world, source)
                if not stats or (stats.current.hp or 0) <= 0 or not sourcePos then
                    engine:removeBuff(source, buffId, "caster_dead")
                elseif not currentWeaponHasTags(engine.world, source, {"two-handed", "sword"}) then
                    engine:removeBuff(source, buffId, "weapon_changed")
                else
                    charge.turnsRemaining = (charge.turnsRemaining or 1) - 1
                    if charge.turnsRemaining > 0 then
                        local x, y = sourcePos.x + charge.dx, sourcePos.y + charge.dy
                        if canAdvance(engine.world, Terrain.get(engine.world), source,
                            sourcePos.x, sourcePos.y, charge.dx, charge.dy) then
                            engine:relocateEntity(source, x, y, {skipOpportunityAttack = true})
                        else
                            engine:removeBuff(source, buffId, "charge_blocked")
                            emit(engine, "ChargeResolved", {
                                entity = source, abilityId = charge.abilityId, castId = charge.castId, hit = false,
                            })
                        end
                    else
                        local x, y = sourcePos.x + charge.dx, sourcePos.y + charge.dy
                        local targets = resolveAreaTargets(engine, {
                            source = source, targetX = x, targetY = y,
                            terrain = Terrain.get(engine.world),
                        },
                            charge.abilityId)
                        engine:removeBuff(source, buffId, "charge_resolved")
                        local outcomes = {}
                        if #targets > 0 then
                            local definition = engine.abilities[charge.abilityId]
                            local delayed = {}
                            for key, value in pairs(definition) do delayed[key] = value end
                            delayed.effects = {charge.effectId}
                            local context = {
                                source = source, sourceId = source, targets = targets,
                                terrain = Terrain.get(engine.world),
                                ability = delayed, abilityId = charge.abilityId,
                                targetX = x, targetY = y,
                                castId = charge.castId,
                                flatDamageBonus = charge.storedDamage or 0,
                                staggerRate = 0.50 + (stats.base.sensing or 0) * 0.02
                                    + (stats.base.agility or 0) * 0.02,
                            }
                            local _, hits = engine:applyAbility(source, delayed, charge.targetX, charge.targetY, context)
                            outcomes = hits
                            onGreatswordAttackComplete(engine, context, outcomes)
                        end
                        emit(engine, "ChargeResolved", {
                            entity = source, abilityId = charge.abilityId, castId = charge.castId,
                            hit = attackSucceeded(outcomes),
                        })
                    end
                end
            end
        end
    end
end

local function findLeapLanding(engine, source, trapX, trapY)
    local pos = position(engine.world, source)
    if not pos then return nil end
    local maxRange = agility(engine, source) >= 20 and 3 or 2
    local terrain = Terrain.get(engine.world)
    if not terrain then return nil end
    local candidates = {}
    for y = math.max(1, pos.y - maxRange), math.min(terrain.height, pos.y + maxRange) do
        for x = math.max(1, pos.x - maxRange), math.min(terrain.width, pos.x + maxRange) do
            local distance = chebyshevDistance(pos.x, pos.y, x, y)
            if distance > 0 and distance <= maxRange and tileIsOpen(engine.world, terrain, source, x, y)
                and lineOfSight(terrain, pos.x, pos.y, x, y) then
                candidates[#candidates + 1] = {
                    x = x, y = y, distance = chebyshevDistance(trapX, trapY, x, y),
                }
            end
        end
    end
    table.sort(candidates, function(a, b)
        if a.distance ~= b.distance then return a.distance > b.distance end
        if a.y ~= b.y then return a.y < b.y end
        return a.x < b.x
    end)
    return candidates[1]
end

local function onTrapTriggered(engine, data)
    local source = data and data.entity
    if not source or not learned(engine.world, source, "gs_wolf_leap")
        or not currentWeaponHasTags(engine.world, source, {"two-handed", "sword"}) then return end
    local stats = component(engine.world, source, "Stats")
    if not stats or stats.current.hp <= 0 then return end
    if math.random() >= 0.5 then return end
    local landing = findLeapLanding(engine, source, data.x, data.y)
    if landing then
        data.escaped = engine:tryUseAbility(source, "gs_wolf_leap", landing.x, landing.y, nil, true)
        if data.escaped then data.escapeAbilityId = "gs_wolf_leap" end
    end
end

local function onItemEquipped(engine, data)
    local entityId = data and data.entity
    if not entityId or data.replacing then return end
    if currentWeaponHasTags(engine.world, entityId, {"two-handed", "sword"}) then
        local buffs = component(engine.world, entityId, "Buffs")
        if (data.slot == "armor" or data.slot == "helmet")
            and buffs and buffs.activeBuffs and buffs.activeBuffs.gs_stance_buff then
            applyStance(engine, {source = entityId, abilityId = "gs_stance"}, true)
        end
    else
        for _, buffId in ipairs({
            "gs_stance_buff", "gs_stance_heavy_buff", "gs_stance_light_buff",
            "gs_edge_buff", "gs_edge_kill_buff", "gs_grip_buff", "gs_wolf_slash_buff",
            "gs_lunge_charge", "gs_heavy_lunge_charge",
        }) do
            engine:removeBuff(entityId, buffId, "weapon_changed")
        end
    end
end

local function onGreatswordKill(engine, data)
    local source = data and data.killer
    local weapon = data and WeaponDef.builtin[data.attackWeaponId]
    if not source or not weapon or not currentWeaponHasTags(engine.world, source, {"two-handed", "sword"}) then return end
    local twoHanded, sword
    for _, tag in ipairs(weapon.tags or {}) do
        if tag == "two-handed" then twoHanded = true end
        if tag == "sword" then sword = true end
    end
    if not twoHanded or not sword then return end
    if learned(engine.world, source, "gs_edge") then
        emit(engine, "BuffApplyRequest", {
            source = source, target = source, buffId = "gs_edge_kill_buff", duration = 6,
        })
    end
    if learned(engine.world, source, "gs_unstoppable") then
        emit(engine, "EnergyRestoreRequest", {
            source = source, target = source, effectId = "gs_unstoppable",
            baseValue = 5, result = {},
        })
    end
end

local function prepareHeavyCharge(engine, ctx)
    return prepareCharge(engine, ctx, true)
end

local function prepareLightCharge(engine, ctx)
    return prepareCharge(engine, ctx, false)
end

local function validateWith(id)
    if id == "basic_attack" or id == "gs_heavy_cleave" then return validateBasicAttack end
    if id == "gs_step_slash" then return validateStepSlash end
    if id == "gs_stance" then return validateStance end
    if id == "gs_wolf_leap" then return validateWolfLeap end
end

local function resolveWith(id)
    return function(engine, ctx)
        return resolveAreaTargets(engine, ctx, id)
    end
end

function Greatsword.register(engine)
    assert(engine and engine.registerAbilityHooks, "RuleEngine must expose registerAbilityHooks")

    local hooksByAbility = {
        basic_attack = {
            validate = validateWith("basic_attack"),
            resolveTargets = resolveWith("basic_attack"),
            onCastComplete = onGreatswordAbilityComplete,
        },
        gs_step_slash = {
            validate = validateWith("gs_step_slash"),
            prepare = prepareStepSlash,
            resolveTargets = resolveWith("gs_step_slash"),
            onHit = applyStepSlashKnockback,
            onCastComplete = onGreatswordAbilityComplete,
        },
        gs_heavy_cleave = {
            validate = validateWith("gs_heavy_cleave"),
            prepare = prepareHeavyCleave,
            resolveTargets = resolveWith("gs_heavy_cleave"),
            onHit = applyHeavyCleaveBleed,
            onCastComplete = onGreatswordAbilityComplete,
        },
        gs_stance = {
            validate = validateWith("gs_stance"),
            resolveTargets = resolveWith("gs_stance"),
            onCastComplete = onGreatswordAbilityComplete,
        },
        gs_wolf_leap = {
            validate = validateWith("gs_wolf_leap"),
            prepare = prepareWolfLeap,
            resolveTargets = resolveWith("gs_wolf_leap"),
            onCastComplete = onGreatswordAbilityComplete,
        },
        gs_lunge = {
            validate = validateAdvance,
            prepare = prepareLightCharge,
            resolveTargets = resolveWith("gs_lunge"),
            onCastComplete = onGreatswordAbilityComplete,
        },
        gs_heavy_lunge = {
            validate = validateAdvance,
            prepare = prepareHeavyCharge,
            resolveTargets = resolveWith("gs_heavy_lunge"),
            onCastComplete = onGreatswordAbilityComplete,
        },
        gs_wolf_slash = {
            validate = validateAdvance,
            prepare = prepareWolfSlash,
            resolveTargets = resolveWith("gs_wolf_slash"),
            onCastComplete = onGreatswordAbilityComplete,
        },
        gs_grip = {
            validate = validateStance,
            resolveTargets = resolveWith("gs_grip"),
            onCastComplete = onGreatswordAbilityComplete,
        },
    }

    for abilityId, hooks in pairs(hooksByAbility) do
        if abilityId ~= "basic_attack" then hooks.getEnergyCost = getGreatswordEnergyCost end
        engine:registerAbilityHooks(abilityId, hooks)
    end
    if engine.events then
        engine.events:on("TurnEnd", function() processChargeTurnEnd(engine) end, 200)
        engine.events:on("TrapTriggered", function(data) onTrapTriggered(engine, data) end)
        engine.events:on("EntityDied", function(data) onGreatswordKill(engine, data) end, 200)
        engine.events:on("ItemEquipped", function(data) onItemEquipped(engine, data) end)
        engine.events:on("ItemUnequipped", function(data) onItemEquipped(engine, data) end)
    end
    return hooksByAbility
end


return Greatsword
