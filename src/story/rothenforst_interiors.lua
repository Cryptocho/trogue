-- Enterable Rothenforst shop interiors.
-- Each room is a 256x256 PixelLab top-down scene mapped onto a 16x16 tile
-- board (16 px per tile). The painted doorway sits on row 16, columns 8-9;
-- the player walks through it to return to the town street outside.
local MerchantStock = require("src.story.merchant_stock")

local Interiors = {}

local WIDTH, HEIGHT = 16, 16
local DOOR_COLS = {8, 9}
local DOOR_ROW = 16

local AREAS = {
    rothenforst_blacksmith = {
        id = "rothenforst_blacksmith",
        parent = "rothenforst",
        buildingId = "blacksmith",
        shopId = "blacksmith",
        name = "铁匠铺",
        image = "rothenforst/interior_blacksmith",
        spawn = {x = 8, y = 14},
        returnPos = {x = 322, y = 24},
        merchant = {x = 10, y = 8},
        -- Blocked floor cells from furniture painted into the room. Filled in
        -- with rectangles {x, y, width, height} in tile coordinates.
        blocked = {
            {2, 5, 2, 6},   -- sword rack on the left wall
            {7, 4, 4, 3},   -- stone forge
            {5, 8, 2, 3},   -- anvil and stump
            {7, 8, 1, 1},   -- anvil horn
            {14, 6, 2, 5},  -- workbench
            {2, 13, 2, 3},  -- stacked timber
            {4, 13, 3, 3},  -- coal sacks
            {12, 12, 4, 4}, -- barrels
        },
        objective = "炉火和铁砧都在屋里；与铁匠交谈选购，或从门口离开。",
    },
    rothenforst_tailor = {
        id = "rothenforst_tailor",
        parent = "rothenforst",
        buildingId = "tailor",
        shopId = "tailor",
        name = "裁缝铺",
        image = "rothenforst/interior_tailor",
        spawn = {x = 8, y = 14},
        returnPos = {x = 338, y = 24},
        merchant = {x = 8, y = 8},
        blocked = {
            {7, 4, 4, 3},   -- fabric shelves
            {12, 4, 4, 3},  -- dress forms and mannequins
            {2, 8, 5, 4},   -- cutting table and cloth
            {11, 8, 5, 4},  -- drawers and notions table
            {2, 13, 5, 3},  -- yarn and fabric baskets
            {11, 13, 5, 3}, -- folded cloth bench
        },
        objective = "布料与皮甲摆在屋里；与裁缝交谈选购，或从门口离开。",
    },
    rothenforst_weapons = {
        id = "rothenforst_weapons",
        parent = "rothenforst",
        buildingId = "weapons",
        shopId = "weapons",
        name = "武器店",
        image = "rothenforst/interior_weapons",
        spawn = {x = 8, y = 14},
        returnPos = {x = 354, y = 24},
        merchant = {x = 8, y = 7},
        blocked = {
            {2, 4, 6, 3},   -- counter top and front cabinet
            {12, 4, 4, 2},  -- round shield display
            {2, 7, 4, 4},   -- axe rack
            {14, 6, 2, 5},  -- helmet and armor stand
            {2, 11, 3, 5},  -- spears and barrels
            {14, 13, 2, 3}, -- brazier
        },
        objective = "兵器架上摆满了货品；与店主交谈选购，或从门口离开。",
    },
}

local BUILDING_TO_AREA = {}
for id, def in pairs(AREAS) do
    if def.buildingId then BUILDING_TO_AREA[def.buildingId] = id end
end

Interiors.areas = AREAS
Interiors.width = WIDTH
Interiors.height = HEIGHT
Interiors.exitId = "interior_exit"
Interiors.merchantId = "shopkeeper"
Interiors.marketVendorId = "market_vendor"
Interiors.marketShopId = "market"

function Interiors.isInterior(areaId)
    return type(areaId) == "string" and AREAS[areaId] ~= nil
end

function Interiors.name(areaId)
    local def = AREAS[areaId]
    return def and def.name or nil
end

function Interiors.parent(areaId)
    local def = AREAS[areaId]
    return def and def.parent or nil
end

function Interiors.areaForBuilding(buildingId)
    return BUILDING_TO_AREA[buildingId]
end

function Interiors.isExitTile(areaId, x, y)
    if not AREAS[areaId] then return false end
    if y ~= DOOR_ROW then return false end
    for _, col in ipairs(DOOR_COLS) do
        if x == col then return true end
    end
    return false
end

local function buildMap(def)
    local rows = {}
    for y = 1, HEIGHT do
        local cells = {}
        for x = 1, WIDTH do
            local floor = y >= 4 and y <= 15 and x >= 2 and x <= 15
            local doorway = y == DOOR_ROW and (x == 8 or x == 9)
            cells[x] = (floor or doorway) and "." or "#"
        end
        rows[y] = cells
    end
    for _, rect in ipairs(def.blocked or {}) do
        local x0, y0, w, h = rect[1], rect[2], rect[3], rect[4]
        for y = y0, y0 + h - 1 do
            for x = x0, x0 + w - 1 do
                if rows[y] and rows[y][x] then rows[y][x] = "#" end
            end
        end
    end
    for y = 1, HEIGHT do rows[y] = table.concat(rows[y]) end
    return rows
end

function Interiors.buildScene(areaId)
    local def = AREAS[areaId]
    if not def then return nil end
    local shop = MerchantStock.SHOPS[def.shopId]
    if not shop then return nil end
    return {
        mapData = buildMap(def),
        spawn = {x = def.spawn.x, y = def.spawn.y},
        objects = {
            {
                id = Interiors.merchantId,
                art = shop.art,
                x = def.merchant.x,
                y = def.merchant.y,
                solid = true,
                interactive = true,
                label = shop.merchantName,
            },
            {
                id = Interiors.exitId,
                art = "interior_exit",
                x = 8,
                y = DOOR_ROW,
                visual = {baked = true, pick = {x = -48, y = -48, w = 196, h = 104}},
                solid = false,
                interactive = true,
                entrance = true,
                label = "离开",
            },
        },
        enemies = {},
        items = {},
    }
end

function Interiors.interact(story, id)
    if not story or not AREAS[story.area] then return nil end
    local def = AREAS[story.area]
    if id == Interiors.exitId then
        return {type = "exit_interior"}
    elseif id == Interiors.merchantId then
        return {type = "open_shop", shopId = def.shopId}
    end
    return nil
end

return Interiors
