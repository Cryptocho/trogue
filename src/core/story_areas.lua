-- Pure collision helpers shared by story-map transitions and focused tests.
local Areas = {}

function Areas.mapIsSolid(area, mapData, x, y)
    if type(x) ~= "number" or type(y) ~= "number" or x % 1 ~= 0 or y % 1 ~= 0
        or not mapData or y < 1 or y > #mapData or x < 1 or x > #mapData[y] then
        return true
    end
    local char = mapData[y]:sub(x, x)
    if area == "forest" then return char == "#" or char == "^" or char == "+" end
    if area == "church" then return char ~= "." and char ~= "E" end
    return char == "#"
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
    local function blocked(x, y)
        if Areas.mapIsSolid(area, mapData, x, y) then return true end
        -- The forest entrance/exit is a transition trigger, never a landing.
        if area == "forest" and mapData[y]:sub(x, x) == "E" then return true end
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

function Areas.attach(game, copyTable, copyMapData)
    function game:_captureStoryArea(entryPosition)
        if not self.story or not self.world then return nil end
        local area = self.currentMapType
        local renderer = self:getSystem("MapRenderer")
        local fog = self:getSystem("FogOfWar")
        local player = self:getPlayerId()
        local position = player and self.world:getComponent(player, "Position")
        local state = {
            mapData = copyMapData(renderer and renderer.savedMapData),
            treeVariantMap = copyTable(renderer and renderer.treeVariantMap or {}),
            grassVariantMap = copyTable(renderer and renderer.grassVariantMap or {}),
            bushVariantMap = copyTable(renderer and renderer.bushVariantMap or {}),
            explored = fog and copyTable(fog.explored) or nil,
            entities = {},
            entityIds = {},
            entryPos = copyTable(entryPosition or position),
            scene = copyTable(self.storyScene),
            bossId = self.bossSpawn and (self.bossSpawn.entity or self.bossSpawn.entityId),
        }
        if not state.mapData then return nil end

        local storage = self.world:getEntities()
        for _, result in ipairs(self.world:query({"Position"})) do
            if result.id ~= player then
                local components = storage[result.id]
                if components and not components.ShouldDespawn then
                    if not components.StoryObject then
                        local snapshot = copyTable(components)
                        snapshot.PositionTween = nil
                        snapshot.ShouldDespawn = nil
                        state.entities[#state.entities + 1] = snapshot
                        state.entityIds[#state.entities] = result.id
                    end
                    self.world:despawn(result.id, "story_area_leave")
                end
            end
        end
        self.world:processDespawns()
        self.storyAreaStates[area] = state
        if area == "forest" then
            self.forestState = state
            self.bossSpawn = self.bossSpawn and copyTable(self.bossSpawn) or nil
        end
        return state
    end

    function game:_restoreStoryAreaEntities(state)
        local remapped = {}
        for index, components in ipairs(state.entities or {}) do
            local spawned = self.world:spawn(copyTable(components))
            remapped[state.entityIds[index]] = spawned
        end
        self:_sanitizeStoryBuffSources(remapped)
        if state.bossId and remapped[state.bossId] and self.bossSpawn then
            self.bossSpawn.entity = remapped[state.bossId]
            self.bossSpawn.entityId = remapped[state.bossId]
        end
        return remapped
    end

    function game:_sanitizeStoryBuffSources(remapped)
        Areas.remapBuffSources(
            self.world:getComponentStorage("Buffs"), remapped, self.world:getEntities())
    end
end

return Areas
