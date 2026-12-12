-- Fixed 2560x1440 composition rules. Pure data: no window, no love.
local Layout = require("src.ui.layout_2k")

local function assertTrue(value, message)
    if not value then error(message or "expected true", 2) end
end

local function assertEqual(actual, expected, message)
    if actual ~= expected then
        error((message or "value differs") .. ": expected " .. tostring(expected)
            .. ", got " .. tostring(actual), 2)
    end
end

local function overlaps(a, b)
    return a.x < b.x + b.w and b.x < a.x + a.w and a.y < b.y + b.h and b.y < a.y + a.h
end

local function insideCanvas(r)
    return r.x >= 0 and r.y >= 0 and r.x + r.w <= Layout.W and r.y + r.h <= Layout.H
end

local PERSISTENT = {"CONSOLE", "STATUS", "VITALS", "HP_BAR", "MP_BAR", "HOTBAR",
    "HOTBAR_LABEL", "BADGE", "BOSS", "OBJECTIVE", "LOG", "INSPECT"}

return function(register)
    register("2K layout is the single native canvas", function()
        assertEqual(Layout.W, 2560, "canvas width")
        assertEqual(Layout.H, 1440, "canvas height")
        assertEqual(Layout.TILE, 80, "world tile")
        assertEqual(Layout.WORLD_SCALE, 5, "world scale")
        assertEqual(Layout.UI_ART, 2, "ui art pixel")
        assertEqual(Layout.ICON_ART, 32, "icon art size")
    end)

    register("fog field and player zones match the 5x world grid", function()
        assertEqual(Layout.FOG.x, 680, "fog left")
        assertEqual(Layout.FOG.y, 120, "fog top")
        assertEqual(Layout.FOG.w, 1200, "fog width")
        assertEqual(Layout.FOG.h, 1200, "fog height")
        assertEqual(Layout.PLAYER_TILE.x, 1240, "player tile left")
        assertEqual(Layout.PLAYER_TILE.y, 680, "player tile top")
        assertEqual(Layout.NINE.w, 720, "9x9 width")
        assertEqual(Layout.NINE.x + Layout.NINE.w / 2, 1280, "9x9 centred on the player")
    end)

    register("no persistent HUD rect intersects the visible fog field", function()
        for _, name in ipairs(PERSISTENT) do
            local rect = Layout[name]
            assertTrue(rect ~= nil, name .. " exists")
            assertTrue(not overlaps(rect, Layout.FOG),
                name .. " must stay outside the fog field")
            assertTrue(insideCanvas(rect), name .. " must stay inside the canvas")
        end
        assertEqual(#Layout.violations(), 0, "layout violations")
    end)

    register("inspection and side text leave room for a full lateral step of camera lag", function()
        local field = {x = Layout.FOG.x - Layout.TILE, y = Layout.FOG.y,
            w = Layout.FOG.w + 2 * Layout.TILE, h = Layout.FOG.h}
        for _, box in ipairs({Layout.OBJECTIVE, Layout.LOG, Layout.INSPECT, Layout.SKILL_HINT}) do
            assertTrue(not overlaps(box, field), "side text intersects the moving field")
        end
        assertTrue(Layout.BOSS.y + Layout.BOSS.h <= field.y - 40,
            "leave the first visible row's tall wolf silhouette clear")
    end)

    register("console keeps a real outer bottom margin", function()
        local bottom = Layout.CONSOLE.y + Layout.CONSOLE.h
        assertTrue(Layout.H - bottom >= 8,
            "console bottom margin must be at least 8 px, got " .. tostring(Layout.H - bottom))
    end)

    register("hotbar cells and their label strip never share pixels", function()
        assertEqual(Layout.HOTBAR.w, 5 * Layout.CELL + 4 * 8, "hotbar width")
        for index = 1, 5 do
            local slot = Layout.hotbarSlot(index)
            assertEqual(slot.w, Layout.CELL, "slot size")
            assertTrue(slot.x >= Layout.HOTBAR.x, "slot inside hotbar")
            assertTrue(slot.x + slot.w <= Layout.HOTBAR.x + Layout.HOTBAR.w, "slot inside hotbar")
            assertTrue(Layout.HOTBAR_LABEL.y + Layout.HOTBAR_LABEL.h <= slot.y,
                "label strip must end above the well")
            assertTrue(Layout.HOTBAR_LABEL.h >= 20, "label strip fits a 20 px number")
        end
    end)

    register("status slots hold a 64 px icon with a full well", function()
        for index = 1, Layout.STATUS_MAX do
            local slot = Layout.statusSlot(index)
            assertEqual(slot.w, 64, "status icon size")
            assertTrue(slot.x >= Layout.STATUS.x, "status slot inside its area")
            assertTrue(slot.x + slot.w <= Layout.STATUS.x + Layout.STATUS.w,
                "status slot inside its area")
        end
    end)

    register("the right dock never covers the player 9x9", function()
        assertTrue(not overlaps(Layout.DOCK, Layout.NINE), "dock must not touch the 9x9")
        assertTrue(insideCanvas(Layout.DOCK), "dock inside the canvas")
        assertTrue(insideCanvas(Layout.END_CARD), "end card inside the canvas")
    end)

    register("all six skills fit the K page without scrolling", function()
        local last = Layout.skillRow(6)
        assertTrue(last.y + last.h <= Layout.K.footer.y,
            "sixth skill row must end above the footer")
        for index = 1, 6 do
            local row = Layout.skillRow(index)
            local action = Layout.skillAction(index)
            assertTrue(action.x >= row.x and action.x + action.w <= row.x + row.w,
                "skill action inside its row")
            assertTrue(row.x >= Layout.DOCK.x and row.y >= Layout.DOCK.y
                and row.x + row.w <= Layout.DOCK.x + Layout.DOCK.w
                and row.y + row.h <= Layout.DOCK.y + Layout.DOCK.h, "row inside the dock")
        end
    end)

    register("bag grid matches the declared grid and stays in the dock", function()
        assertEqual(Layout.BAG.cols, 10, "bag columns")
        assertEqual(Layout.BAG.rows, 8, "bag rows")
        local last = Layout.bagCell(Layout.BAG.rows, Layout.BAG.cols)
        assertTrue(last.x + last.w <= Layout.DOCK.x + Layout.DOCK.w - Layout.DOCK_PAD,
            "last bag cell inside the dock")
        assertTrue(last.y + last.h <= Layout.BAG.summaryHeader.y,
            "bag grid ends above the summary block")
        for _, slotId in ipairs({"main_hand", "off_hand", "armor", "helmet"}) do
            local socket = Layout.equipSocket(slotId)
            assertTrue(socket ~= nil, slotId .. " socket exists")
            assertEqual(socket.w, Layout.CELL, "socket size")
        end
    end)

    register("hit testing resolves the same rects the layout draws", function()
        local cell = Layout.bagCell(3, 4)
        local kind, row, col = Layout.hitTest(cell.x + 10, cell.y + 10, "bag")
        assertEqual(kind, "bag_cell", "bag hit kind")
        assertEqual(row, 3, "bag hit row")
        assertEqual(col, 4, "bag hit col")
        local slot = Layout.hotbarSlot(2)
        local hotbarKind, index = Layout.hitTest(slot.x + 10, slot.y + 10, "hud")
        assertEqual(hotbarKind, "hotbar", "hotbar hit kind")
        assertEqual(index, 2, "hotbar hit index")
        local action = Layout.skillAction(5)
        local skillKind, skillIndex = Layout.hitTest(action.x + 5, action.y + 5, "k")
        assertEqual(skillKind, "skill_action", "skill hit kind")
        assertEqual(skillIndex, 5, "skill hit index")
        assertEqual(Layout.hitTest(1280, 720, "hud"), nil, "world centre is not a HUD target")
    end)
end
