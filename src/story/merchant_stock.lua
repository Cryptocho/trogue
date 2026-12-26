-- Merchant stock, drag-purchase and quick-sell transactions.
-- Warehouses reuse the player's backpack grid shape so the shop UI can draw
-- both grids with the same cells and footprints.
local ItemDef = require("src.data.definitions.item")

local MerchantStock = {}

-- Standard shop prices for items that can also be sold back by the player.
-- Sell value is half of this price (minimum 1 G).
MerchantStock.BASE_PRICES = {
    weapon_greatsword = 100,
    weapon_dagger = 30,
    weapon_shortsword = 35,
    weapon_battle_axe = 80,
    weapon_spear = 40,
    weapon_mace = 50,
    weapon_longbow = 90,
    weapon_fire_wand = 85,
    weapon_longsword = 65,
    weapon_iron_sword = 70,
    consumable_bandage = 10,
    consumable_health_potion = 28,
    consumable_energy_potion = 25,
    equipment_leather_armor = 48,
    equipment_iron_helmet = 45,
    equipment_chainmail = 110,
}

MerchantStock.SHOPS = {
    blacksmith = {
        id = "blacksmith",
        title = "铁匠铺",
        merchantName = "铁匠",
        art = "shop_blacksmith",
        greeting = "炉火还旺。看中哪件，拖进右边行囊就算成交。",
        stock = {
            {itemId = "equipment_chainmail", price = 110, row = 1, col = 1},
            {itemId = "equipment_iron_helmet", price = 45, row = 1, col = 4},
        },
    },
    tailor = {
        id = "tailor",
        title = "裁缝铺",
        merchantName = "裁缝",
        art = "shop_tailor",
        greeting = "皮甲和绷带都摆在架上，挑好了拖进背包。",
        stock = {
            {itemId = "equipment_leather_armor", price = 48, row = 1, col = 1},
            {itemId = "consumable_bandage", price = 10, row = 1, col = 4},
            {itemId = "consumable_bandage", price = 10, row = 1, col = 5},
            {itemId = "consumable_bandage", price = 10, row = 1, col = 6},
        },
    },
    weapons = {
        id = "weapons",
        title = "武器店",
        merchantName = "店主",
        art = "shop_weapons",
        greeting = "铁剑和长弓都在架上，自己上手挑。",
        stock = {
            {itemId = "weapon_iron_sword", price = 70, row = 1, col = 1},
            {itemId = "weapon_longbow", price = 90, row = 1, col = 3},
        },
    },
    market = {
        id = "market",
        title = "集市",
        merchantName = "商贩",
        art = "shop_market",
        greeting = "绷带和治疗药剂都在这儿，要什么拖进背包就成。",
        stock = {
            {itemId = "consumable_bandage", price = 10, row = 1, col = 1},
            {itemId = "consumable_bandage", price = 10, row = 1, col = 2},
            {itemId = "consumable_bandage", price = 10, row = 1, col = 3},
            {itemId = "consumable_bandage", price = 10, row = 1, col = 4},
            {itemId = "consumable_health_potion", price = 28, row = 2, col = 1},
            {itemId = "consumable_health_potion", price = 28, row = 2, col = 2},
            {itemId = "consumable_health_potion", price = 28, row = 2, col = 3},
        },
    },
    village_smith = {
        id = "village_smith",
        title = "铁匠铺",
        merchantName = "铁匠",
        art = "shop_blacksmith",
        greeting = "炉火早熄了，这些是从火场里抢出来的旧兵器。看中哪件，拖进右边行囊就算成交。",
        stock = {
            {itemId = "weapon_shortsword", price = 35, row = 1, col = 1},
            {itemId = "weapon_spear", price = 40, row = 1, col = 3},
            {itemId = "weapon_mace", price = 50, row = 1, col = 5},
            {itemId = "weapon_iron_sword", price = 70, row = 1, col = 6},
        },
    },
}

local function gridCanPlace(inv, row, col, w, h)
    if type(inv) ~= "table" or type(row) ~= "number" or type(col) ~= "number" then
        return false
    end
    local rows = inv.gridRows or 8
    local cols = inv.gridCols or 10
    if row < 1 or col < 1 or row + h - 1 > rows or col + w - 1 > cols then
        return false
    end
    for r = row, row + h - 1 do
        local slotRow = inv.slots and inv.slots[r]
        for c = col, col + w - 1 do
            if slotRow and slotRow[c] then return false end
        end
    end
    return true
