-- Pure collision helpers shared by story-map transitions and focused tests.
local Terrain = require("src.core.terrain")

local Areas = {}

function Areas.mapIsSolid(area, mapData, x, y)
    return Terrain.isSolidAt(mapData, area, x, y)
end

local function objectAt(scene, x, y)
    for _, object in ipairs(scene and scene.objects or {}) do
        if object.x == x and object.y == y then return object end
    end
    return nil
end

-- Prefer the authored entrance/return cell; if it has become blocked, choose
-- the nearest deterministic passable cell without landing on an actor or prop.
function Areas.findSafePosition(area, mapData, scene, state, preferred)
    local terrain = Terrain.create(mapData, area)
    if not terrain then return nil end

    local function blocked(x, y)
        if terrain:isSolid(x, y) then return true end
        -- Transition tiles are triggers, never landings: re-entering a church
        -- or village on its exit tile would immediately bounce back out.
        if terrain:isExitTile(x, y) then return true end
        -- The forest entrance is a transition trigger, never a landing.
        if area == "forest" and terrain:isEntranceTile(x, y) then return true end
        local object = objectAt(scene, x, y)
        if object and object.solid then return true end
        if state then
            for _, components in ipairs(state.entities or {}) do
                local pos = components.Position
                if pos and pos.x == x and pos.y == y
                    and not components.InventoryItem
                    and (components.Solid or components.Actor or components.Player or components.Trap) then
                    return true
                end
            end
        elseif scene then
            for _, actor in ipairs(scene.enemies or {}) do
                if actor.x == x and actor.y == y then return true end
            end
            local boss = scene.bossSpawn
            if boss and boss.x == x and boss.y == y then return true end
        end
        return false
    end

    if preferred and not blocked(preferred.x, preferred.y) then
        return {x = preferred.x, y = preferred.y}
    end

    local best, bestDistance
    for y, row in ipairs(mapData or {}) do
        for x = 1, #row do
            if not blocked(x, y) then
                local distance = preferred
                    and math.max(math.abs(x - preferred.x), math.abs(y - preferred.y))
                    or 0
                if not best or distance < bestDistance
                    or (distance == bestDistance and (y < best.y or (y == best.y and x < best.x))) then
                    best, bestDistance = {x = x, y = y}, distance
                end
            end
        end
    end
    return best
end

function Areas.remapBuffSources(buffStorage, remapped, liveEntities)
    for _, buffs in pairs(buffStorage or {}) do
        for _, buff in pairs(buffs.activeBuffs or {}) do
            if remapped and remapped[buff.source] then
                buff.source = remapped[buff.source]
            elseif buff.source ~= nil and not (liveEntities and liveEntities[buff.source]) then
                buff.source = nil
            end
        end
    end
end

function Areas.remapFootprintOwners(world, remapped)
    local liveEntities = world:getEntities()
    for _, result in ipairs(world:query({"FootprintBlocker"})) do
        local blocker = result.components.FootprintBlocker
        local oldOwner = blocker and blocker.owner
        local newOwner = oldOwner and remapped[oldOwner]
        if newOwner then
            blocker.owner = newOwner
        elseif blocker and (oldOwner == nil or not liveEntities[oldOwner]
            or world:hasComponent(oldOwner, "ShouldDespawn")) then
            world:removeComponent(result.id, "Position")
            world:despawn(result.id, "orphan_footprint_blocker")
        end
    end
end

return Areas
