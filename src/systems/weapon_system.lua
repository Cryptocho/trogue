-- WeaponSystem: Resolve weapon stats from definitions + component overrides
-- Priority: component inline values > weapon definition defaults
-- Supports primary/secondary weapon slots

local WeaponDef = require("src.data.definitions.weapon")

local DEFAULT_STATS = {
    weaponType = "melee",
    damageType = "physical",
    baseDamage = 2,
    armorPenetration = 0,
    physicalDamageBonus = 0,
    critChance = 0,
    hitRate = 0,
    staggerRate = 0,
    stunRate = 0,
    knockbackRate = 0,
    immobilizeRate = 0,
    critDamageBonus = 0,
    blockChance = 0,
    blockPower = 0,
    bleedChance = 0,
    enchantDamage = 0,
    limbDamage = 0,
    magicDamage = 0,
    burnChance = 0,
    poisonChance = 0,
    slowRate = 0,
    chainChance = 0,
    magicPenetration = 0,
}

local function resolveField(comp, def, field)
    return (comp and comp[field]) or (def and def[field]) or DEFAULT_STATS[field]
end


local WeaponSystem = {
    priority = 5,
    name     = "WeaponSystem",
}

function WeaponSystem:init(world)
    self.world = world

    -- Load built-in weapon definitions
    self.definitions = {}
    if WeaponDef.builtin then
        for id, def in pairs(WeaponDef.builtin) do
            self.definitions[id] = def
        end
    end

    -- Fallback: unarmed / fists
    self._fistsDef = self.definitions["fists"] or (WeaponDef.builtin and WeaponDef.builtin.fists)
end

function WeaponSystem:update(world, dt)
end

-- Lookup weapon definition by weaponId
-- @param weaponId string
-- @return WeaponDefinition or nil
function WeaponSystem:getDefinition(weaponId)
    local definitions = self.definitions or WeaponDef.builtin or {}
    local fistsDef = self._fistsDef or definitions["fists"]
    if not weaponId then return fistsDef end
    return definitions[weaponId] or fistsDef
end

-- Resolve final weapon stats for an entity
-- Priority: component inline field > weapon definition default
-- @param entityId number
-- @return table resolved weapon stats (merged from definition + component)
function WeaponSystem:getResolvedStats(entityId)
    local comp = self.world and self.world.getComponent
        and self.world:getComponent(entityId, "Weapon")
    local weaponId = comp and comp.weaponId or "fists"
    local def = self:getDefinition(weaponId)

    -- A component is optional, and a custom definition may omit optional fields.
    -- In Lua, zero is truthy, so explicit zero overrides remain intact.
    local resolved = {
        weaponId           = weaponId,
        weaponType         = resolveField(comp, def, "weaponType"),
        damageType         = resolveField(comp, def, "damageType"),

        -- Fixed / inherent
        baseDamage         = resolveField(comp, def, "baseDamage"),
        armorPenetration   = resolveField(comp, def, "armorPenetration"),
        physicalDamageBonus= resolveField(comp, def, "physicalDamageBonus"),

        -- Variable / enchantment
        critChance         = resolveField(comp, def, "critChance"),
        hitRate            = resolveField(comp, def, "hitRate"),
        staggerRate        = resolveField(comp, def, "staggerRate"),
        stunRate           = resolveField(comp, def, "stunRate"),
        knockbackRate      = resolveField(comp, def, "knockbackRate"),
        immobilizeRate     = resolveField(comp, def, "immobilizeRate"),
        critDamageBonus    = resolveField(comp, def, "critDamageBonus"),
        blockChance        = resolveField(comp, def, "blockChance"),
        blockPower         = resolveField(comp, def, "blockPower"),
        bleedChance        = resolveField(comp, def, "bleedChance"),
        enchantDamage      = resolveField(comp, def, "enchantDamage"),
        limbDamage         = resolveField(comp, def, "limbDamage"),
        magicDamage        = resolveField(comp, def, "magicDamage"),
        burnChance         = resolveField(comp, def, "burnChance"),
        poisonChance       = resolveField(comp, def, "poisonChance"),
        slowRate           = resolveField(comp, def, "slowRate"),
        chainChance        = resolveField(comp, def, "chainChance"),
        magicPenetration   = resolveField(comp, def, "magicPenetration"),
    }

    return resolved
end


-- Convenience: get weapon definition by id
function WeaponSystem:getDefinitionById(weaponId)
    return self:getDefinition(weaponId)
end

-- Convenience: get base damage only  (kept for backward compatibility with RuleEngine)
function WeaponSystem:getBaseDamage(world, entityId)
    local stats = self:getResolvedStats(entityId)
    return stats.baseDamage
end

-- Convenience: get weapon type string  (kept for backward compatibility)
function WeaponSystem:getWeaponType(world, entityId)
    local stats = self:getResolvedStats(entityId)
    return stats.weaponType
end

-- Convenience: get armor penetration  (kept for backward compatibility)
function WeaponSystem:getArmorPenetration(world, entityId)
    local stats = self:getResolvedStats(entityId)
    return stats.armorPenetration
end

-- Convenience: get physical damage bonus  (kept for backward compatibility)
function WeaponSystem:getPhysicalDamageBonus(world, entityId)
    local stats = self:getResolvedStats(entityId)
    return stats.physicalDamageBonus
end

return WeaponSystem