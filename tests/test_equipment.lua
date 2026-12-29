local ECS = require("src.core.ecs")
local EventBus = require("src.core.events")
local RuleEngineModule = require("src.core.rule_engine")
local PrototypeManager = require("src.utils.prototype")
local InventorySystem = require("src.systems.inventory_system")
local StarterLoadout = require("src.story.starter_loadout")
local GreatswordPlugin = require("src.content.weapons.greatsword.plugin")
local DaggerPlugin = require("src.content.weapons.dagger.plugin")
local ItemDef = require("src.data.definitions.item")
local WeaponDef = require("src.data.definitions.weapon")

local function assertEqual(actual, expected, message)
    if actual ~= expected then
        error((message or "values differ") .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual), 2)
    end
end

local function assertNear(actual, expected, message)
    if math.abs(actual - expected) > 0.000001 then
        error((message or "values differ") .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual), 2)
    end
end

local function copyMethods(source)
    local copy = {}
    for key, value in pairs(source) do
        copy[key] = value
    end
    return copy
end

local function createStats(hp, energy)
    return {
        base = {strength = 10, agility = 5, sensing = 5, spirit = 5, magic = 5, tenacity = 0},
        current = {hp = hp or 100, energy = energy or 50},
        max = {hp = 100, energy = 50},
        computed = {
            physicalDamageBonus = 0,
            blockChance = 0,
            blockPower = 0,
            dodge = 0,
            hitRate = 0,
            handsPower = 0,
            critChance = 0.05,
            critMultiplier = 1.5,
            fieldOfView = 8,
            defense = 0,
            damageReduction = 0,
            armorPenetration = 0,
            controlResistance = 0,
        },
        modifiers = {},
    }
end

local function createFixture()
    local events = EventBus.createEventBus()
    local world = ECS.createWorld()
    world.eventBus = events
    local turnSystem = copyMethods(require("src.systems.turn"))
    world:addSystem(turnSystem)
    local ruleEngine = RuleEngineModule.createRuleEngine(world, events)
    GreatswordPlugin.install(ruleEngine)
    DaggerPlugin.install(ruleEngine)
    local inventorySystem = copyMethods(InventorySystem)
    inventorySystem:init(world)
    inventorySystem:setRuleEngine(ruleEngine)
    return world, events, ruleEngine, inventorySystem
end

local function endEnemyTurn(world)
    local turnSystem = world:getSystem("TurnSystem")
    assert(turnSystem and turnSystem:endEnemyTurn(), "an enemy phase should be active")
end

local function spawnPlayer(world, components)
    components = components or {}
    components.Player = components.Player or {}
    components.Position = components.Position or {x = 4, y = 4}
    components.Weapon = components.Weapon or {weaponId = "fists"}
    components.Stats = components.Stats or createStats()
    components.Buffs = components.Buffs or {activeBuffs = {}}
    components.Inventory = components.Inventory or {
        gridCols = 10, gridRows = 8, slots = {}, items = {}, nextKey = 1,
    }
    components.Equipment = components.Equipment or {
        slots = {main_hand = nil, off_hand = nil, armor = nil, helmet = nil},
    }
    return world:spawn(components)
end

local function countItems(inv)
    local count = 0
    for _ in pairs(inv.items) do count = count + 1 end
    return count
end

local function addItem(inventorySystem, inv, itemId, row, col)
    local def = ItemDef.builtin[itemId]
    local key = inventorySystem:placeItem(inv, itemId, row, col, def.gridWidth, def.gridHeight)
    assert(key, "failed to place test item " .. itemId)
    return key
end

