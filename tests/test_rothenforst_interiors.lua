local Interiors = require("src.story.rothenforst_interiors")
local MerchantStock = require("src.story.merchant_stock")
local Story = require("src.story.prologue")
local Overworld = require("src.story.overworld")
local ItemDef = require("src.data.definitions.item")

local function newInventory()
    local inv = {gridCols = 10, gridRows = 8, slots = {}, items = {}, nextKey = 1}
    for row = 1, inv.gridRows do inv.slots[row] = {} end
    return inv
end

local function countItems(inv)
    local count = 0
    for _ in pairs(inv.items) do count = count + 1 end
    return count
end

local function findStockKey(warehouse, itemId)
    for key, item in pairs(warehouse.items) do
        if item.itemId == itemId then return key, item end
    end
end

local function reachable(mapData, objects, start)
    local blocked = {}
    for _, object in ipairs(objects or {}) do
        if object.solid then blocked[object.y * 100 + object.x] = true end
    end
    local function pass(x, y)
        local row = mapData[y]
        if not row or x < 1 or x > #row then return false end
        if row:sub(x, x) == "#" then return false end
        if blocked[y * 100 + x] then return false end
        return true
    end
    local seen = {[start.y * 100 + start.x] = true}
    local queue = {{x = start.x, y = start.y}}
    local head = 1
    while head <= #queue do
        local cell = queue[head]
        head = head + 1
        for _, delta in ipairs({{1, 0}, {-1, 0}, {0, 1}, {0, -1}}) do
            local nx, ny = cell.x + delta[1], cell.y + delta[2]
            local key = ny * 100 + nx
            if not seen[key] and pass(nx, ny) then
                seen[key] = true
                queue[#queue + 1] = {x = nx, y = ny}
            end
        end
    end
    return seen
end

local function hasApproach(reach, object)
    for dy = -1, 1 do
        for dx = -1, 1 do
            if reach[(object.y + dy) * 100 + object.x + dx] then return true end
        end
    end
    return false
end

return function(register)
    register("shop interiors expose reachable merchant and doorway with blocked furniture", function()
        for areaId, def in pairs(Interiors.areas) do
            local scene = assert(Interiors.buildScene(areaId), "scene must build for " .. areaId)
            assert(#scene.mapData == 16 and #scene.mapData[1] == 16,
                areaId .. " must use a 16x16 tile board")
            assert(scene.mapData[1]:sub(1, 1) == "#" and scene.mapData[16]:sub(1, 1) == "#")
            assert(scene.mapData[16]:sub(8, 9) == "..",
                areaId .. " south doorway must be a two-tile gap")
            for _, rect in ipairs(def.blocked) do
                for y = rect[2], rect[2] + rect[4] - 1 do
                    for x = rect[1], rect[1] + rect[3] - 1 do
                        assert(scene.mapData[y]:sub(x, x) == "#",
                            areaId .. " furniture blocker missing at " .. x .. "," .. y)
                    end
                end
            end
            assert(scene.mapData[def.spawn.y]:sub(def.spawn.x, def.spawn.x) == ".",
                areaId .. " spawn must be on open floor")
            local merchant, exitObject
            for _, object in ipairs(scene.objects) do
                if object.id == Interiors.merchantId then merchant = object end
                if object.id == Interiors.exitId then exitObject = object end
            end
            assert(merchant and merchant.interactive and merchant.solid,
                areaId .. " must contain a solid interactive merchant")
            assert(exitObject and exitObject.interactive and not exitObject.solid,
                areaId .. " must contain an approachable doorway interaction")
            assert(merchant.art == MerchantStock.SHOPS[def.shopId].art,
                areaId .. " merchant art should match its shop definition")
            assert(scene.mapData[merchant.y]:sub(merchant.x, merchant.x) == ".",
                areaId .. " merchant must stand on open floor")
            local reach = reachable(scene.mapData, scene.objects, scene.spawn)
            assert(hasApproach(reach, merchant), areaId .. " merchant needs a reachable approach")
            assert(hasApproach(reach, exitObject), areaId .. " doorway needs a reachable approach")
        end
    end)

    register("interior blockers match painted counter fronts and keep open floor clear", function()
        local blacksmith = assert(Interiors.buildScene("rothenforst_blacksmith"))
        assert(blacksmith.mapData[12]:sub(2, 3) == "..",
            "the floor strip above the timber stack must stay walkable")
        assert(blacksmith.mapData[13]:sub(2, 3) == "##",
            "the timber stack itself must block movement")

        local weapons = assert(Interiors.buildScene("rothenforst_weapons"))
        assert(weapons.mapData[6]:sub(2, 7) == "######",
            "the painted counter base must block the full row")
        assert(weapons.mapData[7]:sub(6, 7) == "..",
            "the floor in front of the counter must stay walkable")
    end)

    register("every merchant stock layout fits the warehouse without overlap", function()
        for shopId, shop in pairs(MerchantStock.SHOPS) do
            local warehouse = assert(MerchantStock.buildWarehouse(shopId), shopId)
            assert(warehouse.gridCols == 10 and warehouse.gridRows == 8)
            local expected = #shop.stock
            local actual = 0
            for _ in pairs(warehouse.items) do actual = actual + 1 end
            assert(actual == expected, shopId .. " must place every listed item")
            for row = 1, warehouse.gridRows do
                for col = 1, warehouse.gridCols do
                    local key = warehouse.slots[row][col]
                    if key then
                        local item = warehouse.items[key]
                        assert(item, shopId .. " has a dangling slot key")
                        local def = ItemDef.builtin[item.itemId]
                        assert(def, shopId .. " references a known item")
                        assert(row >= item.row and row < item.row + def.gridHeight
                            and col >= item.col and col < item.col + def.gridWidth,
                            shopId .. " slot lies outside the item footprint")
                    end
                end
            end
            for key, item in pairs(warehouse.items) do
                local def = ItemDef.builtin[item.itemId]
                for row = item.row, item.row + def.gridHeight - 1 do
                    for col = item.col, item.col + def.gridWidth - 1 do
                        assert(warehouse.slots[row][col] == key,
                            shopId .. " footprint must fill every occupied cell")
                    end
                end
            end
        end
    end)

    register("dragging from a warehouse buys into the exact bag cells and removes stock", function()
        local story = Story.create()
        story.panel = nil
        story.phase = "camp"
        story.gold = 200
        local inv = newInventory()
        local warehouse = MerchantStock.ensure(story, "blacksmith")
        local chainKey, chain = findStockKey(warehouse, "equipment_chainmail")
        assert(chainKey and chain.price == 110)

        local ok, reason, result = MerchantStock.buy(
            story, "blacksmith", inv, chainKey, 3, 4)
        assert(ok, reason)
        assert(story.gold == 90, "purchase must deduct the listed price")
        assert(not warehouse.items[chainKey], "purchased item must leave the warehouse")
        assert(not warehouse.slots[1][1] and not warehouse.slots[2][2],
            "warehouse footprint cells must be cleared")
        local placed = assert(inv.items[result.key])
        assert(placed.itemId == "equipment_chainmail" and placed.row == 3 and placed.col == 4)
        for row = 3, 4 do
            for col = 4, 5 do
                assert(inv.slots[row][col] == result.key,
                    "purchased multi-cell item must occupy its full footprint")
            end
        end

        local helmetKey = findStockKey(warehouse, "equipment_iron_helmet")
        ok, reason, result = MerchantStock.buy(story, "blacksmith", inv, helmetKey)
        assert(ok, reason)
        assert(story.gold == 45 and result.row and result.col)
        assert(MerchantStock.remainingCount(story, "blacksmith") == 0)
        local again, why = MerchantStock.buy(story, "blacksmith", inv, helmetKey)
        assert(not again and why == "商品已售出")
    end)

    register("failed purchases preserve gold, stock and the player's bag", function()
        local story = Story.create()
        story.panel = nil
        story.phase = "camp"
        story.gold = 5
        local inv = newInventory()
        local warehouse = MerchantStock.ensure(story, "market")
        local bandageKey = findStockKey(warehouse, "consumable_bandage")
        local ok, reason = MerchantStock.buy(story, "market", inv, bandageKey, 1, 1)
        assert(not ok and reason == "金币不足")
        assert(story.gold == 5 and warehouse.items[bandageKey] and countItems(inv) == 0)

        story.gold = 200
        inv.slots[1][1] = 1
        inv.items[1] = {itemId = "consumable_bandage", row = 1, col = 1}
        local blacksmith = MerchantStock.ensure(story, "blacksmith")
        local chainKey = findStockKey(blacksmith, "equipment_chainmail")
        ok, reason = MerchantStock.buy(story, "blacksmith", inv, chainKey, 1, 1)
        assert(not ok and reason == "背包放不下")
        assert(story.gold == 200 and blacksmith.items[chainKey] and countItems(inv) == 1)
    end)

    register("cutting room interactions and leaving interiors update the story area", function()
        local story = Story.create()
        story.panel = nil
        story.phase = "camp"
        story.area = "rothenforst"
        for building, areaId in pairs({
            blacksmith = "rothenforst_blacksmith",
            tailor = "rothenforst_tailor",
            weapons = "rothenforst_weapons",
        }) do
            local command = story:interact(building)
            assert(command and command.type == "enter_interior" and command.area == areaId,
                building .. " should enter its interior")
        end
        local shop = story:interact("market_vendor")
        assert(shop and shop.type == "open_shop" and shop.shopId == "market",
            "market vendor should open the market warehouse")
        assert(story:interact("market") == nil, "market scenery is not directly interactive")

        local before = story.timeMinutes
        assert(story:arrive("rothenforst_blacksmith"), "entering an interior takes no travel time")
        assert(story.timeMinutes == before and story.area == "rothenforst_blacksmith")
        local merchant = story:interact("shopkeeper")
        assert(merchant and merchant.type == "open_shop" and merchant.shopId == "blacksmith")
        local exit = story:interact("interior_exit")
        assert(exit and exit.type == "exit_interior")
        assert(story:openMap() == nil, "the world-map panel stays closed inside a house")

        assert(not story:arrive("rothenforst_weapons"),
            "cannot jump straight from one interior to another")
        assert(story:arrive("rothenforst"), "leaving an interior returns to its town")
        assert(story.area == "rothenforst" and story.timeMinutes == before)
    end)

    register("the outdoor market keeps its stall and exposes a vendor interaction", function()
        local scene = Overworld.build({phase = "camp"})
        local market, vendor
        for _, object in ipairs(scene.objects) do
            if object.id == "market" then market = object end
            if object.id == "market_vendor" then vendor = object end
        end
        assert(market and not market.interactive, "market stall should be scenery")
        assert(vendor and vendor.interactive and vendor.solid,
            "market vendor must be an interactive solid NPC beside the stall")
        assert(vendor.label == "集市商贩" and vendor.art == "shop_market")
    end)
end
