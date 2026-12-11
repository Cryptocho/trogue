-- Greatsword ability hooks. Combat effects remain in RuleEngine; this module only
-- validates targeting, describes exact targets, and emits rule requests.

local AbilityDef = require("src.data.definitions.ability")
local ItemDef = require("src.data.definitions.item")
local WeaponDef = require("src.data.definitions.weapon")
local Coordinates = require("src.core.coordinates")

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

local function mapRenderer(world)
    if world and world.getSystem then return world:getSystem("MapRenderer") end
    return world and world.systems and world.systems.MapRenderer or nil
end

local function mapSize(renderer)
    return renderer and renderer.width or 0, renderer and renderer.height or 0
end

local function inBounds(renderer, x, y)
    local width, height = mapSize(renderer)
    return type(x) == "number" and type(y) == "number"
        and x % 1 == 0 and y % 1 == 0
        and x >= 1 and x <= width and y >= 1 and y <= height
end

local function isSolid(renderer, x, y)
    return renderer ~= nil and renderer.isSolid ~= nil and renderer:isSolid(x, y) or false
end

local function lineOfSight(renderer, x1, y1, x2, y2)
    return Coordinates.hasLineOfSight(x1, y1, x2, y2, function(x, y)
        return isSolid(renderer, x, y)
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
    for _, entityId in ipairs(entitiesAt(world, x, y)) do
        if isHostile(world, source, entityId) then
            targets[#targets + 1] = entityId
        end
    end
    return sortEntityIds(targets)
end

local function tileHasBlocker(world, source, x, y)
    for _, entityId in ipairs(entitiesAt(world, x, y)) do
        if entityId ~= source and (
            component(world, entityId, "Actor") ~= nil
            or component(world, entityId, "Player") ~= nil
            or component(world, entityId, "Solid") ~= nil
        ) then
            return true
        end
    end
    return false
end

local function tileIsOpen(world, renderer, source, x, y)
    return inBounds(renderer, x, y) and not isSolid(renderer, x, y)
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

local function frontArc(centerX, centerY, dx, dy, renderer)
    local flankX, flankY = -dy, dx
    local tiles = {}
    for _, offset in ipairs({-1, 0, 1}) do
        local x = centerX + flankX * offset
        local y = centerY + flankY * offset
        if inBounds(renderer, x, y) then
            tiles[#tiles + 1] = {x = x, y = y}
        end
    end
    return tiles
end

local function hasHostileInTiles(world, renderer, source, fromX, fromY, tiles)
    for _, tile in ipairs(tiles) do
        if lineOfSight(renderer, fromX, fromY, tile.x, tile.y)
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
    local renderer = mapRenderer(world)
    if not srcPos or not inBounds(renderer, tx, ty) then
        return false, "Target is outside the map"
    end
    if chebyshevDistance(srcPos.x, srcPos.y, tx, ty) ~= 1 then
        return false, "Target must be adjacent"
    end
    if isSolid(renderer, tx, ty) then return false, "Target is blocked" end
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
    ctx.armorPenBonus = math.floor(4 + sensing * 0.5)
    return true
end

local function validateStepSlash(engine, ctx)
    local world = engine.world
    local source = sourceId(ctx)
    local srcPos = position(world, source)
    local tx, ty = targetCoordinates(ctx, srcPos)
    local renderer = mapRenderer(world)
    if not srcPos or not inBounds(renderer, tx, ty) then
        return false, "Target is outside the map"
    end
    if chebyshevDistance(srcPos.x, srcPos.y, tx, ty) ~= 1 then
        return false, "Target tile must be adjacent"
    end
    if isSolid(renderer, tx, ty) then return false, "Target tile is blocked" end

    local hostiles = hostileTargetsAt(world, source, tx, ty)
    if #hostiles > 0 then return true end
    if tileHasBlocker(world, source, tx, ty) then
        return false, "Target tile is occupied"
    end

    local dx, dy = directionFrom(srcPos.x, srcPos.y, tx, ty)
    local newSourceX, newSourceY = tx, ty
    local strikeCenterX, strikeCenterY = newSourceX + dx, newSourceY + dy
    local tiles = frontArc(strikeCenterX, strikeCenterY, dx, dy, renderer)
    if not hasHostileInTiles(world, renderer, source, newSourceX, newSourceY, tiles) then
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
    local renderer = mapRenderer(world)
    if not srcPos or not inBounds(renderer, tx, ty) then
        return false, "Landing tile is outside the map"
    end
    local distance = chebyshevDistance(srcPos.x, srcPos.y, tx, ty)
    local maxRange = agility(engine, source) >= 20 and 3 or 2
    if distance < 1 or distance > maxRange then
        return false, "Landing tile is out of range"
    end
    if not tileIsOpen(world, renderer, source, tx, ty) then
        return false, "Landing tile is blocked"
    end
    if not lineOfSight(renderer, srcPos.x, srcPos.y, tx, ty) then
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
    local renderer = mapRenderer(world)
    if not srcPos or not inBounds(renderer, tx, ty)
        or chebyshevDistance(srcPos.x, srcPos.y, tx, ty) ~= 1 then
        return false, "Step tile is no longer valid"
    end
    if #hostileTargetsAt(world, source, tx, ty) > 0 then
        ctx.targetX, ctx.targetY = tx, ty
        return true
    end

    if not tileIsOpen(world, renderer, source, tx, ty) then
        return false, "Step tile is no longer open"
    end
    local dx, dy = directionFrom(srcPos.x, srcPos.y, tx, ty)
    local strikeTiles = frontArc(tx + dx, ty + dy, dx, dy, renderer)
    if not hasHostileInTiles(world, renderer, source, tx, ty, strikeTiles) then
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
    local renderer = mapRenderer(world)
    local maxRange = agility(engine, source) >= 20 and 3 or 2
    if not srcPos or not inBounds(renderer, tx, ty)
        or chebyshevDistance(srcPos.x, srcPos.y, tx, ty) < 1
        or chebyshevDistance(srcPos.x, srcPos.y, tx, ty) > maxRange
        or not tileIsOpen(world, renderer, source, tx, ty)
        or not lineOfSight(renderer, srcPos.x, srcPos.y, tx, ty) then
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
    local ability = AbilityDef.builtin[abilityId]
    if abilityId == "gs_step_slash" and #hostileTargetsAt(world, source, tx, ty) == 0 then
        local dx, dy = directionFrom(srcPos.x, srcPos.y, tx, ty)
        areaOriginX, areaOriginY = tx, ty
        tx, ty = tx + dx, ty + dy
    end
    local renderer = mapRenderer(world)
    local width, height = mapSize(renderer)
    local tiles = ability.effectAreaFunc(areaOriginX, areaOriginY, tx, ty, width, height)
    local targetIds = {}
    local seen = {}

    for _, tile in ipairs(tiles) do
        if lineOfSight(renderer, areaOriginX, areaOriginY, tile.x, tile.y) then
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

local function applyStance(engine, ctx)
    local source = sourceId(ctx)
    local bonuses = AbilityDef.builtin.gs_stance.attackMetadata.armorWeightBonuses
    local weight = armorWeight(engine, source)
    local buffs = component(engine.world, source, "Buffs")
    local activeStance = buffs and buffs.activeBuffs and buffs.activeBuffs.gs_stance_buff
    if activeStance then activeStance.greatswordAttackCount = 0 end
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
        duration = AbilityDef.builtin.gs_stance.attackMetadata.duration,
    })
    local bonusBuffId = weight == "heavy" and "gs_stance_heavy_buff" or "gs_stance_light_buff"
    local bonus = bonuses[weight]
    emit(engine, "BuffApplyRequest", {
        source = source,
        target = source,
        buffId = bonusBuffId,
        duration = AbilityDef.builtin.gs_stance.attackMetadata.duration,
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
    local tx, ty = targetCoordinates(ctx, srcPos)
    local dx, dy = directionFrom(srcPos.x, srcPos.y, tx, ty)
    if dx == 0 and dy == 0 then return {} end

    local primaryPositions = {}
    local primarySeen = {}
    local excluded = targetIdsFromOutcomes(outcomes)
    for _, targetId in ipairs(ctx.targets or {}) do excluded[targetId] = true end
    for _, outcome in ipairs(outcomes or {}) do
        local target = outcome and (outcome.target or outcome.entity)
        if outcome and outcome.hit and target ~= nil and not primarySeen[target] then
            local targetPos = position(world, target)
            if targetPos then
                primarySeen[target] = true
                primaryPositions[#primaryPositions + 1] = {id = target, x = targetPos.x, y = targetPos.y}
            end
        end
    end
    table.sort(primaryPositions, function(a, b)
        if a.y ~= b.y then return a.y < b.y end
        if a.x ~= b.x then return a.x < b.x end
        return tostring(a.id) < tostring(b.id)
    end)

    local renderer = mapRenderer(world)
    local candidates = {}
    local seen = {}
    for _, primary in ipairs(primaryPositions) do
        for offsetY = -1, 1 do
            for offsetX = -1, 1 do
                if offsetX ~= 0 or offsetY ~= 0 then
                    local x, y = primary.x + offsetX, primary.y + offsetY
                    local isInFront = (x - srcPos.x) * dx + (y - srcPos.y) * dy > 0
                    if isInFront and inBounds(renderer, x, y)
                        and lineOfSight(renderer, srcPos.x, srcPos.y, x, y) then
                        for _, entityId in ipairs(hostileTargetsAt(world, source, x, y)) do
                            if not excluded[entityId] and not seen[entityId] then
                                seen[entityId] = true
                                candidates[#candidates + 1] = entityId
                            end
                        end
                    end
                end
            end
        end
    end
    return candidates
end

local function onGreatswordAttackComplete(engine, ctx, outcomes)
    if not attackSucceeded(outcomes) then return end
    local source = sourceId(ctx)
    local requirements = AbilityDef.builtin.gs_brutal_training.requiresWeaponTags
    if not currentWeaponHasTags(engine.world, source, requirements) then return end

    local buffs = component(engine.world, source, "Buffs")
    local stance = buffs and buffs.activeBuffs and buffs.activeBuffs.gs_stance_buff
    if not stance then return end

    stance.greatswordAttackCount = (stance.greatswordAttackCount or 0) + 1
    if stance.greatswordAttackCount < AbilityDef.builtin.gs_stance.attackMetadata.thirdAttackEvery then return end
    stance.greatswordAttackCount = 0

    local targets = resolveCleaveTargets(engine, ctx, outcomes)
    local metadata = AbilityDef.builtin.gs_stance.attackMetadata
    for index = 1, math.min(metadata.cleaveTargetLimit, #targets) do
        engine:applyEffect("gs_stance_cleave_damage", source, targets[index], {
            damageScale = metadata.cleaveDamageScale,
            armorPenBonus = ctx.armorPenBonus,
            isSecondary = true,
            abilityId = getAbilityId(ctx),
            attackId = ctx.castId,
        })
    end
end

local function applyStepSlashKnockback(engine, ctx, outcome)
    if not outcome or outcome.hit == false then return end
    local metadata = AbilityDef.builtin.gs_step_slash.attackMetadata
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
            abilityId = getAbilityId(ctx),
            attackId = ctx.castId,
        })
    end
end

local function applyHeavyCleaveBleed(engine, ctx, outcome)
    if not outcome or outcome.hit == false then return end
    local metadata = AbilityDef.builtin.gs_heavy_cleave.attackMetadata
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
        })
    end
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
            onCastComplete = onGreatswordAttackComplete,
        },
        gs_step_slash = {
            validate = validateWith("gs_step_slash"),
            prepare = prepareStepSlash,
            resolveTargets = resolveWith("gs_step_slash"),
            onHit = applyStepSlashKnockback,
            onCastComplete = onGreatswordAttackComplete,
        },
        gs_heavy_cleave = {
            validate = validateWith("gs_heavy_cleave"),
            prepare = prepareHeavyCleave,
            resolveTargets = resolveWith("gs_heavy_cleave"),
            onHit = applyHeavyCleaveBleed,
            onCastComplete = onGreatswordAttackComplete,
        },
        gs_stance = {
            validate = validateWith("gs_stance"),
            resolveTargets = resolveWith("gs_stance"),
            onCastComplete = applyStance,
        },
        gs_wolf_leap = {
            validate = validateWith("gs_wolf_leap"),
            prepare = prepareWolfLeap,
            resolveTargets = resolveWith("gs_wolf_leap"),
        },
    }

    for abilityId, hooks in pairs(hooksByAbility) do
        engine:registerAbilityHooks(abilityId, hooks)
    end
    return hooksByAbility
end


return Greatsword
