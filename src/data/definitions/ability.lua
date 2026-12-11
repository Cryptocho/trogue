-- AbilityDefinition: Ability definitions
-- Ability definitions (Gameplay Layer)

-- Ability modes
local AbilityMode = {
    ACTIVATED = "activated",     -- Activated ability
    SUSTAINED = "sustained",     -- Sustained ability
    PASSIVE = "passive",         -- Passive ability
}

-- Target types
local TargetType = {
    SELF = "self",               -- Self
    SINGLE = "single",           -- Single target
    AREA = "area",               -- AOE area
    LINE = "line",               -- Linear
    CONE = "cone",               -- Cone
}

-- Create ability definition
-- @param def table: Ability definition data
-- @return AbilityDefinition
local function createAbilityDefinition(def)
    return {
        -- Basic info
        id = def.id or error("Ability id required"),
        name = def.name or def.id,
        description = def.description or "",
        
        -- Ability mode (MVP only supports activated)
        mode = def.mode or AbilityMode.ACTIVATED,
        
        -- Cooldown (turns)
        cooldown = def.cooldown or 0,
        minCooldown = def.minCooldown or 0,  -- Min cooldown (talent reduction)
        
        -- Cost
        cost = def.cost or {},  -- {energy = 10, hp = 0, etc.}
        
        -- Target selection
        targetType = def.targetType or TargetType.SINGLE,
        range = def.range or 1,        -- Ability range
        radius = def.radius or 0,       -- AOE radius
        
        -- Effect list
        effects = def.effects or {},    -- {effectId1, effectId2, ...}
        
        -- Icon/resource
        icon = def.icon or nil,
        
        -- Cast animation time (optional)
        castTime = def.castTime or 0,
        
        -- Tags
        tags = def.tags or {},

        -- Passive buff ID (used by applyPassiveAbilities to auto-apply permanent buff)
        passiveBuff = def.passiveBuff or nil,

        -- Range function for mouse aiming: (sourceX, sourceY, targetX, targetY, mapW, mapH) -> {{x,y},...}
        rangeFunc = def.rangeFunc or nil,

        -- Effect area function: (sourceX, sourceY, targetX, targetY, mapW, mapH) -> {{x,y},...}
        -- Determines which tiles are affected by the ability (supersedes targetType)
        effectAreaFunc = def.effectAreaFunc or nil,
        -- Aim and cast metadata used by controls and RuleEngine hooks.
        minRange = def.minRange or def.range or 1,
        maxRange = def.maxRange or def.range or 1,
        castImmediately = def.castImmediately or false,
        hotbarSlot = def.hotbarSlot,
        skillPointCost = def.skillPointCost or 0,
        unlockedByDefault = def.unlockedByDefault or false,
        requiresLineOfSight = def.requiresLineOfSight or false,
        requiresPassableTarget = def.requiresPassableTarget or false,
        allowEmptyTargets = def.allowEmptyTargets or false,
        noWeaponHitProcs = def.noWeaponHitProcs or false,
        requiresHostileTarget = def.requiresHostileTarget or false,
        greatswordAttack = def.greatswordAttack or false,
        attackMetadata = def.attackMetadata or nil,
        requiresWeaponTags = def.requiresWeaponTags or nil,
    }
end
local function isInBounds(x, y, mapW, mapH)
    return x >= 1 and x <= mapW and y >= 1 and y <= mapH
end

