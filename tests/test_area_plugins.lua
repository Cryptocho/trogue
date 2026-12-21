local Content = require("src.core.content")

local function assertTrue(value, message)
    if not value then error(message or "expected true", 2) end
end

local function assertEqual(actual, expected, message)
    if actual ~= expected then
        error((message or "values differ") .. ": expected " .. tostring(expected)
            .. ", got " .. tostring(actual), 2)
    end
end

local function isolatedEnvironment(catalog)
    local env = {}
    for key, value in pairs(_G) do env[key] = value end
    if catalog then
        env.require = function(name)
            if name == "src.core.content" then return {get = function() return catalog end} end
            return require(name)
        end
    end
    return env
end

local function fakePrologue(catalog)
    local chunk, loadError = loadfile("src/story/prologue.lua", "t", isolatedEnvironment(catalog))
    assert(chunk, loadError)
    return chunk()
end

local function areaCatalog(id, area)
    return {
        areas = {[id] = area},
        origins = {areas = {[id] = "test/areas/" .. id .. "/plugin.lua"}},
    }
end

local function fakeStoryArt(catalog, graphics)
    local env = isolatedEnvironment(catalog)
    env.love = {graphics = graphics}
    local chunk, loadError = loadfile("src/ui/story_art.lua", "t", env)
    assert(chunk, loadError)
    return chunk()
end

