-- Story clock, opening choreography, actor actions and audio timing.
local StoryRuntime = {}
local IntroCutscene = require("src.story.intro_cutscene")

function StoryRuntime.update(game, dt)
    game.storyClock = (game.storyClock or 0) + dt
    if game.storyIntro and game.storyIntro.phase == "dispatch" then
        IntroCutscene.update(game, dt)
    elseif game.storyIntro and game.storyIntro.phase == "ready" then
        game.storyIntro.dialogueT = (game.storyIntro.dialogueT or 0) + dt
    end
    if game.storyAction then
        local action = game.storyAction
        action.elapsed = math.min(action.duration, action.elapsed + dt)
        if action.elapsed >= action.duration then
            if action.action == "oak_door_open" and game.finishOakDoorOpen then
                game:finishOakDoorOpen(action)
            elseif action.action == "pounce" and action.entity then
                local position = game.world and game.world:getComponent(action.entity, "Position")
                if position then game:_resetPositionTween(action.entity, position) end
            end
            game.storyAction = nil
        end
    end
    if game.storyAudio and game.storyAudio.update then game.storyAudio:update(game, dt) end
end

function StoryRuntime.syncNeutralUnits(game)
    if game.story then require("src.story.neutral_units").sync(game) end
end

return StoryRuntime
