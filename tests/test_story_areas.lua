local Areas = require("src.core.story_areas")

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
end
