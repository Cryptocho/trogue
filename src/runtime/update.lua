-- Orders run systems and delegates stateful work to its owners.
local RuntimeUpdate = {}
local RuntimeInput = require("src.runtime.input")
local StoryRuntime = require("src.runtime.story_runtime")
local AreaTransitions = require("src.runtime.area_transitions")
local StoryInteraction = require("src.runtime.story_interaction")

function RuntimeUpdate.update(game, love, dt)
    if game.devOverlay and game.devOverlay:isOpen() then return end
    dt = math.max(0, tonumber(dt) or 0)
    StoryRuntime.update(game, dt)
    RuntimeInput.updateHeld(game, love)

    if game.world then
        if RuntimeInput.isGameplayAllowed(game)
            and not RuntimeInput.storyOverlayBlocksWorld(game) then
            game.world:update(dt)
        end
        game.world:processDespawns()
        StoryRuntime.syncNeutralUnits(game)
        AreaTransitions.update(game)
        if RuntimeInput.isGameplayAllowed(game) then game:updateVisibleBoss()
        else game.visibleBoss = nil end
        game:updateStoryFocus()
        StoryInteraction.updatePending(game)
    end

    if not RuntimeInput.isGameplayAllowed(game) then
        game:setInventoryVisible(false)
        if game.characterModal and game.characterModal:isOpen() then
            game.characterModal:reset()
        end
    end
    if game.combatFeedback then game.combatFeedback:update(dt) end
    if game.smokeMode and game.runtimeSmoke then
        require("src.runtime_smoke").afterUpdate(game)
    end

    if game.runLifecycle and game.gameState ~= "playing" then
        local summary = game.runLifecycle:getTerminalSnapshot()
        if summary then
            game.runSummary = summary
            game.levelReached = summary.levelReached
            game.turnCount = summary.turnsSurvived
            game.enemiesKilled = summary.enemiesSlain
            game.bossDefeated = summary.bossDefeated
        end
    end
end

return RuntimeUpdate
