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
local function blockingEntityAt(world, moverId, x, y)
    local mover = ownerOf(world, moverId)
    for _, id in ipairs(world:getSpatialHash():getAt(x, y) or {}) do
        local owner = ownerOf(world, id)
        if owner ~= mover and not world:hasComponent(id, "ShouldDespawn")
            and not world:hasComponent(owner, "ShouldDespawn")
            and (not world:hasComponent(id, "InventoryItem")
            or world:hasComponent(id, "Solid")
            or world:hasComponent(id, "Actor")
            or world:hasComponent(id, "Player")) then
            return owner
        end
    end
    return nil
end

local function solidEntityAt(world, moverId, x, y)
    local mover = ownerOf(world, moverId)
    for _, id in ipairs(world:getSpatialHash():getAt(x, y) or {}) do
        local owner = ownerOf(world, id)
        if owner ~= mover and not world:hasComponent(id, "ShouldDespawn")
            and not world:hasComponent(owner, "ShouldDespawn")
            and world:hasComponent(id, "Solid") then
            return owner
        end
    end
    return nil
end

local function tileHasBlocker(world, moverId, x, y)
    if blockingEntityAt(world, moverId, x, y) then return true end
    return false
end

local function footprintSpec(actor)
    local footprint = actor and actor.footprint
    if type(footprint) ~= "table" then return nil end
    local width, height = footprint.width or 1, footprint.height or 1
    local anchorX, anchorY = footprint.anchorX or 0, footprint.anchorY or 0
    if type(width) ~= "number" or type(height) ~= "number"
        or type(anchorX) ~= "number" or type(anchorY) ~= "number"
        or width < 1 or height < 1 or width % 1 ~= 0 or height % 1 ~= 0
        or anchorX % 1 ~= 0 or anchorY % 1 ~= 0 or anchorX < 0 or anchorY < 0
        or anchorX >= width or anchorY >= height then
        return nil
    end
    return width, height, anchorX, anchorY
end

local function occupiedCells(world, entityId)
    local position = world:getComponent(entityId, "Position")
    if not position or type(position.x) ~= "number" or type(position.y) ~= "number" then
        return {}
    end
    local width, height, anchorX, anchorY = footprintSpec(world:getComponent(entityId, "Actor"))
    if not width then return {{x = position.x, y = position.y}} end
    local cells = {}
    for y = 0, height - 1 do
        for x = 0, width - 1 do
            cells[#cells + 1] = {
                x = position.x + x - anchorX,
                y = position.y + y - anchorY,
            }
        end
    end
    return cells
end

local function distanceToEntity(world, entityId, x, y, metric)
    local closest = math.huge
    for _, cell in ipairs(occupiedCells(world, entityId)) do
        local dx, dy = math.abs(x - cell.x), math.abs(y - cell.y)
        local distance = metric == "manhattan" and dx + dy or math.max(dx, dy)
        if distance < closest then closest = distance end
    end
    return closest
end

local function addFootprint(world, entityId)
    local actor = world:getComponent(entityId, "Actor")
    local position = world:getComponent(entityId, "Position")
    local width, height, anchorX, anchorY = footprintSpec(actor)
    if not width or not position then return {} end

    local existing = {}
    for _, result in ipairs(world:query({"FootprintBlocker"})) do
        local blocker = result.components.FootprintBlocker
        if blocker and blocker.owner == entityId
            and not world:hasComponent(result.id, "ShouldDespawn") then
            existing[result.id] = true
        end
    end
    local spawned = {}
    for y = 0, height - 1 do
        for x = 0, width - 1 do
            if x ~= anchorX or y ~= anchorY then
                local bx, by = position.x + x - anchorX, position.y + y - anchorY
                local present = false
                for blockerId in pairs(existing) do
                    local blockerPosition = world:getComponent(blockerId, "Position")
                    if blockerPosition and blockerPosition.x == bx and blockerPosition.y == by then
                        present = true
                        break
                    end
                end
                if not present then
                    spawned[#spawned + 1] = world:spawn({
                        Position = {x = bx, y = by},
                        FootprintBlocker = {owner = entityId},
                        Solid = {},
                    })
                end
            end
        end
    end
    return spawned
end

local function removeFootprint(world, entityId)
    local removed = 0
    for _, result in ipairs(world:query({"FootprintBlocker"})) do
        local blocker = result.components.FootprintBlocker
        if blocker and blocker.owner == entityId then
            world:removeComponent(result.id, "Position")
            world:despawn(result.id, "footprint_owner_removed")
            removed = removed + 1
        end
    end
    return removed
end

return {
    tileHasBlocker = tileHasBlocker,
    blockingEntityAt = blockingEntityAt,
    solidEntityAt = solidEntityAt,
    ownerOf = ownerOf,
    occupiedCells = occupiedCells,
    distanceToEntity = distanceToEntity,
    addFootprint = addFootprint,
    removeFootprint = removeFootprint,
}
