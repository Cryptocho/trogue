local ItemDef = require("src.data.definitions.item")
local SkillTrees = require("src.data.skill_trees")
local Coordinates = require("src.core.coordinates")

local InventorySystem = {
    priority = 2,
    name = "InventorySystem",
}

function InventorySystem:init(world)
    self.world = world
    self.events = world.eventBus
    self.itemDefs = ItemDef.builtin
    self.enabled = true
    self.ruleEngine = world.ruleEngine

    if self.events then
        self.events:on("PickupRequest", function(data)
            self:_handlePickup(data)
        end)
        self.events:on("EntityDied", function(data)
            self:_handleDeathDrop(data)
        end, 10)
        self.events:on("InventoryDropItem", function(data)
            self:_handleDrop(data)
        end)
        self.events:on("InventoryUseItem", function(data)
            self:_handleUse(data)
        end)
        self.events:on("InventoryEquipItem", function(data)
            self:_handleEquip(data)
        end)
        self.events:on("InventoryUnequipItem", function(data)
            self:_handleUnequip(data)
        end)
    end
end

function InventorySystem:update(world, dt)
end

function InventorySystem:getItemDef(itemId)
    return self.itemDefs[itemId]
end

function InventorySystem:setRuleEngine(ruleEngine)
    self.ruleEngine = ruleEngine
    return self
end

local function findItemKey(inv, itemId)
    for itemKey, item in pairs(inv.items or {}) do
        if item.itemId == itemId then
            return itemKey
        end
    end
    return nil
end

function InventorySystem:_recalculateEquipmentStats(entityId, slot, itemDef)
    local stats = self.world:getComponent(entityId, "Stats")
    if not stats then return end

    stats.modifiers = stats.modifiers or {}
    local modifierKey = "equip_" .. slot
    stats.modifiers[modifierKey] = nil

    if itemDef and type(itemDef.statModifiers) == "table" then
        local modifiers = {}
        for stat, value in pairs(itemDef.statModifiers) do
            if type(value) == "number" then
                modifiers[stat] = value
            end
        end
        if next(modifiers) then
            stats.modifiers[modifierKey] = modifiers
        end
    end

    local ruleEngine = self.ruleEngine
    if ruleEngine and type(ruleEngine.recalculateStats) == "function" then
        ruleEngine:recalculateStats(entityId)
    end
end

function InventorySystem:_setMainHandWeapon(entityId, weaponId)
    local ruleEngine = self.ruleEngine
    self.world:setComponent(entityId, "Weapon", {weaponId = weaponId or "fists"})
    local ability = self.world:getComponent(entityId, "Ability")
    if ability and type(ability.abilities) == "table" then
        local hotbar = SkillTrees.hotbar(weaponId, ability.abilities)
        ability.hotbar = hotbar or {"basic_attack", "search"}
    end

    if ruleEngine and type(ruleEngine.applyPassiveAbilities) == "function" then
        ruleEngine:applyPassiveAbilities(entityId)
    end
end

function InventorySystem:initializePlayerLoadout(entityId)
    local inv = self.world:getComponent(entityId, "Inventory")
    local equip = self.world:getComponent(entityId, "Equipment")
    if not inv or not equip then return false end
    if inv._starterLoadoutInitialized then return true end
    local ability = self.world:getComponent(entityId, "Ability")
    if ability then
        ability.abilities = ability.abilities or {}
        ability.abilities.search = true
    end

    inv.slots = inv.slots or {}
    inv.items = inv.items or {}
    equip.slots = equip.slots or {}

    if not equip.slots.main_hand then
        local swordKey = findItemKey(inv, "weapon_greatsword")
        if not swordKey then
            local row, col = self:findFreeSlot(inv, 2, 1)
            if not row then return false end
            swordKey = self:placeItem(inv, "weapon_greatsword", row, col, 2, 1)
        end
        local sword = inv.items[swordKey]
        if not sword then return false end
        if sword.row and sword.row > 0 then
            self:clearGridOnly(inv, swordKey)
        end
        equip.slots.main_hand = swordKey
        self:_setMainHandWeapon(entityId, "greatsword")
    end

    local requiredItems = {
        {itemId = "weapon_dagger", count = 1},
        {itemId = "consumable_health_potion", count = 1},
        {itemId = "consumable_bandage", count = 2},
    }
    for _, required in ipairs(requiredItems) do
        local present = 0
        for _, item in pairs(inv.items) do
            if item.itemId == required.itemId then
                present = present + 1
            end
        end
        local itemDef = self.itemDefs[required.itemId]
        for _ = present + 1, required.count do
            local row, col = self:findFreeSlot(inv, itemDef.gridWidth, itemDef.gridHeight)
            if not row then return false end
            if not self:placeItem(inv, required.itemId, row, col, itemDef.gridWidth, itemDef.gridHeight) then
                return false
            end
        end
    end

    inv._starterLoadoutInitialized = true
    return true
