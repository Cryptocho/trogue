-- EffectDefinition: Effect definitions
-- Effect definitions (Gameplay Layer)

-- Effect types
local EffectType = {
    DAMAGE = "damage",
    HEAL = "heal",
    RESTORE_ENERGY = "restore_energy",
    BUFF = "buff",
    DEBUFF = "debuff",
    KNOCKBACK = "knockback",
    SEARCH = "search",
}

-- Damage types
local DamageType = {
    PHYSICAL = "physical",
    FIRE = "fire",
    ICE = "ice",
    LIGHTNING = "lightning",
    POISON = "poison",
    ARCANE = "arcane",
    DARK = "dark",
}

-- Create effect definition
-- @param def table: Effect definition data
-- @return EffectDefinition
local function createEffectDefinition(def)
    return {
        -- Basic info
        id = def.id or error("Effect id required"),
        name = def.name or def.id,
        description = def.description or "",
        
        -- Effect type
        type = def.type or EffectType.DAMAGE,
        
        -- Damage, healing, and resource values
        value = def.value or 0,
        valueScale = def.valueScale or {},
        valueFormula = def.valueFormula or nil,
        damageType = def.damageType or DamageType.PHYSICAL,
        buffId = def.buffId or nil,
        duration = def.duration or 0,
        tags = def.tags or {},
        chance = def.chance or nil,
        chanceFormula = def.chanceFormula or nil,
        hitBonus = def.hitBonus or 0,
        critBonus = def.critBonus or 0,
        armorPenBonus = def.armorPenBonus or 0,
        requiresHit = def.requiresHit or false,
        applyOnMiss = def.applyOnMiss or false,
        cures = def.cures or {},
        noWeaponHitProcs = def.noWeaponHitProcs or false,
    }
end