return function(register)
    register("area plugins use one data contract and build fresh independent scenes", function()
        local camp = require("src.content.areas.bandit_camp.plugin").areas.bandit_camp
        local oak = require("src.content.areas.oak_hollow.plugin").areas.oak_hollow
        for id, area in pairs({bandit_camp = camp, oak_hollow = oak}) do
            assertTrue(type(area.name) == "string" and area.name ~= "", id .. " needs a name")
            assertTrue(type(area.buildScene) == "function", id .. " needs a scene builder")
            assertTrue(type(area.travelCosts) == "table", id .. " needs route data")
            assertTrue(type(area.mapNode) == "table", id .. " needs an atlas marker")
            assertTrue(type(area.objective) == "string", id .. " needs an objective")

            local first = area.buildScene({area = id, phase = "camp"})
            local second = area.buildScene({area = id, phase = "camp"})
            assertTrue(first ~= second and first.mapData ~= second.mapData,
                id .. " builder must return per-run scene data")
            first.mapData[1] = "mutated"
            assertTrue(second.mapData[1] ~= "mutated", id .. " scene state leaked between builds")
        end
    end)

    register("a minimal area plugin can omit custom rendering", function()
        local catalog = Content.fromPlugins({
            {
                origin = "test/areas/example/plugin.lua",
                plugin = {
                    id = "test.area.example",
                    areas = {
                        example = {
                            name = "示例地点",
                            buildScene = function()
                                return {mapData = {"###", "#.#", "###"}, objects = {}, enemies = {}}
                            end,
                        },
                    },
                },
            },
        })
        local area = catalog.areas.example
        assertTrue(area.ground == nil and area.drawGround == nil,
            "custom rendering should remain optional")
        assertEqual(area.buildScene().mapData[2], "#.#")
    end)

    register("areas without atlas nodes and mapOrder remain named map destinations", function()
        local Layout = require("src.ui.story_layout")
        local story = fakePrologue(areaCatalog("hidden_marker", {
            name = "无标记洞窟",
            buildScene = function() return {mapData = {"."}, objects = {}, enemies = {}} end,
            isKnown = function() return true end,
            travelCosts = {village = 60},
        })).create()
        story:openMap()
        local route
        for _, option in ipairs(story.panel.choices) do
            if option.id == "hidden_marker" then route = option end
        end
        assertTrue(route ~= nil, "an unspecified mapOrder must receive a visible default")
        assertEqual(route.label, "无标记洞窟", "route labels must not require a mapNode")

        local panel = {
            kind = "map", selected = 1,
            choices = {{destination = "hidden_marker", label = route.label}},
        }
        local controls = Layout.controls({story = {panel = panel}})
        local x, y = Layout.target({story = {panel = panel}}, "choice", 1)
        local kind, index = Layout.hitTest({story = {panel = panel}}, x, y)
        assertTrue(controls[1] ~= nil, "the route remains usable without a mapNode")
        assertEqual(kind, "choice")
        assertEqual(index, 1)
    end)

    register("invalid area routes and missing scene builders fail during story setup", function()
        local function buildScene()
            return {mapData = {"."}, objects = {}, enemies = {}}
        end
        local invalid = {
            {
                id = "unknown route",
                area = {name = "坏路线", buildScene = buildScene, travelCosts = {missing = 60}},
                message = "unknown area ID",
            },
            {
                id = "invalid cost",
                area = {name = "坏耗时", buildScene = buildScene, travelCosts = {village = -1}},
                message = "invalid travel cost",
            },
            {
                id = "missing builder",
                area = {name = "无场景", travelCosts = {village = 60}},
                message = "needs buildScene",
            },
            {
                id = "unavailable thorsby",
                area = {name = "无效城镇路线", buildScene = buildScene, travelCosts = {thorsby = 60}},
                message = "unavailable built-in area 'thorsby'",
            },
        }
        for _, case in ipairs(invalid) do
            local ok, err = pcall(fakePrologue, areaCatalog(case.id:gsub(" ", "_"), case.area))
            assertTrue(not ok, case.id .. " should fail early")
            assertTrue(tostring(err):find(case.message, 1, true),
                case.id .. " should explain the invalid area contract")
        end

        local thorsbyOk, thorsbyError = pcall(fakePrologue, areaCatalog("thorsby", {
            name = "冲突地点", buildScene = buildScene,
        }))
        assertTrue(not thorsbyOk and tostring(thorsbyError):find("thorsby", 1, true),
            "thorsby must remain reserved as a built-in area ID")
    end)

    register("plugin routes can return to connected forest locations", function()
        local story = fakePrologue(areaCatalog("forest_waystation", {
            name = "林中驿站",
            buildScene = function() return {mapData = {"."}, objects = {}, enemies = {}} end,
            isKnown = function() return true end,
            travelCosts = {forest = 60},
        })).create()
        story:openMap()
        for _, option in ipairs(story.panel.choices) do
            assertTrue(option.id ~= "forest_waystation",
                "a forest-only plugin route must not become a village route")
            assertTrue(option.id ~= "forest",
                "ordinary village-to-forest discovery must remain unchanged")
        end
        story.area = "forest"
        story:openMap()
        local arrival
        for _, option in ipairs(story.panel.choices) do
            if option.id == "forest_waystation" then arrival = option end
        end
        assertTrue(arrival ~= nil, "explicit forest connection should be available")
        story:choose("forest_waystation")
        assertEqual(story.panel.context, "travel_confirm")
        local command = story:choose("travel_confirm")
        assertEqual(command.area, "forest_waystation")
        assertTrue(story:arrive(command.area))
        assertEqual(story.area, "forest_waystation")
        assertEqual(story.timeMinutes, 60)

        story:openMap()
        local forest
        for _, option in ipairs(story.panel.choices) do
            if option.id == "forest" then forest = option end
        end
        assertTrue(forest ~= nil, "plugin must expose its connected forest return")
        assertEqual(forest.travelCostMinutes, 60)
        story:choose("forest")
        assertEqual(story.panel.context, "travel_confirm")
        command = story:choose("travel_confirm")
        assertEqual(command.area, "forest")
        assertTrue(story:arrive(command.area))
        assertEqual(story.area, "forest")
        assertEqual(story.timeMinutes, 120)
    end)

    register("custom ground is opt-in and ordinary plugin maps keep wall tiles", function()
        local graphics = {
            setColor = function() end,
            draw = function() end,
        }
        local art = fakeStoryArt({
            areas = {
                default = {name = "默认地点"},
                custom = {
                    name = "自绘地点",
                    drawGround = function() end,
                },
            },
        }, graphics)
        assertTrue(not art.hasCustomGround({name = "默认地点"}),
            "an area without ground data must use the common renderer")
        assertTrue(art.hasCustomGround({ground = {image = "authored_ground"}}),
            "an authored ground image opts into StoryArt")
        assertTrue(art.hasCustomGround({drawGround = function() end}),
            "a custom renderer opts into StoryArt")

        local customCalls, groundDraws = 0, 0
        local noGroundArt = fakeStoryArt({
            areas = {
                default = {name = "默认地点"},
                custom = {drawGround = function() customCalls = customCalls + 1 end},
            },
        }, {
            setColor = function() end,
            draw = function() groundDraws = groundDraws + 1 end,
        })
        noGroundArt.drawGround({story = {area = "default"}}, 0, 0, nil)
        assertEqual(groundDraws, 0, "default areas must not inherit the village ash plate")
        noGroundArt.drawGround({story = {area = "custom"}}, 0, 0, nil)
        assertEqual(customCalls, 1, "custom drawGround must opt into StoryArt rendering")

        local floorQuad, wallQuad = {}, {}
        local drewWall = false
        local env = isolatedEnvironment()
        env.love = {graphics = {
            setColor = function() end,
            draw = function(_, quad) if quad == wallQuad then drewWall = true end end,
        }}
        local renderer = assert(loadfile("src/systems/map_renderer.lua", "t", env))()
        renderer.quads = {[0] = floorQuad, [1] = wallQuad}
        renderer:loadMap({"###", "#.#", "###"}, "default_plugin_area")
        assertEqual(renderer.tiles[1][1], 1, "walls must decode to the visible TILE_WALL")
        assertEqual(renderer.tiles[2][2], 0, "open cells must remain floor")
        renderer:draw(2, 2, 0, 0, nil)
        assertTrue(drewWall, "the standard tile pass must draw plugin-map walls")
    end)

    register("map choices slide in six-row windows without covering the back control", function()
        local Layout = require("src.ui.story_layout")
        local areas, origins = {}, {}
        for i = 1, 7 do
            local id = "extra_" .. i
            areas[id] = {
                name = "地点" .. i,
                buildScene = function() return {mapData = {"."}, objects = {}, enemies = {}} end,
                isKnown = function() return true end,
                travelCosts = {village = 60},
            }
            origins[id] = "test/areas/" .. id .. "/plugin.lua"
        end
        local story = fakePrologue({areas = areas, origins = {areas = origins}}).create()
        story:openMap()
        local panel = story.panel
        assertEqual(#panel.choices, 8, "village plus seven independent routes")
        local game = {story = {panel = panel}}
        local function assertVisibleRange(firstExpected, lastExpected)
            local first, last = Layout.visibleChoiceRange(panel)
            assertEqual(first, firstExpected)
            assertEqual(last, lastExpected)
            local controls = Layout.controls(game)
            assertTrue(controls[first] ~= nil and controls[last] ~= nil)
            for index = first, last do
                local row = controls[index]
                assertTrue(row ~= nil, "visible destination button is missing")
                assertTrue(row.y + row.h <= controls.back.y,
                    "a map choice must not overlap the back control")
                local x, y = Layout.target(game, "choice", index)
                local kind, hit = Layout.hitTest(game, x, y)
                assertEqual(kind, "choice")
                assertEqual(hit, index)
            end
            assertTrue(controls[first - 1] == nil and controls[last + 1] == nil,
                "only six destination buttons should be in the window")
        end

        assertVisibleRange(1, 6)
        panel.selected = 4
        assertVisibleRange(2, 7)
        panel.selected = 8
        assertVisibleRange(3, 8)
    end)
end
