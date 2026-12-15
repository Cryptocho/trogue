-- Run-level death, victory, and restart state. This module does not create or
-- perform I/O for game systems; a caller injects the fresh-run initializer.

local RunLifecycle = {}

local BOSS_PROTOTYPE_ID = "mad_blue_wolf"
local TERMINAL_STATES = {gameover = true, victory = true}

local function isFiniteNumber(value)
    return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

local function normalizedId(value)
    if type(value) ~= "string" then return nil end
    return value:lower():gsub("^%s+", ""):gsub("%s+$", "")
end

local function getComponent(world, entityId, name)
    if not world or entityId == nil then return nil end
    if type(world.getComponent) == "function" then
        return world:getComponent(entityId, name)
    end
    local storage = world.components and world.components[name]
    return storage and storage[entityId] or nil
end

local function copySummary(summary)
    if not summary then return nil end
    return {
        gameState = summary.gameState,
        turnsSurvived = summary.turnsSurvived,
        levelReached = summary.levelReached,
        enemiesSlain = summary.enemiesSlain,
        bossDefeated = summary.bossDefeated,
    }
end

local function isBoss(actor)
    if type(actor) ~= "table" then return false end
    if actor.isBoss == true then return true end
    return normalizedId(actor.prototypeId) == BOSS_PROTOTYPE_ID
        or normalizedId(actor.id) == BOSS_PROTOTYPE_ID
end