return function(register)
    register("player starter loadout, fixed hotbar, sword unequip and fists", function()
        local world, events, _, inventorySystem = createFixture()
        local prototypes = PrototypeManager.createPrototypeManager(world)
        prototypes:load("src.data.prototypes.entities")
        local playerId = prototypes:spawn("player", {Position = {x = 4, y = 4}})
        local inv = world:getComponent(playerId, "Inventory")
        local equip = world:getComponent(playerId, "Equipment")
        local ability = world:getComponent(playerId, "Ability")
        ability.abilities.prelearned_skill = true

        assertEqual(countItems(inv), 0, "prototypes keep no duplicate starter inventory")
        assertEqual(inv.nextKey, 1)
        assertEqual(world:getComponent(playerId, "Weapon").weaponId, "fists")
        assertEqual(ability.abilities.gs_step_slash, nil,
            "weapon-specific skills come from the story loadout")
        assertEqual(equip.slots.main_hand, nil)
        assertEqual(inventorySystem:initializePlayerLoadout(playerId, StarterLoadout), true)
        assertEqual(inventorySystem:initializePlayerLoadout(playerId, StarterLoadout), true)
        assertEqual(countItems(inv), 5, "loadout initialization must not duplicate starter items")
        assertEqual(inv.items[1].itemId, "weapon_greatsword")
        assertEqual(inv.items[5].itemId, "weapon_dagger", "a dagger must be available to the starter")
        assertEqual(inv.items[5].row, 1, "starter dagger stays usable in the backpack")
        assertEqual(inv.items[5].col, 1)
        assertEqual(inv.items[1].row, 0, "equipped sword uses the equipment-only grid position")
        assertEqual(inv.items[1].col, 0)
        assertEqual(inv.slots[1][1], 5, "the dagger keeps its initial visible grid position")
        assertEqual(inv.slots[1][2], 2, "the potion keeps its initial visible grid position")
        assertEqual(inv.slots[1][3], 3, "the first bandage keeps its initial visible grid position")
        assertEqual(inv.slots[1][4], 4, "the second bandage keeps its initial visible grid position")
        assertEqual(equip.slots.main_hand, 1)
        assertEqual(world:getComponent(playerId, "Weapon").weaponId, "greatsword")
        assertEqual(inv.gridCols, 10)
        assertEqual(inv.gridRows, 8)

        local potionCount, bandageCount = 0, 0
        for _, item in pairs(inv.items) do
            if item.itemId == "consumable_health_potion" then potionCount = potionCount + 1 end
            if item.itemId == "consumable_bandage" then bandageCount = bandageCount + 1 end
        end
        assertEqual(potionCount, 1)
        assertEqual(bandageCount, 2)

        assertEqual(#ability.hotbar, 8)
        assertEqual(ability.hotbar[1], "basic_attack")
        assertEqual(ability.hotbar[2], "gs_step_slash")
        assertEqual(ability.hotbar[3], "gs_heavy_cleave")
        assertEqual(ability.hotbar[4], "gs_stance")
        assertEqual(ability.hotbar[5], "gs_wolf_leap")
        assertEqual(ability.hotbar[6], "gs_lunge")
        assertEqual(ability.hotbar[7], "gs_grip")
        assertEqual(ability.hotbar[8], "search")
        assertEqual(ability.abilities.basic_attack, true)
        assertEqual(ability.abilities.gs_step_slash, true)
        assertEqual(ability.abilities.dg_ambush, true)
        assertEqual(ability.abilities.search, true, "every survivor starts with 探查")
        assertEqual(ability.abilities.prelearned_skill, true,
            "starter skills are added without discarding skills already learned")
        assertEqual(ability.abilities.gs_heavy_cleave, nil, "later fixed slots stay locked")
        assertEqual(ability.abilities.gs_stance, nil)
        assertEqual(ability.abilities.gs_wolf_leap, nil)
        assertEqual(world:getComponent(playerId, "Player").skillPoints, 0)

        local tags = {}
        for _, tag in ipairs(WeaponDef.builtin.greatsword.tags) do tags[tag] = true end
        assertEqual(tags["two-handed"], true)
        assertEqual(tags.sword, true)
        assertEqual(tags.greatsword, true, "tree and combat tag checks share the greatsword tag")
        local daggerTags = {}
        for _, tag in ipairs(WeaponDef.builtin.dagger.tags) do daggerTags[tag] = true end
        assertEqual(daggerTags.dagger, true)
        assertEqual(ItemDef.builtin.weapon_dagger.tags[2], "dagger")

        events:emit("InventoryUnequipItem", {entity = playerId, slot = "main_hand"})
        assertEqual(equip.slots.main_hand, nil)
        assertEqual(world:getComponent(playerId, "Weapon").weaponId, "fists")
        assertEqual(#ability.hotbar, 2, "unarmed state hides weapon-specific skills")
        assertEqual(ability.hotbar[2], "search")
        assert(inv.items[1].row > 0, "unequipped sword returns to the backpack")
        events:emit("InventoryEquipItem", {entity = playerId, itemKey = 1})
        assertEqual(equip.slots.main_hand, 1)
        assertEqual(world:getComponent(playerId, "Weapon").weaponId, "greatsword")
        assertEqual(ability.hotbar[6], "gs_lunge")
        ability.cooldowns.gs_lunge = 4
        events:emit("InventoryEquipItem", {entity = playerId, itemKey = 5})
        assertEqual(equip.slots.main_hand, 5)
        assertEqual(world:getComponent(playerId, "Weapon").weaponId, "dagger")
        assertEqual(#ability.hotbar, 9)
        assertEqual(ability.hotbar[2], "dg_ambush")
        assertEqual(ability.hotbar[8], "dg_hunt")
        assertEqual(ability.hotbar[9], "search")
        assertEqual(ability.cooldowns.gs_lunge, 4, "weapon switching does not reset inactive skill cooldowns")
        events:emit("InventoryEquipItem", {entity = playerId, itemKey = 1})
        assertEqual(equip.slots.main_hand, 1)
        assertEqual(world:getComponent(playerId, "Weapon").weaponId, "greatsword")
        assertEqual(ability.hotbar[6], "gs_lunge")
        assertEqual(ability.hotbar[8], "search")
        assertEqual(ability.cooldowns.gs_lunge, 4)
        assertEqual(countItems(inv), 5, "weapon swaps must not duplicate items")

        events:emit("InventoryDropItem", {entity = playerId, itemKey = 1})
        assertEqual(equip.slots.main_hand, 1, "an equipped item cannot be dropped without unequipping")
        assertEqual(countItems(inv), 5)
        local blankPlayerId = spawnPlayer(world)
        assertEqual(inventorySystem:initializePlayerLoadout(blankPlayerId, StarterLoadout), true)
        local blankInv = world:getComponent(blankPlayerId, "Inventory")
        assertEqual(countItems(blankInv), 5)
        assertEqual(blankInv.items[5].itemId, "weapon_dagger",
            "loadout initialization preserves the configured item IDs and order")
        assertEqual(world:getComponent(blankPlayerId, "Equipment").slots.main_hand, 1)
        assertEqual(blankInv.items[1].itemId, "weapon_greatsword")
        assertEqual(blankInv.items[1].row, 0)
        assertEqual(world:getComponent(blankPlayerId, "Weapon").weaponId, "greatsword")
        local blankSlots, blankItems = blankInv.slots, blankInv.items
        assertEqual(inventorySystem:initializePlayerLoadout(blankPlayerId, StarterLoadout), true)
        assertEqual(blankInv.slots, blankSlots, "idempotent initialization keeps the existing grid")
        assertEqual(blankInv.items, blankItems, "idempotent initialization keeps existing item records")
    end)

    register("generic loadouts and giveItems leave the bag unchanged on failure", function()
        local world, _, _, inventorySystem = createFixture()
        local playerId = spawnPlayer(world, {
            Inventory = {gridCols = 1, gridRows = 1, slots = {}, items = {}, nextKey = 1},
        })
        local inv = world:getComponent(playerId, "Inventory")
        local originalSlots, originalItems = inv.slots, inv.items

        local initialized = inventorySystem:initializePlayerLoadout(playerId, {
            items = {
                {itemId = "consumable_health_potion"},
                {itemId = "consumable_bandage"},
            },
        })
        assertEqual(initialized, false, "an oversized loadout is rejected")
        assertEqual(inv.slots, originalSlots)
        assertEqual(inv.items, originalItems)
        assertEqual(inv.nextKey, 1)

        local accepted, reason = inventorySystem:giveItems(playerId, {
            "consumable_health_potion", "weapon_greatsword",
        })
        assertEqual(accepted, false)
        assertEqual(reason, "no_space")
        assertEqual(inv.slots, originalSlots, "a failed grant cannot commit staged grid changes")
        assertEqual(inv.items, originalItems, "a failed grant cannot leave its first item behind")
        assertEqual(inv.nextKey, 1, "failed grants do not consume item keys")

        accepted, reason = inventorySystem:giveItems(playerId, {"consumable_health_potion", "unknown_item"})
        assertEqual(accepted, false)
        assertEqual(reason, "unknown_item")
        assertEqual(inv.items, originalItems)

        local definitions
        accepted, definitions = inventorySystem:giveItems(playerId, {"consumable_health_potion"})
        assertEqual(accepted, true)
        assertEqual(definitions[1], ItemDef.builtin.consumable_health_potion)
        assertEqual(countItems(inv), 1)
        assertEqual(inv.items[1].itemId, "consumable_health_potion")
        local available, unavailableReason = inventorySystem:giveItems(
            world:spawn({Actor = {}}), {"consumable_bandage"})
        assertEqual(available, false, "entities without inventories cannot receive items")
        assertEqual(unavailableReason, "unavailable")
    end)

    register("initializing an already-started player does not refill a used starter consumable", function()
        local world, _, _, inventorySystem = createFixture()
        local playerId = spawnPlayer(world)
        assertEqual(inventorySystem:initializePlayerLoadout(playerId, StarterLoadout), true)
        local inv = world:getComponent(playerId, "Inventory")
        local potionKey
        for key, item in pairs(inv.items) do
            if item.itemId == "consumable_health_potion" then potionKey = key end
        end
        assert(potionKey, "starter potion must be present before use")
        assertEqual(inventorySystem:removeItem(inv, potionKey), "consumable_health_potion")

        assertEqual(inventorySystem:initializePlayerLoadout(playerId, StarterLoadout), true)
        assertEqual(inv.items[potionKey], nil, "one-time initialization must not restore a consumed potion")
        assertEqual(countItems(inv), 4)
    end)

    register("a non-main-hand item invalidates a starter loadout without committing changes", function()
        local world, _, _, inventorySystem = createFixture()
        local playerId = spawnPlayer(world, {
            Ability = {
                abilities = {basic_attack = true}, cooldowns = {}, charges = {},
                hotbar = {"basic_attack"},
            },
            Inventory = {gridCols = 3, gridRows = 3, slots = {}, items = {}, nextKey = 1},
        })
        local inv = world:getComponent(playerId, "Inventory")
        local equip = world:getComponent(playerId, "Equipment")
        local ability = world:getComponent(playerId, "Ability")
        local originalSlots, originalItems = inv.slots, inv.items
        local originalEquipment, originalAbilities = equip.slots, ability.abilities
        local accepted = inventorySystem:initializePlayerLoadout(playerId, {
            abilities = {basic_attack = true, new_skill = true},
            items = {
                {itemId = "consumable_health_potion", row = 1, col = 1},
                {itemId = "consumable_bandage", row = 1, col = 2, mainHand = true},
            },
        })

        assertEqual(accepted, false)
        assertEqual(inv.slots, originalSlots)
        assertEqual(inv.items, originalItems)
        assertEqual(inv.nextKey, 1)
        assertEqual(equip.slots, originalEquipment)
        assertEqual(ability.abilities, originalAbilities)
        assertEqual(world:getComponent(playerId, "Weapon").weaponId, "fists")
        assertEqual(inv._starterLoadoutInitialized, nil)
    end)

    register("weapon changes refresh Brutal Training once without passive stat drift", function()
        local world, events, ruleEngine, inventorySystem = createFixture()
        local playerId = spawnPlayer(world, {
            Ability = {abilities = {gs_brutal_training = true}, cooldowns = {}},
        })
        local stats = world:getComponent(playerId, "Stats")
        local buffs = world:getComponent(playerId, "Buffs")
        local inv = world:getComponent(playerId, "Inventory")
        ruleEngine:recalculateStats(playerId)
        local baseCrit = stats.computed.critChance
        local baseMaxEnergy = stats.max.energy

        local applyCalls = 0
        local applyPassiveAbilities = ruleEngine.applyPassiveAbilities
        ruleEngine.applyPassiveAbilities = function(self, entityId)
            applyCalls = applyCalls + 1
            return applyPassiveAbilities(self, entityId)
        end

        local greatsword = addItem(inventorySystem, inv, "weapon_greatsword", 1, 1)
        local shortsword = addItem(inventorySystem, inv, "weapon_shortsword", 1, 4)

        events:emit("InventoryEquipItem", {entity = playerId, itemKey = greatsword})
        assertEqual(applyCalls, 1, "equip refreshes the conditional passive once")
        assertEqual(world:getComponent(playerId, "Weapon").weaponId, "greatsword")
        assert(buffs.activeBuffs.gs_brutal_training_buff, "two-handed sword activates Brutal Training")
        assertEqual(stats.max.energy, baseMaxEnergy + 5)
        assertNear(stats.computed.critChance, baseCrit + 0.04)

        events:emit("InventoryEquipItem", {entity = playerId, itemKey = shortsword})
        assertEqual(applyCalls, 2, "a weapon swap refreshes once after the final weapon is set")
        assertEqual(world:getComponent(playerId, "Weapon").weaponId, "shortsword")
        assertEqual(buffs.activeBuffs.gs_brutal_training_buff, nil)
        assertEqual(stats.max.energy, baseMaxEnergy)
        assertNear(stats.computed.critChance, baseCrit)

        events:emit("InventoryDropItem", {entity = playerId, itemKey = shortsword})
        assertEqual(applyCalls, 2, "dropping an equipped weapon is rejected without refreshing")
        events:emit("InventoryUnequipItem", {entity = playerId, slot = "main_hand"})
        assertEqual(applyCalls, 3, "unequip refreshes once")
        assertEqual(world:getComponent(playerId, "Weapon").weaponId, "fists")
        assertEqual(stats.max.energy, baseMaxEnergy)
        assertNear(stats.computed.critChance, baseCrit)

        events:emit("InventoryDropItem", {entity = playerId, itemKey = shortsword})
        assertEqual(applyCalls, 3, "dropping an unequipped item does not change the active weapon")
        assertEqual(countItems(inv), 1)

        stats.current.energy = 20
        for _ = 1, 20 do
            events:emit("InventoryEquipItem", {entity = playerId, itemKey = greatsword})
            assertEqual(applyCalls % 2, 0)
            assert(buffs.activeBuffs.gs_brutal_training_buff)
            assertEqual(stats.max.energy, baseMaxEnergy + 5)
            assertEqual(stats.current.energy, 20, "equipping repeatedly cannot refill energy")
            assertNear(stats.computed.critChance, baseCrit + 0.04)

            events:emit("InventoryUnequipItem", {entity = playerId, slot = "main_hand"})
            assertEqual(applyCalls % 2, 1)
            assertEqual(buffs.activeBuffs.gs_brutal_training_buff, nil)
            assertEqual(stats.max.energy, baseMaxEnergy)
            assertNear(stats.computed.critChance, baseCrit)
            assertEqual(countItems(inv), 1, "weapon cycles do not duplicate inventory items")
        end
    end)

    register("armor and helmet replace symmetrically without modifier drift", function()
        local world, events, ruleEngine, inventorySystem = createFixture()
        local playerId = spawnPlayer(world)
        local inv = world:getComponent(playerId, "Inventory")
        local stats = world:getComponent(playerId, "Stats")

        ruleEngine:recalculateStats(playerId)
        local baseDefense = stats.computed.defense
        local baseDodge = stats.computed.dodge
        local baseBlockPower = stats.computed.blockPower
        local baseReduction = stats.computed.damageReduction
        events:emit("InventoryEquipItem", {entity = playerId, itemKey = 9999})
        assertEqual(world:getComponent(playerId, "Equipment").slots.armor, nil)
        assertEqual(stats.computed.defense, baseDefense, "rejected equipment leaves stats unchanged")

        local leather = addItem(inventorySystem, inv, "equipment_leather_armor", 1, 1)
        local chainmail = addItem(inventorySystem, inv, "equipment_chainmail", 1, 4)
        local helmet = addItem(inventorySystem, inv, "equipment_iron_helmet", 5, 1)

        assertEqual(ItemDef.builtin.equipment_leather_armor.armorWeight, "light")
        assertEqual(ItemDef.builtin.equipment_iron_helmet.armorWeight, "heavy")
        assertEqual(ItemDef.builtin.equipment_chainmail.armorWeight, "heavy")
        assertEqual(ItemDef.builtin.equipment_chainmail.gridWidth, 2)
        assertEqual(ItemDef.builtin.equipment_chainmail.gridHeight, 2)

        events:emit("InventoryEquipItem", {entity = playerId, itemKey = leather})
        assertEqual(world:getComponent(playerId, "Equipment").slots.armor, leather)
        assertEqual(stats.modifiers.equip_armor.defense, 4)
        assertEqual(stats.modifiers.equip_armor.dodge, 3)
        assertEqual(stats.computed.defense, baseDefense + 4)
        assertEqual(stats.computed.dodge, baseDodge + 3)

        events:emit("InventoryEquipItem", {entity = playerId, itemKey = chainmail})
        assertEqual(world:getComponent(playerId, "Equipment").slots.armor, chainmail)
        assertEqual(stats.modifiers.equip_armor.defense, 7)
        assertEqual(stats.modifiers.equip_armor.dodge, -2)
        assertNear(stats.modifiers.equip_armor.damageReduction, 0.05)
        assertEqual(stats.computed.defense, baseDefense + 7)
        assertEqual(stats.computed.dodge, baseDodge - 2)
        assertNear(stats.computed.damageReduction, baseReduction + 0.05)
        assert(inv.items[leather].row > 0, "replaced armor returns to the grid")
        assertEqual(inv.items[chainmail].row, 0)
        assertEqual(countItems(inv), 3, "replacement preserves one entry per item")

        events:emit("InventoryEquipItem", {entity = playerId, itemKey = helmet})
        assertEqual(world:getComponent(playerId, "Equipment").slots.helmet, helmet)
        assertEqual(stats.modifiers.equip_helmet.defense, 3)
        assertEqual(stats.modifiers.equip_helmet.blockPower, 2)
        assertEqual(stats.computed.defense, baseDefense + 10)
        assertEqual(stats.computed.blockPower, baseBlockPower + 2)
        events:emit("InventoryUnequipItem", {entity = playerId, slot = "helmet"})
        assertEqual(stats.modifiers.equip_helmet, nil)
        assertEqual(stats.computed.defense, baseDefense + 7)
        assertEqual(stats.computed.blockPower, baseBlockPower)

        for _ = 1, 30 do
            events:emit("InventoryUnequipItem", {entity = playerId, slot = "armor"})
            assertEqual(stats.modifiers.equip_armor, nil)
            assertEqual(stats.computed.defense, baseDefense)
            assertEqual(stats.computed.dodge, baseDodge)
            assertNear(stats.computed.damageReduction, baseReduction)
            events:emit("InventoryEquipItem", {entity = playerId, itemKey = chainmail})
            assertEqual(stats.modifiers.equip_armor.defense, 7)
            assertEqual(stats.computed.defense, baseDefense + 7)
            assertEqual(stats.computed.dodge, baseDodge - 2)
            assertNear(stats.computed.damageReduction, baseReduction + 0.05)
            assertEqual(countItems(inv), 3, "repeated swaps must not duplicate equipment")
        end
    end)

    register("stunned potion use skips exactly one turn before any consumable effect", function()
        local world, events, _, system = createFixture()
        world:addSystem(copyMethods(require("src.systems.turn")))
        local id = spawnPlayer(world, {
            Stats = createStats(40),
            Buffs = {activeBuffs = {stunned = {duration = 1}}},
        })
        local inv = world:getComponent(id, "Inventory")
        local hp = world:getComponent(id, "Stats").current
        local key = addItem(system, inv, "consumable_health_potion", 1, 1)
        local request = {entity = id, itemKey = key}
        local item = inv.items[key]
        local controls, effects, uses, ends = {}, 0, 0, 0
        events:on("ActionControlResolved", function(data) controls[#controls + 1] = data end)
        events:on("ConsumableEffectRequest", function() effects = effects + 1 end)
        events:on("ItemUsed", function() uses = uses + 1 end)
        events:on("PlayerTurnEnd", function() ends = ends + 1 end)

        events:emit("InventoryUseItem", request)
        events:emit("InventoryUseItem", request) -- another input before the enemy turn runs
        assertEqual(#controls, 1)
        assertEqual(controls[1].isPlayerTurn, true)
        assertEqual(controls[1].actionType, "item_use")
        assertEqual(controls[1].reason, "stunned")
        assertEqual(ends, 1)
        assertEqual(effects, 0)
        assertEqual(uses, 0)
        assertEqual(hp.hp, 40)
        assertEqual(inv.slots[1][1], key)
        assertEqual(inv.items[key], item)

        endEnemyTurn(world)
        assertEqual(world:getComponent(id, "Buffs").activeBuffs.stunned, nil)
        events:emit("InventoryUseItem", request)
        assertEqual(#controls, 2)
        assertEqual(effects, 1)
        assertEqual(uses, 1)
        assertEqual(ends, 2)
        assertEqual(hp.hp, 75)
        assertEqual(inv.items[key], nil)

        system:init(ECS.createWorld())
        assertEqual(system.ruleEngine, nil, "a new world must not inherit the previous run's engine")
    end)

    register("stun ignores invalid uses and gear; a cure at full HP is still actionable", function()
        local world, events, _, system = createFixture()
        local id = spawnPlayer(world)
        local buffs = world:getComponent(id, "Buffs").activeBuffs
        local inv = world:getComponent(id, "Inventory")
        local potion = addItem(system, inv, "consumable_health_potion", 1, 1)
        local energy = addItem(system, inv, "consumable_energy_potion", 1, 2)
        local bandage = addItem(system, inv, "consumable_bandage", 1, 3)
        local armor = addItem(system, inv, "equipment_leather_armor", 2, 1)
        local checks, turns, failure = 0, 0
        events:on("ActionControlResolved", function() checks = checks + 1 end)
        events:on("PlayerTurnEnd", function() turns = turns + 1 end)
        events:on("InventoryUseFailed", function(data) failure = data.reason end)
        buffs.stunned = {duration = 1}
        events:emit("InventoryEquipItem", {entity = id, itemKey = armor})
        assertEqual(world:getComponent(id, "Equipment").slots.armor, armor)
        for _, key in ipairs({9999, armor, potion, energy, bandage}) do
            events:emit("InventoryUseItem", {entity = id, itemKey = key})
        end
        assertEqual(failure, "at_max")
        assertEqual(turns, 0)
        assertEqual(checks, 0)
        assertEqual(countItems(inv), 4)

        buffs.bleeding = {duration = 3}
        events:emit("InventoryUseItem", {entity = id, itemKey = bandage})
        assertEqual(checks, 1)
        assertEqual(turns, 1)
        assertEqual(inv.slots[1][3], bandage)
        assert(buffs.bleeding, "a blocked bandage must not remove bleeding")
        endEnemyTurn(world)
        events:emit("InventoryUseItem", {entity = id, itemKey = bandage})
        assertEqual(checks, 2)
        assertEqual(turns, 2)
        assertEqual(buffs.bleeding, nil)
        assertEqual(inv.items[bandage], nil)
    end)

    register("consumables resolve through RuleEngine and consume one turn only on success", function()
        local world, events, _, inventorySystem = createFixture()
        local playerId = spawnPlayer(world, {
            Stats = createStats(50, 10),
            Buffs = {
                activeBuffs = {bleeding = {duration = 3, remainingTurns = 3}},
            },
        })
        local inv = world:getComponent(playerId, "Inventory")
        local stats = world:getComponent(playerId, "Stats")
        local buffs = world:getComponent(playerId, "Buffs")
        local starts, turns = 0, 0
        events:on("PlayerTurnStart", function() starts = starts + 1 end)
        events:on("PlayerTurnEnd", function() turns = turns + 1 end)
        events:on("ConsumableEffectRequest", function()
            assertEqual(starts, turns + 1, "item action starts before its effect resolves")
        end)

        local potion = addItem(inventorySystem, inv, "consumable_health_potion", 1, 1)
        local energyPotion = addItem(inventorySystem, inv, "consumable_energy_potion", 1, 2)
        local bandage = addItem(inventorySystem, inv, "consumable_bandage", 1, 3)

        events:emit("InventoryUseItem", {entity = playerId, itemKey = potion})
        assertEqual(stats.current.hp, 85, "health potion restores 35 HP")
        assertEqual(inv.items[potion], nil)
        assertEqual(turns, 1)

        endEnemyTurn(world)
        events:emit("InventoryUseItem", {entity = playerId, itemKey = energyPotion})
        assertEqual(stats.current.energy, 35, "energy potion restores 25 Energy")
        assertEqual(inv.items[energyPotion], nil)
        assertEqual(turns, 2)

        endEnemyTurn(world)
        events:emit("InventoryUseItem", {entity = playerId, itemKey = bandage})
        assertEqual(stats.current.hp, 95, "bandage restores 10 HP")
        assertEqual(buffs.activeBuffs.bleeding, nil, "bandage cures bleeding")
        assertEqual(inv.items[bandage], nil)
        assertEqual(turns, 3)

        local rejectedPotion = addItem(inventorySystem, inv, "consumable_health_potion", 1, 1)
        stats.current.hp = stats.max.hp
        events:emit("InventoryUseItem", {entity = playerId, itemKey = rejectedPotion})
        assertEqual(stats.current.hp, 100)
        assert(inv.items[rejectedPotion], "an ineffective potion is not consumed")
        assertEqual(turns, 3, "a rejected use consumes no turn")

        events:emit("InventoryUseItem", {entity = playerId, itemKey = 9999})
        assertEqual(turns, 3, "an invalid item action consumes no turn")
        assert(inv.items[rejectedPotion], "invalid requests do not consume items")
    end)

    register("usable story items dispatch synchronously before consuming the item and one turn", function()
        local world, events, _, system = createFixture()
        local playerId = spawnPlayer(world)
        local inv = world:getComponent(playerId, "Inventory")
        local itemDef = ItemDef.create({
            id = "test_usable_story_item",
            type = ItemDef.ItemType.QUEST,
            tags = {"usable"},
        })
        system.itemDefs = {[itemDef.id] = itemDef}
        local key = assert(system:placeItem(inv, itemDef.id, 1, 1, 1, 1))
        local requests, consumables, turns = 0, 0, 0
        events:on("StoryItemUseRequest", function(data)
            requests = requests + 1
            assertEqual(data.entity, playerId)
            assertEqual(data.itemId, itemDef.id)
            assertEqual(data.itemKey, key)
            data.result.success = true
        end)
        events:on("ConsumableEffectRequest", function() consumables = consumables + 1 end)
        events:on("PlayerTurnEnd", function() turns = turns + 1 end)

        events:emit("InventoryUseItem", {entity = playerId, itemKey = key})
        assertEqual(requests, 1)
        assertEqual(consumables, 0)
        assertEqual(turns, 1)
        assertEqual(inv.items[key], nil)
    end)
end
