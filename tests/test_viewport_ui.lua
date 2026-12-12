-- Fixed 2K viewport contract. The product has exactly one native canvas:
-- 2560x1440 at world scale 5. There is no 320/640 mode and no resize path.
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
