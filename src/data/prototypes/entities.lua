-- The camera scales map pixels by five. Source sprites have different native
-- grids: give each an integer screen enlargement and keep the opaque bounds
-- separate from transparent padding for shadow and overhead placement.
local worldScale = require("src.ui.viewport").WORLD_SCALE
local SkillTrees = require("src.data.skill_trees")
local starterAbilities = {basic_attack = true, gs_step_slash = true, dg_ambush = true,
    search = true}

local function sprite(index, name, canvas, scale, inkW, inkH)
    local units = scale / worldScale
    return {
        tileIndex = index, sprite = "assets/sprites/" .. name .. ".png",
        drawWidth = canvas * units, drawHeight = canvas * units,
        inkWidth = inkW * units, inkHeight = inkH * units,
    }
end

-- Bandit camp enemies share one stat shape; weapon and ability kits differ.
local builtins = {
    player = {
        Renderable = sprite(2, "player_greatsword", 32, 3, 23, 29),
        Player = {
            level = 1,
            currentXP = 0,
            nextLevelXP = 30,
            attributePoints = 0,
            skillPoints = 0,
        },
        Weapon = {weaponId = "greatsword"},
        Stats = {
            base = {strength = 10, agility = 5, sensing = 5, spirit = 5, magic = 5, tenacity = 0},
            current = {hp = 100, energy = 50},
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
                sanPower = 0,
                naturalResistance = 0,
                cooling = 0,
                magicPower = 0,
                magicDownFloat = 0,
                magicCooling = 0,
                magicUpFloat = 0,
                counterChance = 0,
                magicResistance = 0,
                darkResistance = 0,
                heroicChance = 0,
                damageAbsorb = 0,
                armorPenetration = 0,
                defense = 0,
                damageReduction = 0,
            },
            modifiers = {},
        },
        Ability = {
            abilities = starterAbilities,
            hotbar = SkillTrees.hotbar("greatsword", starterAbilities),
            cooldowns = {},
            charges = {},
            skillPoints = 0,
        },
        Buffs = {activeBuffs = {}},
        Inventory = {
            gridCols = 10, gridRows = 8,
            slots = {[1] = {[1] = 5, [2] = 2, [3] = 3, [4] = 4}},
            items = {
                [1] = {itemId = "weapon_greatsword", row = 0, col = 0},
                [2] = {itemId = "consumable_health_potion", row = 1, col = 2},
                [3] = {itemId = "consumable_bandage", row = 1, col = 3},
                [4] = {itemId = "consumable_bandage", row = 1, col = 4},
                [5] = {itemId = "weapon_dagger", row = 1, col = 1},
            },
            nextKey = 6, _starterLoadoutInitialized = true,
        },
        Equipment = {slots = {main_hand = 1, off_hand = nil, armor = nil, helmet = nil}},
    },

    goblin = {
        Renderable = sprite(3, "goblin", 32, 3, 19, 25),
        Actor = {prototypeId = "goblin", displayName = "Goblin", xpReward = 25},
        AIState = {state = "idle", alertedTurn = 0, targetX = nil, targetY = nil},
        Weapon = {weaponId = "shortsword"},
        Stats = {
            base = {strength = 8, agility = 6, sensing = 3, spirit = 4, magic = 3, tenacity = 0},
            current = {hp = 36, energy = 30},
            max = {hp = 36, energy = 30},
            computed = {
                physicalDamageBonus = 0,
                blockChance = 0,
                blockPower = 0,
                dodge = 0,
                hitRate = 0,
                handsPower = 0,
                critChance = 0.05,
                critMultiplier = 1.2,
                fieldOfView = 5,
                sanPower = 0,
                naturalResistance = 0,
                cooling = 0,
                magicPower = 0,
                magicDownFloat = 0,
                magicCooling = 0,
                magicUpFloat = 0,
                counterChance = 0,
                magicResistance = 0,
                darkResistance = 0,
                heroicChance = 0,
                damageAbsorb = 0,
                armorPenetration = 0,
                defense = 1,
                damageReduction = 0,
            },
            modifiers = {},
        },
        Ability = {
            abilities = {punch = true},
            cooldowns = {},
        },
        Buffs = {activeBuffs = {}},
    },

    soul = {
        Renderable = {tileIndex = 3},
        Actor = {prototypeId = "soul", displayName = "游魂", xpReward = 8},
        AIState = {state = "idle", alertedTurn = 0, targetX = nil, targetY = nil},
        Weapon = {weaponId = "fangs"},
        Stats = {
            base = {strength = 5, agility = 4, sensing = 3, spirit = 2, magic = 1, tenacity = 0},
            current = {hp = 22, energy = 20},
            max = {hp = 22, energy = 20},
            computed = {
                physicalDamageBonus = 0, blockChance = 0, blockPower = 0, dodge = 0,
                hitRate = 0, handsPower = 0, critChance = 0.02, critMultiplier = 1.2,
                fieldOfView = 5, sanPower = 0, naturalResistance = 0, cooling = 0,
                magicPower = 0, magicDownFloat = 0, magicCooling = 0, magicUpFloat = 0,
                counterChance = 0, magicResistance = 0, darkResistance = 0,
                heroicChance = 0, damageAbsorb = 0, armorPenetration = 0,
                defense = 0, damageReduction = 0,
            },
            modifiers = {},
        },
        Ability = {abilities = {punch = true}, cooldowns = {}},
        Buffs = {activeBuffs = {}},
    },

    rat = {
        Renderable = sprite(4, "rat", 24, 3, 22, 19),
        Actor = {prototypeId = "rat", displayName = "Rat", xpReward = 10},
        AIState = {state = "idle", alertedTurn = 0, targetX = nil, targetY = nil},
        Weapon = {weaponId = "fangs"},
        Stats = {
            base = {strength = 4, agility = 8, sensing = 2, spirit = 2, magic = 2, tenacity = 0},
            current = {hp = 14, energy = 20},
            max = {hp = 14, energy = 20},
            computed = {
                physicalDamageBonus = 0,
                blockChance = 0,
                blockPower = 0,
                dodge = 0,
                hitRate = 0,
                handsPower = 0,
                critChance = 0.10,
                critMultiplier = 1.5,
                fieldOfView = 5,
                sanPower = 0,
                naturalResistance = 0,
                cooling = 0,
                magicPower = 0,
                magicDownFloat = 0,
                magicCooling = 0,
                magicUpFloat = 0,
                counterChance = 0,
                magicResistance = 0,
                darkResistance = 0,
                heroicChance = 0,
                damageAbsorb = 0,
                armorPenetration = 0,
                defense = 0,
                damageReduction = 0,
            },
            modifiers = {},
        },
        Ability = {
            abilities = {punch = true},
            cooldowns = {},
        },
        Buffs = {activeBuffs = {}},
    },

    orc = {
        Renderable = sprite(5, "orc", 40, 3, 27, 30),
        Actor = {prototypeId = "orc", displayName = "Orc", xpReward = 45},
        AIState = {state = "idle", alertedTurn = 0, targetX = nil, targetY = nil},
        Weapon = {weaponId = "battle_axe"},
        Stats = {
            base = {strength = 12, agility = 3, sensing = 2, spirit = 5, magic = 2, tenacity = 0},
            current = {hp = 65, energy = 40},
            max = {hp = 65, energy = 40},
            computed = {
                physicalDamageBonus = 0,
                blockChance = 0,
                blockPower = 0,
                dodge = 0,
                hitRate = 0,
                handsPower = 0,
                critChance = 0.03,
                critMultiplier = 1.5,
                fieldOfView = 5,
                sanPower = 0,
                naturalResistance = 0,
                cooling = 0,
                magicPower = 0,
                magicDownFloat = 0,
                magicCooling = 0,
                magicUpFloat = 0,
                counterChance = 0,
                magicResistance = 0,
                darkResistance = 0,
                heroicChance = 0,
                damageAbsorb = 0,
                armorPenetration = 0,
                defense = 3,
                damageReduction = 0,
            },
            modifiers = {},
        },
        Ability = {
            abilities = {punch = true},
            cooldowns = {},
        },
        Buffs = {activeBuffs = {}},
    },

    poison_pool = {
        Renderable = {tileIndex = 6},
        Solid = {},
        EffectTile = {
            effectType = "poison",
            damage = 5,
            duration = 3,
            spreadChance = 0.3,
            tickRate = 1
        }
    },

    fire_pool = {
        Renderable = {tileIndex = 7},
        Solid = {},
        EffectTile = {
            effectType = "fire",
            damage = 8,
            duration = 2,
            spreadChance = 0.5,
            tickRate = 1
        }
    },

    -- ── Ground item placeholder ───────────────────────────────────────────
    _item_placeholder = {
        Renderable  = {tileIndex = 9},
        InventoryItem = {itemId = nil, quantity = 1},
    },
}

local content = require("src.core.content").get()
for id, prototype in pairs(content.prototypes) do
    local origin = content.origins and content.origins.prototypes
        and content.origins.prototypes[id] or "<unknown plugin>"
    assert(builtins[id] == nil, "Content prototype '" .. tostring(id)
        .. "' from " .. origin .. " collides with a built-in entity")
    builtins[id] = prototype
end

return builtins