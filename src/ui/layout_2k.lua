-- Fixed 2560x1440 composition. Pure data + pure functions: no love dependency,
-- so the headless test runner can assert every rule without a window.
--
-- World contract (owned by the platform): scale 5, tile 80 px, camera centred
-- on the player tile. Player tile = 1240..1320 x 680..760, fog field (15x15,
-- chebyshev 7) = 680..1880 x 120..1320. Everything below is expressed in
-- screen pixels at that one native canvas; there is no other layout.
local Layout = {}
local Trees = require("src.data.skill_trees")
local Viewport = require("src.ui.viewport")

-- Compatibility aliases; viewport owns the native canvas and render scales.
Layout.W = Viewport.WIDTH
Layout.H = Viewport.HEIGHT
Layout.TILE = 80
Layout.WORLD_SCALE = Viewport.WORLD_SCALE
Layout.UI_ART = Viewport.UI_SCALE
Layout.ICON_ART = 32         -- every UI icon is 32x32 art, drawn at 2x = 64 px
Layout.CELL = 72             -- one slot/cell on screen
Layout.CELL_GAP = 4

-- ---------------------------------------------------------------- world zones
local function rect(x, y, w, h) return {x = x, y = y, w = w, h = h} end

Layout.PLAYER_TILE = rect(1240, 680, 80, 80)
Layout.FOG = rect(680, 120, 1200, 1200)        -- 15x15 visible field
Layout.NINE = rect(920, 360, 720, 720)         -- 9x9 around the player
Layout.BAND_LEFT = rect(0, 0, 680, 1440)       -- never shows visible tiles
Layout.BAND_RIGHT = rect(1880, 0, 680, 1440)
Layout.BAND_TOP = rect(0, 0, 2560, 120)
Layout.BAND_BOTTOM = rect(0, 1320, 2560, 120)

-- ---------------------------------------------------------------- persistent HUD
-- No persistent rect may intersect Layout.FOG.
Layout.CONSOLE = rect(388, 1320, 1784, 112)
Layout.BADGE = rect(472, 1338, 156, 80)
Layout.VITALS = rect(650, 1342, 288, 72)
Layout.HP_BAR = rect(650, 1342, 288, 32)
Layout.MP_BAR = rect(650, 1382, 288, 32)
Layout.HOTBAR = rect(964, 1350, 632, 72)
Layout.HOTBAR_LABEL = rect(964, 1330, 632, 20)
Layout.STATUS = rect(1622, 1330, 312, 92)
Layout.BAG_HINT = rect(1956, 1338, 132, 80)
-- A wolf at the top edge extends 40 px above the visible field.
Layout.BOSS = rect(880, 4, 800, 76)
Layout.OBJECTIVE = rect(40, 36, 540, 88)
-- Leave room on both sides for a full horizontal step of camera lag.
Layout.LOG = rect(40, 1064, 552, 254)
Layout.INSPECT = rect(1968, 36, 552, 388)
Layout.SKILL_HINT = rect(1968, 1088, 552, 196)

Layout.LOG_LINES = 7
Layout.LOG_LINE_H = 34
Layout.STATUS_MAX = 3

-- ---------------------------------------------------------------- modals
-- The right dock may overlap the fog field, never Layout.NINE.
Layout.DOCK = rect(1666, 8, 884, 1312)
Layout.DOCK_TITLE_H = 64
Layout.DOCK_PAD = 24
Layout.END_CARD = rect(856, 460, 848, 520)

-- K: a full page per weapon; tree positions and tabs are authored with each
-- plugin, while the character sheet shares the same binding.
Layout.K = {
    body = rect(1736, 112, 784, 1136),
    tabs = {
        attributes = rect(2260, 108, 236, 68),
    },
    attrHeader = rect(1748, 240, 336, 32),
    attrRow0 = rect(1748, 300, 336, 64),
    derivedHeader = rect(2140, 240, 360, 32),
    derivedRow0 = rect(2140, 310, 360, 66),
    statusHeader = rect(1748, 950, 740, 32),
    statusRow0 = rect(1748, 1004, 740, 42),
    equipHeader = rect(1748, 670, 740, 32),
    equipRow0 = rect(1748, 734, 740, 46),
    skillAction = rect(2212, 1152, 276, 68),
    footer = rect(1736, 1256, 764, 40),
}

