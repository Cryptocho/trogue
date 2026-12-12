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

return {tileHasBlocker = tileHasBlocker}
