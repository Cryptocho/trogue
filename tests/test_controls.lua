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

    local mapRenderer = {
        name = "MapRenderer",
        priority = -10,
        width = 12,
        height = 12,
        solidTiles = {},
    }
    function mapRenderer:isSolid(x, y)
        if x < 1 or x > self.width or y < 1 or y > self.height then
            return true
        end
        return self.solidTiles[x .. "," .. y] == true
    end
    world:addSystem(mapRenderer)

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

    local counts = {playerTurnEnds = 0, collisions = 0, moves = 0}
    events:on("PlayerTurnEnd", function() counts.playerTurnEnds = counts.playerTurnEnds + 1 end)
    events:on("CollisionDetected", function() counts.collisions = counts.collisions + 1 end)
    events:on("MoveAttempt", function() counts.moves = counts.moves + 1 end)

    return {
        events = events,
        world = world,
        playerId = playerId,
        enemyId = enemyId,
        mapRenderer = mapRenderer,
        engine = engine,
        turnSystem = turnSystem,
        movementSystem = movementSystem,
        inputSystem = inputSystem,
        counts = counts,
    }
end

local function chebyshev(a, b)
    return math.max(math.abs(a.x - b.x), math.abs(a.y - b.y))
end

return function(register)
    register("keyboard bump requests basic attack without collision movement", function()
        local f = createFixture({enemyPosition = {x = 3, y = 2}})
        f.inputSystem:handleMove({dx = 1, dy = 0})
        assertEqual(#f.engine.abilityUses, 1)
        assertEqual(f.engine.abilityUses[1].abilityId, "basic_attack")
        assertEqual(f.engine.abilityUses[1].targetX, 3)
        assertEqual(f.counts.collisions, 0)
        assertEqual(f.counts.moves, 1)
        assertEqual(f.world:getComponent(f.playerId, "Position").x, 2)
        assertEqual(#f.engine.calls, 1, "bump must not resolve movement control and melee control twice")
        assertEqual(f.engine.calls[1].actionType, "melee")
        assertEqual(f.counts.playerTurnEnds, 1)
    end)

    register("adjacent enemy click attacks and consumes exactly one turn", function()
        local f = createFixture({enemyPosition = {x = 3, y = 2}, duplicateAbilityUsed = 2})
        f.inputSystem.clickedTile = {x = 3, y = 2}
        f.inputSystem:handleClick(0, 0)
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
            f.events:emit("TurnEnd", {})
            f.inputSystem:handleClick(0, 0)
            local nextPos = f.world:getComponent(f.playerId, "Position")
            assertTrue(chebyshev(nextPos, {x = 8, y = 2}) < chebyshev(pos, {x = 8, y = 2}), "path step should approach the enemy")
            pos = nextPos
        end
        assertEqual(pos.x, 7)
        f.events:emit("TurnEnd", {})
        f.inputSystem:handleClick(0, 0)
        assertEqual(#f.engine.abilityUses, 1, "the next click at adjacency should attack")
        assertEqual(f.world:getComponent(f.playerId, "Position").x, 7, "player must stop adjacent")
    end)

    register("invalid clicks and locked fixed hotbar slots do not act", function()
        local f = createFixture({enemyPosition = {x = 3, y = 2}})
        f.mapRenderer.solidTiles["3,2"] = true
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
        assertEqual(f.engine.calls[1].actionType, "melee")
        f.inputSystem:cancelAim()
    end)

    register("self-target hotbar ability casts immediately", function()
        local f = createFixture({unlockStance = true})
        f.inputSystem:handleKey("4")
        assertEqual(f.inputSystem:isInAimMode(), false)
        assertEqual(#f.engine.abilityUses, 1)
        assertEqual(f.engine.abilityUses[1].abilityId, "gs_stance")
        assertEqual(f.engine.abilityUses[1].targetX, 2)
        assertEqual(f.engine.abilityUses[1].targetY, 2)
        assertEqual(#f.engine.calls, 1, "action token should avoid a second control resolution")
        assertEqual(f.counts.playerTurnEnds, 1)
    end)

    register("stunned player skips hotbar, movement and wait actions once each", function()
        local f = createFixture({controlResolver = function(_, _, _)
            return false, "stunned", {allowed = false, outcome = "skip", reason = "stunned", consumesTurn = true}
        end})
        f.inputSystem:handleKey("2")
        assertEqual(f.inputSystem:isInAimMode(), false)
        assertEqual(#f.engine.abilityUses, 0)
        assertEqual(f.counts.playerTurnEnds, 1)

        f.events:emit("TurnEnd", {})
        f.inputSystem:handleKey("space")
        assertEqual(f.counts.playerTurnEnds, 2)
        f.events:emit("TurnEnd", {})
        f.inputSystem:handleMove({dx = 1, dy = 0})
        assertEqual(f.counts.playerTurnEnds, 3)
        assertEqual(f.world:getComponent(f.playerId, "Position").x, 2)
        assertEqual(#f.engine.abilityUses, 0)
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

        f.events:emit("TurnEnd", {})
        blocked = true
        f.inputSystem:handleWait()
        assertEqual(#restCalls, 1, "blocked wait must not restore resources")
        assertEqual(f.counts.playerTurnEnds, 2)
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
    register("shared viewport scales and normal startup window bounds", function()
        local Viewport = require("src.ui.viewport")
        local Config = require("src.config")
        assertEqual(Viewport.worldScale(320, 240), 1)
        assertEqual(Viewport.worldScale(640, 480), 2)
        assertEqual(Viewport.worldScale(1920, 1080), 4)
        assertEqual(Viewport.worldScale(2560, 1440), 6)
        assertEqual(Viewport.uiScale(320, 240), 0.5)
        assertEqual(Viewport.uiScale(640, 480), 1)
        assertEqual(Viewport.uiScale(2560, 1440), 3, "UI scale is capped at 3")
        assertEqual(Viewport.worldScale(nil, 480), Config.SCALE, "invalid world dimensions use legacy scale")
        assertEqual(Viewport.uiScale(640, 0), 1, "invalid UI dimensions use reference scale")

        local width, height = Viewport.startupSize(2560, 1440)
        assertEqual(width, 2176, "QHD startup uses the 85% 16:9 cap")
        assertEqual(height, 1224)
        width, height = Viewport.startupSize(1024, 768)
        assertEqual(width, 869, "small desktop uses a bounded 4:3 fallback")
        assertEqual(height, 652)
        width, height = Viewport.startupSize(nil, nil)
        assertEqual(width, 640, "unknown desktop retains conf width")
        assertEqual(height, 480, "unknown desktop retains conf height")
    end)

    register("screen clicks use presented camera, zoom, dimensions and logical fallback", function()
        local f = createFixture()
        local InputSystem = require("src.systems.input")
        local Coordinates = require("src.core.coordinates")
        local Config = require("src.config")
        local Viewport = require("src.ui.viewport")
        f.mapRenderer.width = 60
        f.mapRenderer.height = 60
        f.world:setComponent(f.playerId, "Position", {x = 21, y = 19})
        f.world:addComponent(f.playerId, "PositionTween", {
            active = true,
            visualX = 20.327118150039,
            visualY = 19.4,
            targetX = 22,
            targetY = 20,
        })

        local previousLove = rawget(_G, "love")
        local viewportWidth, viewportHeight = 640, 480
        _G.love = {graphics = {
            getWidth = function() return viewportWidth end,
            getHeight = function() return viewportHeight end,
        }}
        local ok, err = pcall(function()
            local function pointForTile(tileX, tileY, cameraX, cameraY, width, height, scale)
                local x, y = Coordinates.tileToScreen(
                    tileX, tileY, cameraX, cameraY, width, height, scale
                )
                return math.floor((x + Config.TILE_SIZE / 2) * scale),
                    math.floor((y + Config.TILE_SIZE / 2) * scale)
            end

            local presentedCameraX, presentedCameraY = 20.327118150039, 19.4
            local viewports = {
                {width = 320, height = 240, scale = 1},
                {width = 640, height = 480, scale = 2},
                {width = 2560, height = 1440, scale = 6},
            }
            for _, viewport in ipairs(viewports) do
                viewportWidth, viewportHeight = viewport.width, viewport.height
                local scale = Viewport.worldScale(viewportWidth, viewportHeight)
                assertEqual(scale, viewport.scale)
                f.inputSystem:setRenderedCamera(
                    presentedCameraX, presentedCameraY, scale, viewportWidth, viewportHeight
                )
                local x, y = pointForTile(
                    22, 21, presentedCameraX, presentedCameraY,
                    viewportWidth, viewportHeight, scale
                )
                local tileX, tileY = InputSystem._screenToWorldTile(f.inputSystem, x, y)
                assertEqual(tileX, 22, "horizontal tile endpoint must round-trip at each zoom")
                assertEqual(tileY, 21, "vertical tile endpoint must round-trip at each zoom")
            end

            -- Until a new frame is drawn after resize, use the dimensions and zoom
            -- attached to the last presented camera rather than live window values.
            viewportWidth, viewportHeight = 640, 480
            local resizeCameraX, resizeCameraY, resizeScale = 20.167995983682, 19.125, 2
            f.inputSystem:setRenderedCamera(
                resizeCameraX, resizeCameraY, resizeScale, viewportWidth, viewportHeight
            )
            local x, y = pointForTile(
                22, 21, resizeCameraX, resizeCameraY, viewportWidth, viewportHeight, resizeScale
            )
            viewportWidth, viewportHeight = 2560, 1440
            local tileX, tileY = InputSystem._screenToWorldTile(f.inputSystem, x, y)
            assertEqual(tileX, 22, "resize before redraw must keep the last presented horizontal transform")
            assertEqual(tileY, 21, "resize before redraw must keep the last presented vertical transform")

            -- A completed resized frame may use both a new scale and a new tween camera.
            local resizedCameraX, resizedCameraY = 23.7, 22.7
            local resizedScale = Viewport.worldScale(viewportWidth, viewportHeight)
            f.inputSystem:setRenderedCamera(
                resizedCameraX, resizedCameraY, resizedScale, viewportWidth, viewportHeight
            )
            x, y = pointForTile(
                24, 23, resizedCameraX, resizedCameraY,
                viewportWidth, viewportHeight, resizedScale
            )
            tileX, tileY = InputSystem._screenToWorldTile(f.inputSystem, x, y)
            assertEqual(tileX, 24, "new zoom/camera must hit its presented horizontal tile")
            assertEqual(tileY, 23, "new zoom/camera must hit its presented vertical tile")

            f.inputSystem:clearRenderedCamera()
            x, y = pointForTile(22, 19, 21, 19, viewportWidth, viewportHeight, resizedScale)
            tileX, tileY = InputSystem._screenToWorldTile(f.inputSystem, x, y)
            assertEqual(tileX, 22, "pre-render/transition fallback must use the logical camera")
            assertEqual(tileY, 19)
        end)
        _G.love = previousLove
        if not ok then error(err, 0) end
    end)
end