Layout.K.nodes = {}
for _, treeId in ipairs(Trees.order) do
    local treeLayout = Trees.layouts[treeId]
    Layout.K.tabs[treeId] = rect(treeLayout.tab.x, treeLayout.tab.y, treeLayout.tab.w, treeLayout.tab.h)
    local nodes = {}
    for index, point in ipairs(treeLayout.nodes) do
        nodes[index] = rect(point.x, point.y, 136, 108)
    end
    Layout.K.nodes[treeId] = nodes
end

-- Backpack (same dock)
Layout.BAG = {
    portrait = rect(1736, 112, 160, 160),
    socket0 = rect(1920, 160, 72, 72),
    socketLabel0 = rect(1920, 238, 72, 28),
    stats0 = rect(2240, 132, 280, 34),
    grid = rect(1750, 296, 756, 604),
    gridOrigin = {x = 1750, y = 296},
    cols = 10,
    rows = 8,
    summaryHeader = rect(1736, 940, 784, 32),
    summaryRow0 = rect(1736, 980, 784, 44),
    footer = rect(1736, 1256, 784, 40),
}

-- Merchant warehouse overlay: the shop grid mirrors the player's bag dock on
-- the left, while the real backpack dock stays on the right for drag-to-buy.
Layout.SHOP = {
    dock = rect(40, 8, 884, 1312),
    grid = rect(124, 296, 756, 604),
    gridOrigin = {x = 124, y = 296},
    cols = 10,
    rows = 8,
    info = rect(944, 96, 700, 1140),
    leave = rect(1056, 1248, 480, 80),
}

-- ---------------------------------------------------------------- accessors
function Layout.hotbarSlot(index)
    index = math.max(1, math.min(8, math.floor(index or 1)))
    return rect(Layout.HOTBAR.x + (index - 1) * (Layout.CELL + 8), Layout.HOTBAR.y,
        Layout.CELL, Layout.CELL)
end

function Layout.statusSlot(index)
    index = math.max(1, math.min(Layout.STATUS_MAX + 1, math.floor(index or 1)))
    return rect(Layout.STATUS.x + 4 + (index - 1) * (Layout.CELL + 8),
        Layout.HOTBAR.y + 4, Layout.ICON_ART * 2, Layout.ICON_ART * 2)
end

function Layout.bagCell(row, col)
    row = math.max(1, math.min(Layout.BAG.rows, math.floor(row or 1)))
    col = math.max(1, math.min(Layout.BAG.cols, math.floor(col or 1)))
    return rect(Layout.BAG.gridOrigin.x + (col - 1) * (Layout.CELL + Layout.CELL_GAP),
        Layout.BAG.gridOrigin.y + (row - 1) * (Layout.CELL + Layout.CELL_GAP),
        Layout.CELL, Layout.CELL)
end

function Layout.shopCell(row, col)
    row = math.max(1, math.min(Layout.SHOP.rows, math.floor(row or 1)))
    col = math.max(1, math.min(Layout.SHOP.cols, math.floor(col or 1)))
    return rect(Layout.SHOP.gridOrigin.x + (col - 1) * (Layout.CELL + Layout.CELL_GAP),
        Layout.SHOP.gridOrigin.y + (row - 1) * (Layout.CELL + Layout.CELL_GAP),
        Layout.CELL, Layout.CELL)
end

local SOCKET_ORDER = {"main_hand", "off_hand", "armor", "helmet"}
function Layout.equipSocket(slotId)
    for index, id in ipairs(SOCKET_ORDER) do
        if id == slotId then
            local base = Layout.BAG.socket0
            return rect(base.x + (index - 1) * 168, base.y, Layout.CELL, Layout.CELL)
        end
    end
    return nil
end

function Layout.attributeRow(index)
    index = math.max(1, math.min(5, math.floor(index or 1)))
    local base = Layout.K.attrRow0
    return rect(base.x, base.y + (index - 1) * base.h, base.w, base.h)
end

function Layout.attributePlus(index)
    local row = Layout.attributeRow(index)
    return rect(row.x + 280, row.y + 10, 44, 44)
end