end

MerchantStock.gridCanPlace = gridCanPlace

function MerchantStock.firstFreeSlot(inv, w, h)
    local rows = inv and inv.gridRows or 8
    local cols = inv and inv.gridCols or 10
    for r = 1, rows - h + 1 do
        for c = 1, cols - w + 1 do
            if gridCanPlace(inv, r, c, w, h) then return r, c end
        end
    end
    return nil, nil
end

local function gridPlaceItem(inv, itemId, row, col, w, h)
    if not gridCanPlace(inv, row, col, w, h) then return nil end
    inv.slots = inv.slots or {}
    inv.items = inv.items or {}
    inv.nextKey = inv.nextKey or 1
    local key = inv.nextKey
    inv.nextKey = key + 1
    for r = row, row + h - 1 do
        inv.slots[r] = inv.slots[r] or {}
        for c = col, col + w - 1 do
            inv.slots[r][c] = key
        end
    end
    inv.items[key] = {itemId = itemId, row = row, col = col}
    return key
end

MerchantStock.gridPlaceItem = gridPlaceItem

local function gridRemoveItem(inv, key, def)
    local item = inv.items and inv.items[key]
    if not item then return end
    def = def or ItemDef.builtin[item.itemId]
    if not def then
        inv.items[key] = nil
        return
    end
    for r = item.row, item.row + def.gridHeight - 1 do
        local slotRow = inv.slots and inv.slots[r]
        if slotRow then
            for c = item.col, item.col + def.gridWidth - 1 do
                if slotRow[c] == key then slotRow[c] = nil end
            end
        end
    end
    inv.items[key] = nil
end

function MerchantStock.buildWarehouse(shopId)
    local shop = MerchantStock.SHOPS[shopId]
    if not shop then return nil end
    local warehouse = {
        gridCols = 10, gridRows = 8,
        slots = {}, items = {}, nextKey = 1,
    }
    for r = 1, warehouse.gridRows do warehouse.slots[r] = {} end
    for _, entry in ipairs(shop.stock or {}) do
        local def = assert(ItemDef.builtin[entry.itemId],
            "unknown merchant stock item: " .. tostring(entry.itemId))
        local w, h = def.gridWidth, def.gridHeight
        assert(entry.row >= 1 and entry.col >= 1
            and entry.row + h - 1 <= warehouse.gridRows
            and entry.col + w - 1 <= warehouse.gridCols,
            "merchant stock out of grid bounds: " .. tostring(entry.itemId))
        for r = entry.row, entry.row + h - 1 do
            for c = entry.col, entry.col + w - 1 do
                assert(not warehouse.slots[r][c],
                    "merchant stock overlaps at " .. r .. "," .. c
                        .. " for " .. tostring(entry.itemId))
            end
        end
        local key = warehouse.nextKey
        warehouse.nextKey = key + 1
        for r = entry.row, entry.row + h - 1 do
            for c = entry.col, entry.col + w - 1 do
                warehouse.slots[r][c] = key
            end
        end
        warehouse.items[key] = {
            itemId = entry.itemId, row = entry.row, col = entry.col,
            price = entry.price or 0,
        }
    end
    return warehouse
end

function MerchantStock.ensure(story, shopId)
    if not story or not MerchantStock.SHOPS[shopId] then return nil end
    story.merchantStocks = story.merchantStocks or {}
    if not story.merchantStocks[shopId] then
        story.merchantStocks[shopId] = MerchantStock.buildWarehouse(shopId)
    end
    return story.merchantStocks[shopId]
end

function MerchantStock.itemAt(warehouse, row, col)
    if not warehouse or not row or not col then return nil end
    local slotRow = warehouse.slots and warehouse.slots[row]
    local key = slotRow and slotRow[col]
    if not key then return nil end
    return key, warehouse.items and warehouse.items[key]
end

function MerchantStock.clampTarget(inv, row, col, w, h)
    local rows = inv and inv.gridRows or 8
    local cols = inv and inv.gridCols or 10
    local maxRow = rows - h + 1
    local maxCol = cols - w + 1
    if maxRow < 1 or maxCol < 1 then return nil, nil end
    return math.max(1, math.min(maxRow, math.floor(row + 0.5))),
        math.max(1, math.min(maxCol, math.floor(col + 0.5)))
end

