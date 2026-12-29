-- Forced movement and its landing previews share the same occupancy rule.
-- A loose pickup can share a tile with an actor; all other occupants block.
-- Large actors own their extra tiles through lightweight solid blockers.
-- Target lookups resolve those blockers back to the actor that owns them.
local function ownerOf(world, entityId)
    if entityId == nil or not world or not world.getComponent then return entityId end
    local blocker = world:getComponent(entityId, "FootprintBlocker")
    if blocker and blocker.owner ~= nil then
        if not world.hasComponent or not world:hasComponent(blocker.owner, "ShouldDespawn") then
            return blocker.owner
        end
    end
    return entityId
end

-- Forced movement and its landing previews share the same occupancy rule.
-- A loose pickup can share a tile with an actor; all other occupants block.
local function tileHasBlocker(world, moverId, x, y)
    for _, id in ipairs(world:getSpatialHash():getAt(x, y) or {}) do
        if id ~= moverId and (not world:hasComponent(id, "InventoryItem")
            or world:hasComponent(id, "Solid")
            or world:hasComponent(id, "Actor")
            or world:hasComponent(id, "Player")) then
            return true
        end
    end
    return false
end

return {tileHasBlocker = tileHasBlocker, ownerOf = ownerOf}
