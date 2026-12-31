local function assertEqual(actual, expected, message)
    if actual ~= expected then
        error((message or "values differ") .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual), 2)
    end
end

local function assertTrue(value, message)
    if not value then error(message or "expected true", 2) end
end

local function copyMethods(source)
    local copy = {}
    for key, value in pairs(source) do copy[key] = value end
    return copy
end

local function loadMapRenderer(env)
    local modules = {}
    local baseRequire = env.require
    env.require = function(name)
        if modules[name] then return modules[name] end
        if name:match("^src%.systems%.map_renderer") then
            local path = name:gsub("%.", "/") .. ".lua"
            modules[name] = assert(loadfile(path, "t", env))()
            return modules[name]
        end
        return baseRequire(name)
    end
    return env.require("src.systems.map_renderer")
end

local function countRandomDraws(run)
    local original, draws = math.random, 0
    math.random = function()
        draws = draws + 1
        return 0
    end
    local ok, err = pcall(run)
    math.random = original
    if not ok then error(err, 0) end
    return draws
end

local Terrain = require("src.core.terrain")
local StarterLoadout = require("src.story.starter_loadout")
local InventorySystem = require("src.systems.inventory_system")

local function makeTerrain(width, height)
    local rows = {}
    for y = 1, height do rows[y] = string.rep(".", width) end
    return Terrain.create(rows, "forest")
end

local function setTerrainSolid(terrain, x, y, solid)
    local row = terrain.mapData[y]
    local char = solid and "#" or "."
    terrain.mapData[y] = row:sub(1, x - 1) .. char .. row:sub(x + 1)
end

local function setFixtureTerrainSize(fixture, width, height)
    fixture.terrain = makeTerrain(width, height)
    Terrain.set(fixture.world, fixture.terrain)
end

local function endEnemyTurn(world)
    local turnSystem = world:getSystem("TurnSystem")
    assertTrue(turnSystem, "turn system should own the enemy-turn boundary")
    assertTrue(turnSystem:endEnemyTurn(), "an enemy phase should be active")
end