-- Default export
return {
    -- Constants
    Type = EffectType,
    DamageType = DamageType,
    
    -- Factory function
    create = createEffectDefinition,
    
    -- Built-in effects (for MVP)
    builtin = {
        -- Physical damage
        damage_physical = createEffectDefinition({
            id = "damage_physical",
            name = "Physical Damage",
            description = "Deals physical damage",
            type = EffectType.DAMAGE,
            value = 5,
            damageType = DamageType.PHYSICAL,
        }),
        
        -- Fire damage
        damage_fire = createEffectDefinition({
            id = "damage_fire",
            name = "Fire Damage",
            description = "Deals fire damage",
            type = EffectType.DAMAGE,
            value = 8,
            damageType = DamageType.FIRE,
        }),
        
        -- Minor heal
        heal_minor = createEffectDefinition({
            id = "heal_minor",
            name = "Minor Heal",
            description = "Restores minor health",
            type = EffectType.HEAL,
            value = 10,
        }),
        
        -- Shield buff
        buff_shield = createEffectDefinition({
            id = "buff_shield",
            name = "Shield",
            description = "Grants shield protection",
            type = EffectType.BUFF,
            buffId = "shield",
            duration = 3,
        }),
        
        -- Burn debuff
        burn = createEffectDefinition({
            id = "burn",
            name = "Burn",
            description = "Takes fire damage each turn",
            type = EffectType.DEBUFF,
            buffId = "burning",
            duration = 3,  -- 3 ticks total (decremented first, ticked if >= 0)
        }),
        
        -- Burn damage (DOT tick)
        burn_damage = createEffectDefinition({
            id = "burn_damage",
            name = "Burn Damage",
            description = "Burn DOT damage",
            type = EffectType.DAMAGE,
            value = 8,
            damageType = DamageType.FIRE,
        }),

        -- Knockback
        knockback_1 = createEffectDefinition({
            id = "knockback_1",
            name = "Knockback",
            description = "Knocks target back 3 tiles",
            type = EffectType.KNOCKBACK,
            value = 3,
        }),

        -- Opportunity Attack (enemy attacks when player leaves adjacent tile)
        opportunity_attack = createEffectDefinition({
            id = "opportunity_attack",
            name = "Opportunity Attack",
            description = "Attack when target leaves adjacent tile",
            type = EffectType.DAMAGE,
            valueFormula = {
                basePercent = 0.5,
                statScaling = {{stat = "strength", multiplier = 2}},
            },
            damageType = DamageType.PHYSICAL,
            chance = 0.5,
        }),

        -- Utility search: main.lua reveals visible traps and hidden doors on
        -- the synchronous SearchRequest event.
        search_area = createEffectDefinition({
            id = "search_area",
            name = "Search",
            description = "Reveals traps and hidden doors within the current field of view",
            type = EffectType.SEARCH,
        }),

        -- Greatsword attacks; primary damage is scaled by the ordered RuleEngine pipeline.
        gs_basic_damage = createEffectDefinition({
            id = "gs_basic_damage",
            name = "Greatsword Strike",
            type = EffectType.DAMAGE,
            valueFormula = {basePercent = 1.0},
            damageType = DamageType.PHYSICAL,
        }),
        gs_step_slash_damage = createEffectDefinition({
            id = "gs_step_slash_damage",
            name = "Step Slash",
            type = EffectType.DAMAGE,
            valueFormula = {basePercent = 0.2, statScaling = {{stat = "strength", multiplier = 2}}},
            damageType = DamageType.PHYSICAL,
        }),
        gs_heavy_cleave_damage = createEffectDefinition({
            id = "gs_heavy_cleave_damage",
            name = "Heavy Cleave",
            type = EffectType.DAMAGE,
            valueFormula = {basePercent = 0.5, statScaling = {{stat = "strength", multiplier = 3}}},
            damageType = DamageType.PHYSICAL,
        }),
        gs_stance_cleave_damage = createEffectDefinition({
            id = "gs_stance_cleave_damage",
            name = "Stance Cleave",
            type = EffectType.DAMAGE,
            valueFormula = {basePercent = 1.0},
            damageType = DamageType.PHYSICAL,
        }),
        gs_lunge_damage = createEffectDefinition({
            id = "gs_lunge_damage", name = "Arrowstep Slash", type = EffectType.DAMAGE,
            valueFormula = {
                basePercent = 0,
                statScaling = {
                    {stat = "strength", multiplier = 1.5},
                    {stat = "sensing", multiplier = 1},
                    {stat = "agility", multiplier = 2},
                },
            },
            damageType = DamageType.PHYSICAL,
        }),
        gs_wolf_slash_damage = createEffectDefinition({
            id = "gs_wolf_slash_damage", name = "Wolf Leap Slash", type = EffectType.DAMAGE,
            valueFormula = {basePercent = 1, statScaling = {{stat = "strength", multiplier = 2}}},
            damageType = DamageType.PHYSICAL,
        }),
        gs_heavy_lunge_damage = createEffectDefinition({
            id = "gs_heavy_lunge_damage", name = "Heavy Arrowstep Slash", type = EffectType.DAMAGE,
            valueFormula = {
                basePercent = 0.20,
                statScaling = {
                    {stat = "strength", multiplier = 1.5},
                    {stat = "sensing", multiplier = 1},
                    {stat = "agility", multiplier = 2},
                },
            },
            damageType = DamageType.PHYSICAL,
        }),
        dg_ambush_damage = createEffectDefinition({
            id = "dg_ambush_damage", name = "Ambush", type = EffectType.DAMAGE,
            valueFormula = {basePercent = 0.6, statScaling = {{stat = "agility", multiplier = 2}}},
            damageType = DamageType.PHYSICAL,
        }),
        dg_weakness_damage = createEffectDefinition({
            id = "dg_weakness_damage", name = "Weakpoint Strike", type = EffectType.DAMAGE,
            valueFormula = {basePercent = 1},
            damageType = DamageType.PHYSICAL,
        }),
        dg_hunt_damage = createEffectDefinition({
            id = "dg_hunt_damage", name = "Hunt", type = EffectType.DAMAGE,
            valueFormula = {basePercent = 1},
            damageType = DamageType.PHYSICAL,
        }),
        dg_parry_damage = createEffectDefinition({
            id = "dg_parry_damage", name = "Riposte", type = EffectType.DAMAGE,
            valueFormula = {basePercent = 0.6},
            damageType = DamageType.PHYSICAL,
            noWeaponHitProcs = true,
        }),
        counter_attack = createEffectDefinition({
            id = "counter_attack", name = "Counterattack", type = EffectType.DAMAGE,
            valueFormula = {basePercent = 0.5},
            damageType = DamageType.PHYSICAL,
            noWeaponHitProcs = true,
        }),

        -- Core status applications.
        bleeding = createEffectDefinition({
            id = "bleeding", name = "Bleeding", type = EffectType.DEBUFF,
            buffId = "bleeding", duration = 3, requiresHit = true,
        }),
        stunned = createEffectDefinition({
            id = "stunned", name = "Stunned", type = EffectType.DEBUFF,
            buffId = "stunned", duration = 1, requiresHit = true,
        }),
        confused = createEffectDefinition({
            id = "confused", name = "Confused", type = EffectType.DEBUFF,
            buffId = "confused", duration = 3, requiresHit = true,
        }),
        bleed_damage = createEffectDefinition({
            id = "bleed_damage",
            name = "Bleeding",
            type = EffectType.DAMAGE,
            valueFormula = {targetMaxHpPercent = 0.03, flatBonus = 2},
            damageType = DamageType.PHYSICAL,
        }),

        -- Inventory consumables.
        heal_potion = createEffectDefinition({
            id = "heal_potion", name = "Health Potion", type = EffectType.HEAL, value = 35,
        }),
        restore_energy_minor = createEffectDefinition({
            id = "restore_energy_minor", name = "Energy Potion",
            type = EffectType.RESTORE_ENERGY, value = 25,
        }),
        bandage = createEffectDefinition({
            id = "bandage", name = "Bandage", type = EffectType.HEAL, value = 10,
            cures = {"bleeding"},
        }),

    },
}
