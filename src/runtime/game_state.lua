-- Stable public game facade over replaceable run data and persistent UI state.
-- Plain run-state data plus the small set of fields that outlive a run.
local GameState = {}

local PERSISTENT_FIELDS = {
    gameHUD = true,
    characterModal = true,
    devOverlay = true,
    runLifecycle = true,
    storyAudio = true,
    smokeMode = true,
    runtimeSmoke = true,
    runtimeSmokeFailed = true,
}

function GameState.newRun()
    return {
        inventoryVisible = false,
        gameState = "playing",
        runId = 0,
        enemiesKilled = 0,
        levelReached = 1,
        turnCount = 1,
        bossDefeated = false,
        bossSighted = {},
        currentMapType = "forest",
        churchEntrancePos = {x = 25, y = 25},
        initialItemSpawnCount = 0,
        _blockedChurchEntry = false,
        _blockedVillageEntry = false,
        _blockedInteriorExit = false,
        _down_p = false,
        _down_tab = false,
        _down_i = false,
        _storyAbilityStarts = {},
        storyAreaStates = {},
        storyClock = 0,
        storyRunStarted = false,
    }
end

function GameState.create()
    return GameState.newRun()
end

function GameState.snapshotRunState(game)
    local snapshot = {}
    for key, value in pairs(game) do
        if not PERSISTENT_FIELDS[key] and type(value) ~= "function" then
            snapshot[key] = value
        end
    end
    return snapshot
end

function GameState.restoreRunState(game, snapshot)
    for key, value in pairs(game) do
        if not PERSISTENT_FIELDS[key] and type(value) ~= "function" then
            game[key] = nil
        end
    end
    for key, value in pairs(snapshot) do game[key] = value end
end

function GameState.replaceRun(game, run)
    assert(type(run) == "table", "run state must be a table")
    GameState.restoreRunState(game, run)
end

return GameState
