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

    register("plugin interactions dispatch custom search options and retain close/back behavior", function()
        local calls = 0
        local story = fakePrologue(areaCatalog("search_site", {
            name = "搜查地点",
            buildScene = function() return {mapData = {"."}, objects = {}, enemies = {}} end,
            interactions = {
                search = {
                    title = "翻找现场",
                    kind = "dialogue",
                    context = "elder_request",
                    text = "现场还有可供搜查的痕迹。",
                    inspectArt = {image = "search_scene", scale = 4},
                    journal = {id = "search-site", text = "你记录了搜查地点的线索。"},
                    choices = {
                        {
                            id = "elder_wood",
                            label = "仔细搜查",
                            extra = {
                                id = "close",
                                detail = "extra detail",
                                target = "搜查结果",
                                onChoose = function() error("extra fields must not replace dispatch") end,
                            },
                            detail = "仔细查看痕迹",
                            onChoose = function(activeStory, option)
                                calls = calls + 1
                                assertTrue(activeStory.panel == nil,
                                    "the plugin panel must close before its callback")
                                activeStory.searched = option.target
                                activeStory:interact("followup")
                                return {type = "search", target = option.target}
                            end,
                        },
                        {
                            id = "disabled_search",
                            label = "暂不可用",
                            extra = {enabled = false},
                            onChoose = function() error("disabled options must not run") end,
                        },
                        {id = "close", label = "离开"},
                    },
                },
                followup = {
                    text = "搜查后可以继续。",
                    choices = {{
                        id = "search_more",
                        label = "再搜查一次",
                        onChoose = function()
                            calls = calls + 1
                            return {type = "search_again"}
                        end,
                    }},
                },
                plain = {text = "这里只提供离开选项。"},
                omi = {
                    text = "这处地点也有一段自己的互动。",
                    choices = {{
                        id = "omi_leave",
                        label = "继续",
                        onChoose = function() return {type = "plugin_omi"} end,
                    }},
                },
                note_panel = {
                    kind = "note",
                    text = "纸条上有两条可选操作。",
                    choices = {
                        {id = "note_read", label = "读完", onChoose = function()
                            return {type = "note_read"}
                        end},
                        {id = "close", label = "离开"},
                    },
                },
            },
        })).create()
        story:choose("continue")
        story:choose("sword")
        story:choose("confirm_survivor")
        story:choose("camp_leave")
        story.area = "search_site"
        story:interact("search")
        assertEqual(story.panel.text, "现场还有可供搜查的痕迹。")
        assertEqual(story.panel.inspectArt.image, "search_scene",
            "plugin inspect art should be carried to the panel")
        assertEqual(story.panel.inspectArt.scale, 4)
        assertEqual(story.panel.choices[2].enabled, false,
            "option.extra fields must be copied to the displayed choice")
        assertEqual(story.panel.choices[1].detail, "仔细查看痕迹",
            "option.extra must not override dispatch or display fields")
        local journaled = false
        for _, entry in ipairs(story.journalEntries) do
            if entry.id == "search-site" then journaled = true end
        end
        assertTrue(journaled, "interaction journals must still be recorded")

        assertEqual(story:choose("disabled_search"), nil)
        assertTrue(story.panel ~= nil, "a disabled choice must leave its panel open")
        assertEqual(calls, 0, "disabled callbacks must not run")

        local command = story:choose(1)
        assertEqual(command.type, "search")
        assertEqual(command.target, "搜查结果")
        assertEqual(story.searched, "搜查结果",
            "extra.id must not replace the option's dispatch ID")
        assertEqual(story.timber.jobStatus, "not_started",
            "plugin dispatch must not fall through to the colliding built-in plot handler")
        assertEqual(calls, 1)
        assertEqual(story.panel.text, "搜查后可以继续。")
        assertEqual(story:choose("search_more").type, "search_again",
            "custom choices must also dispatch by ID")
        assertEqual(story.panel, nil)
        assertEqual(story:choose("elder_wood"), nil, "a stale option ID must not dispatch twice")
        assertEqual(calls, 2)

        story:interact("omi")
        assertEqual(story.panel.text, "这处地点也有一段自己的互动。",
            "a plugin may use the same entity ID as the built-in Omi interaction")
        assertEqual(story:choose("omi_leave").type, "plugin_omi")

        story:interact("note_panel")
        assertEqual(story.panel.kind, "note")
        assertEqual(#story.panel.choices, 2)
        assertEqual(story:choose("note_read").type, "note_read")

        story:interact("plain")
        assertEqual(story.panel.title, "搜查地点", "an omitted title should use the area name")
        assertEqual(story.panel.choices[1].id, "close",
            "an omitted choice list must generate the standard close option")
        assertEqual(story:back(), true, "back must remain available on plugin panels")
        assertEqual(story.panel, nil)
        story:interact("plain")
        assertEqual(story:choose("close"), nil)
        assertEqual(story.panel, nil, "the generated close option must close by ID")
        assertEqual(calls, 2, "close options must not invoke a custom action")
    end)

    register("plugin choices receive optional runtime context without changing existing callbacks", function()
        local received
        local story = fakePrologue(areaCatalog("context_site", {
            name = "上下文地点",
            buildScene = function() return {mapData = {"."}, objects = {}, enemies = {}} end,
            interactions = {
                search = {
                    text = "搜查地点。",
                    choices = {{
                        id = "use_context",
                        label = "继续",
                        onChoose = function(_, _, ctx)
                            received = ctx
                            return {type = "context_result", marker = ctx.marker}
                        end,
                    }},
                },
            },
        })).create()
        story:choose("continue")
        story:choose("sword")
        story:choose("confirm_survivor")
        story:choose("camp_leave")
        story.area = "context_site"
        story:interact("search")

        local context = {marker = "runtime-owned"}
        local command = story:choose("use_context", context)
        assertTrue(received == context, "the optional third callback argument is the runtime context")
        assertEqual(command.type, "context_result")
        assertEqual(command.marker, "runtime-owned")
        assertEqual(story.panel, nil, "callbacks still run after their panel closes")
    end)

    register("plugin inspect art reaches rendered inspect panels and rejects note panels", function()
        local story = fakePrologue(areaCatalog("inspect_art_site", {
            name = "调查地点",
            buildScene = function() return {mapData = {"."}, objects = {}, enemies = {}} end,
            interactions = {
                doorway = {
                    text = "一道门。",
                    inspectArt = {image = "oak_door", scale = 5},
                },
            },
        })).create()
        story:choose("continue")
        story:choose("sword")
        story:choose("confirm_survivor")
        story:choose("camp_leave")
        story.area = "inspect_art_site"
        story:interact("doorway")
        assertEqual(story.panel.kind, "inspect")
        assertEqual(story.panel.inspectArt.image, "oak_door")
        assertEqual(story.panel.inspectArt.scale, 5)

        local ok, err = pcall(fakePrologue, areaCatalog("note_art_site", {
            name = "便笺地点",
            buildScene = function() return {mapData = {"."}, objects = {}, enemies = {}} end,
            interactions = {
                note = {
                    kind = "note",
                    text = "纸上有字。",
                    inspectArt = {image = "oak_door", scale = 5},
                },
            },
        }))
        assertTrue(not ok, "note panels must not accept art that StoryView does not render")
        assertTrue(tostring(err):find("test/areas/note_art_site/plugin.lua", 1, true),
            "unsupported inspect art should report its content origin")
        assertTrue(tostring(err):find("interactions.note.inspectArt", 1, true),
            "unsupported inspect art should identify its plugin field")
        assertTrue(tostring(err):find("only supported for inspect or dialogue panels", 1, true),
            "unsupported inspect art should explain the allowed panel kinds")
    end)

    register("plugin interactions resolve shared identifiers by active area and keep callback context local", function()
        local function area(id, marker)
            return {
                name = marker,
                buildScene = function()
                    return {mapData = {"."}, objects = {{id = "target"}}, enemies = {}}
                end,
                interactions = {
                    omi = {
                        kind = "dialogue",
                        context = "plugin_omi",
                        text = marker,
                        choices = {{
                            id = "omi_leave",
                            label = "继续",
                            onChoose = function(story, _, ctx)
                                assertEqual(ctx.scene.objects[1].id, "target")
                                ctx.scene.objects[1].handledIn = marker
                                story.panel = {
                                    kind = "inspect",
                                    title = "callback result",
                                    text = marker,
                                    choices = {{id = "close", label = "离开"}},
                                    selected = 1,
                                    context = "plugin_result",
                                }
                                return {type = "plugin_omi", area = id}
                            end,
                        }},
                    },
                },
            }
        end
        local story = fakePrologue({
            areas = {
                plugin_first = area("plugin_first", "第一处"),
                plugin_second = area("plugin_second", "第二处"),
            },
            origins = {areas = {
                plugin_first = "test/areas/plugin_first/plugin.lua",
                plugin_second = "test/areas/plugin_second/plugin.lua",
            }},
        }).create()
        story:choose("continue")
        story:choose("sword")
        story:choose("confirm_survivor")
        story:choose("camp_leave")

        story.area = "plugin_first"
        story.neutralUnits = {omi = {dead = true}}
        story:interact("omi")
        assertEqual(story.panel.text, "第一处",
            "the active plugin's object takes precedence over built-in IDs and stale neutral state")
        story.neutralUnits = nil
        local firstScene = {objects = {{id = "target"}}}
        local firstCommand = story:choose("omi_leave", {scene = firstScene})
        assertEqual(firstCommand.area, "plugin_first")
        assertEqual(firstScene.objects[1].handledIn, "第一处",
            "callbacks can update active scene state directly")
        assertEqual(story.panel.context, "plugin_result",
            "callbacks can replace the closed panel without another routing API")

        story.panel = nil
        story.area = "plugin_second"
        story:interact("omi")
        assertEqual(story.panel.text, "第二处",
            "the same object ID resolves against the other active area")
        local secondScene = {objects = {{id = "target"}}}
        local secondCommand = story:choose("omi_leave", {scene = secondScene})
        assertEqual(secondCommand.area, "plugin_second",
            "the same choice ID keeps its active area's callback")
        assertEqual(secondScene.objects[1].handledIn, "第二处")
    end)

    register("invalid plugin interactions and choices fail with their content origin", function()
        local function buildScene()
            return {mapData = {"."}, objects = {}, enemies = {}}
        end
        local function option(id)
            return {id = id, label = id, onChoose = function() end}
        end
        local cases = {
            {name = "missing text", interaction = {}, field = "interactions.inspect.text"},
            {name = "malformed text", interaction = {text = false}, field = "interactions.inspect.text"},
            {name = "unsupported kind", interaction = {text = "有效", kind = "intro"},
                field = "interactions.inspect.kind"},
            {name = "missing inspect art image", interaction = {
                text = "有效", inspectArt = {scale = 5},
            }, field = "interactions.inspect.inspectArt"},
            {name = "invalid inspect art scale", interaction = {
                text = "有效", inspectArt = {image = "door", scale = 0},
            }, field = "interactions.inspect.inspectArt.scale"},
            {name = "malformed choices", interaction = {text = "有效", choices = "search"},
                field = "interactions.inspect.choices"},
            {name = "missing handler", interaction = {text = "有效", choices = {
                {id = "search", label = "搜查"},
            }}, field = "interactions.inspect.choices[1].onChoose"},
            {name = "duplicate IDs", interaction = {text = "有效", choices = {
                {id = "search", label = "搜查", onChoose = function() end},
                {id = "search", label = "再搜查", onChoose = function() end},
            }}, field = "interactions.inspect.choices[2].id"},
            {name = "too many note choices", interaction = {text = "便笺", kind = "note", choices = {
                option("first"), option("second"), option("third"),
            }}, field = "interactions.inspect.choices", message = "at most 2 choices for note panels"},
            {name = "too many inspect choices", interaction = {text = "调查", choices = {
                option("first"), option("second"), option("third"), option("fourth"),
            }}, field = "interactions.inspect.choices", message = "at most 3 choices for inspect panels"},
        }
        for _, case in ipairs(cases) do
            local catalog = areaCatalog("invalid_interaction", {
                name = "无效互动",
                buildScene = buildScene,
                interactions = {inspect = case.interaction},
            })
            local ok, err = pcall(fakePrologue, catalog)
            assertTrue(not ok, case.name .. " should fail during story setup")
            assertTrue(tostring(err):find("test/areas/invalid_interaction/plugin.lua", 1, true),
                case.name .. " should include the content origin")
            assertTrue(tostring(err):find("area 'invalid_interaction'", 1, true),
                case.name .. " should include the area ID")
            assertTrue(tostring(err):find(case.field, 1, true),
                case.name .. " should identify the invalid field")
            if case.message then
                assertTrue(tostring(err):find(case.message, 1, true),
                    case.name .. " should explain the supported choice count")
            end
        end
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
        local oldLove = rawget(_G, "love")
        _G.love = env.love
        local ok, err = pcall(function() renderer:draw(2, 2, 0, 0, nil) end)
        _G.love = oldLove
        assertTrue(ok, tostring(err))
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