local function makeRangeFunc(minRange, maxRange)
    return function(sx, sy, tx, ty, mapW, mapH)
        local tiles = {}
        for dy = -maxRange, maxRange do
            for dx = -maxRange, maxRange do
                local distance = math.max(math.abs(dx), math.abs(dy))
                local x, y = sx + dx, sy + dy
                if distance >= minRange and distance <= maxRange and isInBounds(x, y, mapW, mapH) then
                    tiles[#tiles + 1] = {x = x, y = y}
                end
            end
        end
        return tiles
    end
end

local function singleTileArea(sx, sy, tx, ty, mapW, mapH)
    if isInBounds(tx, ty, mapW, mapH) then return {{x = tx, y = ty}} end
    return {}
end

local function frontArcArea(sx, sy, tx, ty, mapW, mapH)
    local dx = tx > sx and 1 or (tx < sx and -1 or 0)
    local dy = ty > sy and 1 or (ty < sy and -1 or 0)
    if dx == 0 and dy == 0 then return {} end
    local flankX, flankY = -dy, dx
    local tiles = {}
    for _, offset in ipairs({-1, 0, 1}) do
        local x, y = tx + flankX * offset, ty + flankY * offset
        if isInBounds(x, y, mapW, mapH) then
            tiles[#tiles + 1] = {x = x, y = y}
        end
    end
    return tiles
end

local adjacentRange = makeRangeFunc(1, 1)
local leapAimRange = makeRangeFunc(1, 3)
local singleTargetAreaFunc = singleTileArea
local stepSlashArea = frontArcArea

local function selfRange(sx, sy, tx, ty, mapW, mapH)
    if isInBounds(sx, sy, mapW, mapH) then return {{x = sx, y = sy}} end
    return {}
end


-- Default export
return {
    -- Constants
    Mode = AbilityMode,
    TargetType = TargetType,
    
    -- Factory function
    create = createAbilityDefinition,
    
    -- Built-in abilities (for MVP)
    builtin = {
        -- Basic attack
        punch = createAbilityDefinition({
            id = "punch",
            name = "Punch",
            description = "Melee attack, deals minor damage",
            mode = AbilityMode.ACTIVATED,
            cooldown = 0,
            cost = {},
            targetType = TargetType.SINGLE,
            range = 1,
            effects = {"damage_physical"},
            rangeFunc = function(sx, sy, tx, ty, mapW, mapH)
                local tiles = {}
                for dy = -1, 1 do
                    for dx = -1, 1 do
                        if dx ~= 0 or dy ~= 0 then
                            local nx, ny = sx + dx, sy + dy
                            if nx >= 1 and nx <= mapW and ny >= 1 and ny <= mapH then
                                table.insert(tiles, {x = nx, y = ny})
                            end
                        end
                    end
                end
                return tiles
            end,
            effectAreaFunc = function(sx, sy, tx, ty, mapW, mapH)
                return {{x = tx, y = ty}}
            end,
        }),
        
        -- Heal
        heal = createAbilityDefinition({
            id = "heal",
            name = "Heal",
            description = "Restore health to self",
            mode = AbilityMode.ACTIVATED,
            cooldown = 3,
            cost = {energy = 5},
            targetType = TargetType.SELF,
            range = 0,
            effects = {"heal_minor"},
            rangeFunc = function(sx, sy, tx, ty, mapW, mapH)
                return {{x = sx, y = sy}}
            end,
            effectAreaFunc = function(sx, sy, tx, ty, mapW, mapH)
                return {{x = sx, y = sy}}
            end,
        }),
        
        -- Fireball
        fireball = createAbilityDefinition({
            id = "fireball",
            name = "Fireball",
            description = "Deal fire damage to an area",
            mode = AbilityMode.ACTIVATED,
            cooldown = 4,
            cost = {energy = 15},
            targetType = TargetType.AREA,
            range = 5,
            radius = 2,
            effects = {"damage_fire", "burn"},
            rangeFunc = function(sx, sy, tx, ty, mapW, mapH)
                local tiles = {}
                for dy = -5, 5 do
                    for dx = -5, 5 do
                        if math.max(math.abs(dx), math.abs(dy)) <= 5 then
                            local nx, ny = sx + dx, sy + dy
                            if nx >= 1 and nx <= mapW and ny >= 1 and ny <= mapH then
                                table.insert(tiles, {x = nx, y = ny})
                            end
                        end
                    end
                end
                return tiles
            end,
            effectAreaFunc = function(sx, sy, tx, ty, mapW, mapH)
                local tiles = {}
                for dy = -2, 2 do
                    for dx = -2, 2 do
                        if math.max(math.abs(dx), math.abs(dy)) <= 2 then
                            local nx, ny = tx + dx, ty + dy
                            if nx >= 1 and nx <= mapW and ny >= 1 and ny <= mapH then
                                table.insert(tiles, {x = nx, y = ny})
                            end
                        end
                    end
                end
                return tiles
            end,
        }),
        
        -- Shield
        shield = createAbilityDefinition({
            id = "shield",
            name = "Shield",
            description = "Apply shield buff to self",
            mode = AbilityMode.ACTIVATED,
            cooldown = 5,
            cost = {energy = 10},
            targetType = TargetType.SELF,
            range = 0,
            effects = {"buff_shield"},
            rangeFunc = function(sx, sy, tx, ty, mapW, mapH)
                return {{x = sx, y = sy}}
            end,
            effectAreaFunc = function(sx, sy, tx, ty, mapW, mapH)
                return {{x = sx, y = sy}}
            end,
        }),

        -- Passive Strength (legacy passive used by existing enemies)
        passive_strength = createAbilityDefinition({
            id = "passive_strength",
            name = "Passive Strength",
            description = "Increases physical damage by 3",
            mode = AbilityMode.PASSIVE,
            tags = {"passive"},
            passiveBuff = "passive_strength_buff",
        }),

        basic_attack = createAbilityDefinition({
            id = "basic_attack",
            name = "Strike",
            description = "Strike one adjacent enemy with your weapon.",
            mode = AbilityMode.ACTIVATED,
            cooldown = 0,
            cost = {},
            targetType = TargetType.SINGLE,
            range = 1,
            minRange = 1,
            maxRange = 1,
            effects = {"gs_basic_damage"},
            tags = {"attack", "greatsword"},
            hotbarSlot = 1,
            unlockedByDefault = true,
            requiresHostileTarget = true,
            greatswordAttack = true,
            attackMetadata = {damageFormula = {basePercent = 1.0}},
            rangeFunc = adjacentRange,
            effectAreaFunc = singleTargetAreaFunc,
        }),

        gs_step_slash = createAbilityDefinition({
            id = "gs_step_slash",
            name = "Step Slash",
            description = "Step into an empty adjacent tile, then slash a three-tile front arc.",
            mode = AbilityMode.ACTIVATED,
            cooldown = 4,
            cost = {energy = 10},
            targetType = TargetType.AREA,
            range = 1,
            minRange = 1,
            maxRange = 1,
            radius = 1,
            effects = {"gs_step_slash_damage"},
            tags = {"attack", "greatsword", "area"},
            hotbarSlot = 2,
            unlockedByDefault = true,
            requiresHostileTarget = true,
            greatswordAttack = true,
            attackMetadata = {
                damageFormula = {basePercent = 1.2, statScaling = {{stat = "strength", multiplier = 2}}},
                knockbackChance = {base = 0.40, stat = "agility", multiplier = 0.02, cap = 1.0},
                knockbackDistance = 1,
            },
            rangeFunc = adjacentRange,
            effectAreaFunc = stepSlashArea,
        }),

        gs_heavy_cleave = createAbilityDefinition({
            id = "gs_heavy_cleave",
            name = "Heavy Cleave",
            description = "A heavy adjacent strike that pierces armor and can cause three turns of bleeding.",
            mode = AbilityMode.ACTIVATED,
            cooldown = 5,
            cost = {energy = 12},
            targetType = TargetType.SINGLE,
            range = 1,
            minRange = 1,
            maxRange = 1,
            effects = {"gs_heavy_cleave_damage"},
            tags = {"attack", "greatsword"},
            hotbarSlot = 3,
            skillPointCost = 1,
            requiresHostileTarget = true,
            greatswordAttack = true,
            attackMetadata = {
                damageFormula = {basePercent = 1.5, statScaling = {{stat = "strength", multiplier = 3}}},
                armorPenBonusFormula = {base = 4, stat = "sensing", multiplier = 0.5, rounding = "floor"},
                bleedChance = {base = 0.40, stat = "sensing", multiplier = 0.02, cap = 1.0},
                bleedDuration = 3,
            },
            rangeFunc = adjacentRange,
            effectAreaFunc = singleTargetAreaFunc,
        }),

        gs_stance = createAbilityDefinition({
            id = "gs_stance",
            name = "Greatsword Stance",
            description = "Adopt a ten-turn stance that improves defense and empowers every third Greatsword attack.",
            mode = AbilityMode.ACTIVATED,
            cooldown = 10,
            cost = {energy = 10},
            targetType = TargetType.SELF,
            range = 0,
            minRange = 0,
            maxRange = 0,
            effects = {},
            tags = {"greatsword", "stance"},
            hotbarSlot = 4,
            skillPointCost = 1,
            castImmediately = true,
            rangeFunc = selfRange,
            effectAreaFunc = selfRange,
            attackMetadata = {
                buffId = "gs_stance_buff",
                duration = 10,
                armorWeightBonuses = {
                    heavy = {blockChance = 10, blockPower = 12},
                    light = {dodge = 7, critChance = 0.07},
                },
                thirdAttackEvery = 3,
                cleaveDamageScale = 0.75,
                cleaveTargetLimit = 2,
            },
        }),

        gs_wolf_leap = createAbilityDefinition({
            id = "gs_wolf_leap",
            name = "Wolf Leap",
            description = "Leap to an open tile in sight within two tiles (three with Agility 20+).",
            mode = AbilityMode.ACTIVATED,
            cooldown = 6,
            cost = {energy = 8},
            targetType = TargetType.SINGLE,
            range = 3,
            minRange = 1,
            maxRange = 3,
            effects = {},
            tags = {"greatsword", "movement"},
            hotbarSlot = 5,
            skillPointCost = 1,
            requiresLineOfSight = true,
            requiresPassableTarget = true,
            allowEmptyTargets = true,
            rangeFunc = leapAimRange,
            effectAreaFunc = singleTargetAreaFunc,
        }),

        gs_brutal_training = createAbilityDefinition({
            id = "gs_brutal_training",
            name = "Brutal Training",
            description = "While wielding a two-handed sword, gain +4% crit chance, +5 max energy, and +5 tenacity.",
            mode = AbilityMode.PASSIVE,
            cooldown = 0,
            cost = {},
            targetType = TargetType.SELF,
            range = 0,
            effects = {},
            skillPointCost = 1,
            tags = {"passive", "greatsword"},
            passiveBuff = "gs_brutal_training_buff",
            requiresWeaponTags = {"two-handed", "sword"},
        }),
    },
}