local function createFixture(options)
    options = options or {}
    local EventBus = require("src.core.events")
    local ECS = require("src.core.ecs")
    local InputSystem = require("src.systems.input")
    local MovementSystem = require("src.systems.movement")
    local TurnSystem = require("src.systems.turn")

    local events = EventBus.createEventBus()
    local world = ECS.createWorld()
    world.eventBus = events

    local terrain = makeTerrain(12, 12)
    Terrain.set(world, terrain)

    if options.withTweenSystem then
        world:addSystem(copyMethods(require("src.systems.tween_system")))
    end

    local hotbar = {
        "basic_attack", "gs_step_slash", "gs_heavy_cleave", "gs_stance", "gs_wolf_leap",
    }
    local unlocked = {basic_attack = true, gs_step_slash = true}
    if options.unlockStance then unlocked.gs_stance = true end
    local playerId = world:spawn({
        Player = {},
        Position = {x = 2, y = 2},
        Ability = {abilities = unlocked, hotbar = hotbar, cooldowns = {}},
        Stats = {base = {agility = 10}, current = {hp = 20}, computed = {}, max = {hp = 20}},
        Buffs = {activeBuffs = {}},
    })

    local enemyId
    if options.enemyPosition then
        enemyId = world:spawn({
            Actor = {},
            Position = {x = options.enemyPosition.x, y = options.enemyPosition.y},
            AIState = {state = "idle", alertedTurn = 0, targetX = nil, targetY = nil},
            Ability = {abilities = {punch = true}, cooldowns = {}},
            Stats = {base = {}, current = {hp = 10}, computed = {}, max = {hp = 10}},
            Buffs = {activeBuffs = options.enemyBuffs or {}},
        })
    end

    local definitions = {
        basic_attack = {actionType = "melee", targetType = "single"},
        gs_step_slash = {actionType = "melee", targetType = "single"},
        gs_heavy_cleave = {actionType = "melee", targetType = "single"},
        gs_stance = {actionType = "ability", targetType = "self"},
        gs_wolf_leap = {actionType = "ability", targetType = "single"},
        punch = {actionType = "melee", targetType = "single"},
    }
    local engine = {calls = {}, cached = {}, abilityUses = {}, controlResolver = options.controlResolver}
    function engine:canUse(entityId, abilityId)
        return self.definitions[abilityId] ~= nil, "unknown ability"
    end
    function engine:getAbilityDef(abilityId)
        return self.definitions[abilityId]
    end
    function engine:checkActionControl(entityId, actionType, context)
        local token = context and context.actionToken
        if token and self.cached[token] then
            local cached = self.cached[token]
            return cached.allowed, cached.reason, cached.result
        end
        self.calls[#self.calls + 1] = {entity = entityId, actionType = actionType, context = context}
        local allowed, reason, result
        if self.controlResolver then
            allowed, reason, result = self.controlResolver(entityId, actionType, context)
        else
            allowed, reason = true, nil
            result = {allowed = true, outcome = "continue", consumesTurn = false}
        end
        result = result or {allowed = allowed, outcome = allowed and "continue" or "skip", consumesTurn = false}
        if token then self.cached[token] = {allowed = allowed, reason = reason, result = result} end
        return allowed, reason, result
    end
    function engine:clearActionControl(token)
        self.cached[token] = nil
    end
    engine.definitions = definitions

    events:on("AbilityUse", function(data)
        engine.abilityUses[#engine.abilityUses + 1] = data
        if options.abilityFailure then
            events:emit("AbilityUseFailed", {
                entity = data.entity,
                abilityId = data.abilityId,
                reason = "invalid_target",
                consumesTurn = false,
            })
            return
        end
        local abilityDef = definitions[data.abilityId]
        local allowed, reason, result = engine:checkActionControl(
            data.entity, abilityDef and abilityDef.actionType or "ability",
            {actionToken = data.actionToken}
        )
        if allowed then
            for _ = 1, (options.duplicateAbilityUsed or 1) do
                events:emit("AbilityUsed", {
                    entity = data.entity,
                    abilityId = data.abilityId,
                    targetX = data.targetX,
                    targetY = data.targetY,
                })
            end
        else
            events:emit("AbilityUseFailed", {
                entity = data.entity,
                abilityId = data.abilityId,
                reason = reason,
                consumesTurn = result and result.consumesTurn,
                outcome = result and result.outcome,
            })
        end
        if data.actionToken then engine:clearActionControl(data.actionToken) end
    end)

    local turnSystem = copyMethods(TurnSystem)
    local movementSystem = copyMethods(MovementSystem)
    local inputSystem = copyMethods(InputSystem)
    world:addSystem(turnSystem)
    world:addSystem(movementSystem)
    world:addSystem(inputSystem)
    turnSystem = world:getSystem("TurnSystem")
    movementSystem = world:getSystem("MovementSystem")
    inputSystem = world:getSystem("InputSystem")
    inputSystem:setTurnSystem(turnSystem)
    inputSystem:setRuleEngine(engine)
    movementSystem:setRuleEngine(engine)
    inputSystem.clickedTile = nil
    function inputSystem:_screenToWorldTile()
        if not self.clickedTile then return nil, nil end
        return self.clickedTile.x, self.clickedTile.y
    end

    local counts = {playerTurnStarts = 0, playerTurnEnds = 0, collisions = 0, moves = 0}
    events:on("PlayerTurnStart", function() counts.playerTurnStarts = counts.playerTurnStarts + 1 end)
    events:on("PlayerTurnEnd", function() counts.playerTurnEnds = counts.playerTurnEnds + 1 end)
    events:on("CollisionDetected", function() counts.collisions = counts.collisions + 1 end)
    events:on("MoveAttempt", function() counts.moves = counts.moves + 1 end)

    return {
        events = events,
        world = world,
        playerId = playerId,
        enemyId = enemyId,
        terrain = terrain,
        engine = engine,
        turnSystem = turnSystem,
        movementSystem = movementSystem,
        inputSystem = inputSystem,
        tweenSystem = world:getSystem("TweenSystem"),
        counts = counts,
    }
end

local function chebyshev(a, b)
    return math.max(math.abs(a.x - b.x), math.abs(a.y - b.y))
end

local function assertPlayerCameraLock(f, message)
    local Coordinates = require("src.core.coordinates")
    local Viewport = require("src.ui.viewport")
    local RenderSystem = require("src.systems.render")
    local position = f.world:getComponent(f.playerId, "Position")
    local tween = f.world:getComponent(f.playerId, "PositionTween")
    local cameraX, cameraY = Viewport.cameraPosition(position, tween)
    local expectedX = tween and tween.active and tween.visualX or position.x
    local expectedY = tween and tween.active and tween.visualY or position.y
    assertEqual(cameraX, expectedX, (message or "camera") .. " x tracks actor")
    assertEqual(cameraY, expectedY, (message or "camera") .. " y tracks actor")

    local player
    for _, entity in ipairs(RenderSystem:getEntityPositions(f.world)) do
        if entity.isPlayer then player = entity; break end
    end
    assertTrue(player, "player render position should be available")
    assertEqual(player.renderX, cameraX, (message or "sprite") .. " x matches camera")
    assertEqual(player.renderY, cameraY, (message or "sprite") .. " y matches camera")

    local offsetX, offsetY = Coordinates.cameraOffsets(
        cameraX, cameraY, Viewport.WIDTH, Viewport.HEIGHT, Viewport.WORLD_SCALE
    )
    local centerX, centerY = Coordinates.projectWorldPoint(
        (player.renderX - 1) * Coordinates.TILE_SIZE + Coordinates.TILE_SIZE / 2,
        (player.renderY - 1) * Coordinates.TILE_SIZE + Coordinates.TILE_SIZE / 2,
        offsetX, offsetY, Viewport.WORLD_SCALE
    )
    assertEqual(centerX, 1280, (message or "actor") .. " stays centered horizontally")
    assertEqual(centerY, 720, (message or "actor") .. " stays centered vertically")
end

-- Public LÖVE callbacks backed by actual prototypes, rule hooks, fog and turns.
local function createChurchGame()
    local env = copyMethods(_G)
    env.love = {}
    local game = assert(loadfile("src/main.lua", "t", env))()
    local world = require("src.core.ecs").createWorld()
    world.eventBus = require("src.core.events").createEventBus()
    local prototypes = require("src.utils.prototype").createPrototypeManager(world)
    prototypes:load("src.data.prototypes.entities")
    local player = prototypes:spawn("player", {Position = {x = 20, y = 7}})
    local rules = require("src.core.rule_engine").createRuleEngine(world, world.eventBus)
    require("src.content.weapons.greatsword.plugin").install(rules)
    require("src.content.weapons.dagger.plugin").install(rules)
    local inventory = copyMethods(InventorySystem)
    world:addSystem(inventory)
    inventory:setRuleEngine(rules)
    assert(inventory:initializePlayerLoadout(player, StarterLoadout))
    world:getComponent(player, "Ability").abilities.gs_wolf_leap = true
    local map = loadMapRenderer(env)
    map.init = nil -- Skip GPU resources; load the real collision grid.
    map:loadMap(require("src.utils.map_generator").generateMap("church", 30, 32))
    world:addSystem(map)
    Terrain.set(world, map.terrain)
    for _, name in ipairs({"turn", "movement", "input", "fog_of_war"}) do
        world:addSystem(copyMethods(require("src.systems." .. name)))
    end
    local fog = world:getSystem("FogOfWar")
    fog:loadMap(map.width, map.height)
    fog:update(world, 0)
    local input = world:getSystem("InputSystem")
    input:setTurnSystem(world:getSystem("TurnSystem"))
    input:setRuleEngine(rules)
    input:setRenderedCamera(20, 7, 5, 2560, 1440)
    world:getSystem("MovementSystem"):setRuleEngine(rules)
    game.world, game.playerId, game.inputSystem = world, player, input
    game.currentMapType = "church"
    local trace = {starts = 0, turns = 0, rolls = 0, requests = 0}
    world.eventBus:on("PlayerTurnStart", function() trace.starts = trace.starts + 1 end)
    world.eventBus:on("PlayerTurnEnd", function() trace.turns = trace.turns + 1 end)
    world.eventBus:on("ActionControlResolved", function(data)
        trace.rolls, trace.control = trace.rolls + 1, data
    end)
    world.eventBus:on("AbilityUse", function(data)
        trace.requests, trace.request = trace.requests + 1, data
    end)
    world.eventBus:on("AbilityUsed", function(data) trace.used = data end)
    world.eventBus:on("AbilityUseFailed", function(data) trace.failed = data end)
    world.eventBus:on("DamageRequest", function(data) trace.target = data.target end)
    return game, env.love, trace, prototypes
end

return function(register)
    register("hotbar and mouse leap to open two/three-tile landings, including loose loot", function()
        for _, case in ipairs({{19, 2}, {20, 3}, {19, 2, true}}) do
            local game, callbacks, trace = createChurchGame()
            local world, player = game.world, game.playerId
            local stats = world:getComponent(player, "Stats")
            stats.base.agility = case[1]
            local tx, energy = 20 + case[2], stats.current.energy
            local loot = case[3] and world:spawn({Position = {x = tx, y = 7},
                InventoryItem = {itemId = "consumable_bandage"}})
            callbacks.keypressed("5")
            assertEqual(game.inputSystem:getPendingAbility(), "gs_wolf_leap")
            assertEqual(trace.rolls, 0)
            assertEqual(trace.starts, 0)
            callbacks.mousepressed(1280 + 80 * case[2], 720, 1)
            assertEqual(trace.requests, 1)
            assertEqual(trace.starts, 1)
            assertEqual(trace.used.abilityId, "gs_wolf_leap")
            assertEqual(trace.used.targetX, tx)
            assertEqual(trace.used.targetY, 7)
            assertEqual(world:getComponent(player, "Position").x, tx)
            assertEqual(stats.current.energy, energy - 8)
            assertEqual(world:getComponent(player, "Ability").cooldowns.gs_wolf_leap, 6)
            assertEqual(trace.turns, 1)
            assertEqual(trace.rolls, 1)
            if loot then
                assertEqual(world:getComponent(loot, "InventoryItem").itemId, "consumable_bandage")
                assertEqual(world:getComponent(loot, "Position").x, tx)
                assertEqual(world:getComponent(loot, "Position").y, 7)
            end
        end
    end)

    register("Step Slash click takes an empty step and attacks only the shifted arc", function()
        for _, y in ipairs({6, 7, 8}) do
            local game, callbacks, trace, prototypes = createChurchGame()
            local enemy = prototypes:spawn("goblin", {Position = {x = 22, y = y}})
            callbacks.keypressed("2")
            callbacks.mousepressed(1360, 720, 1)
            assertEqual(trace.requests, 1)
            assertEqual(trace.request.targetX, 21)
            assertEqual(trace.used.targetX, 22)
            assertEqual(trace.used.targetY, 7)
            assertEqual(trace.target, enemy)
            assertEqual(game.world:getComponent(game.playerId, "Position").x, 21)
            assertEqual(trace.turns, 1)
            assertEqual(trace.rolls, 1)
        end
    end)

    register("aim rejects invalid landings and empty slash arcs before committing an action", function()
        local game, callbacks, trace = createChurchGame()
        local world, player = game.world, game.playerId
        local stats = world:getComponent(player, "Stats")
        local energy = stats.current.energy
        world:spawn({Position = {x = 21, y = 7}, InventoryItem = {}, Solid = {}})
        world:spawn({Position = {x = 19, y = 7}, Actor = {}})
        for _, case in ipairs({{"5", 0}, {"5", 1}, {"5", -1}, {"5", 3}, {"2", 0, -1}}) do
            callbacks.keypressed(case[1])
            callbacks.mousepressed(1280 + 80 * case[2], 720 + 80 * (case[3] or 0), 1)
            if game.inputSystem:isInAimMode() then callbacks.keypressed("escape") end
        end
        assertEqual(trace.requests, 0)
        assertEqual(trace.rolls, 0)
        assertEqual(trace.starts, 0)
        assertEqual(trace.turns, 0)
        assertEqual(stats.current.energy, energy)
        assertEqual(world:getComponent(player, "Position").x, 20)
    end)

    register("aim changes, cancellation and stale targets or resources are free under confusion", function()
        local game, callbacks, trace, prototypes = createChurchGame()
        local world, player = game.world, game.playerId
        local ability = world:getComponent(player, "Ability")
        local stats = world:getComponent(player, "Stats")
        local enemy = prototypes:spawn("goblin", {Position = {x = 21, y = 7}})
        world:getComponent(player, "Buffs").activeBuffs.confused = {duration = 3}
        local draws = countRandomDraws(function()
            callbacks.keypressed("1")
            callbacks.keypressed("2")
            assertEqual(game.inputSystem:getPendingAbility(), "gs_step_slash")
            callbacks.keypressed("2")
            assertTrue(not game.inputSystem:isInAimMode())
            callbacks.keypressed("1")
            callbacks.keypressed("escape")
            callbacks.keypressed("1")
            callbacks.mousepressed(1360, 720, 2)
            assertTrue(not game.inputSystem:isInAimMode())
            callbacks.keypressed("3") -- unlearned
            callbacks.keypressed("2")
            ability.cooldowns.gs_step_slash = 2
            callbacks.mousepressed(1360, 720, 1)
            callbacks.keypressed("2") -- still cooling down
            ability.cooldowns.gs_step_slash = 0
            callbacks.keypressed("2")
            stats.current.energy = 0
            callbacks.mousepressed(1360, 720, 1)
            callbacks.keypressed("2") -- still short on energy
            callbacks.keypressed("1")
            world:setComponent(enemy, "Position", {x = 23, y = 7})
            callbacks.mousepressed(1360, 720, 1)
        end)
        assertEqual(draws, 0)
        assertEqual(trace.rolls, 0)
        assertEqual(trace.starts, 0)
        assertEqual(trace.turns, 0)
        assertEqual(trace.requests, 0)
        assertEqual(world:getComponent(player, "Position").x, 20)
        assertEqual(world:getComponent(player, "Position").y, 7)
        assertTrue(not game.inputSystem:isInAimMode())
    end)

    register("confusion acquired while aiming stumbles once on the committed melee click", function()
        local game, callbacks, trace, prototypes = createChurchGame()
        local world, player = game.world, game.playerId
        prototypes:spawn("goblin", {Position = {x = 21, y = 7}})
        local stats = world:getComponent(player, "Stats")
        local energy = stats.current.energy
        callbacks.keypressed("2")
        assertEqual(trace.rolls, 0)
        world:getComponent(player, "Buffs").activeBuffs.confused = {duration = 3}
        local draws = countRandomDraws(function() callbacks.mousepressed(1360, 720, 1) end)
        assertEqual(draws, 2, "one confusion roll and one landing choice")
        assertEqual(trace.rolls, 1)
        assertEqual(trace.control.outcome, "stumble")
        assertEqual(trace.failed.reason, "confused")
        assertTrue(trace.failed.consumesTurn)
        assertEqual(trace.starts, 1)
        assertEqual(trace.turns, 1)
        assertEqual(trace.target, nil)
        assertEqual(trace.used, nil)
        assertEqual(chebyshev(world:getComponent(player, "Position"), {x = 20, y = 7}), 1)
        assertEqual(stats.current.energy, energy)
        assertEqual(world:getComponent(player, "Ability").cooldowns.gs_step_slash, nil)
    end)

    register("movement confusion respects blocked corners but can stumble over and onto loot", function()
        for _, blocked in ipairs({false, true}) do
            local game, callbacks, trace = createChurchGame()
            local world, player = game.world, game.playerId
            world:spawn({Position = {x = 20, y = 6}, Solid = {}})
            world:spawn({Position = {x = 19, y = 7}, InventoryItem = {}, Solid = blocked and {} or nil})
            local loot = world:spawn({Position = {x = 19, y = 6}, InventoryItem = {}})
            world:getComponent(player, "Buffs").activeBuffs.confused = {duration = 3}
            local draws = countRandomDraws(function() callbacks.keypressed("q") end)
            assertEqual(draws, 2)
            assertEqual(trace.rolls, 1)
            assertEqual(trace.control.outcome, "stumble")
            assertEqual(trace.turns, 1, "a selected stumble must actually move, not collide")
            local pos = world:getComponent(player, "Position")
            assertEqual(chebyshev(pos, {x = 20, y = 7}), 1)
            assertEqual(pos.x == 19 and pos.y == 6, not blocked)
            assertTrue(world:getComponent(loot, "InventoryItem"))
        end
    end)

    register("a self-cast only resolves control when usable; stun spends one turn without casting", function()
        local game, callbacks, trace = createChurchGame()
        local world, player = game.world, game.playerId
        local ability = world:getComponent(player, "Ability")
        local stats = world:getComponent(player, "Stats")
        local active = world:getComponent(player, "Buffs").activeBuffs
        active.stunned = {duration = 1}
        ability.abilities.gs_stance = true
        ability.cooldowns.gs_stance = 2
        callbacks.keypressed("4")
        ability.cooldowns.gs_stance = 0
        stats.current.energy = 9
        callbacks.keypressed("4")
        assertEqual(trace.rolls, 0)
        assertEqual(trace.starts, 0)
        assertEqual(trace.turns, 0)
        assertEqual(trace.requests, 0)
        stats.current.energy = 10
        callbacks.keypressed("4")
        assertEqual(trace.rolls, 1)
        assertEqual(trace.starts, 1)
        assertEqual(trace.turns, 1)
        assertEqual(trace.failed.reason, "stunned")
        assertEqual(stats.current.energy, 10)
        assertEqual(ability.cooldowns.gs_stance, 0)
        assertEqual(active.gs_stance_buff, nil)
        endEnemyTurn(world)
        callbacks.keypressed("4")
        assertEqual(trace.rolls, 2)
        assertEqual(trace.starts, 2)
        assertEqual(trace.turns, 2)
        assertEqual(trace.used.abilityId, "gs_stance")
        assertTrue(active.gs_stance_buff)
        assertEqual(stats.current.energy, 0)
    end)

    register("P press and poll share control and a latch, including across the stunned turn", function()
        for _, pollFirst in ipairs({false, true}) do
            local game, callbacks, trace = createChurchGame()
            local world, player = game.world, game.playerId
            local inventory = assert(game:getSystem("InventorySystem"))
            local bag = world:getComponent(player, "Inventory")
            local before = inventory:getTotalUsed(bag)
            for _ = 1, 2 do
                world:spawn({Position = {x = 20, y = 7}, InventoryItem = {itemId = "consumable_bandage"}})
            end
            local pickups, down = 0, true
            world.eventBus:on("PickupRequest", function() pickups = pickups + 1 end)
            callbacks.keyboard = {isDown = function(key) return key == "p" and down end}
            local function pressAndHold()
                if pollFirst then callbacks.update(0) end
                callbacks.keypressed("p", "p", false)
                callbacks.update(0)
                callbacks.keypressed("p", "p", true)
                callbacks.update(0)
            end
            world:getComponent(player, "Buffs").activeBuffs.stunned = {duration = 1}
            pressAndHold()
            assertEqual(trace.control.reason, "stunned")
            assertEqual(trace.rolls, 1)
            assertEqual(trace.turns, 1)
            assertEqual(pickups, 0)
            assertEqual(inventory:getTotalUsed(bag), before)
            game.inputSystem:handlePickup() -- no second attempt in the enemy phase
            assertEqual(trace.rolls, 1)
            endEnemyTurn(world)
            pressAndHold() -- still held, even though stun has expired
            assertEqual(trace.rolls, 1)
            assertEqual(pickups, 0)
            down = false
            callbacks.keyreleased("p")
            callbacks.update(0)
            down = true
            pressAndHold()
            assertEqual(trace.rolls, 2)
            assertEqual(trace.turns, 1, "normal pickup remains free")
            assertEqual(pickups, 1)
            assertEqual(inventory:getTotalUsed(bag), before + 1)
            assertEqual(#world:query({"InventoryItem"}), 1)
        end
    end)

    register("pickup rejects repeat, disabled, modal, out-of-turn and empty-tile input", function()
        local f = createFixture()
        local input = f.inputSystem
        input:handleKey("p")
        f.world:spawn({Position = {x = 2, y = 2}, InventoryItem = {itemId = "consumable_bandage"}})
        input:handleKey("p", "p", true)
        input:setEnabled(false)
        input:handlePickup()
        input:setEnabled(true)
        input.showInventoryUI = true
        input:handlePickup()
        input.showInventoryUI = false
        f.turnSystem.inputAllowed = false
        input:handlePickup()
        input:handleKey("p")
        assertEqual(#f.engine.calls, 0)
        assertEqual(f.counts.playerTurnEnds, 0)
    end)

    register("keyboard bump requests basic attack without collision movement", function()
        local f = createFixture({enemyPosition = {x = 3, y = 2}})
        f.inputSystem:handleMove({dx = 1, dy = 0})
        assertEqual(#f.engine.abilityUses, 1)
        assertEqual(f.engine.abilityUses[1].abilityId, "basic_attack")
        assertEqual(f.engine.abilityUses[1].targetX, 3)
        assertEqual(f.counts.collisions, 0)
        assertEqual(f.counts.moves, 1)
        assertEqual(f.world:getComponent(f.playerId, "Position").x, 2)
        assertEqual(f.counts.playerTurnStarts, 1, "bump control must not start a second player action")
        assertEqual(#f.engine.calls, 1, "bump must not resolve movement control and melee control twice")
        assertEqual(f.engine.calls[1].actionType, "melee")
        assertEqual(f.counts.playerTurnEnds, 1)
        f.events:emit("CollisionDetected", {isPlayer = true})
        assertEqual(f.turnSystem:isInputAllowed(), false,
            "enemy-phase collisions cannot reopen player input")
    end)

    register("failed bump releases input without consuming the turn", function()
        local f = createFixture({
            enemyPosition = {x = 3, y = 2},
            abilityFailure = true,
        })
        f.inputSystem:handleMove({dx = 1, dy = 0})
        assertEqual(f.counts.playerTurnStarts, 1)
        assertEqual(f.counts.playerTurnEnds, 0)
        assertEqual(f.turnSystem:getPhase(), "player")
        assertTrue(f.turnSystem:isInputAllowed(), "non-consuming failure must not leave movement locked")
    end)

    register("adjacent enemy requires an attack skill before the click consumes one turn", function()
        local f = createFixture({enemyPosition = {x = 3, y = 2}, duplicateAbilityUsed = 2})
        f.inputSystem.clickedTile = {x = 3, y = 2}
        f.inputSystem:handleClick(0, 0)
        assertEqual(#f.engine.abilityUses, 0, "plain click must not swing a weapon")
        assertEqual(f.counts.playerTurnEnds, 0, "plain click must not consume a turn")
        assertTrue(f.turnSystem:isInputAllowed())
        assertEqual(f.inputSystem:isInAimMode(), false)

        f.inputSystem:handleKey("1")
        assertTrue(f.inputSystem:isInAimMode(), "selecting the basic attack enters aim mode")
        assertEqual(f.inputSystem:getPendingAbility(), "basic_attack")
        assertEqual(f.counts.playerTurnEnds, 0, "selecting a skill is free")
        f.inputSystem:handleAimClick(0, 0)
        assertEqual(#f.engine.abilityUses, 1)
        assertEqual(f.engine.abilityUses[1].abilityId, "basic_attack")
        assertEqual(f.counts.moves, 0)
        assertEqual(f.counts.playerTurnEnds, 1, "duplicate AbilityUsed notifications must not end the turn twice")
        assertEqual(f.world:getComponent(f.playerId, "Position").x, 2)
    end)

    register("far enemy click advances one A-star step and stops adjacent", function()
        local f = createFixture({enemyPosition = {x = 8, y = 2}})
        f.inputSystem.clickedTile = {x = 8, y = 2}
        f.inputSystem:handleClick(0, 0)
        local pos = f.world:getComponent(f.playerId, "Position")
        assertEqual(pos.x, 3, "one click should move only one path step")
        assertEqual(chebyshev(pos, {x = 8, y = 2}), 5)
        assertEqual(#f.engine.abilityUses, 0)
        assertEqual(f.counts.moves, 1)

        while chebyshev(pos, {x = 8, y = 2}) > 1 do
            endEnemyTurn(f.world)
            f.inputSystem:handleClick(0, 0)
            local nextPos = f.world:getComponent(f.playerId, "Position")
            assertTrue(chebyshev(nextPos, {x = 8, y = 2}) < chebyshev(pos, {x = 8, y = 2}), "path step should approach the enemy")
            pos = nextPos
        end
        assertEqual(pos.x, 7)
        endEnemyTurn(f.world)
        f.inputSystem:handleClick(0, 0)
        assertEqual(#f.engine.abilityUses, 0,
            "clicking an adjacent enemy without selecting a skill must not attack")
        assertEqual(f.world:getComponent(f.playerId, "Position").x, 7, "player must stop adjacent")
        f.inputSystem:handleKey("1")
        f.inputSystem:handleAimClick(0, 0)
        assertEqual(#f.engine.abilityUses, 1, "a selected attack skill then a click should attack")
        assertEqual(f.world:getComponent(f.playerId, "Position").x, 7, "player must stay adjacent")
    end)

    register("invalid clicks and locked fixed hotbar slots do not act", function()
        local f = createFixture({enemyPosition = {x = 3, y = 2}})
        setTerrainSolid(f.terrain, 3, 2, true)
        f.inputSystem.clickedTile = {x = 3, y = 2}
        f.inputSystem:handleClick(0, 0)
        f.inputSystem.clickedTile = nil
        f.inputSystem:handleClick(0, 0)
        assertEqual(f.counts.moves, 0)
        assertEqual(#f.engine.abilityUses, 0)
        assertEqual(f.inputSystem:getHotbarAbility(1), "basic_attack")
        assertEqual(f.inputSystem:getHotbarAbility(2), "gs_step_slash")
        assertEqual(f.inputSystem:getHotbarAbility(3), nil, "locked slot must not shift or become selectable")
        f.inputSystem:handleKey("3")
        assertEqual(f.inputSystem:isInAimMode(), false)
        assertEqual(#f.engine.calls, 0)
        f.inputSystem:handleKey("2")
        assertEqual(f.inputSystem:getPendingAbility(), "gs_step_slash")
        assertEqual(#f.engine.calls, 0, "preview must not roll control")
        f.inputSystem:cancelAim()
    end)

    register("number keys six through eight select learned hotbar skills and nine casts Search", function()
        local f = createFixture()
        local ability = f.world:getComponent(f.playerId, "Ability")
        ability.hotbar[6] = "gs_lunge"
        ability.hotbar[7] = "gs_grip"
        ability.hotbar[8] = "dg_hunt"
        ability.abilities.gs_lunge = true
        ability.abilities.gs_grip = true
        ability.abilities.dg_hunt = true
        for _, abilityId in ipairs({"gs_lunge", "gs_grip", "dg_hunt"}) do
            f.engine.definitions[abilityId] = {actionType = "ability", targetType = "single"}
        end

        for slot = 6, 8 do
            local expected = ability.hotbar[slot]
            assertEqual(f.inputSystem.KEY_ABILITIES[tostring(slot)], slot)
            assertEqual(f.inputSystem:getHotbarAbility(slot), expected)
            f.inputSystem:handleKey(tostring(slot))
            assertEqual(f.inputSystem:getPendingAbility(), expected,
                "number key must select its matching hotbar slot")
            f.inputSystem:cancelAim()
        end

        ability.hotbar[9] = "search"
        ability.abilities.search = true
        f.engine.definitions.search = {actionType = "ability", targetType = "self"}
        assertEqual(f.inputSystem.KEY_ABILITIES["9"], 9)
        assertEqual(f.inputSystem:getHotbarAbility(9), "search")
        f.inputSystem:handleKey("9")
        assertEqual(f.engine.abilityUses[#f.engine.abilityUses].abilityId, "search")
        assertEqual(f.inputSystem:isInAimMode(), false)
    end)

    register("Search hotbar input does not cancel an aim or stop auto movement", function()
        local f = createFixture()
        local ability = f.world:getComponent(f.playerId, "Ability")
        ability.hotbar[9] = "search"
        ability.abilities.search = true
        f.engine.definitions.search = {
            actionType = "ability",
            targetType = "self",
            allowDuringAim = false,
            allowDuringAutoMove = false,
        }

        local Pointer = require("src.runtime.input.pointer")
        local Layout = require("src.ui.layout_2k")
        local game = {world = f.world, inputSystem = f.inputSystem, inventoryVisible = false}
        local love = {graphics = {getDimensions = function() return 2560, 1440 end}}
        local RuntimeInput = {
            activeTarget = function() return "world" end,
            isGameplayAllowed = function() return true end,
            storyOverlayBlocksWorld = function() return false end,
            isWorldPointerBlocked = require("src.runtime.input").isWorldPointerBlocked,
        }
        Pointer.install(game, love, RuntimeInput)
        local slot = Layout.hotbarSlot(9)

        f.inputSystem:handleAbility("basic_attack")
        assertTrue(f.inputSystem:isInAimMode())
        f.inputSystem:handleKey("9")
        assertTrue(f.inputSystem:isInAimMode(), "keyboard Search must not cancel active aim")
        assertEqual(f.inputSystem:getPendingAbility(), "basic_attack")
        love.mousepressed(slot.x + 10, slot.y + 10, 1)
        assertTrue(f.inputSystem:isInAimMode(), "mouse Search must not cancel active aim")
        assertEqual(#f.engine.abilityUses, 0)

        f.inputSystem:cancelAim()
        f.inputSystem.autoMoveActive = true
        f.inputSystem.autoMovePath = {"pending"}
        f.inputSystem:handleKey("9")
        assertTrue(f.inputSystem.autoMoveActive, "keyboard Search must not stop auto movement")
        assertEqual(f.inputSystem.autoMovePath[1], "pending")
        love.mousepressed(slot.x + 10, slot.y + 10, 1)
        assertTrue(f.inputSystem.autoMoveActive, "mouse Search must not stop auto movement")
        assertEqual(#f.engine.abilityUses, 0)
    end)

    register("self-target hotbar ability casts immediately", function()
        local f = createFixture({unlockStance = true})
        f.inputSystem:handleKey("4")
        assertEqual(f.inputSystem:isInAimMode(), false)
        assertEqual(#f.engine.abilityUses, 1)
        assertEqual(f.engine.abilityUses[1].abilityId, "gs_stance")
        assertEqual(f.engine.abilityUses[1].targetX, 2)
        assertEqual(f.engine.abilityUses[1].targetY, 2)
        assertEqual(#f.engine.calls, 1, "self-cast must resolve control once")
        assertEqual(f.counts.playerTurnEnds, 1)
    end)

    register("stunned player skips committed hotbar, movement and wait actions once each", function()
        local f = createFixture({enemyPosition = {x = 3, y = 2}, controlResolver = function(_, _, _)
            return false, "stunned", {allowed = false, outcome = "skip", reason = "stunned", consumesTurn = true}
        end})
        f.inputSystem:handleKey("2")
        assertTrue(f.inputSystem:isInAimMode())
        assertEqual(#f.engine.calls, 0)
        assertEqual(f.counts.playerTurnEnds, 0)
        f.inputSystem.clickedTile = {x = 3, y = 2}
        f.inputSystem:handleAimClick(0, 0)
        assertEqual(f.inputSystem:isInAimMode(), false)
        assertEqual(#f.engine.abilityUses, 1)
        assertEqual(#f.engine.calls, 1)
        assertEqual(f.counts.playerTurnEnds, 1)

        endEnemyTurn(f.world)
        f.inputSystem:handleKey("space")
        assertEqual(f.counts.playerTurnEnds, 2)
        endEnemyTurn(f.world)
        f.inputSystem:handleMove({dx = 0, dy = 1})
        assertEqual(f.counts.playerTurnEnds, 3)
        assertEqual(f.world:getComponent(f.playerId, "Position").y, 2)
        assertEqual(#f.engine.abilityUses, 1)
        assertEqual(#f.engine.calls, 3)
    end)

    register("stunned AI actor skips its action through RuleEngine control hook", function()
        local f = createFixture({
            enemyPosition = {x = 3, y = 2},
            enemyBuffs = {stunned = {duration = 1}},
            controlResolver = function(_, _, _)
                return false, "stunned", {allowed = false, outcome = "skip", reason = "stunned", consumesTurn = true}
            end,
        })
        local AISystem = require("src.systems.ai")
        local aiSystem = copyMethods(AISystem)
        f.world:addSystem(aiSystem)
        aiSystem:setRuleEngine(f.engine)
        f.turnSystem:consumePlayerAction({entity = f.playerId, action = "test"})
        aiSystem:update(f.world, 0)
        assertEqual(#f.engine.abilityUses, 0)
        assertEqual(f.counts.moves, 0)
        assertEqual(#f.engine.calls, 1)
    end)
    register("wait calls optional recovery only after control passes", function()
        local blocked = false
        local f = createFixture({controlResolver = function()
            if blocked then
                return false, "stunned", {allowed = false, outcome = "skip", reason = "stunned", consumesTurn = true}
            end
            return true, nil, {allowed = true, outcome = "continue", consumesTurn = false}
        end})
        local restCalls = {}
        f.inputSystem:setRecovery({
            tryRest = function(_, entityId, enemyInSight)
                restCalls[#restCalls + 1] = {entity = entityId, enemyInSight = enemyInSight}
                return true
            end,
        })

        f.inputSystem:handleWait()
        assertEqual(#restCalls, 1)
        assertEqual(restCalls[1].entity, f.playerId)
        assertEqual(restCalls[1].enemyInSight, false)
        assertEqual(f.counts.playerTurnEnds, 1)

        endEnemyTurn(f.world)
        blocked = true
        f.inputSystem:handleWait()
        assertEqual(#restCalls, 1, "blocked wait must not restore resources")
        assertEqual(f.counts.playerTurnEnds, 2)
    end)

    register("waiting discards an uncommitted movement buffer before enemy phase", function()
        local f = createFixture()
        f.inputSystem:handleKey("right")
        assertEqual(#f.inputSystem.keyBuffer, 1, "direction waits for the short input buffer")

        f.inputSystem:handleKey("space")
        assertEqual(f.turnSystem:getPhase(), "enemy")
        assertEqual(f.counts.playerTurnEnds, 1, "wait consumes the player action")
        assertEqual(#f.inputSystem.keyBuffer, 0, "the wait supersedes buffered movement")

        f.inputSystem:update(f.world, f.inputSystem.keyBufferWindow)
        assertEqual(f.counts.moves, 0, "the superseded move must not be emitted in enemy phase")
        assertEqual(f.inputSystem:handleMove({dx = 1, dy = 0}), false,
            "direct input is rejected during enemy phase")
        f.events:emit("MoveAttempt", {
            entity = f.playerId, dx = 1, dy = 0, isPlayer = true,
        })
        assertEqual(f.world:getComponent(f.playerId, "Position").x, 2,
            "MovementSystem rejects direct out-of-phase attempts too")
    end)

    register("auto-move cannot spend a free step during enemy phase", function()
        local f = createFixture()
        f.inputSystem:startAutoMove({
            {x = 2, y = 2}, {x = 3, y = 2}, {x = 4, y = 2},
        }, f.playerId)
        assertEqual(f.world:getComponent(f.playerId, "Position").x, 3)
        assertEqual(f.turnSystem:getPhase(), "enemy")
        assertEqual(f.counts.moves, 1)

        f.inputSystem:autoMoveStep()
        assertEqual(f.counts.moves, 1, "auto-move waits for the next player phase")
        assertEqual(f.world:getComponent(f.playerId, "Position").x, 3)
    end)

    register("bump forwards a pre-resolved action token without a second control roll", function()
        local f = createFixture({enemyPosition = {x = 3, y = 2}})
        local token = "pre-resolved-move"
        f.engine.cached[token] = {
            allowed = true,
            reason = nil,
            result = {allowed = true, outcome = "continue", consumesTurn = false},
        }
        f.events:emit("MoveAttempt", {
            entity = f.playerId,
            dx = 1,
            dy = 0,
            isPlayer = true,
            actionToken = token,
        })
        assertEqual(#f.engine.calls, 0, "AbilityUse must reuse the cached outer action result")
        assertEqual(f.engine.abilityUses[1].actionToken, token)
        assertEqual(f.counts.collisions, 0)
        assertEqual(f.counts.playerTurnEnds, 1)
    end)
    register("native viewport uses the fixed 2K canvas and scale", function()
        local Viewport = require("src.ui.viewport")
        local Layout = require("src.ui.layout_2k")
        local Coordinates = require("src.core.coordinates")
        local width, height, scale = 2560, 1440, Viewport.worldScale()
        assertEqual(width, Layout.W)
        assertEqual(height, Layout.H)
        assertEqual(scale, 5)
        assertEqual(Viewport.uiScale(2560, 1440), Layout.UI_ART)
        assertEqual(Viewport.startupSize, nil, "production has no adaptive startup sizing")
        assertEqual(Layout.TILE, Coordinates.TILE_SIZE * scale)

        local cameraX, cameraY = 21, 19
        local offsetX, offsetY = Coordinates.cameraOffsets(
            cameraX, cameraY, width, height, scale
        )
        local tileX, tileY = Coordinates.tileToScreen(
            cameraX, cameraY, cameraX, cameraY, width, height, scale, offsetX, offsetY
        )
        local centerX, centerY = Coordinates.projectWorldPoint(
            (cameraX - 1) * Coordinates.TILE_SIZE + Coordinates.TILE_SIZE / 2,
            (cameraY - 1) * Coordinates.TILE_SIZE + Coordinates.TILE_SIZE / 2,
            offsetX, offsetY, scale
        )
        assertEqual(tileX * scale, 1240, "player tile starts at the fixed world center")
        assertEqual(tileY * scale, 680, "player tile starts at the fixed world center")
        assertEqual(centerX, 1280, "camera centers the player's tile horizontally")
        assertEqual(centerY, 720, "camera centers the player's tile vertically")
    end)
    register("LÖVE requests borderless desktop fullscreen without overriding normal errors", function()
        local previousLove = rawget(_G, "love")
        _G.love = {}
        local previousArg = rawget(_G, "arg")
        _G.arg = {}
        local ok, err = pcall(function()
            dofile("src/conf.lua")
            local config = {window = {}, modules = {}}
            love.conf(config)
            assertEqual(config.window.width, 2560)
            assertEqual(config.window.height, 1440)
            assertEqual(config.window.fullscreen, true)
            assertEqual(config.window.fullscreentype, "desktop")
            assertEqual(config.window.display, 1)
            assertEqual(config.window.resizable, false)
            assertEqual(config.window.highdpi, false)
            assertEqual(config.window.usedpiscale, false)
            assertEqual(config.modules.audio, true,
                "optional story audio requires the LÖVE audio module")
            assertEqual(config.window.minwidth, nil)
            assertEqual(config.window.minheight, nil)
            assertEqual(love.errorhandler, nil, "normal users retain LÖVE's debug handler")
            _G.arg = {"--smoke"}
            love.conf({window = {}, modules = {}})
            assertTrue(type(love.errorhandler) == "function",
                "smoke handler must be installed during early configuration")
        end)
        _G.love = previousLove
        _G.arg = previousArg
        if not ok then error(err, 0) end
    end)

    register("normal startup accepts any drawable while smoke requires native 2K", function()
        for _, moduleName in ipairs({"src.runtime_smoke", "src.runtime_smoke_extended",
            "src.runtime_smoke_art"}) do
            assertEqual(package.loaded[moduleName], nil, moduleName .. " starts unloaded")
        end
        local env = copyMethods(_G)
        local flags = {fullscreen = false, fullscreentype = "exclusive", resizable = false}
        local drawableWidth, starts, status = 2560, 0, nil
        env.arg = {}
        env.io = {stderr = {write = function() end}}
        env.love = {
            window = {getMode = function() return 2560, 1440, flags end},
            graphics = {
                getDimensions = function() return drawableWidth, 1440 end,
                setDefaultFilter = function() end,
            },
            event = {quit = function(code) status = code end},
        }
        local game = assert(loadfile("src/main.lua", "t", env))()
        function game:initializeFreshRun()
            starts = starts + 1
            self.world = require("src.core.ecs").createWorld()
            self.events = require("src.core.events").createEventBus()
            return {playerId = self.world:spawn({Player = {}})}
        end
        env.love.load({})
        assertEqual(starts, 1)
        assertEqual(status, nil)
        drawableWidth = 1920
        env.love.load({})
        assertEqual(starts, 2, "normal startup must not reject a non-native drawable")
        assertEqual(status, nil)
        for _, moduleName in ipairs({"src.runtime_smoke", "src.runtime_smoke_extended",
            "src.runtime_smoke_art"}) do
            assertEqual(package.loaded[moduleName], nil, "normal startup leaves " .. moduleName .. " unloaded")
        end
    end)

    register("smoke rejects windowed and exclusive modes before startup", function()
        local diagnostic, status
        local env = copyMethods(_G)
        env.io = {stderr = {write = function(_, text) diagnostic = text end}}
        env.arg = {"--smoke"}
        local flags = {fullscreen = false, fullscreentype = "desktop", resizable = false}
        env.love = {
            window = {getMode = function()
                return 2560, 1440, flags
            end},
            graphics = {getDimensions = function() return 2560, 1440 end},
            event = {quit = function(code) status = code end},
        }
        assert(loadfile("src/conf.lua", "t", env))()
        env.love.conf({window = {}, modules = {}})
        local exit = env.love.errorhandler("test boot error")
        assertTrue(diagnostic:find("test boot error", 1, true))
        assertEqual(exit(), 1)

        local game = assert(loadfile("src/main.lua", "t", env))()
        env.love.load({"--smoke"})
        assertEqual(status, 1)
        assertEqual(game.world, nil)
        assertTrue(diagnostic:find("无边框全屏", 1, true))
        flags.fullscreen, flags.fullscreentype, status = true, "exclusive", nil
        env.love.load({"--smoke"})
        assertEqual(status, 1)
        assertEqual(game.world, nil)
    end)

    register("closed right dock leaves the visible eastern tiles playable", function()
        local f = createFixture({enemyPosition = {x = 9, y = 2}})
        f.inputSystem._screenToWorldTile = require("src.systems.input")._screenToWorldTile
        local env = copyMethods(_G)
        local function noop() end
        local scale = 1
        local mx, my = 1840, 720 -- seven tiles east, inside the closed dock
        env.love = {
            mouse = {getPosition = function() return mx, my end},
            graphics = {
                clear = noop, push = noop, origin = noop, setScissor = noop,
                translate = noop, getDimensions = function() return 2560, 1440 end,
                scale = function(n) scale = n end,
                pop = function() scale = 1 end,
            },
        }
        local game = assert(loadfile("src/main.lua", "t", env))()
        game.world, game.inputSystem = f.world, f.inputSystem
        f.world:addSystem({
            name = "MapRenderer",
            draw = function() assertEqual(scale, 5) end,
        })
        game.combatFeedback = {drawScreen = function(_, project)
            assertEqual(scale, 1, "screen feedback must run after the world pop")
            local x, y = project(24, 24)
            assertEqual(x, 1280)
            assertEqual(y, 720)
        end}
        env.love.draw()
        assertEqual(game.hoveredEntity.id, f.enemyId)
        env.love.keypressed("1")
        assertEqual(game.selectedAbility, "basic_attack")
        env.love.mousepressed(820, 1380, 1) -- passive vitals, not a hotbar button
        assertTrue(f.inputSystem:isInAimMode(), "a HUD click must not consume aim")
        env.love.mousepressed(mx, my, 2)
        assertEqual(game.selectedAbility, nil)
        env.love.keypressed("right")
        assertEqual(#f.inputSystem.keyBuffer, 1)
        env.love.keypressed("i")
        assertEqual(#f.inputSystem.keyBuffer, 0)
        env.love.mousepressed(mx, my, 1)
        game.characterModal = require("src.ui.character_modal").create()
        env.love.keypressed("k")
        env.love.mousepressed(1360, 720, 1)
        env.love.keypressed("k")
        assertEqual(f.counts.moves, 0, "both modals must capture world clicks")
        env.love.mousepressed(mx, my, 1)
        assertEqual(f.counts.moves, 1, "closed dock must not prevent the enemy approach")
    end)

    register("map edges block player and control-resolved actor movement", function()
        local f = createFixture({enemyPosition = {x = 2, y = 11}})
        setFixtureTerrainSize(f, 60, 63)
        local terrain = f.terrain

        for _, edge in ipairs({
            {0, 1}, {terrain.width + 1, 1},
            {1, 0}, {1, terrain.height + 1},
        }) do
            assertTrue(terrain:isSolid(edge[1], edge[2]),
                "out-of-bounds tiles must be solid")
        end
        assertEqual(terrain:isSolid(1, 1), false)
        assertTrue(terrain:isSolid(56, 64), "the reported forest tile must be outside the solid map")

        f.world:setComponent(f.playerId, "Position", {x = terrain.width, y = 49})
        f.events:emit("MoveAttempt", {
            entity = f.playerId, dx = 1, dy = 0, isPlayer = true, controlResolved = true,
        })
        local playerPos = f.world:getComponent(f.playerId, "Position")
        assertEqual(playerPos.x, terrain.width, "player must not cross the eastern edge")

        f.world:setComponent(f.enemyId, "Position", {x = 56, y = terrain.height})
        f.events:emit("MoveAttempt", {
            entity = f.enemyId, dx = 0, dy = 1, isPlayer = false, controlResolved = true,
        })
        local enemyPos = f.world:getComponent(f.enemyId, "Position")
        assertEqual(enemyPos.x, 56)
        assertEqual(enemyPos.y, terrain.height, "a live actor must not cross into the reported y=64 tile")
    end)

    register("input pathing reads the current Terrain after an active-map replacement", function()
        local f = createFixture()
        setFixtureTerrainSize(f, 5, 3)
        assertTrue(f.inputSystem:findPath(2, 2, 4, 2, f.playerId),
            "the first active map has a clear route")

        local replacement = makeTerrain(5, 3)
        for y = 1, replacement.height do setTerrainSolid(replacement, 3, y, true) end
        Terrain.set(f.world, replacement)
        assertEqual(f.inputSystem:findPath(2, 2, 4, 2, f.playerId), nil,
            "pathing must not retain a terrain snapshot from the previous map")
    end)

    register("passive HUD bounds do not split explored church tiles or intercept pathing", function()
        for _, case in ipairs({
            {1964, 320, 29, 2}, {2000, 320, 29, 2}, -- same tile, straddles inspector edge
            {480, 1080, 10, 12}, -- empty upper log area
            {480, 100, 10, 4, 12}, -- outside the actual objective plate
        }) do
            local game, callbacks = createChurchGame()
            local y = case[5] or 7
            game.world:setComponent(game.playerId, "Position", {x = 20, y = y})
            game.inputSystem:setRenderedCamera(20, y, 5, 2560, 1440)
            local fog = game.world:getSystem("FogOfWar")
            fog:update(game.world, 0)
            fog.explored[case[4]][case[3]] = true
            callbacks.mousepressed(case[1], case[2], 1)
            local goal = game.inputSystem.autoMoveTarget
            assertTrue(goal, "explored floor must start pathing under passive HUD bounds")
            assertEqual(goal.x, case[3])
            assertEqual(goal.y, case[4])
        end
    end)

    register("solid trees and bushes retain a grass floor behind fading canopies", function()
        local env = copyMethods(_G)
        local grass, edge, drawn = {}, {}, {}
        env.love = {graphics = {
            setColor = function() end,
            draw = function(_, quad, x)
                drawn[x] = drawn[x] or {}
                table.insert(drawn[x], quad)
            end,
        }}
        local map = loadMapRenderer(env)
        map.floorQuads[15] = grass
        map.floorQuads[0] = edge
        map:loadMap({".^+."})
        map:draw(2, 1, 0, 0)
        assertEqual(drawn[16][1], grass, "tree base needs grass")
        assertEqual(drawn[32][1], grass, "bush base needs grass")
        assertEqual(#drawn[16], 1, "opaque centre must not double-draw")
        assertEqual(drawn[0][1], grass, "back transparent forest notches with turf")
        assertEqual(drawn[0][2], edge, "original transition remains on top")
        assertTrue(map:isSolid(2, 1) and map:isSolid(3, 1))
        assertEqual(map.floorBitmasks[1][1], 0, "neighbouring floor edges must not change")
        assertEqual(map.floorBitmasks[1][4], 0)
        drawn = {}
        map:draw(2, 1, 0, 0, {getFogAlpha = function() return 1 end})
        assertEqual(next(drawn), nil, "grass must not reveal hidden terrain")
    end)

    register("forest and church share the presented tile offset and hide unknown markers", function()
        local env = copyMethods(_G)
        local color, drawn
        env.love = {graphics = {
            setColor = function(...) color = {...} end,
            rectangle = function(_, x, y)
                drawn[#drawn + 1] = {x = x, y = y, alpha = color[4]}
            end,
        }}
        local map = loadMapRenderer(env)
        local markers = {}
        local renderer = {drawPassageMarker = function(_, x, y, isChurch)
            markers[#markers + 1] = {x = x, y = y, isChurch = isChurch}
        end}
        map.world = {getSystem = function(_, name)
            assertEqual(name, "RenderSystem")
            return renderer
        end}
        local cameraX = 2.265625
        local ox, oy = require("src.core.coordinates").cameraOffsets(cameraX, 1, 2560, 1440, 5)
        for _, row in ipairs({"..E", "#.E"}) do
            local fog = {getFogAlpha = function() return 1 end}
            map:loadMap({row})
            markers = {}
            assertEqual(map:isSolid(3, 1), false, "passage must remain walkable")
            drawn = {}
            map:draw(cameraX, 1, ox, oy, fog)
            assertEqual(#drawn, 0, "unexplored floor and markers must leave the backdrop untouched")
            function fog:getFogAlpha(x) return x == 3 and 0.5 or 1 end
            map:draw(cameraX, 1, ox, oy, fog)
            local memory = drawn[#drawn]
            assertTrue(#drawn >= 2, "remembered entrance or exit needs a marker and fog")
            assertEqual(memory.x, 32 + ox)
            assertEqual(memory.y, oy)
            assertTrue(memory.alpha > 0 and memory.alpha < 1, "remembered terrain remains dimly visible")
            assertEqual(table.concat(color, ","), "1,1,1,1", "terrain tint must not affect actors")
            assertEqual(#markers, 0, "unknown and remembered entrances must not show a lantern")
            drawn = {}
            function fog:getFogAlpha(x) return x == 3 and 0 or 1 end
            map:draw(cameraX, 1, ox, oy, fog)
            assertEqual(#markers, 1, "draw exactly one lantern over the visible passage")
            assertEqual(markers[1].isChurch, row == "#.E")
            assertEqual(markers[1].x, 32 + ox)
            assertEqual(markers[1].y, oy)
            assertTrue(drawn[#drawn].alpha < 0.2, "marker tint must leave the terrain readable")
        end
    end)

    register("keyboard diagonal and interrupted moves keep the actor and camera locked", function()
        local Config = require("src.config")
        local f = createFixture({withTweenSystem = true})
        f.world:addComponent(f.playerId, "Renderable", {tileIndex = 1})

        f.inputSystem:handleKey("q")
        local position = f.world:getComponent(f.playerId, "Position")
        local tween = f.world:getComponent(f.playerId, "PositionTween")
        assertEqual(position.x, 1)
        assertEqual(position.y, 1)
        assertEqual(tween.startX, 2, "first animation starts at the original tile")
        assertEqual(tween.startY, 2)
        assertPlayerCameraLock(f, "first keyboard frame")
        f.inputSystem:handleKeyReleased("q")

        f.tweenSystem:update(f.world, Config.MOVE_DURATION / 2)
        local interruptedX, interruptedY = tween.visualX, tween.visualY
        assertTrue(interruptedX ~= 2 and interruptedY ~= 2,
            "diagonal tween advances on both axes")
        assertPlayerCameraLock(f, "diagonal midpoint")

        endEnemyTurn(f.world)
        f.inputSystem:handleKey("d")
        f.inputSystem:processKeyBuffer()
        position = f.world:getComponent(f.playerId, "Position")
        assertEqual(position.x, 2)
        assertEqual(position.y, 1)
        assertEqual(tween.startX, interruptedX, "interruption retargets from current sprite x")
        assertEqual(tween.startY, interruptedY, "interruption retargets from current sprite y")
        assertEqual(tween.visualX, interruptedX, "interruption has no first-frame sprite snap")
        assertEqual(tween.visualY, interruptedY)
        assertPlayerCameraLock(f, "interrupted first frame")
        f.inputSystem:handleKeyReleased("d")

        f.tweenSystem:update(f.world, Config.MOVE_DURATION / 3)
        assertPlayerCameraLock(f, "interrupted movement midpoint")
        f.tweenSystem:update(f.world, Config.MOVE_DURATION)
        assertEqual(tween.active, false)
        assertPlayerCameraLock(f, "completed interrupted movement")

        endEnemyTurn(f.world)
        f.inputSystem:handleKey("c")
        position = f.world:getComponent(f.playerId, "Position")
        assertEqual(position.x, 3, "next turn starts a continuous diagonal move")
        assertEqual(position.y, 2)
        assertEqual(tween.startX, 2)
        assertEqual(tween.startY, 1)
        assertPlayerCameraLock(f, "continuous move first frame")
    end)

    register("mouse pathing keeps camera and actor aligned between chained steps", function()
        local Config = require("src.config")
        local f = createFixture({withTweenSystem = true})
        f.world:addComponent(f.playerId, "Renderable", {tileIndex = 1})
        f.inputSystem.clickedTile = {x = 6, y = 2}
        f.inputSystem:handleClick(0, 0)
        assertTrue(f.inputSystem.autoMoveActive, "far mouse click should start pathing")

        for step = 1, 4 do
            assertPlayerCameraLock(f, "path step " .. step .. " start")
            f.tweenSystem:update(f.world, Config.MOVE_DURATION / 2)
            assertPlayerCameraLock(f, "path step " .. step .. " midpoint")
            f.tweenSystem:update(f.world, Config.MOVE_DURATION)
            assertPlayerCameraLock(f, "path step " .. step .. " end")
            endEnemyTurn(f.world)
            f.inputSystem:update(f.world, 0)
        end
        assertEqual(f.inputSystem.autoMoveActive, false, "path stops at the clicked tile")
        local position = f.world:getComponent(f.playerId, "Position")
        assertEqual(position.x, 6)
        assertEqual(position.y, 2)
    end)

    register("multi-cell relocation tween does not clamp the camera or sprite", function()
        local Config = require("src.config")
        local f = createFixture({withTweenSystem = true})
        f.world:addComponent(f.playerId, "Renderable", {tileIndex = 1})
        f.events:emit("MoveAttempt", {
            entity = f.playerId, dx = 4, dy = 0, isPlayer = true, controlResolved = true,
        })
        local position = f.world:getComponent(f.playerId, "Position")
        local tween = f.world:getComponent(f.playerId, "PositionTween")
        assertEqual(position.x, 6)
        assertEqual(tween.visualX, 2, "long move begins at its actual origin")
        assertPlayerCameraLock(f, "multi-cell first frame")
        f.tweenSystem:update(f.world, Config.MOVE_DURATION / 2)
        assertEqual(tween.visualX, 5)
        assertPlayerCameraLock(f, "multi-cell midpoint")
        f.tweenSystem:update(f.world, Config.MOVE_DURATION)
        assertPlayerCameraLock(f, "multi-cell completion")
    end)

    register("moving camera keeps actor, fog and pointer projection aligned", function()
        local Layout = require("src.ui.layout_2k")
        local Coordinates = require("src.core.coordinates")
        local f = createFixture({enemyPosition = {x = 21, y = 20}})
        setFixtureTerrainSize(f, 60, 60)
        f.inputSystem._screenToWorldTile = require("src.systems.input")._screenToWorldTile
        f.world:setComponent(f.playerId, "Position", {x = 20, y = 20})
        f.world:addComponent(f.playerId, "Renderable", {tileIndex = 1})
        local tween = {active = true}
        f.world:addComponent(f.playerId, "PositionTween", tween)
        local function noop() end
        local mx, my, projectedX, projectedY
        local env = copyMethods(_G)
        env.love = {mouse = {getPosition = function() return mx, my end},
            graphics = {clear = noop, push = noop, pop = noop, origin = noop,
                setScissor = noop, translate = noop, getDimensions = function()
                    return 2560, 1440
                end, scale = noop}}
        local game = assert(loadfile("src/main.lua", "t", env))()
        game.world, game.inputSystem = f.world, f.inputSystem
        game.combatFeedback = {drawScreen = function(_, project)
            projectedX, projectedY = project(20 * 16 + 8, 19 * 16 + 8)
        end}
        f.world:addSystem({name = "MapRenderer", draw = noop})
        for _, case in ipairs({
            {0, 0}, {0, -1}, {0, 1}, {-1, 0}, {1, 0}, {-0.625, 0.5},
        }) do
            tween.visualX, tween.visualY = 20 + case[1], 20 + case[2]
            mx, my = 1280 + (1 - case[1]) * 80, 720 - case[2] * 80
            env.love.draw()
            local camera = f.inputSystem.renderedCamera
            assertEqual(camera.x, tween.visualX)
            assertEqual(camera.y, tween.visualY)
            assertEqual(tween.visualY, 20 + case[2], "camera must not change sprite animation")
            assertPlayerCameraLock(f, "rendered movement stage")
            assertEqual(projectedX, mx)
            assertEqual(projectedY, my)
            local selectedX, selectedY = f.inputSystem:_screenToWorldTile(mx, my)
            assertEqual(selectedX, 21, "pointer stays aligned with the projected enemy tile")
            assertEqual(selectedY, 20, "pointer stays aligned with the projected enemy tile")
            local hoveredTile, hoveredId = f.inputSystem:getHoveredTarget(mx, my, {
                isVisible = function(_, x, y) return x == 21 and y == 20 end,
            })
            assertEqual(hoveredTile.x, 21)
            assertEqual(hoveredTile.y, 20)
            assertEqual(hoveredId, f.enemyId, "fog and hover use the same camera transform")
            assertTrue(1280 >= Layout.FOG.x and 1280 < Layout.FOG.x + Layout.FOG.w
                and 720 >= Layout.FOG.y and 720 < Layout.FOG.y + Layout.FOG.h,
                "the player remains in the unobscured field at every tween stage")
        end

        for _, delta in ipairs({{4, -3}, {-4, 3}}) do
            tween.visualX, tween.visualY = 20 + delta[1], 20 + delta[2]
            mx, my = 1280 + (1 - delta[1]) * 80, 720 - delta[2] * 80
            env.love.draw()
            local camera = f.inputSystem.renderedCamera
            assertEqual(camera.x, tween.visualX, "multi-cell movement is not camera-clamped")
            assertEqual(camera.y, tween.visualY, "multi-cell movement follows vertically")
            assertPlayerCameraLock(f, "multi-cell rendered stage")
            assertEqual(projectedX, mx)
            assertEqual(projectedY, my)
        end
    end)

    register("screen clicks and hover use the exact presented tween camera", function()
        local f = createFixture({enemyPosition = {x = 22, y = 19}})
        local InputSystem = require("src.systems.input")
        f.inputSystem._screenToWorldTile = InputSystem._screenToWorldTile
        local Coordinates = require("src.core.coordinates")
        local Config = require("src.config")
        local Viewport = require("src.ui.viewport")
        local width, height, scale = 2560, 1440, Viewport.worldScale()
        setFixtureTerrainSize(f, 60, 60)
        f.world:setComponent(f.playerId, "Position", {x = 21, y = 19})
        f.world:addComponent(f.playerId, "PositionTween", {
            active = true,
            visualX = 20.327118150039,
            visualY = 19.4,
            targetX = 21,
            targetY = 19,
        })

        local previousLove = rawget(_G, "love")
        _G.love = {graphics = {
            getWidth = function() return width end,
            getHeight = function() return height end,
        }}
        local ok, err = pcall(function()
            local cameraX, cameraY = Viewport.cameraPosition(
                f.world:getComponent(f.playerId, "Position"),
                f.world:getComponent(f.playerId, "PositionTween")
            )
            local offsetX, offsetY = Coordinates.cameraOffsets(
                cameraX, cameraY, width, height, scale
            )
            f.inputSystem:setRenderedCamera(
                cameraX, cameraY, scale, width, height, offsetX, offsetY
            )
            local tileLeftX, tileLeftY = Coordinates.tileToScreen(
                22, 19, cameraX, cameraY, width, height, scale, offsetX, offsetY
            )
            local screenX = math.floor((tileLeftX + Config.TILE_SIZE / 2) * scale)
            local screenY = math.floor((tileLeftY + Config.TILE_SIZE / 2) * scale)
            local tileX, tileY = InputSystem._screenToWorldTile(f.inputSystem, screenX, screenY)
            assertEqual(tileX, 22, "screen input must retain the rendered tweened camera")
            assertEqual(tileY, 19, "screen input must retain the rendered tweened camera")

            local fog = {isVisible = function(_, x, y) return x == 22 and y == 19 end}
            local hoveredTile, hoveredEntityId =
                f.inputSystem:getHoveredTarget(screenX, screenY, fog)
            assertEqual(hoveredTile.x, 22)
            assertEqual(hoveredTile.y, 19)
            assertEqual(hoveredEntityId, f.enemyId, "hover reports the visible entity id")
            local hiddenTile, hiddenEntity =
                f.inputSystem:getHoveredTarget(screenX, screenY, {isVisible = function() return false end})
            assertEqual(hiddenTile, nil, "unseen tiles must not be exposed as hover")
            assertEqual(hiddenEntity, nil, "unseen entities must not be exposed as hover")
            local lootId = f.world:spawn({
                Position = {x = 23, y = 19},
                InventoryItem = {itemId = "consumable_bandage", quantity = 1},
            })
            local lootLeftX, lootLeftY = Coordinates.tileToScreen(
                23, 19, cameraX, cameraY, width, height, scale, offsetX, offsetY
            )
            local lootScreenX = math.floor((lootLeftX + Config.TILE_SIZE / 2) * scale)
            local lootScreenY = math.floor((lootLeftY + Config.TILE_SIZE / 2) * scale)
            local lootTile, hoveredLootId = f.inputSystem:getHoveredTarget(
                lootScreenX, lootScreenY,
                {isVisible = function(_, x, y) return x == 23 and y == 19 end}
            )
            assertEqual(lootTile.x, 23)
            assertEqual(hoveredLootId, lootId, "visible ground loot is surfaced for inspect")
            local worldFog = copyMethods(require("src.systems.fog_of_war"))
            f.world:addSystem(worldFog)
            worldFog:loadMap(60, 60)
            f.inputSystem:handleClick(screenX, screenY)
            assertEqual(f.counts.moves, 0, "unexplored clicks cannot start auto-movement")
            assertEqual(#f.engine.abilityUses, 0)
            worldFog:update(f.world, 0)
            f.inputSystem:handleClick(screenX, screenY)
            assertEqual(#f.engine.abilityUses, 0,
                "plain click must not attack an enemy on the tween-projected tile")
            assertEqual(f.counts.playerTurnEnds, 0)
            f.engine.definitions.basic_attack.effectAreaFunc = function(_, _, x, y)
                return {{x = x, y = y}}
            end
            f.inputSystem:handleKey("1")
            worldFog:loadMap(60, 60)
            f.inputSystem:handleAimClick(screenX, screenY)
            assertEqual(#f.engine.abilityUses, 0, "aim cannot select an unseen enemy")
            worldFog:update(f.world, 0)
            f.inputSystem:handleAimClick(screenX, screenY)
            assertEqual(f.engine.abilityUses[1].abilityId, "basic_attack",
                "the selected skill click must attack the enemy on the tween-projected tile")
            assertEqual(f.engine.abilityUses[1].targetX, 22)
            assertEqual(f.engine.abilityUses[1].targetY, 19)
            assertEqual(f.counts.playerTurnEnds, 1)
            f.inputSystem:clearRenderedCamera()
            assertEqual(f.inputSystem:_screenToWorldTile(screenX, screenY), nil,
                "after map transitions clicks must wait for the next presented frame")
        end)
        _G.love = previousLove
        if not ok then error(err, 0) end
    end)
end