end

-- Grid operations (public for InventoryUI)

function InventorySystem:canPlace(inv, row, col, w, h)
    if row < 1 or col < 1 or row + h - 1 > inv.gridRows or col + w - 1 > inv.gridCols then
        return false
    end
    for r = row, row + h - 1 do
        for c = col, col + w - 1 do
            if not inv.slots[r] then
                inv.slots[r] = {}
            end
            if inv.slots[r][c] then
                return false
            end
        end
    end
    return true
end

function InventorySystem:findFreeSlot(inv, w, h)
    for r = 1, inv.gridRows - h + 1 do
        for c = 1, inv.gridCols - w + 1 do
            if self:canPlace(inv, r, c, w, h) then
                return r, c
            end
        end
    end
    return nil, nil
end

function InventorySystem:placeItem(inv, itemId, row, col, w, h)
    if not self:canPlace(inv, row, col, w, h) then
        return nil
    end
    local key = inv.nextKey
    inv.nextKey = inv.nextKey + 1
    for r = row, row + h - 1 do
        if not inv.slots[r] then
            inv.slots[r] = {}
        end
        for c = col, col + w - 1 do
            inv.slots[r][c] = key
        end
    end
    inv.items[key] = {itemId = itemId, row = row, col = col}
    return key
end

function InventorySystem:removeItem(inv, itemKey)
    local item = inv.items[itemKey]
    if not item then return nil end
    local itemDef = self.itemDefs[item.itemId]
    if not itemDef then
        inv.items[itemKey] = nil
        return nil
    end
    for r = item.row, item.row + itemDef.gridHeight - 1 do
        if inv.slots[r] then
            for c = item.col, item.col + itemDef.gridWidth - 1 do
                if inv.slots[r][c] == itemKey then
                    inv.slots[r][c] = nil
                end
            end
        end
    end
    inv.items[itemKey] = nil
    return item.itemId
end

function InventorySystem:clearGridOnly(inv, itemKey)
    local item = inv.items[itemKey]
    if not item then return end
    local itemDef = self.itemDefs[item.itemId]
    if not itemDef then return end
    for r = item.row, item.row + itemDef.gridHeight - 1 do
        if inv.slots[r] then
            for c = item.col, item.col + itemDef.gridWidth - 1 do
                if inv.slots[r][c] == itemKey then
                    inv.slots[r][c] = nil
                end
            end
        end
    end
    item.row = 0
    item.col = 0
end

function InventorySystem:getTotalUsed(inv)
    local count = 0
    for _ in pairs(inv.items) do
        count = count + 1
    end
    return count
end

function InventorySystem:getTotalCapacity(inv)
    return inv.gridCols * inv.gridRows
end

-- Pickup

function InventorySystem:_handlePickup(data)
    if not data.entity or not data.targetX or not data.targetY then
        self:_fail("invalid request")
        return
    end

    local inv = self.world:getComponent(data.entity, "Inventory")
    if not inv then self:_fail("no inventory") return end

    local spatialHash = self.world:getSpatialHash()
    local entities = spatialHash:getAt(data.targetX, data.targetY)
    if not entities or #entities == 0 then self:_fail("nothing to pick up") return end

    local itemEntityId = nil
    local invItem = nil
    for _, eid in ipairs(entities) do
        local ii = self.world:getComponent(eid, "InventoryItem")
        if ii then itemEntityId = eid; invItem = ii; break end
    end

    if not invItem or not itemEntityId then self:_fail("no item here") return end

    local itemId = invItem.itemId
    local itemDef = self.itemDefs[itemId]
    if not itemDef then self:_fail("unknown item") return end

    local w, h = itemDef.gridWidth, itemDef.gridHeight
    local row, col = self:findFreeSlot(inv, w, h)
    if not row then self:_fail("inventory full") return end

    local key = self:placeItem(inv, itemId, row, col, w, h)
    self.world:despawn(itemEntityId, "picked_up")

    if self.events then
        self.events:emit("PickupSucceeded", {
            entity = data.entity,
            itemId = itemId,
            itemKey = key,
        })
    end
end

-- Death drop

