return function(register)
    register("local prop metadata drives labels and precise fog-aware picking", function()
        local names = {
            "src.ui.skin", "src.ui.story_layout", "src.ui.viewport",
            "src.ui.layout_2k", "src.config", "src.story.rothenforst_interiors",
            "src.ui.story_object_view",
        }
        local previous, previousLove = {}, rawget(_G, "love")
        for _, name in ipairs(names) do previous[name] = package.loaded[name] end

        local labels, arrows = {}, {}
        local skin = {
            PAL = {
                brassHi = {1, 0.8, 0.5}, focus = {0.2, 0.9, 0.3},
                text = {1, 1, 1}, textDim = {0.5, 0.5, 0.5},
                danger = {1, 0, 0},
            },
            getFont = function(size)
                return {getWidth = function(_, value) return #value * size end}
            end,
            drawSoftPlate = function() end,
            drawArt = function(name)
                if name == "dart" then arrows[#arrows + 1] = name end
            end,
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
            ["src.ui.viewport"] = {
                WIDTH = 2560, HEIGHT = 1440, WORLD_SCALE = 5,
                worldScale = function() return 5 end,
            },
            ["src.ui.layout_2k"] = {hitTest = function() end},
            ["src.config"] = {TILE_SIZE = 16},
            ["src.story.rothenforst_interiors"] = {isInterior = function() return false end},
        }
        for name, module in pairs(stubs) do package.loaded[name] = module end
        package.loaded["src.ui.story_object_view"] = nil
        local doorwayLines, doorwayWidths, doorwayColors = {}, {}, {}
        _G.love = {graphics = {
            push = function() end,
            pop = function() end,
            setLineWidth = function(width)
                doorwayWidths[#doorwayWidths + 1] = width
            end,
            setColor = function(r, g, b, a)
                doorwayColors[#doorwayColors + 1] = {r, g, b, a}
            end,
            rectangle = function(mode, x, y, w, h)
                doorwayLines[#doorwayLines + 1] = {mode = mode, x = x, y = y, w = w, h = h}
            end,
        }}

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

            local entrance = {
                id = "oak_entrance", art = "oak_entrance", x = 4, y = 28,
                visual = {baked = true, pick = {x = -300, y = -240, w = 260, h = 280}},
                interactive = true, entrance = true, label = "树洞入口",
            }
            game.story.area, game.currentMapType = "oak_hollow", "oak_hollow"
            game.lastCameraX, game.lastCameraY = 4, 28
            game.storyScene = {objects = {entrance}}
            local doorway = assert(view.doorwayRect(game, entrance))
            assert(doorway.x == 980 and doorway.y == 480
                and doorway.w == 260 and doorway.h == 280,
                "entrance hitbox comes from the authored visual pick at the viewport edge")
            assert(view.pickObject(game, doorway.x + 20, doorway.y + 20) == entrance.id,
                "the painted doorway uses its metadata hitbox")
            assert(view.drawDoorwayHighlight(game, doorway.x + 20, doorway.y + 20, false),
                "the same metadata hitbox drives the doorway hover highlight")
            assert(#doorwayLines == 2 and doorwayLines[1].x == doorway.x
                and doorwayLines[1].y == doorway.y and doorwayLines[1].w == doorway.w
                and doorwayLines[1].h == doorway.h,
                "the outline and click rectangle use identical geometry without labels")
            assert(doorwayWidths[1] > doorwayWidths[2]
                and doorwayColors[1][4] > 0
                and doorwayColors[2][2] > doorwayColors[2][1],
                "a colored inner stroke sits over a contrasting dark outline")
            local beforeBlocked = #doorwayLines
            assert(not view.drawDoorwayHighlight(game, doorway.x + 20, doorway.y + 20, true)
                and #doorwayLines == beforeBlocked,
                "a pointer already claimed by UI draws no doorway border")
            doorwayLines = {}
            assert(view.pickObject(game, doorway.x + doorway.w, doorway.y + 20) == nil
                and not view.drawDoorwayHighlight(game, doorway.x + doorway.w, doorway.y + 20, false),
                "outside pixels neither click nor highlight the doorway")
            assert(view.pickObject(game, 1280, 617) == nil,
                "the entrance nameplate cannot extend its clickable surface")
            local labelEntrance = {
                id = "label_entrance", art = "oak_entrance", x = 6, y = 8,
                visual = {pick = {x = -48, y = -32, w = 96, h = 72}},
                interactive = true, entrance = true, label = "门洞入口",
            }
            game.lastCameraX, game.lastCameraY = 5, 5
            game.storyScene = {objectLabels = true, objects = {labelEntrance}}
            local labelX, labelY = 1360, 870
            assert(view.pickObject(game, labelX, labelY) == nil,
                "the entrance's visible nameplate is outside its doorway click area")
            assert(not view.drawDoorwayHighlight(game, labelX, labelY, false),
                "the entrance label does not receive doorway-outline hover")
            labels, arrows = {}, {}
            view.drawNameplates(game, labelX, labelY)
            assert(labels[1] == labelEntrance.label and #arrows == 0,
                "an entrance nameplate stays visible but does not draw the hover arrow outside the doorway")
            local labelDoorway = assert(view.doorwayRect(game, labelEntrance))
            local doorX, doorY = labelDoorway.x + 20, labelDoorway.y + 20
            assert(view.pickObject(game, doorX, doorY) == labelEntrance.id,
                "the actual entrance doorway remains clickable")
            arrows = {}
            view.drawNameplates(game, doorX, doorY)
            assert(#arrows == 1,
                "the hover arrow still follows the clickable doorway surface")
            game.lastCameraX, game.lastCameraY = 4, 28
            game.storyScene = {objects = {entrance}}
            game.storyAction = {action = "opening", doorId = entrance.id}
            assert(view.pickObject(game, doorway.x + 20, doorway.y + 20) == nil
                and not view.drawDoorwayHighlight(game, doorway.x + 20, doorway.y + 20, false),
                "locked story actions suppress doorway input feedback")
            game.storyAction = nil
            game.shopSession = {}
            assert(not view.drawDoorwayHighlight(game, doorway.x + 20, doorway.y + 20, false),
                "shop overlays suppress doorway feedback")
            game.shopSession = nil
            game.devOverlay = {isOpen = function() return true end}
            assert(not view.drawDoorwayHighlight(game, doorway.x + 20, doorway.y + 20, false),
                "the F1 developer overlay suppresses doorway feedback")
            game.devOverlay = nil
            entrance.hidden = true
            assert(view.pickObject(game, doorway.x + 20, doorway.y + 20) == nil
                and not view.drawDoorwayHighlight(game, doorway.x + 20, doorway.y + 20, false),
                "hidden entrances cannot be clicked or highlighted")
            entrance.hidden, entrance.interactive = false, false
            assert(view.pickObject(game, doorway.x + 20, doorway.y + 20) == nil
                and not view.drawDoorwayHighlight(game, doorway.x + 20, doorway.y + 20, false),
                "noninteractive entrances cannot be clicked or highlighted")
            entrance.interactive = true
            isVisible = false
            assert(view.pickObject(game, doorway.x + 20, doorway.y + 20) == nil
                and not view.drawDoorwayHighlight(game, doorway.x + 20, doorway.y + 20, false),
                "fog hides both the doorway hitbox and its hover feedback")
            isVisible = true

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
        assert(door.visual.openAnimation.image == "oak_door_open"
            and door.visual.openAnimation.frames == 9)
        assert(door.visual.hiddenGround == "oak_seal_wall",
            "hidden wall art is authored alongside the door metadata")
        local entrance = assert(objects.oak_entrance)
        assert(entrance.visual.baked and entrance.visual.pick.x == -300
            and entrance.visual.pick.w == 260 and entrance.visual.pick.h == 280,
            "the baked entrance carries the single screen-space hitbox")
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

    register("Rothenforst interior exits carry their painted doorway hitbox", function()
        local interiors = require("src.story.rothenforst_interiors")
        local scene = assert(interiors.buildScene("rothenforst_blacksmith"))
        local exit
        for _, object in ipairs(scene.objects) do
            if object.id == interiors.exitId then exit = object end
        end
        assert(exit and exit.entrance and exit.visual.baked and exit.visual.pick.x == -48
            and exit.visual.pick.y == -48 and exit.visual.pick.w == 196
            and exit.visual.pick.h == 104,
            "interior hover and click geometry comes from the authored object metadata")
    end)

    register("real Rothenforst shopfront objects share authored click and hover bounds", function()
        local previousLove = rawget(_G, "love")
        local rectangles = {}
        _G.love = {graphics = {
            push = function() end,
            pop = function() end,
            setLineWidth = function() end,
            setColor = function() end,
            rectangle = function(mode, x, y, w, h)
                rectangles[#rectangles + 1] = {mode = mode, x = x, y = y, w = w, h = h}
            end,
        }}
        local ok, err = pcall(function()
            local Overworld = require("src.story.overworld")
            local scene = Overworld.build({area = "village", phase = "camp", overworldSeed = 41})
            local byId = {}
            for _, object in ipairs(scene.objects) do byId[object.id] = object end
            for _, id in ipairs({"blacksmith", "tailor", "weapons"}) do
                assert(byId[id].entrance and byId[id].visual.pick.x == -65
                    and byId[id].visual.pick.y == -110 and byId[id].visual.pick.w == 145
                    and byId[id].visual.pick.h == 155,
                    id .. " is authored as an enterable shopfront")
            end
            assert(not byId.tavern.entrance and not byId.guild.entrance
                and not byId.market.entrance,
                "non-enterable service buildings are not treated as shop doors")
            local shop = assert(byId.blacksmith)
            local visible = true
            local game = {
                currentMapType = "overworld",
                story = {area = "rothenforst"},
                lastCameraX = shop.x, lastCameraY = shop.y,
                storyScene = {objects = {shop}},
                getSystem = function()
                    return {isVisible = function() return visible end}
                end,
            }
            local view = require("src.ui.story_object_view")
            local rect = assert(view.doorwayRect(game, shop))
            assert(rect.x == 1215 and rect.y == 610 and rect.w == 145 and rect.h == 155)
            assert(view.doorwayRect(game, byId.tavern) == nil,
                "ordinary building labels do not gain doorway hitboxes")
            assert(view.pickObject(game, rect.x + 20, rect.y + 20) == shop.id)
            assert(view.drawDoorwayHighlight(game, rect.x + 20, rect.y + 20, false))
            assert(rectangles[1].x == rect.x and rectangles[1].y == rect.y
                and rectangles[1].w == rect.w and rectangles[1].h == rect.h,
                "real object metadata drives the same rendered hover rectangle")
            assert(view.pickObject(game, rect.x + rect.w, rect.y + 20) == nil
                and not view.drawDoorwayHighlight(game, rect.x + rect.w, rect.y + 20, false))
            visible = false
            assert(view.pickObject(game, rect.x + 20, rect.y + 20) == nil
                and not view.drawDoorwayHighlight(game, rect.x + 20, rect.y + 20, false),
                "fog suppresses both shopfront input and hover feedback")
        end)
        _G.love = previousLove
        if not ok then error(err, 0) end
    end)
end
