-- StatsComponent: Entity attributes (base, current, max, computed, modifiers)
-- Pure data component
-- Pure data component: entity attribute values

local StatsComponent = {
    base = {
        strength = 10,
        agility = 5,
        sensing = 5,
        spirit = 5,
        magic = 5,
        tenacity = 0,
    },
    current = {
        hp = 10,
        energy = 50,
    },
    max = {
        hp = 10,
        energy = 50,
    },
    computed = {
        weaponDamagePercent = 0,
        physicalDamageBonus = 0,
        blockChance = 0, -- percentage points
        blockPower = 0,
        dodge = 0, -- percentage points
        hitRate = 0, -- percentage points
        handsPower = 0,
        critChance = 0.05, -- fraction
        critMultiplier = 1.5,
        fieldOfView = 8,
        sanPower = 0,
        naturalResistance = 0,
        tenacity = 0, -- base and active modifiers
        controlResistance = 0, -- fraction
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
        damageReduction = 0, -- fraction
        defense = 0,
    },
    modifiers = {},
    _baseComputed = nil,
    _baseAttributes = nil,
    _baseMaxHp = nil,
    _baseMaxEnergy = nil,
    _progressionDeltas = nil,
}

return StatsComponent