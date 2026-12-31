local AbilityDef = require("src.data.definitions.ability")
local EffectDef = require("src.data.definitions.effect")
local BuffDef = require("src.data.definitions.buff")
local cloneDefinition = require("src.core.definition_copy").clone
local SkillTrees = require("src.data.skill_trees")
local StarterLoadout = require("src.story.starter_loadout")
local Greatsword = require("src.content.weapons.greatsword.plugin")
local GreatswordDefs = require("src.content.weapons.greatsword.definitions")
local ECS = require("src.core.ecs")
local Terrain = require("src.core.terrain")
local EventBus = require("src.core.events")
local RuleEngineModule = require("src.core.rule_engine")
local TurnSystem = require("src.systems.turn")

local function assertEqual(actual, expected, message)
    if actual ~= expected then
        error((message or "values differ") .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual), 2)
    end
end

local function assertTrue(value, message)
    if not value then error(message or "expected true", 2) end
end

local function assertFalse(value, message)
    if value then error(message or "expected false", 2) end
end

local function containsTile(tiles, x, y)
    for _, tile in ipairs(tiles) do
        if tile.x == x and tile.y == y then return true end
    end
    return false
end

local function testTerrain(world, width, height)
    local rows = {}
    for y = 1, height do rows[y] = string.rep(".", width) end
    local terrain = Terrain.create(rows, "forest")
    Terrain.set(world, terrain)
    return terrain
end

local function setSolid(terrain, x, y, solid)
    local row = terrain.mapData[y]
    local char = solid and "#" or "."
    terrain.mapData[y] = row:sub(1, x - 1) .. char .. row:sub(x + 1)
end

