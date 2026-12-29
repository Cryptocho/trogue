-- Dagger ability hooks for direct targeting, movement, reactions, and follow-up hits.
local AbilityDef = require("src.data.definitions.ability")
local ItemDef = require("src.data.definitions.item")
local WeaponDef = require("src.data.definitions.weapon")
local Coordinates = require("src.core.coordinates")
local Terrain = require("src.core.terrain")
local Occupancy = require("src.core.occupancy")
local tileHasBlocker = Occupancy.tileHasBlocker
local ownerOf = Occupancy.ownerOf

local Dagger = {}

local function component(world, entityId, name)
    if world and world.getComponent then return world:getComponent(entityId, name) end
    local storage = world and world.components and world.components[name]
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

local function inBounds(terrain, x, y)
    return terrain and x and y and x >= 1 and y >= 1
        and x <= terrain.width and y <= terrain.height
end

local function isSolid(terrain, x, y)
    return terrain and terrain.isSolid and terrain:isSolid(x, y) or false
end

local function openTile(world, terrain, entityId, x, y)
    return inBounds(terrain, x, y) and not isSolid(terrain, x, y)
        and not tileHasBlocker(world, entityId, x, y)
end

local function distance(x1, y1, x2, y2)
    return math.max(math.abs(x2 - x1), math.abs(y2 - y1))
end

local function hasTags(world, entityId, wanted)
    local weapon = component(world, entityId, "Weapon")
    local definition = weapon and WeaponDef.builtin[weapon.weaponId]
    local tags = (weapon and weapon.tags) or (definition and definition.tags) or {}
    local found = {}
    for _, tag in ipairs(tags) do found[tag] = true end
    for _, tag in ipairs(wanted) do if not found[tag] then return false end end
    return true
end

local function learned(world, entityId, abilityId)
    local ability = component(world, entityId, "Ability")
    return ability and ability.abilities and ability.abilities[abilityId] == true
end

local function isHostile(world, source, target)
    if target == source then return false end
    if component(world, source, "Player") then return component(world, target, "Actor") ~= nil end
    return component(world, target, "Player") ~= nil
end

