local Overworld = require("src.story.overworld")
local StoryPrologue = require("src.story.prologue")
local RoadServices = require("src.story.road_services")
local StoryNeutralUnits = require("src.story.neutral_units")

local OverworldWalking = {}

local function hasNearbyCombatThreat(game, position)
    if not position or not game.world then return false end
    for _, result in ipairs(game.world:query({"Actor", "Position", "AIState"})) do
        local state, target = result.components.AIState, result.components.Position
        if state and state.state ~= "idle" and target
            and math.max(math.abs(target.x - position.x), math.abs(target.y - position.y)) <= 8 then
            local stats = result.components.Stats
            if not stats or not stats.current or (stats.current.hp or 0) > 0 then return true end
        end
    end
    return false
end

function OverworldWalking.update(game)
    if not game.story or game.currentMapType ~= "overworld" then return false end
    StoryNeutralUnits.sync(game)
    local playerId = game:getPlayerId()
    local position = playerId and game.world:getComponent(playerId, "Position")
    if not position then return false end
    local area = Overworld.areaAt(position.x, position.y)
    if area and area ~= game.story.area and game.story.walkInto then
        local oldLayout = StoryPrologue.layoutSignature(game.story)
        if game.story:walkInto(area) then
            if oldLayout ~= StoryPrologue.layoutSignature(game.story) then
                game:refreshStoryScene()
            else
                game._storySceneSignature = StoryPrologue.sceneSignature(game.story) .. "|map=overworld"
            end
            game:updateStoryFocus()
        end
    end
    local francis = RoadServices.francisGreetingTarget(
        game.story, game.storyScene, position, hasNearbyCombatThreat(game, position))
    if not francis then return area ~= nil end
    if game.inputSystem then
        game.inputSystem:cancelAim()
        game.inputSystem:stopAutoMove("francis_encounter")
    end
    game.pendingStoryInteraction = nil
    local tween = game.world:getComponent(playerId, "PositionTween")
    if tween and tween.active then return true end
    game:interactStoryObject(francis.id)
    return true
end

return OverworldWalking
