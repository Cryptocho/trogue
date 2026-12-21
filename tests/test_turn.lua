local ECS = require("src.core.ecs")
local Events = require("src.core.events")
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

local function fixture()
    local world = ECS.createWorld()
    local events = Events.createEventBus()
    world.eventBus = events
    local player = world:spawn({Player = {}, Position = {x = 2, y = 2}})
    local turn = {}
    for key, value in pairs(TurnSystem) do turn[key] = value end
    world:addSystem(turn)
    return world, events, turn, player
end

return function(register)
    register("TurnSystem owns movement and enemy phase boundaries exactly once", function()
        local world, events, turn, player = fixture()
        local starts, playerEnds, turnEnds = 0, 0, 0
        events:on("PlayerTurnStart", function() starts = starts + 1 end)
        events:on("PlayerTurnEnd", function() playerEnds = playerEnds + 1 end)
        events:on("TurnEnd", function()
            turnEnds = turnEnds + 1
            assertEqual(turn:getPhase(), "processing", "turn-end listeners run in settlement")
            assertFalse(turn:endEnemyTurn(), "settlement cannot be entered recursively")
        end)

        events:emit("MoveAttempt", {entity = player, isPlayer = true})
        assertEqual(starts, 1)
        assertEqual(turn:getPhase(), "player")
        assertFalse(turn:isInputAllowed())

        events:emit("MoveSucceeded", {entity = player, isPlayer = true})
        events:emit("MoveSucceeded", {entity = player, isPlayer = true})
        assertEqual(playerEnds, 1, "duplicate completion cannot end the player phase twice")
        assertEqual(turn:getPhase(), "enemy")
        assertFalse(turn:isInputAllowed())
        assertFalse(turn:startTurn(), "player input cannot restart during the enemy phase")
        assertTrue(turn:endEnemyTurn())
        assertFalse(turn:endEnemyTurn(), "duplicate enemy completion is ignored")
        assertEqual(turnEnds, 1)
        assertEqual(turn:getTurnCount(), 2)
        assertEqual(turn:getPhase(), "player")
        assertTrue(turn:isInputAllowed())
    end)

    register("invalid and reaction ability outcomes do not consume turns; accepted outcomes do", function()
        local _, events, turn, player = fixture()
        local starts, playerEnds = 0, 0
        events:on("PlayerTurnStart", function() starts = starts + 1 end)
        events:on("PlayerTurnEnd", function() playerEnds = playerEnds + 1 end)

        events:emit("AbilityUseFailed", {entity = player, consumesTurn = false})
        events:emit("AbilityUsed", {entity = player, isReaction = true})
        assertEqual(starts, 0)
        assertEqual(playerEnds, 0)
        assertEqual(turn:getPhase(), "player")

        events:emit("ActionControlResolved", {
            entity = player, abilityId = "test", isPlayerTurn = true, allowed = true,
        })
        events:emit("AbilityUseFailed", {entity = player, abilityId = "test", consumesTurn = false})
        assertEqual(starts, 1, "control resolution begins a legal ability attempt")
        assertEqual(playerEnds, 0, "a later invalid/fizzled result does not consume")
        assertTrue(turn:isInputAllowed())

        events:emit("ActionControlResolved", {
            entity = player, abilityId = "test", isPlayerTurn = true, allowed = true,
        })
        events:emit("AbilityUsed", {entity = player, abilityId = "test"})
        events:emit("AbilityUsed", {entity = player, abilityId = "test"})
        assertEqual(playerEnds, 1, "success plus duplicate notifications ends once")
        assertEqual(turn:getPhase(), "enemy")
        assertTrue(turn:endEnemyTurn())

        events:emit("ActionControlResolved", {
            entity = player, abilityId = "test", isPlayerTurn = true, allowed = false,
        })
        events:emit("AbilityUseFailed", {
            entity = player, abilityId = "test", consumesTurn = true, reason = "stunned",
        })
        assertEqual(playerEnds, 2, "a committed control-blocked action consumes one turn")
        assertEqual(turn:getPhase(), "enemy")
    end)

    register("non-movement actions use the TurnSystem consuming boundary", function()
        local _, events, turn, player = fixture()
        local starts, playerEnds, payload = 0, 0, nil
        events:on("PlayerTurnStart", function() starts = starts + 1 end)
        events:on("PlayerTurnEnd", function(data) playerEnds = playerEnds + 1; payload = data end)

        assertTrue(turn:consumePlayerAction({entity = player, action = "item_use", itemId = "potion"}))
        assertEqual(starts, 1)
        assertEqual(playerEnds, 1)
        assertEqual(payload.action, "item_use")
        assertEqual(turn:getPhase(), "enemy")
        assertFalse(turn:consumePlayerAction({entity = player, action = "wait"}),
            "a second action cannot consume the same enemy-phase turn")
        assertEqual(starts, 1)
        assertEqual(playerEnds, 1)
    end)
end
