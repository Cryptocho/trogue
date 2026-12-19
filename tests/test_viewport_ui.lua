-- Fixed authored 2K composition with one centered aspect-fit presentation transform.
local Viewport = require("src.ui.viewport")
local Layout = require("src.ui.layout_2k")
local GameHUD = require("src.ui.game_hud")
local InventoryUI = require("src.systems.inventory_ui")
local CharacterModal = require("src.ui.character_modal")

local function assertTrue(value, message)
    if not value then error(message or "expected true", 2) end
end

local function assertEqual(actual, expected, message)
    if actual ~= expected then
        error((message or "value differs") .. ": expected " .. tostring(expected)
            .. ", got " .. tostring(actual), 2)
    end
end

return function(register)
    register("world scale is a fixed 5x at the native canvas", function()
        assertEqual(Viewport.worldScale(2560, 1440), 5, "world scale at 2560x1440")
    end)

    register("camera follows the actor's interpolated tile without clamping either axis", function()
        local Coordinates = require("src.core.coordinates")
        local position = {x = 30, y = 24}
        local tween = {active = true}
        for _, visual in ipairs({
            {x = 8, y = 12}, {x = 29.25, y = 23.5}, {x = 30, y = 24},
        }) do
            tween.visualX, tween.visualY = visual.x, visual.y
            local cameraX, cameraY = Viewport.cameraPosition(position, tween)
            assertEqual(cameraX, visual.x, "camera x follows the rendered actor position")
            assertEqual(cameraY, visual.y, "camera y follows the rendered actor position")
            local offsetX, offsetY = Coordinates.cameraOffsets(
                cameraX, cameraY, Viewport.WIDTH, Viewport.HEIGHT, Viewport.WORLD_SCALE
            )
            local centerX, centerY = Coordinates.projectWorldPoint(
                (visual.x - 1) * Coordinates.TILE_SIZE + Coordinates.TILE_SIZE / 2,
                (visual.y - 1) * Coordinates.TILE_SIZE + Coordinates.TILE_SIZE / 2,
                offsetX, offsetY, Viewport.WORLD_SCALE
            )
            assertEqual(centerX, 1280, "actor tile remains centered horizontally")
            assertEqual(centerY, 720, "actor tile remains centered vertically")
        end
        tween.active = false
        local cameraX, cameraY = Viewport.cameraPosition(position, tween)
        assertEqual(cameraX, position.x, "idle camera uses logical position")
        assertEqual(cameraY, position.y, "idle camera uses logical position")
    end)

    register("presentation maps native 2K to an exact identity", function()
        local transform = Viewport.presentation(2560, 1440)
        assertEqual(transform.scale, 1)
        assertEqual(transform.x, 0)
        assertEqual(transform.y, 0)
        assertEqual(transform.width, 2560)
        assertEqual(transform.height, 1440)
        local x, y = Viewport.toLogical(1280, 720, 2560, 1440)
        assertEqual(x, 1280)
        assertEqual(y, 720)
    end)

    register("presentation fits 1080p and larger 16:9 drawables uniformly", function()
        local hd = Viewport.presentation(1920, 1080)
        assertEqual(hd.scale, 0.75)
        assertEqual(hd.x, 0)
        assertEqual(hd.y, 0)
        local x, y = Viewport.toLogical(960, 540, 1920, 1080)
        assertEqual(x, 1280)
        assertEqual(y, 720)

        local larger = Viewport.presentation(3840, 2160)
        assertEqual(larger.scale, 1.5)
        assertEqual(larger.x, 0)
        assertEqual(larger.y, 0)
        x, y = Viewport.toLogical(1920, 1080, 3840, 2160)
        assertEqual(x, 1280)
        assertEqual(y, 720)
    end)

    register("non-16:9 drawables center bars and reject every bar pointer", function()
        local transform = Viewport.presentation(1600, 1200)
        assertEqual(transform.scale, 0.625)
        assertEqual(transform.x, 0)
        assertEqual(transform.y, 150)
        assertEqual(transform.width, 1600)
        assertEqual(transform.height, 900)
        local x, y = Viewport.toLogical(800, 600, 1600, 1200)
        assertEqual(x, 1280)
        assertEqual(y, 720)
        x, y = Viewport.toLogical(800, 149.999, 1600, 1200)
        assertEqual(x, nil, "top bar rejects pointer")
        assertEqual(y, nil)
        x, y = Viewport.toLogical(800, 1050, 1600, 1200)
        assertEqual(x, nil, "bottom bar rejects pointer")
        assertEqual(y, nil)
    end)

    register("draw scopes the unchanged 2K composition inside the centered drawable", function()
        local operations = {}
        local env = {}
        for key, value in pairs(_G) do env[key] = value end
        env.love = {
            graphics = {
                getDimensions = function() return 1600, 1200 end,
                push = function(mode) operations[#operations + 1] = {"push", mode} end,
                pop = function() operations[#operations + 1] = {"pop"} end,
                origin = function() operations[#operations + 1] = {"origin"} end,
                clear = function() operations[#operations + 1] = {"clear"} end,
                setScissor = function(...)
                    operations[#operations + 1] = {"scissor", ...}
                end,
                translate = function(x, y) operations[#operations + 1] = {"translate", x, y} end,
                scale = function(value) operations[#operations + 1] = {"scale", value} end,
            },
            mouse = {getPosition = function() return 800, 100 end},
        }
        local game = assert(loadfile("src/main.lua", "t", env))()
        game.world = {
            query = function() return {} end,
            getSystem = function() return nil end,
        }
        game.gameState = "gameover" -- no gameplay HUD/feedback dependencies
        env.love.draw()
        assertEqual(game.lastWorldWidth, 2560, "composition remains native 2K")
        assertEqual(game.lastWorldHeight, 1440)
        assertEqual(game.lastWorldScale, 5, "world zoom remains 5x")
        local expected = {push = false, clear = false, scissor = false,
            translate = false, scale = false}
        for _, op in ipairs(operations) do
            if op[1] == "push" and op[2] == "all" then expected.push = true end
            if op[1] == "clear" then expected.clear = true end
            if op[1] == "scissor" and op[2] == 0 and op[3] == 150
                and op[4] == 1600 and op[5] == 900 then
                expected.scissor = true
            end
            if op[1] == "translate" and op[2] == 0 and op[3] == 150 then
                expected.translate = true
            end
            if op[1] == "scale" and op[2] == 0.625 then expected.scale = true end
        end
        assertTrue(expected.push and expected.clear and expected.scissor
            and expected.translate and expected.scale,
            "letterbox bars are cleared and the full authored composition is clipped")
    end)

    register("ui scale is a fixed 2x art pixel", function()
        assertEqual(Viewport.uiScale(2560, 1440), 2, "ui scale at 2560x1440")
        assertEqual(Layout.UI_ART, 2, "layout art pixel")
    end)

    register("HUD, backpack and character panel share the layout module", function()
        local hud = GameHUD.getLayoutBounds(2560, 1440)
        assertEqual(hud.console.x, Layout.CONSOLE.x, "hud console x")
        assertEqual(hud.console.y, Layout.CONSOLE.y, "hud console y")
        assertEqual(hud.hotbar.w, Layout.HOTBAR.w, "hud hotbar width")
        assertEqual(hud.boss.w, Layout.BOSS.w, "hud boss width")
        assertEqual(hud.dock.x, Layout.DOCK.x, "hud dock x")

        local bag = InventoryUI.getLayoutBounds(2560, 1440)
        assertEqual(bag.x, Layout.DOCK.x, "bag dock x")
        assertEqual(bag.y, Layout.DOCK.y, "bag dock y")
        assertEqual(bag.width, Layout.DOCK.w, "bag dock width")
        assertEqual(bag.height, Layout.DOCK.h, "bag dock height")
        assertEqual(bag.slotSize, Layout.CELL, "bag slot size")
        local first = Layout.bagCell(1, 1)
        assertEqual(bag.grid.x, first.x, "bag grid origin x")
        assertEqual(bag.grid.y, first.y, "bag grid origin y")

        local modal = CharacterModal.getLayoutBounds(2560, 1440)
        assertEqual(modal.panel.x, Layout.DOCK.x, "k panel dock x")
        assertEqual(modal.panel.w, Layout.DOCK.w, "k panel dock width")
    end)

    register("every drawn surface stays inside the canvas", function()
        for _, name in ipairs({"CONSOLE", "STATUS", "VITALS", "HOTBAR", "HOTBAR_LABEL",
            "BADGE", "BOSS", "OBJECTIVE", "LOG", "INSPECT", "DOCK", "END_CARD"}) do
            local rect = Layout[name]
            assertTrue(rect.x >= 0 and rect.y >= 0, name .. " origin inside canvas")
            assertTrue(rect.x + rect.w <= Layout.W, name .. " right edge inside canvas")
            assertTrue(rect.y + rect.h <= Layout.H, name .. " bottom edge inside canvas")
        end
    end)

    register("the persistent HUD never covers the visible field", function()
        assertEqual(#Layout.violations(), 0, "layout violations")
        for _, name in ipairs({"CONSOLE", "STATUS", "VITALS", "HOTBAR", "BADGE", "BOSS",
            "OBJECTIVE", "LOG", "INSPECT"}) do
            local rect = Layout[name]
            local overlaps = rect.x < Layout.FOG.x + Layout.FOG.w
                and Layout.FOG.x < rect.x + rect.w
                and rect.y < Layout.FOG.y + Layout.FOG.h
                and Layout.FOG.y < rect.y + rect.h
            assertTrue(not overlaps, name .. " must not intersect the fog field")
        end
    end)

    register("no UI module still scales itself by the window", function()
        local hud = GameHUD.getLayoutBounds(2560, 1440)
        assertEqual(hud.scale, Layout.UI_ART, "hud scale is the art pixel, not a window ratio")
        local bag = InventoryUI.getLayoutBounds(2560, 1440)
        assertEqual(bag.scale, Layout.UI_ART, "bag scale is the art pixel")
    end)
end