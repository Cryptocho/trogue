local Terrain = require("src.core.terrain")
local Areas = require("src.core.story_areas")
local ECS = require("src.core.ecs")
local Thorsby = require("src.data.thorsby")
local MapGenerator = require("src.utils.map_generator")

return function(register)
    register("terrain owns bounds, forest passability and safe arrivals", function()
        local rows = {
            ".......",
            ".^+....",
            "...E...",
            "...,...",
        }
        local terrain = assert(Terrain.create(rows, "forest"))
        assert(terrain.width == 7 and terrain.height == 4)
        assert(terrain:isSolid(2, 2) and terrain:isSolid(3, 2))
        assert(not terrain:isSolid(4, 3))
        assert(not terrain:isSolid(4, 4), "forest path ground must remain passable")
        assert(terrain:isSolid(0, 1) and terrain:isSolid(2.5, 2))
        assert(terrain:isEntranceTile(4, 3))
        local walledForest = assert(Terrain.create({"#..", ".E.", "..."}, "forest"))
        assert(not walledForest.isChurchMap and walledForest:isSolid(1, 1),
            "an explicitly typed forest must retain forest wall rules")
        assert(Areas.mapIsSolid("forest", rows, 2, 2) == terrain:isSolid(2, 2))

        local landing = Areas.findSafePosition("forest", rows, {objects = {}}, nil,
            {x = 4, y = 3})
        assert(landing and (landing.x ~= 4 or landing.y ~= 3),
            "safe landing must not use the forest transition tile")
    end)

    register("terrain owns church objects, void cells and exit rules", function()
        local terrain = assert(Terrain.create({
            "#####",
            "#A.E#",
            "#x..#",
            "#####",
        }, "church"))
        assert(terrain.isChurchMap)
        assert(terrain:isSolid(1, 1), "church walls must block")
        assert(terrain:isSolid(2, 2), "church objects must block")
        assert(terrain:isSolid(2, 3), "void cells must block")
        assert(not terrain:isSolid(3, 3), "church floor must be passable")
        assert(not terrain:isSolid(4, 2), "church exit must be passable")
        assert(terrain:isExitTile(4, 2) and not terrain:isExitTile(3, 2))

        local namedChurch = assert(Terrain.create({"A.E"}, "church"))
        assert(namedChurch.isChurchMap and namedChurch:isSolid(1, 1),
            "explicit church type must not depend on a wall marker")
        local pluginMap = assert(Terrain.create({"#A."}, "plugin_area"))
        assert(not pluginMap.isChurchMap and pluginMap:isSolid(1, 1)
            and not pluginMap:isSolid(2, 1), "named plugin maps must not infer church rules")
        local legacyChurch = assert(Terrain.create({"#A."}))
        assert(legacyChurch.isChurchMap and legacyChurch:isSolid(2, 1),
            "only unnamed legacy maps infer church rules from walls")
    end)

    register("terrain owns Thorsby footprints and can be activated without a renderer", function()
        local rows = MapGenerator.generateMap("thorsby", Thorsby.width, Thorsby.height)
        local terrain = assert(Terrain.create(rows, "thorsby"))
        assert(terrain:isSolid(27, 15), "large tent anchor must block")
        assert(terrain:isSolid(25, 14), "large tent footprint must block")
        assert(not terrain:isSolid(27, 16), "ground in front of the tent must stay open")

        local exit
        for y, row in ipairs(rows) do
            local x = row:find("E", 1, true)
            if x then exit = {x = x, y = y} end
        end
        assert(exit and terrain:isExitTile(exit.x, exit.y))
        assert(not terrain:isSolid(exit.x, exit.y))

        local world = ECS.createWorld()
        assert(Terrain.get(world) == nil)
        Terrain.set(world, terrain)
        assert(Terrain.get(world) == terrain)
        Terrain.set(world, nil)
        assert(Terrain.get(world) == nil)
    end)

    register("renderer map loads bind their terrain resource to the world", function()
        local env = {}
        for key, value in pairs(_G) do env[key] = value end
        local renderer = assert(loadfile("src/systems/map_renderer.lua", "t", env))()
        local world = ECS.createWorld()
        renderer.world = world
        renderer:loadMap({"#####", "#.E.#", "#####"}, "church")
        local terrain = Terrain.get(world)
        assert(terrain == renderer.terrain)
        assert(terrain.width == renderer.width and terrain.height == renderer.height)
        assert(renderer:isSolid(1, 1) == terrain:isSolid(1, 1))
        assert(renderer:isExitTile(3, 2) == terrain:isExitTile(3, 2))
    end)
end