function Layout.derivedRow(index)
    index = math.max(1, math.min(8, math.floor(index or 1)))
    local base = Layout.K.derivedRow0
    local column = (index - 1) % 2
    local line = math.floor((index - 1) / 2)
    return rect(base.x + column * 172, base.y + line * base.h, 160, base.h)
end

-- ---------------------------------------------------------------- hit testing
local function inside(r, x, y)
    return r and x >= r.x and x < r.x + r.w and y >= r.y and y < r.y + r.h
end

Layout.inside = inside

-- state: "hud" | "k" | "bag" | "end"
function Layout.hitTest(x, y, state, page)
    state = state or "hud"
    if state == "end" then
        return inside(Layout.END_CARD, x, y) and "end_card" or nil
    end
    if state == "k" or state == "bag" then
        if not inside(Layout.DOCK, x, y) then return nil end
        if state == "k" then
            for id, tab in pairs(Layout.K.tabs) do
                if inside(tab, x, y) then return "tab", id end
            end
            if page == "attributes" then
                for index = 1, 5 do
                    if inside(Layout.attributePlus(index), x, y) then return "attr_plus", index end
                end
            else
                if inside(Layout.K.skillAction, x, y) then return "skill_action" end
                for index, node in ipairs(Layout.K.nodes[page or Trees.order[1]]) do
                    if inside(node, x, y) then return "skill_node", index end
                end
            end
            if inside(Layout.K.footer, x, y) then return "k_footer" end
            return "dock"
        end
        for index, id in ipairs(SOCKET_ORDER) do
            if inside(Layout.equipSocket(id), x, y) then return "equip_socket", id end
        end
        for row = 1, Layout.BAG.rows do
            for col = 1, Layout.BAG.cols do
                if inside(Layout.bagCell(row, col), x, y) then return "bag_cell", row, col end
            end
        end
        if inside(Layout.BAG.footer, x, y) then return "bag_footer" end
        return "dock"
    end
    if inside(Layout.CONSOLE, x, y) then
        if inside(Layout.HOTBAR, x, y) or inside(Layout.HOTBAR_LABEL, x, y) then
            for index = 1, 8 do
                local slot = Layout.hotbarSlot(index)
                if x >= slot.x and x < slot.x + slot.w then return "hotbar", index end
            end
        end
        if inside(Layout.STATUS, x, y) then return "status" end
        if inside(Layout.VITALS, x, y) then return "vitals" end
        if inside(Layout.BADGE, x, y) then return "badge" end
        if inside(Layout.BAG_HINT, x, y) then return "bag_hint" end
        return "console"
    end
    if inside(Layout.BOSS, x, y) then return "boss" end
    if inside(Layout.OBJECTIVE, x, y) then return "objective" end
    if inside(Layout.LOG, x, y) then return "log" end
    if inside(Layout.INSPECT, x, y) then return "inspect" end
    return nil
end

-- ---------------------------------------------------------------- rules
-- Used by the headless tests and by the capture audit.
function Layout.violations()
    local out = {}
    local function add(name, r, zone, label)
        if inside(r, zone.x, zone.y)
            or inside(zone, r.x, r.y)
            or (r.x < zone.x + zone.w and zone.x < r.x + r.w
                and r.y < zone.y + zone.h and zone.y < r.y + r.h) then
            out[#out + 1] = name .. " intersects " .. label
        end
    end
    add("console", Layout.CONSOLE, Layout.FOG, "fog field")
    add("status", Layout.STATUS, Layout.FOG, "fog field")
    add("vitals", Layout.VITALS, Layout.FOG, "fog field")
    add("hotbar", Layout.HOTBAR, Layout.FOG, "fog field")
    add("badge", Layout.BADGE, Layout.FOG, "fog field")
    add("boss", Layout.BOSS, Layout.FOG, "fog field")
    add("objective", Layout.OBJECTIVE, Layout.FOG, "fog field")
    add("log", Layout.LOG, Layout.FOG, "fog field")
    add("inspect", Layout.INSPECT, Layout.FOG, "fog field")
    add("hotbar labels", Layout.HOTBAR_LABEL, Layout.FOG, "fog field")
    add("hover detail", Layout.SKILL_HINT, Layout.FOG, "fog field")
    add("backpack hint", Layout.BAG_HINT, Layout.FOG, "fog field")
    add("dock", Layout.DOCK, Layout.NINE, "player 9x9")
    return out
end

return Layout
