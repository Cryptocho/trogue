return function(register)
    register("town service panels use their own aspect-preserving art and mark disabled selection", function()
        local names = {
            "src.ui.skin", "src.ui.story_images", "src.ui.story_layout", "src.ui.world_map",
            "src.ui.viewport", "src.ui.names", "src.ui.story_cutscene", "src.core.content",
            "src.config", "src.ui.layout_2k",
        }
        local previous = {}
        for _, name in ipairs(names) do previous[name] = package.loaded[name] end
        local previousView = package.loaded["src.ui.story_view"]
        local previousLove = rawget(_G, "love")
        local artCalls, imageCalls, textCalls = {}, {}, {}

        local palette = {
            void = {0, 0, 0}, text = {1, 1, 1}, textDim = {0.5, 0.5, 0.5},
            brassHi = {1, 0.8, 0.5}, focus = {1, 1, 0.5},
        }
        local skin = {
            PAL = palette,
            drawArt = function(name, _, _, _, opacity)
                artCalls[#artCalls + 1] = {name = name, opacity = opacity}
                return false
            end,
            drawSoftPlate = function() end,
            text = function(_, value, _, _, _, _, color)
                textCalls[#textCalls + 1] = {value = value, color = color}
            end,
            wrap = function(value) return {value} end,
            getFont = function(size)
                return {getWidth = function(_, value) return #value * size end}
            end,
            fit = function(_, value) return value end,
        }
        local artSizes = {
            ["rothenforst/tailor"] = {84, 88},
            ["rothenforst/weapons"] = {84, 84},
            ["rothenforst/market"] = {82, 56},
            ["rothenforst/tavern"] = {114, 82},
            ["rothenforst/chapel"] = {84, 120},
            ["rothenforst/guild"] = {82, 79},
            ["rothenforst/lord"] = {32, 32},
        }
        local images = {
            get = function(name)
                local dimensions = artSizes[name] or {84, 88}
                return {getDimensions = function() return dimensions[1], dimensions[2] end}
            end,
            draw = function(name, _, _, sx, sy)
                imageCalls[#imageCalls + 1] = {name = name, sx = sx, sy = sy}
            end,
        }
        local layout = {
            controls = function()
                return {
                    [1] = {x = 1700, y = 952, w = 526, h = 74},
                    [2] = {x = 1700, y = 1028, w = 526, h = 74},
                }
            end,
            visibleChoiceRange = function(panel) return 1, #panel.choices end,
            hitTest = function() end,
            aiming = function() return false end,
        }
        local stubs = {
            ["src.ui.skin"] = skin,
            ["src.ui.story_images"] = images,
            ["src.ui.story_layout"] = layout,
            ["src.ui.world_map"] = {sites = {}},
            ["src.ui.viewport"] = {mouseToLogical = function() return 0, 0 end},
            ["src.ui.names"] = {},
            ["src.ui.story_cutscene"] = {},
            ["src.core.content"] = {get = function() return {areas = {}} end},
            ["src.config"] = {},
            ["src.ui.layout_2k"] = {},
        }
        for name, module in pairs(stubs) do package.loaded[name] = module end
        package.loaded["src.ui.story_view"] = nil
        _G.love = {
            mouse = {getPosition = function() return 0, 0 end},
            graphics = {
                push = function() end,
                pop = function() end,
                setColor = function() end,
                rectangle = function() end,
            },
        }

        local ok, err = pcall(function()
            local view = require("src.ui.story_view")
            local game = {story = {panel = nil}}
            local cases = {
                road_service_tavern = {"rothenforst/tavern", 3},
                road_service_chapel = {"rothenforst/chapel", 3.5},
                road_service_guild = {"rothenforst/guild", 4},
                road_service_guild_note = {"rothenforst/guild", 4},
                road_service_lord = {"rothenforst/lord", 10},
                road_service_lord_introduction = {"rothenforst/lord", 10},
            }
            for context, expected in pairs(cases) do
                artCalls, imageCalls, textCalls = {}, {}, {}
                game.story.panel = {
                    kind = "shop", context = context, title = "服务", text = "欢迎。",
                    choices = {
                        {id = "unaffordable", label = "商品", detail = "金币不足", enabled = false},
                        {id = "close", label = "离开"},
                    },
                    selected = 1,
                }
                view.draw(game)

                local portrait = imageCalls[1]
                assert(portrait and portrait.name == expected[1], context .. " should show its matching art")
                assert(portrait.sx == expected[2] and portrait.sy == expected[2],
                    context .. " art must preserve its aspect ratio at the conversation size")
                local width, height = images.get(expected[1]):getDimensions()
                assert(width * portrait.sx >= 192 and width * portrait.sx <= 420
                    and height * portrait.sy >= 192 and height * portrait.sy <= 420,
                    context .. " art should fit the left conversation portrait area")
                local vermilion, dart, gray
                for _, call in ipairs(artCalls) do
                    if call.name == "vermilion" and call.opacity > 0 then vermilion = true end
                    if call.name == "dart" and call.opacity > 0 then dart = true end
                end
                for _, call in ipairs(textCalls) do
                    if call.value == "商品" and call.color == palette.textDim then gray = true end
                end
                assert(vermilion and dart, "disabled goods still need a visible selection marker")
                assert(gray, "disabled goods keep their muted text")
            end
        end)

        package.loaded["src.ui.story_view"] = previousView
        for _, name in ipairs(names) do package.loaded[name] = previous[name] end
        _G.love = previousLove
        if not ok then error(err, 0) end
    end)

    register("oak body and discovered-door click bounds include their rendered lower half", function()
        local modules = {
            "src.ui.skin", "src.ui.story_images", "src.ui.story_layout", "src.ui.world_map",
            "src.ui.viewport", "src.ui.names", "src.ui.story_cutscene", "src.core.content",
            "src.config", "src.ui.layout_2k",
        }
        local previous, previousView = {}, package.loaded["src.ui.story_view"]
        local previousLove = rawget(_G, "love")
        for _, name in ipairs(modules) do previous[name] = package.loaded[name] end
        local skin = {
            PAL = {},
            getFont = function(size)
                return {getWidth = function(_, value) return #value * size end}
            end,
        }
        local layout = {
            aiming = function() return false end,
            contains = function(rect, x, y)
                return rect and x >= rect.x and x < rect.x + rect.w
                    and y >= rect.y and y < rect.y + rect.h
            end,
        }
        local stubs = {
            ["src.ui.skin"] = skin,
            ["src.ui.story_images"] = {},
            ["src.ui.story_layout"] = layout,
            ["src.ui.world_map"] = {sites = {}},
            ["src.ui.viewport"] = {},
            ["src.ui.names"] = {},
            ["src.ui.story_cutscene"] = {},
            ["src.core.content"] = {get = function() return {areas = {}} end},
            ["src.config"] = {},
            ["src.ui.layout_2k"] = {},
        }
        for name, module in pairs(stubs) do package.loaded[name] = module end
        package.loaded["src.ui.story_view"] = nil
        _G.love = {}

        local ok, err = pcall(function()
            local view = require("src.ui.story_view")
            local game = {
                currentMapType = "oak_hollow",
                story = {area = "oak_hollow"},
                lastCameraX = 5,
                lastCameraY = 5,
                storyScene = {objects = {
                    {id = "body", art = "oak_body", x = 5, y = 5,
                        interactive = true, label = "村民尸体"},
                    {id = "door", art = "oak_door", x = 10, y = 10,
                        interactive = true, hidden = false, label = "石门"},
                }},
                getSystem = function()
                    return {isVisible = function() return true end}
                end,
            }
            assert(view.pickObject(game, 1280, 740) == "body",
                "body art remains clickable below its cell center")
            assert(view.pickObject(game, 1680, 1140) == "door",
                "door art remains clickable to the wall's bottom edge")
            assert(view.pickObject(game, 1280, 761) == nil,
                "body clicks stop at the actual sprite edge")
            assert(view.pickObject(game, 1680, 1161) == nil,
                "door clicks stop below the wall's bottom edge")
        end)

        package.loaded["src.ui.story_view"] = previousView
        for _, name in ipairs(modules) do package.loaded[name] = previous[name] end
        _G.love = previousLove
        if not ok then error(err, 0) end
    end)

    register("entry and exit doorways outline their gate texture on hover and stay clickable", function()
        local modules = {
            "src.ui.skin", "src.ui.story_images", "src.ui.story_layout", "src.ui.world_map",
            "src.ui.viewport", "src.ui.names", "src.ui.story_cutscene", "src.core.content",
            "src.config", "src.ui.layout_2k", "src.ui.story_view",
        }
        local previous = {}
        local previousLove = rawget(_G, "love")
        for _, name in ipairs(modules) do previous[name] = package.loaded[name] end
        local rects, lineWidths, colors = {}, {}, {}
        local skin = {
            PAL = {focus = {0.2, 0.9, 0.3}},
            drawArt = function() end,
            drawSoftPlate = function() end,
            text = function() end,
            wrap = function(value) return {value} end,
            getFont = function(size)
                return {getWidth = function(_, value) return #value * size end}
            end,
            fit = function(_, value) return value end,
        }
        local layout = {
            aiming = function() return false end,
            controls = function() return {} end,
            hitTest = function() return nil end,
            contains = function(rect, x, y)
                return rect and x >= rect.x and x < rect.x + rect.w
                    and y >= rect.y and y < rect.y + rect.h
            end,
        }
        local stubs = {
            ["src.ui.skin"] = skin,
            ["src.ui.story_images"] = {get = function() return {getDimensions = function() return 32, 32 end} end},
            ["src.ui.story_layout"] = layout,
            ["src.ui.world_map"] = {sites = {}},
            ["src.ui.viewport"] = {mouseToLogical = function() return 0, 0 end},
            ["src.ui.names"] = {},
            ["src.ui.story_cutscene"] = {},
            ["src.core.content"] = {get = function() return {areas = {}} end},
            ["src.config"] = {},
            ["src.ui.layout_2k"] = {},
        }
        for name, module in pairs(stubs) do package.loaded[name] = module end
        package.loaded["src.ui.story_view"] = nil
        _G.love = {
            graphics = {
                push = function() end,
                pop = function() end,
                setColor = function(r, g, b, a)
                    colors[#colors + 1] = {r, g, b, a}
                end,
                setLineWidth = function(width)
                    lineWidths[#lineWidths + 1] = width
                end,
                rectangle = function(mode, x, y, w, h)
                    rects[#rects + 1] = {mode = mode, x = x, y = y, w = w, h = h}
                end,
            },
        }

        local ok, err = pcall(function()
            local view = require("src.ui.story_view")
            local fog = {isVisible = function() return true end}
            local entrance = {id = "oak_entrance", art = "oak_entrance", x = 4, y = 28,
                interactive = true, entrance = true, label = "树洞入口"}
            local door = {id = "oak_hidden_door", art = "oak_door", x = 33, y = 14,
                interactive = true, hidden = false, label = "石门"}
            local game = {
                currentMapType = "oak_hollow",
                story = {area = "oak_hollow"},
                lastCameraX = 4, lastCameraY = 28,
                storyScene = {objects = {entrance, door}},
                getSystem = function() return fog end,
            }
            local r = assert(view.doorwayRect(game, entrance))
            assert(r.x == 980 and r.y == 480 and r.w == 260 and r.h == 280,
                "oak entrance doorway rect must frame the authored tree arch")
            assert(view.pickObject(game, 1000, 500) == "oak_entrance",
                "clicking the painted tree doorway selects the entrance")
            assert(view.pickObject(game, 1300, 500) == nil,
                "clicks outside the tree doorway do not select the entrance")
            assert(view.drawDoorwayHighlight(game, 1000, 500, false) == true,
                "hovering the tree doorway draws a highlight")
            assert(#rects == 2 and rects[1].mode == "line" and rects[2].mode == "line",
                "hover highlight draws a dark outer border and a colored focus border")
            assert(lineWidths[1] > lineWidths[2], "colored outline sits inside a darker backing stroke")
            assert(colors[1][4] > 0 and colors[2][2] > colors[2][1],
                "focus color is visibly colored, not the dark backing stroke")
            local drawn = #rects
            assert(view.drawDoorwayHighlight(game, 1000, 500, true) == false,
                "pointer over UI must suppress doorway feedback")
            assert(#rects == drawn, "blocked pointer draws no doorway border")
            assert(view.drawDoorwayHighlight(game, 1300, 500, false) == false,
                "hovering outside an entrance draws no doorway border")

            game.currentMapType = "rothenforst_blacksmith"
            game.story.area = "rothenforst_blacksmith"
            game.lastCameraX, game.lastCameraY = 8, 16
            local exit = {id = "interior_exit", art = "interior_exit", x = 8, y = 16,
                interactive = true, entrance = true, label = "离开"}
            game.storyScene = {objects = {exit}}
            assert(view.pickObject(game, 1280, 720) == "interior_exit",
                "the painted interior doorway is clickable")
            assert(view.drawDoorwayHighlight(game, 1280, 720, false) == true,
                "interior exit doorway highlights on hover")

            game.currentMapType = "overworld"
            game.story.area = "rothenforst"
            game.lastCameraX, game.lastCameraY = 322, 23
            local shop = {id = "blacksmith", art = "blacksmith", x = 322, y = 23,
                interactive = true, label = "铁匠铺"}
            game.storyScene = {objects = {shop}}
            assert(view.pickObject(game, 1280, 720) == "blacksmith",
                "the enterable Rothenforst shop door is clickable")
            assert(view.drawDoorwayHighlight(game, 1280, 720, false) == true,
                "enterable shop doors outline their texture on hover")

            game.currentMapType = "oak_hollow"
            game.story.area = "oak_hollow"
            game.lastCameraX, game.lastCameraY = 33, 14
            door.opened, door.interactive = true, false
            game.storyScene = {objects = {door}}
            assert(view.pickObject(game, 1280, 720) == nil,
                "the opened stone door is no longer clickable")
        end)

        _G.love = previousLove
        for _, name in ipairs(modules) do package.loaded[name] = previous[name] end
        if not ok then error(err, 0) end
    end)
end
