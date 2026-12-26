-- ItemDefinition: Item definition registry
-- Gameplay Layer — follows the same pattern as weapon.lua / ability.lua / effect.lua / buff.lua
--
-- Each item has a grid footprint (gridWidth × gridHeight) for the Diablo-style backpack.
-- Weapons reference weaponId in weapon.lua; consumables reference effectId in effect.lua.

local ItemType = {
    WEAPON     = "weapon",
    CONSUMABLE = "consumable",
    EQUIPMENT  = "equipment",
    QUEST      = "quest",
}

local EquipSlot = {
    MAIN_HAND = "main_hand",
    OFF_HAND  = "off_hand",
    ARMOR     = "armor",
    HELMET    = "helmet",
}

local Rarity = {
    COMMON   = "common",
    UNCOMMON = "uncommon",
    RARE     = "rare",
}

-- Categorized ground sprites stay in the repository as the fallback for an
-- item whose dedicated icon is missing, corrupt or unknown.
local function legacyItemSprite(def)
    if def.id == "consumable_bandage" then
        return "assets/sprites/drop_bandage.png"
    elseif def.type == ItemType.WEAPON then
        return "assets/sprites/drop_weapon.png"
    elseif def.type == ItemType.EQUIPMENT then
        return "assets/sprites/drop_armor.png"
    end
    return "assets/sprites/drop_potion.png"
end

-- Every built-in item owns one dedicated icon file named after its id, so the
-- bag, the gear sockets, the held stack, the tooltip and the ground drop all
-- show the item itself instead of a category silhouette.
local function itemIconPath(id)
    return "assets/icons/item_" .. tostring(id) .. ".png"
end

-- A purpose-sized 16 px variant keeps thin strokes visible on grass; the
-- renderer uses an integer 3x enlargement inside the 80 px world tile.
local function itemGroundPath(id)
    return "assets/icons/ground/item_" .. tostring(id) .. ".png"
end

local function createItemDef(def)
    local id = def.id or error("Item id required")
    local icon = def.icon or itemIconPath(id)
    return {
        id          = id,
        name        = def.name        or def.id,
        description = def.description or "",
        type        = def.type        or ItemType.CONSUMABLE,
        gridWidth   = def.gridWidth   or 1,
        gridHeight  = def.gridHeight  or 1,
        weaponId    = def.weaponId    or nil,
        equipSlot   = def.equipSlot   or nil,
        level       = def.level       or nil,
        effectId    = def.effectId    or nil,
        effectValue = def.effectValue or nil,
        statModifiers = def.statModifiers or nil,
        armorWeight = def.armorWeight or nil,
        icon        = icon,
        dropSprite  = def.dropSprite  or itemGroundPath(id),
        legacySprite = def.legacySprite or legacyItemSprite(def),
        rarity      = def.rarity      or Rarity.COMMON,
        tags        = def.tags        or {},
    }
end

