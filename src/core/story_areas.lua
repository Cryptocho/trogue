-- Pure collision helpers shared by story-map transitions and focused tests.
local Terrain = require("src.core.terrain")

local Areas = {}

local function copyTable(value, seen)
    if type(value) ~= "table" then return value end
    seen = seen or {}
    if seen[value] then return seen[value] end
    local result = {}
    seen[value] = result
    for key, child in pairs(value) do
        result[copyTable(key, seen)] = copyTable(child, seen)
    end
    return result
end

local function copyMapData(mapData)
    if not mapData then return nil end
    local result = {}
    for y, row in ipairs(mapData) do result[y] = row end
    return result
end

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

function Areas.attach(game, copyTableFn, copyMapDataFn)
    local cloneTable = copyTableFn or copyTable
    local cloneMapData = copyMapDataFn or copyMapData

    function game:_removeAreaEntities(player, state)
        local storage = self.world:getEntities()
        for _, result in ipairs(self.world:query({"Position"})) do
            if result.id ~= player then
                local components = storage[result.id]
                if components and not components.ShouldDespawn then
                    if state and not (self.story and components.StoryObject) then
                        local snapshot = cloneTable(components)
                        snapshot.PositionTween = nil
                        state.entities[#state.entities + 1] = snapshot
                        state.entityIds[#state.entities] = result.id
                    end
                    self.world:despawn(result.id, "story_area_leave")
                end
            end
        end
        self.world:processDespawns()
    end

    function game:_captureArea(entryPosition)
        local terrain = self:_getAreaTerrain()
        local player = self:getPlayerId()
        if not terrain or not player then return nil end
        local renderer = self:getSystem("MapRenderer")
        local fog = self:getSystem("FogOfWar")
        local position = entryPosition or self.world:getComponent(player, "Position")
        local entryPos
        local onExit = position and terrain.isExitTile
            and terrain:isExitTile(position.x, position.y)
        if position and not onExit then
            entryPos = cloneTable(position)
        end
        local state = {
            mapData = cloneMapData(terrain.mapData),
            treeVariantMap = cloneTable(renderer and renderer.treeVariantMap),
            grassVariantMap = cloneTable(renderer and renderer.grassVariantMap),
            bushVariantMap = cloneTable(renderer and renderer.bushVariantMap),
            explored = fog and cloneTable(fog.explored),
            fogViewRange = fog and fog.viewRange,
            entities = {},
            entityIds = {},
            entryPos = entryPos,
            scene = cloneTable(self.storyScene),
            bossSpawn = cloneTable(self.bossSpawn),
        }
        self:_removeAreaEntities(player, state)
        self.storyAreaStates[self.currentMapType] = state
        return state
    end

    function game:_restoreAreaEntities(state)
        local remapped = {}
        for index, components in ipairs(state.entities or {}) do
            local spawned = self.world:spawn(cloneTable(components))
            remapped[state.entityIds[index]] = spawned
        end
        self:_remapAreaBuffSources(remapped)
        self.bossSpawn = cloneTable(state.bossSpawn)
        if self.bossSpawn then
            local bossId = remapped[self.bossSpawn.entity or self.bossSpawn.entityId]
            self.bossSpawn.entity, self.bossSpawn.entityId = bossId, bossId
        end
    end

    function game:_remapAreaBuffSources(remapped)
        Areas.remapBuffSources(
            self.world:getComponentStorage("Buffs"), remapped, self.world:getEntities())
    end
end

return Areas