local function hostilesAt(world, source, x, y)
    local found = {}
    local seen = {}
    for _, entityId in ipairs(world:getSpatialHash():getAt(x, y) or {}) do
        local owner = ownerOf(world, entityId)
        if not seen[owner] then
            local stats = component(world, owner, "Stats")
            if stats and (stats.current.hp or 0) > 0 and isHostile(world, source, owner) then
                seen[owner] = true
                found[#found + 1] = owner
            end
        end
    end
    table.sort(found)
    return found
end

local function adjacentBleedingCount(world, source)
    local pos = position(world, source)
    if not pos then return 0 end
    local count = 0
    for dy = -1, 1 do
        for dx = -1, 1 do
            if dx ~= 0 or dy ~= 0 then
                for _, target in ipairs(hostilesAt(world, source, pos.x + dx, pos.y + dy)) do
                    local buffs = component(world, target, "Buffs")
                    if buffs and buffs.activeBuffs and buffs.activeBuffs.bleeding then
                        count = math.min(5, count + 1)
                    end
                end
            end
        end
    end
    return count
end

local function emit(engine, eventName, data)
    local events = engine.events or engine.world.eventBus
    if events then events:emit(eventName, data) end
    return data
end

local function requestBuff(engine, source, target, buffId, duration, modifiers, extra)
    local request = {
        source = source, target = target, buffId = buffId,
        duration = duration, statModifiers = modifiers, result = {},
    }
    for key, value in pairs(extra or {}) do request[key] = value end
    emit(engine, "BuffApplyRequest", request)
    return request.result and request.result.success == true
end

local function formulaValue(stats, formula)
    stats = stats and stats.base or {}
    local value = formula.base or 0
    value = value + (stats.sensing or 0) * (formula.sensing or 0)
    value = value + (stats.agility or 0) * (formula.agility or 0)
    return value
end

local function prepareDaggerAttack(engine, ctx)
    local source = sourceId(ctx)
    if not hasTags(engine.world, source, {"dagger"}) then return true end
    local stats = component(engine.world, source, "Stats")
    local sensing = stats and stats.base and stats.base.sensing or 0
    local id = ctx.abilityId
    local metadata = ctx.ability and ctx.ability.attackMetadata or {}

    if learned(engine.world, source, "dg_mastery") then
        for _, target in ipairs(ctx.targets or {}) do
            local ai = component(engine.world, target, "AIState")
            if not ai or ai.state == "idle" then
                ctx.finalDamageScale = (ctx.finalDamageScale or 1) * 1.10
                break
            end
        end
    end
    if learned(engine.world, source, "dg_bloodlust") then
        local bleedingCount = adjacentBleedingCount(engine.world, source)
        ctx.critBonus = (ctx.critBonus or 0) + bleedingCount * 0.02
        ctx.weaponDamageScale = (ctx.weaponDamageScale or 1) * (1 + bleedingCount * 0.02)
    end

    if id == "dg_ambush" then
        ctx.armorPenPercent = formulaValue(stats, metadata.armorPenPercent)
    elseif id == "dg_weakness" then
        ctx.weaponDamageScale = (ctx.weaponDamageScale or 1) * metadata.weaponDamageScale
        ctx.hitBonus = (ctx.hitBonus or 0) + metadata.hitBonus
        ctx.armorPenPercent = metadata.armorPenPercent
    elseif id == "dg_hunt" then
        ctx.armorPenBonus = formulaValue(stats, metadata.armorPenBonusFormula)
        ctx.bleedChance = math.min(1, formulaValue(stats, metadata.bleedChanceFormula))
        local weapon = engine:getResolvedWeaponStats(source)
        local formula = metadata.limbDamageBonusFormula
        ctx.limbDamageBonus = (weapon.limbDamage or 0) * formula.limbPercent + sensing * formula.sensing
    end
    return true
end

local function validateDaggerDash(engine, ctx)
    local source = sourceId(ctx)
    local pos = position(engine.world, source)
    local terrain = terrainFor(engine.world, ctx)
    local tx, ty = ctx.targetX, ctx.targetY
    if not pos or not inBounds(terrain, tx, ty) then return false, "目标位置无效" end
    local range = distance(pos.x, pos.y, tx, ty)
    if range < 1 or range > 3 then return false, "碎步最多移动三格" end
    local deltaX, deltaY = math.abs(tx - pos.x), math.abs(ty - pos.y)
    if deltaX > 0 and deltaY > 0 and deltaX ~= deltaY then
        return false, "碎步只能沿八个方向直线突进"
    end
    if not Coordinates.hasLineOfSight(pos.x, pos.y, tx, ty,
        function(x, y) return isSolid(terrain, x, y) end) then
        return false, "突进路径被遮挡"
    end
    local dx = tx > pos.x and 1 or (tx < pos.x and -1 or 0)
    local dy = ty > pos.y and 1 or (ty < pos.y and -1 or 0)
    local x, y = pos.x, pos.y
    for _ = 1, range do
        local nx, ny = x + dx, y + dy
        if not openTile(engine.world, terrain, source, nx, ny) then return false, "突进路径被阻挡" end
        if dx ~= 0 and dy ~= 0 and not Coordinates.canDiagonalMove(x, y, dx, dy, function(px, py)
            return isSolid(terrain, px, py) or tileHasBlocker(engine.world, source, px, py)
        end) then return false, "无法斜穿阻挡" end
        x, y = nx, ny
    end
    return true
end

local function prepareDaggerDash(engine, ctx)
    local source = sourceId(ctx)
    local pos = position(engine.world, source)
    if not pos or not validateDaggerDash(engine, ctx) then return false, "突进路径不再有效" end
    return engine:relocateEntity(source, ctx.targetX, ctx.targetY, {skipOpportunityAttack = true})
end

local function validateDaggerEscape(engine, ctx)
    local source = sourceId(ctx)
    local pos = position(engine.world, source)
    local terrain = terrainFor(engine.world, ctx)
    local tx, ty = ctx.targetX, ctx.targetY
    if not pos or not inBounds(terrain, tx, ty) then return false, "落点无效" end
    local closeEnemies = 0
    for dy = -1, 1 do
        for dx = -1, 1 do
            if dx ~= 0 or dy ~= 0 then
                closeEnemies = closeEnemies + #hostilesAt(engine.world, source, pos.x + dx, pos.y + dy)
            end
        end
    end
    local maxRange = 4 - closeEnemies
    local actualRange = distance(pos.x, pos.y, tx, ty)
    if actualRange < 1 or actualRange > maxRange then return false, "附近敌人限制了跃迁距离" end
    if not openTile(engine.world, terrain, source, tx, ty) then return false, "落点被阻挡" end
    if not Coordinates.hasLineOfSight(pos.x, pos.y, tx, ty,
        function(x, y) return isSolid(terrain, x, y) end) then
        return false, "落点不在视线内"
    end
    return true
end

local function prepareDaggerEscape(engine, ctx)
    local valid = validateDaggerEscape(engine, ctx)
    if not valid then return false, "落点不再有效" end
    return engine:relocateEntity(sourceId(ctx), ctx.targetX, ctx.targetY, {skipOpportunityAttack = true})
end

local function armorWeight(engine, entityId)
    local equipment = component(engine.world, entityId, "Equipment")
    local inventory = component(engine.world, entityId, "Inventory")
    for _, slot in ipairs({"armor", "helmet"}) do
        local key = equipment and equipment.slots and equipment.slots[slot]
        local item = key and inventory and inventory.items and inventory.items[key]
        local definition = item and ItemDef.builtin[item.itemId]
        if definition and definition.armorWeight == "heavy" then return "heavy" end
    end
    return "light"
end

local function applyDaggerStance(engine, source, duration)
    local metadata = AbilityDef.builtin.dg_stance.attackMetadata
    local bonuses = metadata[armorWeight(engine, source)]
    local modifiers = {dodge = 5}
    for stat, value in pairs(bonuses) do modifiers[stat] = (modifiers[stat] or 0) + value end
    requestBuff(engine, source, source, "dg_stance_buff", duration or metadata.duration, modifiers)
end

local function applyParry(engine, ctx)
    local source = sourceId(ctx)
    local stats = component(engine.world, source, "Stats")
    local base = stats and stats.base or {}
    requestBuff(engine, source, source, "dg_parry_buff", 1, {
        blockChance = (base.agility or 0) * 0.5 + (base.sensing or 0) * 0.5,
    })
end

local function applyDaggerEscapeBuff(engine, ctx)
    local source = sourceId(ctx)
    local stats = component(engine.world, source, "Stats")
    local agility = stats and stats.base and stats.base.agility or 0
    local sensing = stats and stats.base and stats.base.sensing or 0
    local pos = position(engine.world, source)
    local enemies = 0
    if pos then
        for dy = -1, 1 do
            for dx = -1, 1 do
                if dx ~= 0 or dy ~= 0 then
                    enemies = enemies + #hostilesAt(engine.world, source, pos.x + dx, pos.y + dy)
                end
            end
        end
    end
    requestBuff(engine, source, source, "dg_escape_buff", 2, {
        dodge = agility,
        blockChance = enemies * sensing * 0.5,
        blockPower = enemies * sensing * 2,
    })
end

local function applyAmbushBleed(engine, ctx, outcome)
    if not outcome or not outcome.hit or outcome.newHealth <= 0 then return end
    local source = sourceId(ctx)
    local target = outcome.target or ctx.target
    local stats = component(engine.world, source, "Stats")
    local metadata = ctx.ability.attackMetadata
    local chance = formulaValue(stats, metadata.bleedChanceFormula)
    if requestBuff(engine, source, target, "bleeding", metadata.bleedDuration, nil, {
        chance = chance, attackWeaponId = outcome.attackWeaponId, abilityId = ctx.abilityId,
        attackId = ctx.castId, castId = ctx.castId,
    }) then
        requestBuff(engine, source, target, "dg_bleed_weakness_buff", metadata.bleedDuration)
    end
end

local function applyWeaknessFollowup(engine, ctx, outcome)
    if not outcome or not outcome.hit or outcome.wasBlocked or outcome.newHealth <= 0 then return end
    local source = sourceId(ctx)
    local target = outcome.target or ctx.target
    local followup = {
        source = source, sourceId = source, abilityId = "basic_attack",
        ability = AbilityDef.builtin.basic_attack, targets = {target},
    }
    prepareDaggerAttack(engine, followup)
    engine:applyEffect("gs_basic_damage", source, target, {
        abilityId = "dg_weakness", attackId = ctx.castId, castId = ctx.castId,
        weaponDamageScale = followup.weaponDamageScale, finalDamageScale = followup.finalDamageScale,
        hitBonus = followup.hitBonus, critBonus = followup.critBonus,
        armorPenBonus = followup.armorPenBonus, isSecondary = true,
    })
end

local function applyHuntEffects(engine, ctx, outcome)
    if not outcome or not outcome.hit or outcome.wasBlocked then return end
    local source = sourceId(ctx)
    local target = outcome.target or ctx.target
    local targetStats = component(engine.world, target, "Stats")
    if not targetStats or (targetStats.current.hp or 0) <= 0 then return end
    if outcome.isSecondary then
        local weapon = engine:getResolvedWeaponStats(source)
        local limb = engine:damageLimb(target,
            (weapon.limbDamage or 0) + (ctx.limbDamageBonus or 0), nil, source)
        outcome.crippledLimb = limb and limb.crippled and limb.part or nil
    end
    if (ctx.bleedChance or 0) > 0 then
        requestBuff(engine, source, target, "bleeding", 3, nil, {
            chance = ctx.bleedChance, attackWeaponId = outcome.attackWeaponId, abilityId = ctx.abilityId,
            attackId = ctx.castId, castId = ctx.castId,
        })
    end
    if outcome.crippledLimb then
        local targetPos = position(engine.world, target)
        if not targetPos then return end
        local repeated = {
            source = source, sourceId = source, target = target,
            targetX = targetPos.x, targetY = targetPos.y,
            ability = AbilityDef.builtin.dg_hunt, abilityId = "dg_hunt",
            targets = {target}, castId = ctx.castId,
            isSecondary = true, repeatAbilityHooks = true,
        }
        prepareDaggerAttack(engine, repeated)
        engine:applyAbility(source, AbilityDef.builtin.dg_hunt, targetPos.x, targetPos.y, repeated)
    end
end

local function onDaggerStepComplete(engine, ctx)
    if ctx.abilityId ~= "dg_step" or not learned(engine.world, sourceId(ctx), "dg_footwork") then return end
    requestBuff(engine, sourceId(ctx), sourceId(ctx), "dg_footwork_buff", 2)
end

local function resolveParry(engine, data)
    if not data or data.isSecondary or not data.target or not data.source then return end
    local defender = component(engine.world, data.target, "Stats")
    local defendingPos, attackingPos = position(engine.world, data.target), position(engine.world, data.source)
    if not defender or defender.current.hp <= 0 or not defendingPos or not attackingPos
        or distance(defendingPos.x, defendingPos.y, attackingPos.x, attackingPos.y) > 1
        or not hasTags(engine.world, data.target, {"dagger"})
        or not learned(engine.world, data.target, "dg_parry") then return end
    local buffs = component(engine.world, data.target, "Buffs")
    local activeParry = buffs and buffs.activeBuffs and buffs.activeBuffs.dg_parry_buff
    if not activeParry and math.random() >= 0.5 then return end
    data.riposte = true
    if activeParry then engine:removeBuff(data.target, "dg_parry_buff", "parried") end
    engine:applyEffect("dg_parry_damage", data.target, data.source, {
        abilityId = "dg_parry", flatDamageBonus = (data.blockPower or 0) * 0.4,
        isSecondary = true, attackId = data.attackId, castId = data.castId,
    })
end

local function extendStance(engine, entityId)
    local buffs = component(engine.world, entityId, "Buffs")
    local stance = buffs and buffs.activeBuffs and buffs.activeBuffs.dg_stance_buff
    if not stance then return end
    stance.duration = (stance.duration or 0) + 1
    emit(engine, "StatusChanged", {
        entity = entityId, buffId = "dg_stance_buff", active = true,
        duration = stance.duration, stacks = stance.stacks,
    })
end

local function reduceCooldowns(engine, entityId, amount)
    local ability = component(engine.world, entityId, "Ability")
    if not ability or not ability.cooldowns then return end
    for abilityId, cooldown in pairs(ability.cooldowns) do
        if abilityId:match("^dg_") and cooldown > 0 then
            local definition = AbilityDef.builtin[abilityId]
            local nextCooldown = cooldown - amount
            if nextCooldown <= 0 and definition and definition.maxCharges and definition.maxCharges > 0 then
                local current = ability.charges and ability.charges[abilityId] or definition.maxCharges - 1
                current = math.min(definition.maxCharges, current + 1)
                ability.charges = ability.charges or {}
                if current >= definition.maxCharges then
                    ability.charges[abilityId] = nil
                    ability.cooldowns[abilityId] = nil
                else
                    ability.charges[abilityId] = current
                    ability.cooldowns[abilityId] = definition.chargeCooldown or definition.cooldown
                end
            elseif nextCooldown <= 0 then
                ability.cooldowns[abilityId] = nil
            else
                ability.cooldowns[abilityId] = nextCooldown
            end
        end
    end
end

local function onKill(engine, data)
    if not data or data.abilityId ~= "dg_hunt" or not data.killer then return end
    if hasTags(engine.world, data.killer, {"dagger"}) and learned(engine.world, data.killer, "dg_hunt") then
        reduceCooldowns(engine, data.killer, 5)
    end
end

local function onEquipmentChanged(engine, data)
    if not data or not data.entity or data.replacing then return end
    local entityId = data.entity
    local buffs = component(engine.world, entityId, "Buffs")
    local stance = buffs and buffs.activeBuffs and buffs.activeBuffs.dg_stance_buff
    if not hasTags(engine.world, entityId, {"dagger"}) then
        engine:removeBuff(entityId, "dg_stance_buff", "weapon_changed")
        engine:removeBuff(entityId, "dg_parry_buff", "weapon_changed")
        engine:removeBuff(entityId, "dg_footwork_buff", "weapon_changed")
        engine:removeBuff(entityId, "dg_escape_buff", "weapon_changed")
    elseif stance and (data.slot == "armor" or data.slot == "helmet") then
        applyDaggerStance(engine, entityId, stance.duration)
    end
end

function Dagger.register(engine)
    assert(engine and engine.registerAbilityHooks, "RuleEngine must expose registerAbilityHooks")
    local basic = engine.abilityHooks and engine.abilityHooks.basic_attack or {}
    local hooks = {
        basic_attack = {
            validate = basic.validate,
            resolveTargets = basic.resolveTargets,
            prepare = prepareDaggerAttack,
            onCastComplete = basic.onCastComplete,
        },
        dg_ambush = {
            validate = basic.validate,
            resolveTargets = basic.resolveTargets,
            prepare = prepareDaggerAttack,
            onHit = applyAmbushBleed,
        },
        dg_weakness = {
            validate = basic.validate,
            resolveTargets = basic.resolveTargets,
            prepare = prepareDaggerAttack,
            onHit = applyWeaknessFollowup,
        },
        dg_step = {
            validate = validateDaggerDash,
            prepare = prepareDaggerDash,
            onCastComplete = onDaggerStepComplete,
        },
        dg_stance = {onCastComplete = function(rules, ctx) applyDaggerStance(rules, sourceId(ctx)) end},
        dg_parry = {onCastComplete = applyParry},
        dg_escape = {
            validate = validateDaggerEscape,
            prepare = prepareDaggerEscape,
            onCastComplete = applyDaggerEscapeBuff,
        },
        dg_hunt = {
            validate = basic.validate,
            resolveTargets = basic.resolveTargets,
            prepare = prepareDaggerAttack,
            onHit = applyHuntEffects,
        },
    }
    for abilityId, abilityHooks in pairs(hooks) do
        engine:registerAbilityHooks(abilityId, abilityHooks)
    end
    if engine.events then
        engine.events:on("AttackBlocked", function(data)
            resolveParry(engine, data)
            if data and data.target then extendStance(engine, data.target) end
        end)
        engine.events:on("AttackMissed", function(data)
            if data and data.reason == "dodge" and data.target then extendStance(engine, data.target) end
        end)
        engine.events:on("EntityDied", function(data) onKill(engine, data) end)
        engine.events:on("ItemEquipped", function(data) onEquipmentChanged(engine, data) end)
        engine.events:on("ItemUnequipped", function(data) onEquipmentChanged(engine, data) end)
    end
    return hooks
end

return Dagger