function InventorySystem:_handleDeathDrop(data)
    if not data.entity or not data.killer then return end

    local weaponComp = self.world:getComponent(data.entity, "Weapon")
    if not weaponComp then return end

    local enemyType = self:_enemyTypeFromWeaponEntity(data.entity)
    if not enemyType then return end

    local lootTable = ItemDef.LootTable[enemyType]
    if not lootTable then return end

    local pos = self.world:getComponent(data.entity, "Position")
    if not pos then return end

    local playerId = data.killer
    local playerInv = self.world:getComponent(playerId, "Inventory")
    if not playerInv then return end

    local dropCount = math.random(lootTable.minDrop, lootTable.maxDrop)
    if dropCount <= 0 then return end

    local totalWeight = 0
    for _, w in ipairs(lootTable.weights) do
        totalWeight = totalWeight + w
    end

    for i = 1, dropCount do
        local r = math.random(totalWeight)
        local cumulative = 0
        local itemId
        for j, w in ipairs(lootTable.weights) do
            cumulative = cumulative + w
            if r <= cumulative then
                itemId = lootTable.items[j]
                break
            end
        end
        if itemId then
            self.world:spawn({
                Position = {x = pos.x, y = pos.y},
                InventoryItem = {itemId = itemId},
                Renderable = {tileIndex = 9},
            })
        end
    end
end

function InventorySystem:_enemyTypeFromWeaponEntity(entityId)
    local weaponComp = self.world:getComponent(entityId, "Weapon")
    if not weaponComp then return nil end

    if weaponComp.weaponId == "shortsword" then return "goblin" end
    if weaponComp.weaponId == "fangs" then return "rat" end
    if weaponComp.weaponId == "battle_axe" then return "orc" end
    return nil
end

-- Drop from inventory

function InventorySystem:_handleDrop(data)
    if not data.entity or not data.itemKey then return false end

    local inv = self.world:getComponent(data.entity, "Inventory")
    if not inv then return false end

    local item = inv.items[data.itemKey]
    if not item or not item.row or item.row < 1 or not item.col or item.col < 1 then
        return false
    end

    local equip = self.world:getComponent(data.entity, "Equipment")
    for _, equippedKey in pairs((equip and equip.slots) or {}) do
        if equippedKey == data.itemKey then
            return false
        end
    end

    local pos = self.world:getComponent(data.entity, "Position")
    if not pos then return false end

    local itemId = self:removeItem(inv, data.itemKey)
    if not itemId then return false end

    self.world:spawn({
        Position = {x = pos.x, y = pos.y},
        InventoryItem = {itemId = itemId},
        Renderable = {tileIndex = 9},
    })

    if self.events then
        self.events:emit("ItemDropped", {
            entity = data.entity,
            itemId = itemId,
            x = pos.x,
            y = pos.y,
        })
    end
    return true
end

-- Use consumable
-- Use consumable or a story item explicitly marked usable.

local function hasTag(tags, wanted)
    for _, tag in ipairs(tags or {}) do
        if tag == wanted then return true end
    end
    return false
end

function InventorySystem:_handleUse(data)
    if not data.entity or not data.itemKey or not self.events then return false end

    local inv = self.world:getComponent(data.entity, "Inventory")
    if not inv then return false end

    local item = inv.items[data.itemKey]
    if not item or not inv.slots[item.row] or inv.slots[item.row][item.col] ~= data.itemKey then
        return false
    end

    local itemDef = self.itemDefs[item.itemId]
    local storyUsable = itemDef and itemDef.type == ItemDef.ItemType.QUEST
        and hasTag(itemDef.tags, "usable")
    if not itemDef
        or (not storyUsable and (itemDef.type ~= ItemDef.ItemType.CONSUMABLE or not itemDef.effectId)) then
        return false
    end

    local turn = self.world:getSystem("TurnSystem")
    if turn and not turn:isInputAllowed() then return false end

    local function fail(reason)
        self.events:emit("InventoryUseFailed", {
            entity = data.entity,
            itemId = item.itemId,
            reason = reason,
        })
        return false
    end

    -- Only a usable item attempts an action. A stun spends that action instead
    -- of applying the effect, consuming the item or ending the turn twice.
    local engine = self.ruleEngine
    local value = itemDef.effectValue or 0
    if not storyUsable and engine and engine.canUseConsumable then
        local usable, reason = engine:canUseConsumable(data.entity, itemDef.effectId, value)
        if not usable then return fail(reason) end
    end
    if engine and engine.checkActionControl then
        local allowed, reason, control = engine:checkActionControl(data.entity, "item_use", {isPlayerTurn = true})
        if not allowed then
            if control and control.consumesTurn then
                if turn then
                    turn:consumePlayerAction({
                        entity = data.entity, action = "skip", reason = reason,
                    })
                end
            end
            return false
        end
    end

    if turn then turn:startTurn() end
    local result = {}
    if storyUsable then
        self.events:emit("StoryItemUseRequest", {
            entity = data.entity, itemId = item.itemId, itemKey = data.itemKey,
            result = result,
        })
    else
        self.events:emit("ConsumableEffectRequest", {
            source = data.entity,
            target = data.entity,
            effectId = itemDef.effectId,
            baseValue = value,
            result = result,
        })
    end

    if result.success ~= true then
        if turn then turn:cancelPlayerAction() end
        return fail(result.reason)
    end

    local itemId = self:removeItem(inv, data.itemKey)
    if not itemId then
        if turn then turn:cancelPlayerAction() end
        return false
    end

    self.events:emit("ItemUsed", {
        entity = data.entity,
        itemId = itemId,
        effectId = itemDef.effectId,
    })
    if turn then
        turn:endPlayerTurn({
            entity = data.entity,
            action = "item_use",
            itemId = itemId,
        })
    end
    return true