function MerchantStock.validate(story, shopId, inv, itemKey, row, col)
    local shop = MerchantStock.SHOPS[shopId]
    if not shop or not inv then return false, "商店不可用" end
    local warehouse = MerchantStock.ensure(story, shopId)
    local item = warehouse and warehouse.items and warehouse.items[itemKey]
    if not item then return false, "商品已售出" end
    local def = ItemDef.builtin[item.itemId]
    if not def then return false, "未知商品" end
    if (story.gold or 0) < (item.price or 0) then return false, "金币不足" end
    local w, h = def.gridWidth, def.gridHeight
    if row == nil or col == nil then
        row, col = MerchantStock.firstFreeSlot(inv, w, h)
        if not row then return false, "背包放不下" end
    end
    if not gridCanPlace(inv, row, col, w, h) then return false, "背包放不下" end
    return true, nil, row, col, item, def
end

function MerchantStock.buy(story, shopId, inv, itemKey, row, col)
    local ok, reason, targetRow, targetCol, item, def =
        MerchantStock.validate(story, shopId, inv, itemKey, row, col)
    if not ok then return false, reason end
    local newKey = gridPlaceItem(inv, item.itemId, targetRow, targetCol,
        def.gridWidth, def.gridHeight)
    if not newKey then return false, "背包放不下" end
    local warehouse = MerchantStock.ensure(story, shopId)
    gridRemoveItem(warehouse, itemKey, def)
    story.gold = (story.gold or 0) - (item.price or 0)
    return true, nil, {
        itemId = item.itemId, key = newKey,
        row = targetRow, col = targetCol, price = item.price or 0,
    }
end

local RARITY_FALLBACK_PRICES = {
    common = 20, uncommon = 40, rare = 60,
}

function MerchantStock.basePrice(itemId)
    local price = MerchantStock.BASE_PRICES[itemId]
    if price then return price end
    for _, shop in pairs(MerchantStock.SHOPS) do
        for _, entry in ipairs(shop.stock or {}) do
            if entry.itemId == itemId and entry.price then return entry.price end
        end
    end
    local def = ItemDef.builtin[itemId]
    if not def then return 0 end
    return RARITY_FALLBACK_PRICES[def.rarity] or 20
end

function MerchantStock.sellPrice(itemId)
    local def = ItemDef.builtin[itemId]
    if not def or def.type == "quest" then return 0 end
    return math.max(1, math.floor(MerchantStock.basePrice(itemId) / 2))
end

function MerchantStock.validateSell(story, shopId, inv, itemKey)
    local shop = MerchantStock.SHOPS[shopId]
    if not shop or not inv then return false, "商店不可用" end
    local item = inv.items and inv.items[itemKey]
    if not item then return false, "背包里没有这件物品" end
    local def = ItemDef.builtin[item.itemId]
    if not def then return false, "未知物品" end
    if def.type == "quest" then return false, "任务物品不能出售" end
    if not item.row or item.row < 1 or not item.col or item.col < 1 then
        return false, "装备中的物品不能出售"
    end
    local price = MerchantStock.sellPrice(item.itemId)
    if price <= 0 then return false, "这件物品不能出售" end
    local warehouse = MerchantStock.ensure(story, shopId)
    local row, col = MerchantStock.firstFreeSlot(warehouse, def.gridWidth, def.gridHeight)
    if not row then return false, "商店货架已满" end
    return true, nil, row, col, item, def, price, MerchantStock.basePrice(item.itemId)
end

function MerchantStock.sell(story, shopId, inv, itemKey)
    local ok, reason, row, col, item, def, price, basePrice =
        MerchantStock.validateSell(story, shopId, inv, itemKey)
    if not ok then return false, reason end
    local warehouse = MerchantStock.ensure(story, shopId)
    local newKey = gridPlaceItem(warehouse, item.itemId, row, col,
        def.gridWidth, def.gridHeight)
    if not newKey then return false, "商店货架已满" end
    warehouse.items[newKey].price = basePrice
    gridRemoveItem(inv, itemKey, def)
    story.gold = (story.gold or 0) + price
    return true, nil, {
        itemId = item.itemId, key = newKey,
        row = row, col = col, price = price,
    }
end

function MerchantStock.remainingCount(story, shopId)
    local warehouse = MerchantStock.ensure(story, shopId)
    if not warehouse then return 0 end
    local count = 0
    for _ in pairs(warehouse.items or {}) do count = count + 1 end
    return count
end

return MerchantStock