local function createRunLifecycle(game, world, eventBus, options)
    assert(type(game) == "table", "game table is required")
    options = options or {}

    local lifecycle = {
        game = game,
        world = world or game.world,
        events = nil,
        terminalSnapshot = nil,
    }
    local playerId = options.playerId or game.playerId
    local initializer = options.initializeFreshRun
    local unsubscribe = nil
    local handledDeaths = {}
    local continued = false
    local lastTurnCount = 0
    local lastLevel = 1

    local function getWorld()
        return lifecycle.world or game.world
    end

    local function resolvePlayerId()
        if playerId ~= nil then return playerId end
        if game.playerId ~= nil then
            playerId = game.playerId
            return playerId
        end
        if type(game.getPlayerId) == "function" then
            local ok, result = pcall(game.getPlayerId, game)
            if ok and result ~= nil then
                playerId = result
                return playerId
            end
        end
        local currentWorld = getWorld()
        if currentWorld and type(currentWorld.query) == "function" then
            local ok, results = pcall(currentWorld.query, currentWorld, {"Player"})
            if ok and results and results[1] and results[1].id ~= nil then
                playerId = results[1].id
            end
        end
        return playerId
    end

    local function readTurnCount()
        local turnSystem = game.turnSystem
        if turnSystem and type(turnSystem.getTurnCount) == "function" then
            local ok, value = pcall(turnSystem.getTurnCount, turnSystem)
            if ok and isFiniteNumber(value) then
                lastTurnCount = math.max(0, math.floor(value))
            end
        end
        return lastTurnCount
    end

    local function readLevel()
        local id = resolvePlayerId()
        local player = getComponent(getWorld(), id, "Player")
        if player and isFiniteNumber(player.level) then
            lastLevel = math.max(1, math.floor(player.level))
        end
        return lastLevel
    end

    local function makeSummary()
        return {
            gameState = game.gameState,
            turnsSurvived = readTurnCount(),
            levelReached = readLevel(),
            enemiesSlain = math.max(0, math.floor(tonumber(game.enemiesKilled) or 0)),
            bossDefeated = game.bossDefeated == true,
        }
    end

    local function refreshTerminalCounters()
        if not lifecycle.terminalSnapshot then return end
        lifecycle.terminalSnapshot.enemiesSlain = math.max(0, math.floor(tonumber(game.enemiesKilled) or 0))
        lifecycle.terminalSnapshot.bossDefeated = game.bossDefeated == true
        lifecycle.terminalSnapshot.gameState = game.gameState
    end

    local function enterTerminalState(state)
        game.gameState = state
        lifecycle.terminalSnapshot = makeSummary()
    end

    local function onEntityDied(data)
        if type(data) ~= "table" or data.entity == nil or handledDeaths[data.entity] then return end
        local entityId = data.entity
        handledDeaths[entityId] = true

        local currentWorld = getWorld()
        local isPlayer = entityId == resolvePlayerId() or getComponent(currentWorld, entityId, "Player") ~= nil
        local actor = data.actor or getComponent(currentWorld, entityId, "Actor")

        if actor and not isPlayer then
            game.enemiesKilled = math.max(0, math.floor(tonumber(game.enemiesKilled) or 0)) + 1
        end
        if isBoss(actor) then game.bossDefeated = true end

        if isPlayer then
            if game.gameState ~= "gameover" then
                -- Player death wins ties, including a boss death emitted earlier
                -- in the same rule/event cascade.
                enterTerminalState("gameover")
            else
                refreshTerminalCounters()
            end
        elseif isBoss(actor) then
            if game.story then
                -- M5's wolf is an optional encounter, not a terminal victory.
                -- The story banner is transient and the player keeps exploring.
                game.storyVictoryUntil = (game.storyClock or 0) + 2.5
            elseif game.gameState == "playing" then
                enterTerminalState("victory")
            else
                refreshTerminalCounters()
            end
        elseif TERMINAL_STATES[game.gameState] then
            refreshTerminalCounters()
        end
    end

    local function bindEvents(events)
        if unsubscribe then
            pcall(unsubscribe)
            unsubscribe = nil
        end
        lifecycle.events = events
        if events and type(events.on) == "function" then
            -- Progression is registered at the default priority. Snapshot after
            -- its EntityDied listener so a same-event level-up is included.
            unsubscribe = events:on("EntityDied", onEntityDied, 10000)
        end
    end

    game.gameState = game.gameState or "playing"
    game.enemiesKilled = math.max(0, math.floor(tonumber(game.enemiesKilled) or 0))
    game.bossDefeated = game.bossDefeated == true
    resolvePlayerId()
    bindEvents(eventBus or game.events)

    function lifecycle:isGameplayActionAllowed()
        if game.gameState == "playing" then return true end
        return false, "run is " .. tostring(game.gameState or "terminal")
    end

    -- Short alias for call sites that already distinguish gameplay actions from
    -- lifecycle controls (R / Enter).
    function lifecycle:canPerformAction(action)
        return self:isGameplayActionAllowed(action)
    end

    function lifecycle:getSummary()
        if TERMINAL_STATES[game.gameState] and lifecycle.terminalSnapshot then
            return copySummary(lifecycle.terminalSnapshot)
        end
        return makeSummary()
    end

    function lifecycle:getTerminalSnapshot()
        return copySummary(lifecycle.terminalSnapshot)
    end

    function lifecycle:continueExploring()
        if game.gameState ~= "victory" or continued then return false, "continuation is not available" end
        continued = true
        game.gameState = "playing"
        -- Intentionally keep bossDefeated and the victory snapshot. Continuing
        -- only resumes exploration; it does not start a new run or respawn the boss.
        return true
    end

    function lifecycle:restartRun()
        if not TERMINAL_STATES[game.gameState] then return false, "restart is only available after a run ends" end
        if type(initializer) ~= "function" then return false, "fresh-run initializer is not configured" end

        local ok, result, detail = pcall(initializer, game)
        if not ok then return false, tostring(result) end
        if result == false then return false, detail or "fresh-run initialization failed" end

        local runtime = type(result) == "table" and result or {}
        if runtime.world then game.world = runtime.world end
        if runtime.events then game.events = runtime.events end
        if runtime.turnSystem then game.turnSystem = runtime.turnSystem end
        if runtime.playerId ~= nil then game.playerId = runtime.playerId end
        lifecycle.world = game.world
        playerId = runtime.playerId or game.playerId
        handledDeaths = {}
        lifecycle.terminalSnapshot = nil
        continued = false
        lastTurnCount = 0
        lastLevel = 1
        game.enemiesKilled = 0
        game.bossDefeated = false
        game.gameState = "playing"
        bindEvents(runtime.events or game.events or lifecycle.events)
        resolvePlayerId()
        return true
    end

    function lifecycle:handleKey(key)
        key = normalizedId(key)
        if key == "r" and TERMINAL_STATES[game.gameState] then
            return self:restartRun()
        end
        if key == "enter" and game.gameState == "victory" then
            return self:continueExploring()
        end
        return false, "key is not available in the current run state"
    end

    return lifecycle
end

return {
    createRunLifecycle = createRunLifecycle,
    create = createRunLifecycle,
}