end

-- Equip

function InventorySystem:_handleEquip(data)
    if not data.entity or not data.itemKey then return false end

    local inv = self.world:getComponent(data.entity, "Inventory")
    if not inv then return false end

    local equip = self.world:getComponent(data.entity, "Equipment")
    if not equip then return false end
    equip.slots = equip.slots or {}

    local item = inv.items[data.itemKey]
    if not item or not item.row or item.row < 1 or not item.col or item.col < 1 then
        return false
    end

    local itemDef = self.itemDefs[item.itemId]
    if not itemDef or not itemDef.equipSlot then return false end

    local slot = itemDef.equipSlot
    local oldItemKey = equip.slots[slot]
    if oldItemKey == data.itemKey then return false end

    -- Free the incoming item's cells before returning the replaced item.
    local oldRow, oldCol = item.row, item.col
    self:clearGridOnly(inv, data.itemKey)
    if oldItemKey and not self:_handleUnequip({entity = data.entity, slot = slot}, true) then
        item.row = oldRow
        item.col = oldCol
        for r = oldRow, oldRow + itemDef.gridHeight - 1 do
            if not inv.slots[r] then inv.slots[r] = {} end
            for c = oldCol, oldCol + itemDef.gridWidth - 1 do
                inv.slots[r][c] = data.itemKey
            end
        end
        return false
    end

    equip.slots[slot] = data.itemKey
    self:_recalculateEquipmentStats(data.entity, slot, itemDef)

    if slot == "main_hand" then
        local weaponId = "fists"
        if itemDef.type == ItemDef.ItemType.WEAPON and itemDef.weaponId then
            weaponId = itemDef.weaponId
        end
        self:_setMainHandWeapon(data.entity, weaponId)
    end

    if self.events then
        self.events:emit("ItemEquipped", {
            entity = data.entity,
            itemId = item.itemId,
            itemKey = data.itemKey,
            slot = slot,
        })
    end
    return true
end

-- Unequip

function InventorySystem:_handleUnequip(data, replacing)
    if not data.entity or not data.slot then return false end

    local inv = self.world:getComponent(data.entity, "Inventory")
    if not inv then return false end

    local equip = self.world:getComponent(data.entity, "Equipment")
    if not equip then return false end
    equip.slots = equip.slots or {}

    local itemKey = equip.slots[data.slot]
    if not itemKey then return false end

    local item = inv.items[itemKey]
    local itemId, itemDef
    if item then
        itemId = item.itemId
        itemDef = self.itemDefs[itemId]
    end

    local w, h = 1, 1
    if itemDef then
        w = itemDef.gridWidth
        h = itemDef.gridHeight
    end
    local row, col
    if item then
        row, col = self:findFreeSlot(inv, w, h)
        -- Unequipping (also during a swap) must never discard the old gear.
        if not row then return false end
    end

    if data.slot == "main_hand" and not replacing then
        self:_setMainHandWeapon(data.entity, "fists")
    end
    equip.slots[data.slot] = nil
    self:_recalculateEquipmentStats(data.entity, data.slot, nil)

    if not item then
        if self.events then
            self.events:emit("ItemUnequipped", {
                entity = data.entity,
                slot = data.slot,
                replacing = replacing == true,
            })
        end
        return true
    end

    item.row = row
    item.col = col
    for r = row, row + h - 1 do
        if not inv.slots[r] then
            inv.slots[r] = {}
        end
        for c = col, col + w - 1 do
            inv.slots[r][c] = itemKey
        end
    end

    if self.events then
        self.events:emit("ItemUnequipped", {
            entity = data.entity,
            itemId = itemId,
            itemKey = itemKey,
            slot = data.slot,
            replacing = replacing == true,
        })
    end
    return true
end

function InventorySystem:_fail(reason)
    if self.events then
        self.events:emit("PickupFailed", {reason = reason})
    end
end

return InventorySystem
