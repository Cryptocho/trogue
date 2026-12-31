local RothenforstInteriors = require("src.story.rothenforst_interiors")

local InteriorTransitions = {}

function InteriorTransitions.enter(game, areaId)
    if not game.story or not RothenforstInteriors.isInterior(areaId) then return false end
    local definition = RothenforstInteriors.areas[areaId]
    if game.story.area ~= definition.parent then return false end
    local playerId = game:getPlayerId()
    local position = playerId and game.world:getComponent(playerId, "Position")
    if not position then return false end
    local previous = game.interiorReturn
    game.interiorReturn = {area = definition.parent, x = position.x, y = position.y}
    local arrived, reason = game:arriveStoryArea(areaId, {spawn = definition.spawn})
    if not arrived then
        game.interiorReturn = previous
        return false, reason
    end
    return true
end

function InteriorTransitions.exit(game)
    if not game.story then return false end
    local area = game.currentMapType
    if not RothenforstInteriors.isInterior(area) then return false end
    local definition = RothenforstInteriors.areas[area]
    local returnTo = game.interiorReturn
    local targetArea = returnTo and returnTo.area or definition.parent
    local spawn = returnTo and {x = returnTo.x, y = returnTo.y}
        or {x = definition.returnPos.x, y = definition.returnPos.y}
    local arrived, reason = game:arriveStoryArea(targetArea, {spawn = spawn})
    if arrived then game.interiorReturn = nil end
    return arrived, reason
end

function InteriorTransitions.updateDoorway(game, position)
    if not RothenforstInteriors.isInterior(game.currentMapType) then return false end
    if not RothenforstInteriors.isExitTile(game.currentMapType, position.x, position.y) then
        game._blockedInteriorExit = false
        return false
    end
    if game._blockedInteriorExit then return false end
    local exited = InteriorTransitions.exit(game)
    game._blockedInteriorExit = not exited
    return exited
end

return InteriorTransitions