local function makeEngine(width, height)
    local world = ECS.createWorld()
    local terrain = testTerrain(world, width or 10, height or 10)

    local events = EventBus.createEventBus()
    local engine = {
        world = world,
        events = events,
        hooks = {},
        relocations = {},
        removedBuffs = {},
        effects = cloneDefinition(EffectDef.builtin),
        abilities = cloneDefinition(AbilityDef.builtin),
        buffs = cloneDefinition(BuffDef.builtin),
    }
    function engine:registerAbilityHooks(abilityId, hooks)
        self.hooks[abilityId] = hooks
    end
    function engine:relocateEntity(entityId, x, y, options)
        local targetPos = self.world:getComponent(entityId, "Position")
        if not targetPos or terrain:isSolid(x, y) then return false, "blocked" end
        for _, otherId in ipairs(self.world:getSpatialHash():getAt(x, y) or {}) do
            if otherId ~= entityId and (
                self.world:getComponent(otherId, "Actor")
                or self.world:getComponent(otherId, "Player")
                or self.world:getComponent(otherId, "Solid")
            ) then
                return false, "occupied"
            end
        end
        self.relocations[#self.relocations + 1] = {entity = entityId, x = x, y = y, options = options}
        self.world:setComponent(entityId, "Position", {x = x, y = y})
        return true
    end
    function engine:removeBuff(entityId, buffId, reason)
        self.removedBuffs[#self.removedBuffs + 1] = {entity = entityId, buffId = buffId, reason = reason}
        local buffs = self.world:getComponent(entityId, "Buffs")
        if buffs and buffs.activeBuffs then buffs.activeBuffs[buffId] = nil end
    end
    function engine:applyEffect(effectId, sourceId, targetId, options)
        self.effects[#self.effects + 1] = {
            effectId = effectId,
            source = sourceId,
            target = targetId,
            options = options,
        }
        return {hit = true, target = targetId, actualDamage = 1, newHealth = 1}
    end

    Greatsword.install(engine)
    return engine, terrain, events
end

local function spawnPlayer(engine, x, y, options)
    options = options or {}
    return engine.world:spawn({
        Player = {},
        Position = {x = x, y = y},
        Weapon = {weaponId = options.weaponId or "greatsword"},
        Stats = {
            base = {strength = 10, agility = options.agility or 5, sensing = options.sensing or 5},
            computed = {},
            current = {hp = 100, energy = 50},
            max = {hp = 100, energy = 50},
            modifiers = {},
        },
        Buffs = {activeBuffs = options.activeBuffs or {}},
        Equipment = {slots = options.equipmentSlots or {}},
        Inventory = {items = options.items or {}},
    })
end

local function spawnEnemy(engine, x, y)
    return engine.world:spawn({
        Actor = {},
        Position = {x = x, y = y},
        Stats = {base = {strength = 5}, current = {hp = 20}, max = {hp = 20}, computed = {}, modifiers = {}},
    })
end

local function withRandom(value, callback)
    local oldRandom = math.random
    math.random = function() return value end
    local ok, err = pcall(callback)
    math.random = oldRandom
    if not ok then error(err, 2) end
end

local function copyAbilityComponent()
    local abilities = cloneDefinition(StarterLoadout.abilities)
    return {
        abilities = abilities,
        cooldowns = {},
        charges = {},
        hotbar = SkillTrees.hotbar("greatsword", abilities),
    }
end
return function(register)
    register("Greatsword definitions expose the complete tree, fixed slots, and exact aim areas", function()
        local ids = {
            "basic_attack", "gs_step_slash", "gs_heavy_cleave",
            "gs_stance", "gs_wolf_leap", "gs_brutal_training", "gs_edge",
            "gs_lunge", "gs_oath", "gs_unstoppable", "gs_wolf_slash",
            "gs_heavy_lunge", "gs_grip",
        }
        for _, id in ipairs(ids) do
            local definition = id == "basic_attack" and AbilityDef.builtin[id] or GreatswordDefs.abilities[id]
            assertTrue(definition ~= nil, "missing ability " .. id)
        end

        local basic = AbilityDef.builtin.basic_attack
        local step = GreatswordDefs.abilities.gs_step_slash
        local heavy = GreatswordDefs.abilities.gs_heavy_cleave
        local stance = GreatswordDefs.abilities.gs_stance
        local leap = GreatswordDefs.abilities.gs_wolf_leap
        local passive = GreatswordDefs.abilities.gs_brutal_training

        assertEqual(AbilityDef.create({id = "generic_attack"}).greatswordAttack, nil,
            "the shared ability factory does not carry greatsword-specific state")
        assertEqual(step.greatswordAttack, nil)
        assertTrue(step.attackMetadata.greatswordAttack,
            "greatsword attack metadata remains plugin-owned")
        assertEqual(basic.hotbarSlot, 1)
        assertEqual(step.hotbarSlot, 2)
        assertEqual(heavy.hotbarSlot, 3)
        assertEqual(stance.hotbarSlot, 4)
        assertEqual(leap.hotbarSlot, 5)
        assertTrue(basic.unlockedByDefault)
        assertTrue(step.unlockedByDefault)
        assertFalse(heavy.unlockedByDefault)
        assertFalse(stance.unlockedByDefault)
        assertFalse(leap.unlockedByDefault)
        assertEqual(heavy.skillPointCost, 1)
        assertEqual(passive.skillPointCost, 1)
        assertEqual(passive.mode, AbilityDef.Mode.PASSIVE)
        assertEqual(passive.passiveBuff, "gs_brutal_training_buff")
        assertEqual(passive.requiresWeaponTags[1], "two-handed")
        assertEqual(passive.requiresWeaponTags[2], "sword")
        assertTrue(stance.castImmediately, "stance must cast immediately on the hotkey")
        assertEqual(stance.cooldown, 10)
        assertEqual(stance.cost.energy, 10)
        assertEqual(leap.cooldown, 6)
        assertEqual(leap.cost.energy, 8)
        assertEqual(leap.minRange, 1)
        assertEqual(leap.maxRange, 3)
        assertEqual(step.cooldown, 4)
        assertEqual(step.cost.energy, 10)
        assertEqual(heavy.cooldown, 5)
        assertEqual(heavy.cost.energy, 12)
        assertEqual(basic.effects[1], "weapon_attack_damage")
        assertEqual(basic.attackMetadata, nil, "the shared attack does not depend on greatsword metadata")
        assertEqual(step.effects[1], "gs_step_slash_damage")
        assertEqual(step.attackMetadata.damageFormula.basePercent, 0.2)
        assertEqual(GreatswordDefs.effects.gs_step_slash_damage.valueFormula.basePercent, 0.2)
        assertEqual(step.attackMetadata.damageFormula.statScaling[1].multiplier, 2)
        assertEqual(step.attackMetadata.knockbackChance.base, 0.40)
        assertEqual(step.attackMetadata.knockbackChance.multiplier, 0.02)
        assertEqual(heavy.effects[1], "gs_heavy_cleave_damage")
        assertEqual(heavy.attackMetadata.damageFormula.basePercent, 0.5)
        assertEqual(GreatswordDefs.abilities.gs_heavy_cleave.effects[1], "gs_heavy_cleave_damage")
        assertEqual(GreatswordDefs.effects.gs_heavy_cleave_damage.valueFormula.basePercent, 0.5)
        assertEqual(heavy.attackMetadata.damageFormula.statScaling[1].multiplier, 3)
        assertEqual(heavy.attackMetadata.bleedDuration, 3)
        assertEqual(stance.attackMetadata.duration, 15)
        assertEqual(stance.attackMetadata.armorWeightBonuses.heavy.blockChance, 10)
        assertEqual(stance.attackMetadata.armorWeightBonuses.heavy.blockPower, 12)
        assertEqual(stance.attackMetadata.armorWeightBonuses.light.dodge, 7)
        assertEqual(stance.attackMetadata.armorWeightBonuses.light.critChance, 0.07)
        assertEqual(stance.attackMetadata.thirdAttackEvery, 3)
        assertEqual(stance.attackMetadata.cleaveDamageScale, 0.75)
        assertEqual(stance.attackMetadata.cleaveTargetLimit, 5)
        assertEqual(GreatswordDefs.abilities.gs_lunge.maxRange, 2)
        assertEqual(GreatswordDefs.abilities.gs_heavy_lunge.maxRange, 3)
        assertEqual(GreatswordDefs.abilities.gs_wolf_slash.hotbarSlot, 6)
        assertEqual(GreatswordDefs.abilities.gs_heavy_lunge.hotbarSlot, 6)
        assertEqual(GreatswordDefs.abilities.gs_grip.hotbarSlot, 7)
        assertTrue(leap.requiresLineOfSight)
        assertTrue(leap.requiresPassableTarget)
        assertTrue(leap.allowEmptyTargets, "Wolf Leap is a movement cast with no entity target")
        assertEqual(passive.hotbarSlot, nil, "passive does not occupy an active hotbar position")
        assertFalse(basic.noWeaponHitProcs)
        assertTrue(AbilityDef.create({id = "proc_suppressed", noWeaponHitProcs = true}).noWeaponHitProcs,
            "AbilityDefinition must preserve noWeaponHitProcs")

        local aim = basic.rangeFunc(5, 5, 5, 5, 10, 10)
        assertEqual(#aim, 8, "adjacent aim must include all eight directions")
        assertFalse(containsTile(aim, 5, 5), "adjacent aim must exclude the caster")
        local cornerAim = basic.rangeFunc(1, 1, 1, 1, 10, 10)
        assertEqual(#cornerAim, 3, "adjacent aim clips out-of-bounds directions")
        assertTrue(containsTile(leap.rangeFunc(5, 5, 8, 5, 10, 10), 8, 5), "leap aim includes range three")
        assertEqual(#stance.rangeFunc(5, 5, 1, 1, 10, 10), 1, "self range only includes the caster tile")

        local cardinal = step.effectAreaFunc(4, 4, 5, 4, 8, 8)
        assertEqual(#cardinal, 3)
        assertTrue(containsTile(cardinal, 5, 3))
        assertTrue(containsTile(cardinal, 5, 4))
        assertTrue(containsTile(cardinal, 5, 5))

        local diagonal = step.effectAreaFunc(4, 4, 5, 5, 8, 8)
        assertEqual(#diagonal, 3)
        assertTrue(containsTile(diagonal, 6, 4), "diagonal arc has one perpendicular flank")
        assertTrue(containsTile(diagonal, 5, 5))
        assertTrue(containsTile(diagonal, 4, 6), "diagonal arc has the opposite perpendicular flank")

        local clipped = step.effectAreaFunc(1, 1, 2, 1, 8, 8)
        assertEqual(#clipped, 2, "arc areas clip tiles beyond the map edge")
        assertFalse(containsTile(clipped, 2, 0))
        assertEqual(#heavy.effectAreaFunc(5, 5, 6, 5, 10, 10), 1)
    end)

    register("Ability component uses unlocked set and fixed slots while Player owns skill points", function()
        local first = copyAbilityComponent()
        local second = copyAbilityComponent()
        local player = {skillPoints = 0}
        assertEqual(first.skillPoints, nil, "skill points are owned by Player, not duplicated on Ability")
        assertEqual(table.concat(first.hotbar, ","),
            "basic_attack,gs_step_slash,gs_heavy_cleave,gs_stance,gs_wolf_leap,gs_lunge,gs_grip,search")
        assertTrue(first.abilities.basic_attack)
        assertTrue(first.abilities.search)
        assertTrue(first.abilities.gs_step_slash)
        assertFalse(first.abilities.gs_heavy_cleave)
        assertEqual(first.hotbar[3], "gs_heavy_cleave")
        assertEqual(first.hotbar[0], nil)
        assertEqual(first.hotbar[6], "gs_lunge")
        assertEqual(first.hotbar[7], "gs_grip")

        assertFalse(player.skillPoints >= 1, "Player skill points gate unlocks")
        player.skillPoints = 1
        if player.skillPoints >= 1 then
            first.abilities.gs_heavy_cleave = true
            player.skillPoints = player.skillPoints - 1
        end
        assertTrue(first.abilities.gs_heavy_cleave)
        assertEqual(player.skillPoints, 0)
        assertEqual(first.hotbar[3], "gs_heavy_cleave")
        assertFalse(second.abilities.gs_heavy_cleave, "ability state must not be shared")

        player.skillPoints = 1
        first.abilities.gs_brutal_training = true
        player.skillPoints = player.skillPoints - 1
        assertTrue(first.abilities.gs_brutal_training)
        assertEqual(first.hotbar[4], "gs_stance", "passive unlock does not shift active hotbar slots")
        assertEqual(first.hotbar[5], "gs_wolf_leap")
    end)

    register("Greatsword RuleEngine hooks validate melee targets and step through empty open tiles", function()
        local engine = makeEngine(8, 8)
        local player = spawnPlayer(engine, 2, 2)
        local adjacentEnemy = spawnEnemy(engine, 3, 2)
        local basic = engine.hooks.basic_attack
        assertTrue(basic.validate(engine, {source = player, targetX = 3, targetY = 2}))
        assertFalse(basic.validate(engine, {source = player, targetX = 4, targetY = 2}), "basic attack rejects non-adjacent targets")
        assertFalse(basic.validate(engine, {source = player, targetX = 2, targetY = 3}), "basic attack rejects empty tiles")
        local resolvedBasic = basic.resolveTargets(engine, {source = player, targetX = 3, targetY = 2})
        assertEqual(#resolvedBasic, 1)
        assertEqual(resolvedBasic[1], adjacentEnemy)

        local dashEngine = makeEngine(8, 8)
        local dasher = spawnPlayer(dashEngine, 2, 2)
        local forwardEnemy = spawnEnemy(dashEngine, 4, 2)
        local step = dashEngine.hooks.gs_step_slash
        local ctx = {source = dasher, targetX = 3, targetY = 2, abilityId = "gs_step_slash"}
        assertTrue(step.validate(dashEngine, ctx), "empty adjacent destination is valid when an enemy is in the slash arc")
        local resolvedStep = step.resolveTargets(dashEngine, ctx)
        assertEqual(#resolvedStep, 1)
        assertEqual(resolvedStep[1], forwardEnemy, "targets resolve before Step Slash relocation")
        assertTrue(step.prepare(dashEngine, ctx))
        assertEqual(dashEngine.world:getComponent(dasher, "Position").x, 3)
        assertEqual(dashEngine.world:getComponent(dasher, "Position").y, 2)
        assertEqual(ctx.targetX, 4, "the slash center is one tile ahead of the new position")
        assertEqual(ctx.targetY, 2)
        assertEqual(dashEngine.relocations[1].options, nil, "Step Slash does not request Wolf Leap's no-opportunity flag")

        local occupiedEngine = makeEngine(8, 8)
        local occupiedPlayer = spawnPlayer(occupiedEngine, 2, 2)
        local occupiedEnemy = spawnEnemy(occupiedEngine, 3, 2)
        local upperFlank = spawnEnemy(occupiedEngine, 3, 1)
        local lowerFlank = spawnEnemy(occupiedEngine, 3, 3)
        local occupiedCtx = {source = occupiedPlayer, targetX = 3, targetY = 2}
        local occupiedStep = occupiedEngine.hooks.gs_step_slash
        assertTrue(occupiedStep.validate(occupiedEngine, occupiedCtx))
        assertTrue(occupiedStep.prepare(occupiedEngine, occupiedCtx))
        assertEqual(#occupiedEngine.relocations, 0, "slash against an occupied enemy tile stays in place")
        local occupiedTargets = occupiedStep.resolveTargets(occupiedEngine, occupiedCtx)
        assertEqual(#occupiedTargets, 3, "Step Slash resolves all three tiles in its eight-way front arc")
        local occupiedSet = {}
        for _, target in ipairs(occupiedTargets) do occupiedSet[target] = true end
        assertTrue(occupiedSet[occupiedEnemy])
        assertTrue(occupiedSet[upperFlank])
        assertTrue(occupiedSet[lowerFlank])

        local emptyEngine = makeEngine(8, 8)
        local emptyPlayer = spawnPlayer(emptyEngine, 2, 2)
        local emptyCtx = {source = emptyPlayer, targetX = 3, targetY = 2}
        assertFalse(emptyEngine.hooks.gs_step_slash.validate(emptyEngine, emptyCtx), "empty step slash without a target must not spend resources or move")
    end)

    register("Heavy Cleave applies its sensing penetration and deterministic bleed only on hit", function()
        local engine = makeEngine(8, 8)
        local player = spawnPlayer(engine, 3, 3, {sensing = 5})
        local enemy = spawnEnemy(engine, 4, 3)
        local events = {}
        engine.events:on("BuffApplyRequest", function(data) events[#events + 1] = data end)

        local hooks = engine.hooks.gs_heavy_cleave
        local ctx = {source = player, targetX = 4, targetY = 3, abilityId = "gs_heavy_cleave"}
        assertTrue(hooks.validate(engine, ctx))
        assertTrue(hooks.prepare(engine, ctx))
        assertEqual(ctx.armorPenPercent, 0.25, "10% + sensing * 3 percentage points")

        withRandom(0, function()
            hooks.onHit(engine, {source = player, target = enemy, abilityId = "gs_heavy_cleave"}, {
                target = enemy,
                hit = false,
                actualDamage = 0,
            })
        end)
        assertEqual(#events, 0, "a failed hit must not apply bleed")
        withRandom(0, function()
            hooks.onHit(engine, {source = player, target = enemy, abilityId = "gs_heavy_cleave"}, {
                target = enemy,
                hit = true,
                actualDamage = 17,
            })
        end)
        assertEqual(#events, 1)
        assertEqual(events[1].buffId, "bleeding")
        assertEqual(events[1].duration, 3)
        assertEqual(events[1].target, enemy)
    end)

    register("Step Slash knockback chance emits a one-tile RuleEngine request on a successful hit", function()
        local engine = makeEngine(8, 8)
        local player = spawnPlayer(engine, 3, 3, {agility = 5})
        local enemy = spawnEnemy(engine, 4, 3)
        local requests = {}
        engine.events:on("KnockbackRequest", function(data) requests[#requests + 1] = data end)

        withRandom(0, function()
            engine.hooks.gs_step_slash.onHit(engine, {
                source = player,
                target = enemy,
                abilityId = "gs_step_slash",
                castId = "slash-miss",
            }, {hit = false, target = enemy, actualDamage = 0})
        end)
        assertEqual(#requests, 0, "a failed hit must not request knockback")
        withRandom(0, function()
            engine.hooks.gs_step_slash.onHit(engine, {
                source = player,
                target = enemy,
                abilityId = "gs_step_slash",
                castId = "slash-1",
            }, {hit = true, target = enemy, actualDamage = 13})
        end)
        assertEqual(#requests, 1)
        assertEqual(requests[1].source, player)
        assertEqual(requests[1].target, enemy)
        assertEqual(requests[1].distance, 1)
        assertEqual(requests[1].attackDamage, 13)
        assertEqual(requests[1].attackId, "slash-1")
    end)

    register("Greatsword Stance uses current armor weight and counts one successful cast once", function()
        local heavyEngine = makeEngine(8, 8)
        local player = spawnPlayer(heavyEngine, 3, 3, {
            equipmentSlots = {helmet = "helm"},
            activeBuffs = {gs_stance_buff = {duration = 1, greatswordAttackCount = 2}},
            items = {helm = {itemId = "equipment_iron_helmet"}},
        })
        local applied = {}
        heavyEngine.events:on("BuffApplyRequest", function(data) applied[#applied + 1] = data end)
        local stanceHook = heavyEngine.hooks.gs_stance
        assertEqual(stanceHook.resolveTargets(heavyEngine, {source = player})[1], player)
        stanceHook.onCastComplete(heavyEngine, {
            source = player, abilityId = "gs_stance", ability = GreatswordDefs.abilities.gs_stance,
        }, {})
        assertEqual(heavyEngine.removedBuffs[1].buffId, "gs_stance_light_buff")
        assertEqual(#applied, 2)
        assertEqual(applied[1].buffId, "gs_stance_buff")
        assertEqual(applied[1].duration, 15)
        assertEqual(applied[2].buffId, "gs_stance_heavy_buff")
        assertEqual(heavyEngine.world:getComponent(player, "Buffs").activeBuffs.gs_stance_buff.greatswordAttackCount, 0,
            "refreshing the stance starts its every-third-attack counter over")

        local lightEngine = makeEngine(8, 8)
        local lightPlayer = spawnPlayer(lightEngine, 3, 3)
        local lightApplied = {}
        lightEngine.events:on("BuffApplyRequest", function(data) lightApplied[#lightApplied + 1] = data end)
        lightEngine.hooks.gs_stance.onCastComplete(lightEngine, {
            source = lightPlayer, abilityId = "gs_stance", ability = GreatswordDefs.abilities.gs_stance,
        }, {})
        assertEqual(lightEngine.removedBuffs[1].buffId, "gs_stance_heavy_buff")
        assertEqual(lightApplied[2].buffId, "gs_stance_light_buff")

        local attackEngine = makeEngine(8, 8)
        local attacker = spawnPlayer(attackEngine, 3, 3, {
            activeBuffs = {gs_stance_buff = {duration = 10}},
        })
        local firstTarget = spawnEnemy(attackEngine, 4, 3)
        local secondTarget = spawnEnemy(attackEngine, 4, 2)
        local thirdTarget = spawnEnemy(attackEngine, 4, 4)
        local attackHook = attackEngine.hooks.basic_attack
        local castCtx = {source = attacker, targetX = 4, targetY = 3, abilityId = "basic_attack", castId = "cast-3"}

        attackHook.onCastComplete(attackEngine, castCtx, {{target = firstTarget, hit = false}})
        assertEqual(attackEngine.world:getComponent(attacker, "Buffs").activeBuffs.gs_stance_buff.greatswordAttackCount, nil,
            "a miss must not advance the stance counter")
        attackHook.onCastComplete(attackEngine, castCtx, {{target = firstTarget, hit = true}})
        assertEqual(attackEngine.world:getComponent(attacker, "Buffs").activeBuffs.gs_stance_buff.greatswordAttackCount, 1)
        attackHook.onCastComplete(attackEngine, castCtx, {
            {target = firstTarget, hit = true}, {target = firstTarget, hit = true},
        })
        assertEqual(attackEngine.world:getComponent(attacker, "Buffs").activeBuffs.gs_stance_buff.greatswordAttackCount, 2,
            "multiple successful primary hits in one cast count once")
        assertEqual(#attackEngine.effects, 0)
        attackHook.onCastComplete(attackEngine, castCtx, {{target = firstTarget, hit = true}})
        assertEqual(attackEngine.world:getComponent(attacker, "Buffs").activeBuffs.gs_stance_buff.greatswordAttackCount, 0)
        assertEqual(#attackEngine.effects, 2, "third successful Greatsword cast cleaves nearby enemies")
        assertEqual(attackEngine.effects[1].effectId, "gs_stance_cleave_damage")
        assertEqual(attackEngine.effects[1].options.damageScale, 0.75)
        assertTrue(attackEngine.effects[1].options.isSecondary)
        assertTrue(attackEngine.effects[2].target == secondTarget or attackEngine.effects[2].target == thirdTarget)
        assertTrue(attackEngine.effects[1].target == secondTarget or attackEngine.effects[1].target == thirdTarget)
        assertTrue(attackEngine.effects[1].target ~= firstTarget)
        attackEngine.world:setComponent(attacker, "Weapon", {weaponId = "shortsword"})
        attackHook.onCastComplete(attackEngine, castCtx, {{target = firstTarget, hit = true}})
        assertEqual(attackEngine.world:getComponent(attacker, "Buffs").activeBuffs.gs_stance_buff.greatswordAttackCount, 0,
            "a non-Greatsword weapon must not advance the Greatsword stance counter")
    end)

    register("Wolf Leap enforces range, passability, occupancy, line of sight, and skips opportunity attacks", function()
        local engine, terrain = makeEngine(10, 10)
        local player = spawnPlayer(engine, 2, 2, {agility = 5})
        local leap = engine.hooks.gs_wolf_leap
        local withinTwo = {source = player, targetX = 4, targetY = 4}
        assertTrue(leap.validate(engine, withinTwo), "two-tile diagonal leap is valid")
        assertTrue(leap.validate(engine, {source = player, targetX = 3, targetY = 2}), "adjacent one-tile leap is valid")
        assertFalse(leap.validate(engine, {source = player, targetX = 5, targetY = 2}), "Agility below 20 caps range at two")
        assertFalse(leap.validate(engine, {source = player, targetX = 0, targetY = 2}), "out-of-map landing is invalid")

        engine.world:setComponent(player, "Stats", {
            base = {strength = 10, agility = 20, sensing = 5}, computed = {}, current = {hp = 100}, max = {hp = 100}, modifiers = {},
        })
        assertTrue(leap.validate(engine, {source = player, targetX = 5, targetY = 2}), "Agility 20 unlocks range three")

        setSolid(terrain, 3, 2, true)
        assertFalse(leap.validate(engine, {source = player, targetX = 4, targetY = 2}), "solid terrain blocks landing and line of sight")
        setSolid(terrain, 3, 2, false)
        local blocker = spawnEnemy(engine, 4, 3)
        assertFalse(leap.validate(engine, {source = player, targetX = 4, targetY = 3}), "occupied landing is invalid")

        engine.world:despawn(blocker)
        engine.world:processDespawns()
        local ctx = {source = player, targetX = 4, targetY = 2, abilityId = "gs_wolf_leap"}
        assertTrue(leap.validate(engine, ctx))
        assertTrue(leap.prepare(engine, ctx))
        assertEqual(engine.relocations[#engine.relocations].x, 4)
        assertEqual(engine.relocations[#engine.relocations].y, 2)
        assertTrue(engine.relocations[#engine.relocations].options.skipOpportunityAttack,
            "Wolf Leap must delegate relocation with skipOpportunityAttack")
        assertEqual(engine.world:getComponent(player, "Position").x, 4)
        assertEqual(engine.world:getComponent(player, "Position").y, 2)
        assertEqual(#leap.resolveTargets(engine, ctx), 0, "open-tile leap has no entity target")
    end)
    register("Wolf Leap rejects occupied tiles before control and commits onto loose loot", function()
        local world = ECS.createWorld()
        local events = EventBus.createEventBus()
        testTerrain(world, 10, 10)
        local player = world:spawn({
            Player = {},
            Position = {x = 2, y = 2},
            Weapon = {weaponId = "greatsword"},
            Stats = {
                base = {strength = 10, agility = 5, sensing = 5, spirit = 5, magic = 5, tenacity = 0},
                current = {hp = 100, energy = 20},
                max = {hp = 100, energy = 20},
                computed = {
                    physicalDamageBonus = 0, blockChance = 0, blockPower = 0, dodge = 0, hitRate = 0,
                    critChance = 0.05, critMultiplier = 1.5, fieldOfView = 5, naturalResistance = 0,
                    controlResistance = 0, magicPower = 0, damageAbsorb = 0, armorPenetration = 0,
                    damageReduction = 0, defense = 0,
                },
                modifiers = {},
            },
            Ability = {abilities = {gs_wolf_leap = true}, cooldowns = {}},
            Buffs = {activeBuffs = {}},
        })
        local rules = RuleEngineModule.createRuleEngine(world, events)
        Greatsword.install(rules)
        local controls = 0
        events:on("ActionControlResolved", function() controls = controls + 1 end)
        local occupant = world:spawn({Position = {x = 4, y = 2}})
        assertFalse(rules:tryUseAbility(player, "gs_wolf_leap", 4, 2), "non-loot occupant")
        world:addComponent(occupant, "InventoryItem", {itemId = "consumable_bandage"})
        world:addComponent(occupant, "Solid", {})
        assertFalse(rules:tryUseAbility(player, "gs_wolf_leap", 4, 2), "solid item")
        assertEqual(controls, 0)
        world:removeComponent(occupant, "Solid")

        local used, reason = rules:tryUseAbility(player, "gs_wolf_leap", 4, 2)
        assertTrue(used, reason)
        assertEqual(controls, 1)
        assertEqual(world:getComponent(occupant, "InventoryItem").itemId, "consumable_bandage")
        assertEqual(#world:getSpatialHash():getAt(4, 2), 2)
        local position = world:getComponent(player, "Position")
        assertEqual(position.x, 4)
        assertEqual(position.y, 2)
        assertEqual(world:getComponent(player, "Stats").current.energy, 12)
        assertEqual(world:getComponent(player, "Ability").cooldowns.gs_wolf_leap, 6)
    end)
    register("Legacy rat punch uses the generic fangs bleed proc exactly once on a hit", function()
        local world = ECS.createWorld()
        local events = EventBus.createEventBus()
        testTerrain(world, 10, 10)

        local function stats(hp)
            return {
                base = {strength = 4, agility = 8, sensing = 2, spirit = 2, magic = 2, tenacity = 0},
                current = {hp = hp, energy = 20},
                max = {hp = hp, energy = 20},
                computed = {
                    physicalDamageBonus = 0, blockChance = 0, blockPower = 0,
                    dodge = 0, hitRate = 0, critChance = 0, critMultiplier = 1.5,
                    damageReduction = 0, armorPenetration = 0, defense = 0,
                },
                modifiers = {},
            }
        end

        local rat = world:spawn({
            Actor = {},
            Position = {x = 4, y = 4},
            Weapon = {weaponId = "fangs"},
            Stats = stats(20),
            Ability = {abilities = {punch = true}, cooldowns = {}},
            Buffs = {activeBuffs = {}},
        })
        local player = world:spawn({
            Player = {},
            Position = {x = 5, y = 4},
            Stats = stats(100),
            Ability = {abilities = {}, cooldowns = {}},
            Buffs = {activeBuffs = {}},
        })
        local procs = {}
        events:on("WeaponHitProc", function(data)
            if data.source == rat then procs[#procs + 1] = data end
        end)
        local rules = RuleEngineModule.createRuleEngine(world, events)

        local used, reason
        withRandom(0, function()
            used, reason = rules:tryUseAbility(rat, "punch", 5, 4)
        end)
        assertTrue(used, reason)
        local bleeding = world:getComponent(player, "Buffs").activeBuffs.bleeding
        assertTrue(bleeding, "the fangs' successful punch must apply its inherent bleed")
        assertEqual(bleeding.duration, 3)
        assertEqual(#procs, 1, "the generic weapon-proc hook must roll/apply bleed once")
        assertEqual(procs[1].weaponId, "fangs")
        assertEqual(procs[1].proc, "bleed")
    end)

    register("Greatsword edge granted after TurnEnd buff processing starts ticking immediately", function()
        local world = ECS.createWorld()
        local events = EventBus.createEventBus()
        world.eventBus = events
        local turn = {}
        for key, value in pairs(TurnSystem) do turn[key] = value end
        world:addSystem(turn)

        local player = world:spawn({
            Player = {},
            Stats = {
                base = {strength = 10, agility = 5, sensing = 5, spirit = 5, magic = 5, tenacity = 0},
                current = {hp = 100, energy = 50},
                max = {hp = 100, energy = 50},
                computed = {},
                modifiers = {},
            },
            Buffs = {activeBuffs = {}},
        })
        local rules = RuleEngineModule.createRuleEngine(world, events)
        Greatsword.install(rules)

        local lateGrant = true
        events:on("TurnEnd", function()
            if not lateGrant then return end
            lateGrant = false
            events:emit("BuffApplyRequest", {
                source = player, target = player, buffId = "gs_edge_buff", duration = 6,
            })
        end, 200)

        assertTrue(turn:endPlayerTurn())
        assertTrue(turn:endEnemyTurn())
        local edge = world:getComponent(player, "Buffs").activeBuffs.gs_edge_buff
        assertEqual(edge.duration, 6)
        assertFalse(edge.freshTick, "a grant after the tick must not skip the next tick")

        assertTrue(turn:endPlayerTurn())
        events:emit("BuffApplyRequest", {
            source = player, target = player, buffId = "gs_edge_buff", duration = 6,
        })
        assertTrue(world:getComponent(player, "Buffs").activeBuffs.gs_edge_buff.freshTick,
            "an enemy-phase grant must defer the current tick")
        assertTrue(turn:endEnemyTurn())
        edge = world:getComponent(player, "Buffs").activeBuffs.gs_edge_buff
        assertEqual(edge.duration, 6)
        assertFalse(edge.freshTick)

        assertTrue(turn:endPlayerTurn())
        assertTrue(turn:endEnemyTurn())
        assertEqual(world:getComponent(player, "Buffs").activeBuffs.gs_edge_buff.duration, 5,
            "the next tick decrements a post-tick grant normally")
    end)
end
