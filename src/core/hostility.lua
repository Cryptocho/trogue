-- Hostility classification shared by perception, rest and reaction systems.
-- Story neutral units carry Actor for targeting but stay non-hostile until
-- their one-turn provoked transition begins.

local Hostility = {}

function Hostility.isHostileActor(world, entityId)
    if not world or entityId == nil then return false end
    local actor = world.getComponent and world:getComponent(entityId, "Actor")
    if not actor then return false end
    if not world:hasComponent(entityId, "Neutral") then return true end
    local aiState = world:getComponent(entityId, "AIState")
    return aiState ~= nil and aiState.state ~= "idle"
end

return Hostility
