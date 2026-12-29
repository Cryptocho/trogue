local Areas = require("src.core.story_areas")
local AreaState = require("src.runtime.area_state")
local Clone = require("src.core.definition_copy")
local ECS = require("src.core.ecs")
local Occupancy = require("src.core.occupancy")

return function(register)
    register("story area passability matches forest, church and ruin masks", function()
        local village = {"#####", "#...#", "#...#", "#####"}
        assert(Areas.mapIsSolid("village", village, 1, 1))
        assert(not Areas.mapIsSolid("village", village, 2, 2))
        assert(Areas.mapIsSolid("village", village, 0, 2))

        local forest = {".....", ".^+..", "..E.."}
        assert(Areas.mapIsSolid("forest", forest, 2, 2))
        assert(Areas.mapIsSolid("forest", forest, 3, 2))
        assert(not Areas.mapIsSolid("forest", forest, 3, 3))
        local entranceLanding = Areas.findSafePosition("forest", {"...E."}, {objects = {}}, nil,
            {x = 4, y = 1})
        assert(entranceLanding.x ~= 4 or entranceLanding.y ~= 1,
            "the passage trigger must never be a forest arrival tile")

        local church = {"#####", "#...#", "#xE.#", "#####"}
        assert(Areas.mapIsSolid("church", church, 2, 3))
        assert(not Areas.mapIsSolid("church", church, 3, 3))
        assert(not Areas.mapIsSolid("church", church, 2, 2))
    end)

    register("safe story arrivals avoid scene blockers and preserve item co-occupancy", function()
        local map = {"#####", "#...#", "#...#", "#...#", "#####"}
        local scene = {
            objects = {{x = 3, y = 3, solid = true}},
            enemies = {{x = 2, y = 2, type = "soul"}},
        }
        local safe = Areas.findSafePosition("village", map, scene, nil, {x = 3, y = 3})
        assert(safe.x == 3 and safe.y == 2, "nearest deterministic tile should be selected")

        local saved = {entities = {
            {Position = {x = 3, y = 2}, Actor = {}},
            {Position = {x = 4, y = 2}, InventoryItem = {}},
        }}
        safe = Areas.findSafePosition("village", map,
            {objects = {{x = 2, y = 2, solid = true}}}, saved, {x = 3, y = 2})
        assert(safe.x == 4 and safe.y == 2, "saved actors block; loose items do not")
    end)

    register("fully blocked story maps reject unsafe arrival", function()
        local map = {"###", "###", "###"}
        local safe = Areas.findSafePosition("village", map, {objects = {}}, nil, {x = 2, y = 2})
        assert(safe == nil)
    end)

    register("area restoration remaps buff sources and removes stale references", function()
        local buffs = {
            [10] = {activeBuffs = {
                remap = {source = 2}, stale = {source = 99}, live = {source = 10},
            }},
        }
        Areas.remapBuffSources(buffs, {[2] = 20}, {[10] = true, [20] = true})
        assert(buffs[10].activeBuffs.remap.source == 20)
        assert(buffs[10].activeBuffs.stale.source == nil)
        assert(buffs[10].activeBuffs.live.source == 10)
    end)

    register("area restoration remaps footprint owners and removes orphan blockers", function()
        local world = ECS.createWorld()
        local oldOwner = world:spawn({
            Position = {x = 5, y = 4},
            Actor = {footprint = {width = 2, height = 2, anchorX = 1, anchorY = 1}},
            Stats = {current = {hp = 100}},
        })
        local blockerIds = Occupancy.addFootprint(world, oldOwner)
        assert(#blockerIds == 3)

        local state = {entities = {}, entityIds = {}}
        local ids = {oldOwner}
        for _, id in ipairs(blockerIds) do ids[#ids + 1] = id end
        for _, id in ipairs(ids) do
            state.entities[#state.entities + 1] = Clone.clone(world:getEntities()[id])
            state.entityIds[#state.entityIds + 1] = id
            world:despawn(id, "save_area_state")
        end
        state.entities[#state.entities + 1] = {
            Position = {x = 8, y = 8},
            Solid = {},
            FootprintBlocker = {owner = 99999},
        }
        state.entityIds[#state.entityIds + 1] = 99998
        world:processDespawns()

        AreaState.restoreEntities({world = world}, state)
        local restored = world:query({"Actor", "Position"})
        assert(#restored == 1)
        local owner = restored[1].id
        assert(owner ~= oldOwner)
        local remappedCount = 0
        for _, result in ipairs(world:query({"FootprintBlocker"})) do
            local blocker = result.components.FootprintBlocker
            if blocker.owner == owner then remappedCount = remappedCount + 1 end
            if blocker.owner == 99999 then
                assert(world:hasComponent(result.id, "ShouldDespawn"))
                assert(world:getComponent(result.id, "Position") == nil)
            end
        end
        assert(remappedCount == 3)
    end)
end
