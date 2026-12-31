return function(register)
    register("local prop metadata drives labels and precise fog-aware picking", function()
        local names = {
            "src.ui.skin", "src.ui.story_layout", "src.ui.viewport",
            "src.ui.layout_2k", "src.config", "src.story.rothenforst_interiors",
            "src.ui.story_object_view",
        }
        local previous, previousLove = {}, rawget(_G, "love")
        for _, name in ipairs(names) do previous[name] = package.loaded[name] end

        local labels = {}
        local skin = {
            PAL = {
                brassHi = {1, 0.8, 0.5}, focus = {1, 1, 0.5},
                text = {1, 1, 1}, textDim = {0.5, 0.5, 0.5},
                danger = {1, 0, 0},
            },
            getFont = function(size)
                return {getWidth = function(_, value) return #value * size end}
            end,
            drawSoftPlate = function() end,
            drawArt = function() end,
            text = function(_, value) labels[#labels + 1] = value end,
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
            ["src.ui.story_layout"] = layout,
            ["src.ui.viewport"] = {WIDTH = 2560, HEIGHT = 1440, worldScale = function() return 5 end},
            ["src.ui.layout_2k"] = {hitTest = function() end},
            ["src.config"] = {TILE_SIZE = 16},
            ["src.story.rothenforst_interiors"] = {isInterior = function() return false end},
        }
        for name, module in pairs(stubs) do package.loaded[name] = module end
        package.loaded["src.ui.story_object_view"] = nil
        _G.love = {graphics = {}}

        local ok, err = pcall(function()
            local view = require("src.ui.story_object_view")
            local isVisible, fogChecks = true, 0
            local object = {
                id = "local_cache", art = "local_crate", x = 6, y = 8,
                interactive = true, label = "旧木箱",
                visual = {scale = 2, pick = {x = -48, y = -32, w = 96, h = 72}},
            }
            local game = {
                currentMapType = "test_area",
                story = {area = "test_area"},
                lastCameraX = 5,
                lastCameraY = 5,
                storyScene = {objectLabels = true, objects = {object}},
                getSystem = function()
                    return {isVisible = function()
                        fogChecks = fogChecks + 1
                        return isVisible
                    end}
                end,
            }

            assert(view.pickObject(game, 1360, 980) == "local_cache",
                "the authored surface works without a central prop ID")
            assert(fogChecks == 1, "picking checks fog once per object")
            assert(view.pickObject(game, 1360, 1000) == nil,
                "the pick rectangle excludes pixels below the authored surface")
            object.label = nil
            assert(view.pickObject(game, 1360, 980) == "local_cache",
                "objects may be clickable without a nameplate")
            view.drawNameplates(game, 0, 0)
            assert(#labels == 0, "a missing optional label does not reach font measurement")
            object.label = "旧木箱"
            fogChecks = 0
            labels = {}
            view.drawNameplates(game, 0, 0)
            assert(labels[1] == "旧木箱" and fogChecks == 1,
                "the area's label and picking visibility share one fog check")

            labels = {}
            isVisible = false
            assert(view.pickObject(game, 1360, 980) == nil,
                "an unseen object cannot be picked through fog")
            view.drawNameplates(game, 0, 0)
            assert(#labels == 0, "an unseen object's nameplate stays hidden")

            isVisible = true
            object.hidden = true
            assert(view.pickObject(game, 1360, 980) == nil,
                "an unrevealed hidden prop cannot be picked")
            labels = {}
            view.drawNameplates(game, 0, 0)
            assert(#labels == 0, "an unrevealed hidden prop has no label")

            local area = require("src.content.areas.oak_hollow.plugin").areas.oak_hollow
            local oakScene = area.buildScene()
            local oakObjects = {}
            for _, authored in ipairs(oakScene.objects) do oakObjects[authored.id] = authored end
            oakObjects.oak_body_1.x, oakObjects.oak_body_1.y = 5, 5
            oakObjects.oak_hidden_door.x, oakObjects.oak_hidden_door.y = 10, 10
            oakObjects.oak_hidden_door.hidden = false
            game.story.area, game.currentMapType = "oak_hollow", "oak_hollow"
            game.lastCameraX, game.lastCameraY = 5, 5
            game.storyScene = oakScene
            isVisible = true
            assert(view.pickObject(game, 1280, 740) == "oak_body_1",
                "the body uses its authored lower pick edge")
            assert(view.pickObject(game, 1680, 1140) == "oak_hidden_door",
                "the door uses its authored lower pick edge")
            assert(view.pickObject(game, 1280, 761) == nil,
                "body clicks stop at the actual metadata boundary")
            assert(view.pickObject(game, 1680, 1161) == nil,
                "door clicks stop below the authored wall surface")
        end)

        for _, name in ipairs(names) do package.loaded[name] = previous[name] end
        _G.love = previousLove
        if not ok then error(err, 0) end
    end)

    register("oak scene authors its visual, reveal, trap, label, and inspect metadata", function()
        local area = require("src.content.areas.oak_hollow.plugin").areas.oak_hollow
        local scene = area.buildScene()
        local objects = {}
        for _, object in ipairs(scene.objects) do objects[object.id] = object end

        assert(scene.objectLabels)
        assert(objects.hatchet.visual.scale == 2 and objects.bundle.visual.scale == 2)
        local body = assert(objects.oak_body_1)
        assert(body.visual.scale == 3 and body.visual.shadow.width == 64
            and body.visual.pick.w == 96 and body.label == "村民尸体")
        local door = assert(objects.oak_hidden_door)
        assert(door.hidden and door.searchReveal.label == "石门"
            and door.searchReveal.unit == "道" and door.searchReveal.cue == "door")
        assert(door.visual.scale == 5 and door.visual.shadow == false
            and door.visual.pick.w == 160)
        for _, trap in ipairs(scene.traps) do assert(trap.art == "oak_trap") end

        assert(area.interactions.oak_hidden_door.inspectArt.image == "oak_door")
        assert(area.interactions.oak_body_1.inspectArt.image == "oak_body")
        local story = {}
        area.interactions.oak_body_1.choices[1].onChoose(story, {}, {
            scene = scene,
            giveItems = function() return false, "no_space" end,
        })
        assert(story.panel.inspectArt.image == "oak_body"
            and story.panel.inspectArt.scale == 5,
            "the local callback result panel owns its inspection image")
    end)
end