local builtin = {
    -- Weapons
    weapon_shortsword = createItemDef({
        id = "weapon_shortsword", name = "Shortsword",
        type = ItemType.WEAPON, gridWidth = 1, gridHeight = 2,
        weaponId = "shortsword", equipSlot = EquipSlot.MAIN_HAND,
        level = 1,
        rarity = Rarity.COMMON, description = "A light blade favored by quick fighters",
    }),
    weapon_battle_axe = createItemDef({
        id = "weapon_battle_axe", name = "Battle Axe",
        type = ItemType.WEAPON, gridWidth = 2, gridHeight = 1,
        weaponId = "battle_axe", equipSlot = EquipSlot.MAIN_HAND,
        level = 2,
        rarity = Rarity.UNCOMMON, description = "A heavy axe that cleaves through armor",
    }),
    weapon_spear = createItemDef({
        id = "weapon_spear", name = "Spear",
        type = ItemType.WEAPON, gridWidth = 1, gridHeight = 2,
        weaponId = "spear", equipSlot = EquipSlot.MAIN_HAND,
        level = 1,
        rarity = Rarity.COMMON, description = "A long shafted weapon with reach",
    }),
    weapon_mace = createItemDef({
        id = "weapon_mace", name = "Mace",
        type = ItemType.WEAPON, gridWidth = 1, gridHeight = 1,
        weaponId = "mace", equipSlot = EquipSlot.MAIN_HAND,
        level = 1,
        rarity = Rarity.COMMON, description = "A blunt weapon effective against armored foes",
    }),
    weapon_longbow = createItemDef({
        id = "weapon_longbow", name = "Longbow",
        type = ItemType.WEAPON, gridWidth = 1, gridHeight = 3,
        weaponId = "longbow", equipSlot = EquipSlot.MAIN_HAND,
        level = 2,
        rarity = Rarity.UNCOMMON, description = "A longbow with greater range and power",
    }),
    weapon_fire_wand = createItemDef({
        id = "weapon_fire_wand", name = "Fire Wand",
        type = ItemType.WEAPON, gridWidth = 1, gridHeight = 1,
        weaponId = "fire_wand", equipSlot = EquipSlot.MAIN_HAND,
        level = 2,
        rarity = Rarity.UNCOMMON, description = "Channels fire magic",
    }),
    weapon_longsword = createItemDef({
        id = "weapon_longsword", name = "Longsword",
        type = ItemType.WEAPON, gridWidth = 1, gridHeight = 2,
        weaponId = "longsword", equipSlot = EquipSlot.MAIN_HAND,
        level = 1,
        rarity = Rarity.COMMON, description = "A balanced one-handed sword",
    }),
    weapon_iron_sword = createItemDef({
        id = "weapon_iron_sword", name = "Iron Sword",
        type = ItemType.WEAPON, gridWidth = 1, gridHeight = 2,
        weaponId = "iron_sword", equipSlot = EquipSlot.MAIN_HAND,
        level = 1,
        rarity = Rarity.COMMON, description = "A standard iron sword",
    }),


    consumable_bandage = createItemDef({
        id = "consumable_bandage", name = "Bandage",
        type = ItemType.CONSUMABLE, gridWidth = 1, gridHeight = 1,
        effectId = "bandage", effectValue = 10,
        rarity = Rarity.COMMON,
        description = "Cures bleeding and restores 10 HP",
        tags = {"consumable", "healing"},
    }),

    -- Consumables
    consumable_health_potion = createItemDef({
        id = "consumable_health_potion", name = "Health Potion",
        type = ItemType.CONSUMABLE, gridWidth = 1, gridHeight = 1,
        effectId = "heal_potion", effectValue = 35,
        rarity = Rarity.COMMON, description = "Restores 35 HP",
    }),
    consumable_energy_potion = createItemDef({
        id = "consumable_energy_potion", name = "Energy Potion",
        type = ItemType.CONSUMABLE, gridWidth = 1, gridHeight = 1,
        effectId = "restore_energy_minor", effectValue = 25,
        rarity = Rarity.COMMON, description = "Restores 25 Energy",
    }),

    -- Equipment
    equipment_leather_armor = createItemDef({
        id = "equipment_leather_armor", name = "Leather Armor",
        type = ItemType.EQUIPMENT, gridWidth = 2, gridHeight = 2,
        equipSlot = EquipSlot.ARMOR, armorWeight = "light",
        level = 1,
        statModifiers = {defense = 4, dodge = 3},
        tags = {"equipment", "armor", "light"},
        rarity = Rarity.COMMON, description = "Basic leather protection",
    }),
    equipment_iron_helmet = createItemDef({
        id = "equipment_iron_helmet", name = "Iron Helmet",
        type = ItemType.EQUIPMENT, gridWidth = 2, gridHeight = 2,
        equipSlot = EquipSlot.HELMET, armorWeight = "heavy",
        level = 2,
        statModifiers = {defense = 3, blockPower = 2},
        tags = {"equipment", "helmet", "heavy"},
        rarity = Rarity.COMMON, description = "A sturdy iron helmet",
    }),
    equipment_chainmail = createItemDef({
        id = "equipment_chainmail", name = "Chainmail",
        type = ItemType.EQUIPMENT, gridWidth = 2, gridHeight = 2,
        equipSlot = EquipSlot.ARMOR, armorWeight = "heavy",
        level = 2,
        statModifiers = {defense = 7, dodge = -2, damageReduction = 0.05},
        tags = {"equipment", "armor", "heavy"},
        rarity = Rarity.COMMON, description = "Heavy interlocking chain armor",
    }),
    quest_solby_letter = createItemDef({
        id = "quest_solby_letter", name = "索尔比的书信",
        type = ItemType.QUEST, gridWidth = 1, gridHeight = 1,
        icon = "assets/story/oak_letter.png",
        dropSprite = "assets/story/oak_letter.png",
        rarity = Rarity.UNCOMMON,
        description = "在橡木洞地宫一具村民尸体上找到的书信。",
        level = 1,
    }),
}

local content = require("src.core.content").get()
local origins = content.origins and content.origins.items or {}
for key, definition in pairs(content.items or {}) do
    local origin = origins[key] or "unknown plugin source"
    assert(type(definition) == "table",
        origin .. ": item catalog entry must be a table: " .. tostring(key))
    assert(type(definition.id) == "string" and definition.id ~= "",
        origin .. ": item catalog entry requires an id: " .. tostring(key))
    assert(key == definition.id,
        origin .. ": item catalog key/id mismatch: " .. tostring(key) .. " ~= " .. definition.id)
    assert(not builtin[key],
        origin .. ": item id '" .. key .. "' collides with built-in definition")
    builtin[key] = createItemDef(definition)
end

local WeaponDef = require("src.data.definitions.weapon")
for itemId, definition in pairs(builtin) do
    if definition.weaponId then
        local origin = origins[itemId] or "built-in definitions"
        assert(WeaponDef.builtin[definition.weaponId],
            origin .. ": item '" .. itemId .. "' references unknown weapon: "
                .. tostring(definition.weaponId))
    end
end

-- Weighted loot tables for death drops
local LootTable = {
    goblin = {
        items = {"weapon_shortsword", "weapon_dagger", "consumable_health_potion"},
        weights = {3, 2, 4},
        minDrop = 0,
        maxDrop = 1,
    },
    rat = {
        items = {"consumable_health_potion"},
        weights = {1},
        minDrop = 0,
        maxDrop = 1,
    },
    orc = {
        items = {"weapon_battle_axe", "weapon_mace", "equipment_leather_armor", "equipment_chainmail", "consumable_health_potion"},
        weights = {3, 3, 2, 1, 3},
        minDrop = 0,
        maxDrop = 2,
    },
}

return {
    ItemType  = ItemType,
    EquipSlot = EquipSlot,
    Rarity    = Rarity,
    create    = createItemDef,
    builtin   = builtin,
    LootTable = LootTable,
}
