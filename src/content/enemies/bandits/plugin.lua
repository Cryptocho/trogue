local worldScale = require("src.ui.viewport").WORLD_SCALE

local function sprite(index, name, canvas, inkW, inkH)
    local units = 3 / worldScale
    return {
        tileIndex = index,
        sprite = "assets/sprites/" .. name .. ".png",
        nativeFacingRight = name == "bandit_blade_b"
            or name == "bandit_archer_a" or name == "bandit_archer_b",
        footPivotX = name == "bandit_spear_a" and 13
            or name == "bandit_spear_b" and 13.5 or nil,
        drawWidth = canvas * units,
        drawHeight = canvas * units,
        inkWidth = inkW * units,
        inkHeight = inkH * units,
    }
end

local function bandit(id, canvas, tileIndex, inkW, inkH, displayName,
    weaponId, xpReward, stats, abilities, fieldOfView)
    local prototype = {
        Renderable = sprite(tileIndex, id, canvas, inkW, inkH),
        Actor = {prototypeId = id, displayName = displayName, xpReward = xpReward},
        AIState = {state = "idle", alertedTurn = 0, targetX = nil, targetY = nil},
        Weapon = {weaponId = weaponId},
        Stats = {
            base = {
                strength = stats.strength, agility = stats.agility,
                sensing = stats.sensing or 4, spirit = stats.spirit or 3,
                magic = 2, tenacity = stats.tenacity or 0,
            },
            current = {hp = stats.hp, energy = stats.energy or 30},
            max = {hp = stats.hp, energy = stats.energy or 30},
            computed = {
                physicalDamageBonus = 0, blockChance = 0, blockPower = 0, dodge = 0,
                hitRate = 0, handsPower = 0, critChance = stats.critChance or 0.05,
                critMultiplier = 1.5, fieldOfView = fieldOfView or 5,
                sanPower = 0, naturalResistance = 0, cooling = 0, magicPower = 0,
                magicDownFloat = 0, magicCooling = 0, magicUpFloat = 0,
                counterChance = 0, magicResistance = 0, darkResistance = 0,
                heroicChance = 0, damageAbsorb = 0, armorPenetration = 0,
                defense = stats.defense or 0, damageReduction = 0,
            },
            modifiers = {},
        },
        Ability = {abilities = {}, cooldowns = {}},
        Buffs = {activeBuffs = {}},
    }
    for _, abilityId in ipairs(abilities) do
        prototype.Ability.abilities[abilityId] = true
    end
    return prototype
end

return {
    id = "bandits",
    requires = {"dagger"},
    prototypes = {
        bandit_spear_a = bandit("bandit_spear_a", 32, 10, 19, 30,
            "持叉土匪", "spear", 30,
            {hp = 44, energy = 30, strength = 9, agility = 5, spirit = 3, defense = 1, critChance = 0.05},
            {"bandit_strike"}, 4),
        bandit_spear_b = bandit("bandit_spear_b", 32, 11, 20, 31,
            "持叉土匪", "spear", 30,
            {hp = 44, energy = 30, strength = 9, agility = 5, spirit = 3, defense = 1, critChance = 0.05},
            {"bandit_strike"}, 4),
        bandit_blade_a = bandit("bandit_blade_a", 32, 12, 21, 30,
            "持刀土匪", "shortsword", 30,
            {hp = 38, energy = 30, strength = 8, agility = 8, spirit = 3, defense = 0, critChance = 0.08},
            {"bandit_strike"}, 4),
        bandit_blade_b = bandit("bandit_blade_b", 32, 13, 26, 29,
            "持刀土匪", "shortsword", 30,
            {hp = 38, energy = 30, strength = 8, agility = 8, spirit = 3, defense = 0, critChance = 0.08},
            {"bandit_strike"}, 4),
        bandit_archer_a = bandit("bandit_archer_a", 32, 14, 26, 29,
            "弓箭土匪", "shortbow", 28,
            {hp = 32, energy = 30, strength = 6, agility = 8, sensing = 6, spirit = 3, defense = 0, critChance = 0.06},
            {"bandit_strike", "bandit_bow_shot"}, 5),
        bandit_archer_b = bandit("bandit_archer_b", 32, 15, 24, 30,
            "弓箭土匪", "shortbow", 28,
            {hp = 32, energy = 30, strength = 6, agility = 8, sensing = 6, spirit = 3, defense = 0, critChance = 0.06},
            {"bandit_strike", "bandit_bow_shot"}, 5),
        bandit_barha = bandit("bandit_barha", 40, 16, 30, 35,
            "强盗头目·巴尔哈", "mace", 150,
            {hp = 140, energy = 60, strength = 13, agility = 3, spirit = 5, tenacity = 1,
                defense = 3, critChance = 0.04},
            {"bandit_strike"}, 4),
        bandit_babo = bandit("bandit_babo", 32, 17, 26, 31,
            "强盗头目·巴伯", "dagger", 150,
            {hp = 95, energy = 60, strength = 9, agility = 12, sensing = 6, spirit = 4,
                defense = 1, critChance = 0.15},
            {"bandit_strike"}, 5),
    },
    install = function(engine)
        return require("src.content.enemies.bandits.abilities").register(engine)
    end,
}
