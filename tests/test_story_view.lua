return function(register)
    local function withPanelView(check)
        local names = {
            "src.ui.skin", "src.ui.story_images", "src.ui.story_layout", "src.ui.story_draw",
            "src.ui.story_atlas_view", "src.ui.world_map",
            "src.ui.viewport", "src.ui.names", "src.ui.story_cutscene", "src.core.content",
            "src.config", "src.ui.layout_2k", "src.ui.story_object_view",
        }
        local previous = {}
        for _, name in ipairs(names) do previous[name] = package.loaded[name] end
        local previousView = package.loaded["src.ui.story_view"]
        local previousLove = rawget(_G, "love")
        local artCalls, imageCalls, textCalls

        local palette = {
            void = {0, 0, 0}, text = {1, 1, 1}, textDim = {0.5, 0.5, 0.5},
            voidHi = {0.1, 0.1, 0.1}, brassHi = {1, 0.8, 0.5}, focus = {1, 1, 0.5},
        }
        local skin = {
            PAL = palette,
            drawArt = function(name, _, _, _, opacity)
                artCalls[#artCalls + 1] = {name = name, opacity = opacity}
                return false
            end,
            drawSoftPlate = function() end,
            text = function(_, value, x, y, w, size, color)
                textCalls[#textCalls + 1] = {value = value, color = color, cx = x + w / 2, cy = y + size / 2}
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
        local stubs = {
            ["src.ui.skin"] = skin,
            ["src.ui.story_images"] = images,
            ["src.ui.story_layout"] = require("src.ui.story_layout"),
            ["src.ui.world_map"] = {sites = {}},
            ["src.ui.viewport"] = {mouseToLogical = function() return 0, 0 end},
            ["src.ui.names"] = require("src.ui.names"),
            ["src.ui.story_cutscene"] = {},
            ["src.core.content"] = {get = function() return {areas = {}} end},
            ["src.config"] = {},
            ["src.ui.layout_2k"] = {},
            ["src.ui.story_object_view"] = {drawNameplates = function() end},
        }
        for name, module in pairs(stubs) do package.loaded[name] = module end
        package.loaded["src.ui.story_draw"] = nil
        package.loaded["src.ui.story_atlas_view"] = nil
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
            local function draw(game)
                artCalls, imageCalls, textCalls = {}, {}, {}
                view.draw(game)
                return artCalls, imageCalls, textCalls
            end
            check(draw, images, palette)
        end)

        package.loaded["src.ui.story_view"] = previousView
        for _, name in ipairs(names) do package.loaded[name] = previous[name] end
        _G.love = previousLove
        if not ok then error(err, 0) end
    end

    register("opening call keeps one prompt while the chapter fades away", function()
        local story = require("src.story.prologue").create()
        withPanelView(function(draw)
            local function chapterAt(t)
                local _, _, texts = draw({story = story, storyIntro = {phase = "ready", dialogueT = t}})
                local chapter, values = nil, {}
                for _, call in ipairs(texts) do
                    if call.value:find("序章", 1, true) then chapter = call.color[4] end
                    values[call.value] = true
                end
                assert(values[story.panel.speaker] and values[story.panel.text])
                assert(values["点击任意处或按 Enter 继续"] and #texts == (chapter and 4 or 3),
                    "show only the speaker, line, single continue prompt and temporary chapter")
                return chapter
            end
            assert(chapterAt(2) == 1)
            local fading = chapterAt(3.5)
            assert(fading > 0 and fading < 1)
            assert(chapterAt(5) == nil)
        end)
    end)

    register("survivor descriptions and stats select the matching portrait", function()
        local story = require("src.story.prologue").create()
        story:choose("continue")
        local game, choices = {story = story}, story.panel.choices
        withPanelView(function(draw)
            local layout = require("src.ui.story_layout")
            local _, _, texts = draw(game)
            local lines = {}
            for _, line in ipairs(texts) do lines[line.value] = line end
            assert(choices[1].description ~= choices[2].description)
            for i = 1, 2 do
                local option = choices[i]
                assert(lines[option.description], "both survivors need a visible description")
                for _, label in ipairs({option.label, option.detail, option.description}) do
                    local line = assert(lines[label])
                    local kind, index = layout.hitTest(game, line.cx, line.cy)
                    assert(kind == "choice" and index == i, label)
                end
            end
        end)
    end)

    register("victory banner names the defeated actor and reserves the wolf insignia", function()
        local story = require("src.story.prologue").create()
        story.panel = nil
        local game = {
            story = story,
            storyClock = 1,
            storyVictoryUntil = 4,
            storyVictoryActor = {prototypeId = "mad_blue_wolf", storyArt = "wolf", bossEmblem = "boss"},
        }
        withPanelView(function(draw)
            local artCalls, _, texts = draw(game)
            local label
            for _, call in ipairs(texts) do
                if call.value:find("已击败", 1, true) then label = call.value end
            end
            assert(label == "已击败狂怒蓝狼", "the wolf banner uses the encounter-owned label")
            local wolfBadge = false
            for _, call in ipairs(artCalls) do
                if call.name == "boss" then wolfBadge = true end
            end
            assert(wolfBadge, "the actor's optional emblem is displayed")

            game.storyVictoryActor = {displayName = "山贼头目", storyArt = "bandit"}
            artCalls, _, texts = draw(game)
            label = nil
            for _, call in ipairs(texts) do
                if call.value:find("已击败", 1, true) then label = call.value end
            end
            assert(label == "已击败山贼头目", "other bosses use their own display name")
            for _, call in ipairs(artCalls) do
                assert(call.name ~= "boss", "non-wolf victories do not show the wolf insignia")
            end
        end)
    end)

    register("town service panels use their own aspect-preserving art and mark disabled selection", function()
        withPanelView(function(draw, images, palette)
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
                game.story.panel = {
                    kind = "shop", context = context, title = "服务", text = "欢迎。",
                    choices = {
                        {id = "unaffordable", label = "商品", detail = "金币不足", enabled = false},
                        {id = "close", label = "离开"},
                    },
                    selected = 1,
                }
                local artCalls, imageCalls, textCalls = draw(game)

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
    end)

    register("inspect panels render their authored local prop art", function()
        withPanelView(function(draw)
            local game = {
                story = {panel = {
                    kind = "inspect",
                    title = "旧箱",
                    text = "木板已经发黑。",
                    inspectArt = {image = "local_crate", scale = 4},
                    choices = {{id = "close", label = "离开"}},
                    selected = 1,
                }},
            }
            local _, imageCalls = draw(game)
            assert(imageCalls[1].name == "local_crate")
            assert(imageCalls[1].sx == 4 and imageCalls[1].sy == 4,
                "panel art and scale come from its authored metadata")
        end)
    end)

    register("travel panels delegate their atlas and route drawing to the map view", function()
        withPanelView(function(draw)
            local game = {
                story = {
                    area = "village",
                    discovered = {},
                    timber = {jobStatus = "not_started"},
                    summary = function()
                        return {location = "索尔比", time = "白昼", deadline = "三日之约"}
                    end,
                    panel = {
                        kind = "map", title = "林地", text = "前往林地。",
                        choices = {{id = "travel", label = "林地", destination = "village_woods"}},
                        selected = 1,
                    },
                },
            }
            local _, imageCalls, textCalls = draw(game)
            assert(imageCalls[1].name == "atlas", "local roads are drawn by the atlas module")
            local title
            for _, call in ipairs(textCalls) do
                if call.value == "林地" then title = true end
            end
            assert(title, "the extracted map panel still draws route choices and title")
        end)
    end)

end
