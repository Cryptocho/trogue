local Events = require("src.core.events")
local RunLifecycle = require("src.core.run_lifecycle")

local function equal(actual, expected, message)
    if actual ~= expected then
        error((message or "values differ") .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual), 2)
    end
end

local function makeWorld()
    return {
        components = {
            Player = {[1] = {level = 3}},
            Actor = {
                [2] = {prototypeId = "rat"},
                [3] = {prototypeId = " MAD_BLUE_WOLF "},
            },
        },
    }
end

local function makeLifecycle(options)
    options = options or {}
    local game = {
        world = options.world or makeWorld(),
        events = options.events or Events.createEventBus(),
        playerId = 1,
        gameState = "playing",
        enemiesKilled = 0,
        bossDefeated = false,
        turnSystem = {
            turns = 12,
            getTurnCount = function(self) return self.turns end,
        },
    }
    local lifecycle = RunLifecycle.createRunLifecycle(
        game, game.world, game.events,
        {playerId = game.playerId, initializeFreshRun = options.initializeFreshRun}
    )
    return game, lifecycle
end

return function(register)
    register("player death is idempotent and summary survives missing player components", function()
        local game, lifecycle = makeLifecycle()
        game.events:emit("EntityDied", {entity = 1, killer = 2})
        equal(game.gameState, "gameover")
        equal(lifecycle:isGameplayActionAllowed(), false)
        local summary = lifecycle:getSummary()
        equal(summary.gameState, "gameover")
        equal(summary.turnsSurvived, 12)
        equal(summary.levelReached, 3)

        game.world.components.Player[1] = nil
        game.turnSystem.turns = 99
        game.events:emit("EntityDied", {entity = 1, killer = 2})
        local terminal = lifecycle:getTerminalSnapshot()
        equal(terminal.turnsSurvived, 12, "repeated death must not replace frozen turn count")
        equal(terminal.levelReached, 3, "snapshot must not dereference a removed player")
        equal(terminal.enemiesSlain, 0)
    end)

    register("boss death counts once and freezes a victory summary", function()
        local game, lifecycle = makeLifecycle()
        -- A default-priority progression listener can update the player before
        -- the lifecycle's late-priority summary snapshot is taken.
        game.events:on("EntityDied", function(data)
            if data.entity == 3 then game.world.components.Player[1].level = 4 end
        end, 0)

        game.events:emit("EntityDied", {entity = 3, killer = 1})
        game.events:emit("EntityDied", {entity = 3, killer = 1})
        equal(game.gameState, "victory")
        equal(game.bossDefeated, true)
        equal(game.enemiesKilled, 1)
        local summary = lifecycle:getSummary()
        equal(summary.levelReached, 4)
        equal(summary.enemiesSlain, 1)
        equal(summary.bossDefeated, true)
        equal(lifecycle:isGameplayActionAllowed(), false)
        summary.enemiesSlain = 999
        equal(lifecycle:getSummary().enemiesSlain, 1, "summary callers must receive a copy")
    end)

    register("victory continuation is one-shot and does not restart the run", function()
        local initializeCalls = 0
        local game, lifecycle = makeLifecycle({initializeFreshRun = function()
            initializeCalls = initializeCalls + 1
        end})
        game.events:emit("EntityDied", {entity = 3, killer = 1})
        equal(lifecycle:handleKey("enter"), true)
        equal(game.gameState, "playing")
        equal(game.bossDefeated, true)
        equal(lifecycle:isGameplayActionAllowed(), true)
        equal(lifecycle:handleKey("enter"), false)
        equal(initializeCalls, 0, "continuation must not invoke fresh-run initializer")
        equal(lifecycle:getTerminalSnapshot().gameState, "victory")
    end)

    register("restart is restricted to terminal states and binds a fresh run", function()
        local newEvents = Events.createEventBus()
        local newWorld = {components = {Player = {[10] = {level = 1}}, Actor = {}}}
        local initializeCalls = 0
        local game, lifecycle = makeLifecycle({initializeFreshRun = function(currentGame)
            initializeCalls = initializeCalls + 1
            currentGame.world = newWorld
            currentGame.events = newEvents
            currentGame.playerId = 10
            currentGame.turnSystem = {getTurnCount = function() return 0 end}
            return {world = newWorld, events = newEvents, playerId = 10}
        end})

        equal(lifecycle:handleKey("r"), false, "R must not restart a live run")
        equal(initializeCalls, 0)
        game.events:emit("EntityDied", {entity = 2, killer = 1})
        equal(lifecycle:handleKey("r"), false, "R is still restricted before a terminal state")
        -- Rat death alone does not end a run.
        equal(game.gameState, "playing")
        game.events:emit("EntityDied", {entity = 1, killer = 2})
        equal(lifecycle:handleKey("r"), true)
        equal(initializeCalls, 1)
        equal(game.gameState, "playing")
        equal(game.enemiesKilled, 0)
        equal(game.bossDefeated, false)
        equal(lifecycle:getTerminalSnapshot(), nil)
        newEvents:emit("EntityDied", {entity = 10, killer = 2})
        equal(game.gameState, "gameover", "lifecycle must listen on the fresh event bus")
    end)

    register("player death has priority over boss victory in either event order", function()
        local firstGame, firstLifecycle = makeLifecycle()
        firstGame.events:emit("EntityDied", {entity = 3, killer = 1})
        firstGame.events:emit("EntityDied", {entity = 1, killer = 3})
        equal(firstGame.gameState, "gameover")
        equal(firstLifecycle:getSummary().bossDefeated, true)
        equal(firstLifecycle:getSummary().enemiesSlain, 1)

        local secondGame, secondLifecycle = makeLifecycle()
        secondGame.events:emit("EntityDied", {entity = 1, killer = 3})
        secondGame.events:emit("EntityDied", {entity = 3, killer = 1})
        equal(secondGame.gameState, "gameover")
        equal(secondLifecycle:getSummary().bossDefeated, true)
        equal(secondLifecycle:getSummary().enemiesSlain, 1)
    end)
end
