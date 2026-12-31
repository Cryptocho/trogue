-- Runtime adapter for content-owned story object actions.
local Clone = require("src.core.definition_copy")

local StoryObjectActions = {}

function StoryObjectActions.saveScene(game)
    local state = game.storyAreaStates and game.storyAreaStates[game.currentMapType]
    if not state then return end
    state.scene = Clone.clone(game.storyScene)
    state.mapData = Clone.clone(game.storyScene and game.storyScene.mapData or state.mapData)
end

function StoryObjectActions.context(game)
    return {
        scene = game.storyScene,
        isAdjacent = function(entityId, object)
            local position = entityId and game.world:getComponent(entityId, "Position")
            return position ~= nil and object ~= nil
                and math.max(math.abs(position.x - object.x), math.abs(position.y - object.y)) <= 1
        end,
        isActionLocked = function() return game.storyAction ~= nil end,
        startAction = function(action)
            if type(action) ~= "table" or game.storyAction then return false end
            action.elapsed = math.max(0, tonumber(action.elapsed) or 0)
            action.duration = math.max(0, tonumber(action.duration) or 0)
            game.storyAction = action
            return true
        end,
        playCue = function(cue, options) return game:playStoryCue(cue, options) end,
        addLog = function(text, color)
            local feedback = game.combatFeedback
            if feedback and feedback.addLog then feedback:addLog(text, color) end
        end,
    }
end

local function findObject(scene, id)
    for _, object in ipairs(scene and scene.objects or {}) do
        if object.id == id then return object end
    end
end
StoryObjectActions.find = findObject

function StoryObjectActions.handleItemUseRequest(game, data)
    if type(data) ~= "table" then return false end
    local result = data.result or {}
    data.result = result
    local story, scene = game.story, game.storyScene
    local context = StoryObjectActions.context(game)
    if story and scene then
        for _, object in ipairs(scene.objects or {}) do
            if type(object.onUseItem) == "function"
                and object.onUseItem(story, object, data, context) then
                if result.success == nil then
                    result.success = false
                    result.reason = "这个物品现在无法使用。"
                end
                StoryObjectActions.saveScene(game)
                return true
            end
        end
    end
    result.success = false
    result.reason = story and "这个物品在此处无法使用。" or "这个物品只能在故事旅途中使用。"
    context.addLog(result.reason)
    return false
end

function StoryObjectActions.attack(game, id)
    if not game.story or not game.storyScene or not game.turnSystem then return false end
    local story, area = game.story, game.currentMapType
    local object = findObject(game.storyScene, id)
    if not object or type(object.onAttack) ~= "function" or object.hidden == true then return false end
    local playerId = game:getPlayerId()
    local position = playerId and game.world:getComponent(playerId, "Position")
    if not position or math.max(math.abs(position.x - object.x), math.abs(position.y - object.y)) > 1
        or not game.turnSystem:isInputAllowed() or game.storyAction then
        return false
    end
    if game.ruleEngine and game.ruleEngine.checkActionControl then
        local allowed, reason, control = game.ruleEngine:checkActionControl(
            playerId, "melee", {isPlayerTurn = true})
        if not allowed then
            if control and control.consumesTurn then
                game.turnSystem:consumePlayerAction({entity = playerId, action = "skip", reason = reason})
            end
            return false
        end
    end
    game.pendingStoryInteraction = nil
    if not game.turnSystem:consumePlayerAction(
        {entity = playerId, action = "attack", target = id}) then
        return false
    end
    if game.currentMapType ~= area or game.story ~= story then return true end
    object = findObject(game.storyScene, id)
    local currentPosition = game.world:getComponent(playerId, "Position")
    if not object or object.hidden == true or type(object.onAttack) ~= "function"
        or not currentPosition
        or math.max(math.abs(currentPosition.x - object.x), math.abs(currentPosition.y - object.y)) > 1 then
        return true
    end
    local handled = object.onAttack(game.story, object, StoryObjectActions.context(game))
    if handled then
        StoryObjectActions.saveScene(game)
        if game.updateStoryFocus then game:updateStoryFocus() end
    end
    return handled == true
end

function StoryObjectActions.complete(game, action, object)
    if not object or type(object.onActionComplete) ~= "function" then return false end
    local context = StoryObjectActions.context(game)
    return object.onActionComplete(game.story, object, context) == true
end

function StoryObjectActions.resume(game)
    if game.storyAction or not game.storyScene then return false end
    for _, object in ipairs(game.storyScene.objects or {}) do
        if object.opening == true and type(object.openingAction) == "table" then
            game.storyAction = Clone.clone(object.openingAction)
            return true
        end
    end
    return false
end

return StoryObjectActions
