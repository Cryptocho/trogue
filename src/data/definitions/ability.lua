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
        maxCharges = def.maxCharges or nil,
        chargeCooldown = def.chargeCooldown or nil,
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

local function makeStraightRangeFunc(maxRange, minRange)
    local directions = {
        {-1, -1}, {0, -1}, {1, -1}, {-1, 0},
        {1, 0}, {-1, 1}, {0, 1}, {1, 1},
    }
    return function(sx, sy, tx, ty, mapW, mapH)
        local tiles = {}
        for _, direction in ipairs(directions) do
            for distance = minRange or 1, maxRange do
                local x, y = sx + direction[1] * distance, sy + direction[2] * distance
                if isInBounds(x, y, mapW, mapH) then tiles[#tiles + 1] = {x = x, y = y} end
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

-- A lunging strike arcs over the three adjacent neighbors facing the target,
-- including the cardinal flanks of a diagonal strike.
local function lungeArea(sx, sy, tx, ty, mapW, mapH)
    local dx = tx > sx and 1 or (tx < sx and -1 or 0)
    local dy = ty > sy and 1 or (ty < sy and -1 or 0)
    if dx == 0 and dy == 0 then return {} end
    local tiles = {}
    local function add(x, y)
        if isInBounds(x, y, mapW, mapH) then tiles[#tiles + 1] = {x = x, y = y} end
    end
    add(tx, ty)
    if dx ~= 0 and dy ~= 0 then
        add(tx - dx, ty)
        add(tx, ty - dy)
    else
        for _, side in ipairs({-1, 1}) do
            add(tx - side * dy, ty + side * dx)
        end
    end
    return tiles
end

local adjacentRange = makeRangeFunc(1, 1)
local leapAimRange = makeRangeFunc(1, 3)
local daggerDashRange = makeStraightRangeFunc(3)
local daggerEscapeRange = makeRangeFunc(1, 4)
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
            name = "普通攻击",
            description = "使用当前武器攻击一名相邻敌人。",
            mode = AbilityMode.ACTIVATED,
            cooldown = 0,
            cost = {},
            targetType = TargetType.SINGLE,
            range = 1,
            minRange = 1,
            maxRange = 1,
            effects = {"gs_basic_damage"},
            tags = {"attack"},
            hotbarSlot = 1,
            unlockedByDefault = true,
            requiresHostileTarget = true,
            greatswordAttack = true,
            attackMetadata = {damageFormula = {basePercent = 1.0}},
            rangeFunc = adjacentRange,
            effectAreaFunc = singleTargetAreaFunc,
        }),

        search = createAbilityDefinition({
            id = "search",
            name = "探查",
            description = "探查当前视野内的陷阱与隐藏门。无冷却，不消耗精力。",
            mode = AbilityMode.ACTIVATED,
            cooldown = 0,
            cost = {},
            targetType = TargetType.SELF,
            range = 0,
            minRange = 0,
            maxRange = 0,
            effects = {"search_area"},
            tags = {"utility", "search"},
            castImmediately = true,
            allowEmptyTargets = true,
            rangeFunc = selfRange,
            effectAreaFunc = selfRange,
        }),

        gs_step_slash = createAbilityDefinition({
            id = "gs_step_slash",
            name = "前踏斩",
            description = "踏前斩击前方三格：造成 20% 武器基础伤害 + 2 倍力量伤害，击退率为 40% + 2 倍敏捷百分点。",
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
            requiresWeaponTags = {"two-handed", "sword"},
            attackMetadata = {
                damageFormula = {basePercent = 0.2, statScaling = {{stat = "strength", multiplier = 2}}},
                knockbackChance = {base = 0.40, stat = "agility", multiplier = 0.02, cap = 1.0},
                knockbackDistance = 1,
            },
            rangeFunc = adjacentRange,
            effectAreaFunc = stepSlashArea,
        }),

        gs_heavy_cleave = createAbilityDefinition({
            id = "gs_heavy_cleave",
            name = "狠劈",
            description = "造成 50% 武器基础伤害 + 3 倍力量伤害。穿透目标 10% + 3 倍感知百分点的防御，出血率为 40% + 2 倍感知百分点。",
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
            requiresWeaponTags = {"two-handed", "sword"},
            attackMetadata = {
                damageFormula = {basePercent = 0.5, statScaling = {{stat = "strength", multiplier = 3}}},
                armorPenPercent = {base = 0.10, stat = "sensing", multiplier = 0.03},
                bleedChance = {base = 0.40, stat = "sensing", multiplier = 0.02, cap = 1.0},
                bleedDuration = 3,
            },
            rangeFunc = adjacentRange,
            effectAreaFunc = singleTargetAreaFunc,
        }),

        gs_stance = createAbilityDefinition({
            id = "gs_stance",
            name = "大剑架势",
            description = "维持 15 回合，坚忍 +5。重装：格挡率 +10%、格挡值 +12、反击率 +5%；轻装：闪避、暴击、反击率各 +7%。每第三次命中的大剑攻击横扫前方五个相邻格。",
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
            greatswordAttack = true,
            requiresWeaponTags = {"two-handed", "sword"},
            rangeFunc = selfRange,
            effectAreaFunc = selfRange,
            attackMetadata = {
                buffId = "gs_stance_buff",
                duration = 15,
                armorWeightBonuses = {
                    heavy = {blockChance = 10, blockPower = 12, counterChance = 0.05},
                    light = {dodge = 7, critChance = 0.07, counterChance = 0.07},
                },
                thirdAttackEvery = 3,
                cleaveDamageScale = 0.75,
                cleaveTargetLimit = 5,
            },
        }),

        gs_wolf_leap = createAbilityDefinition({
            id = "gs_wolf_leap",
            name = "狼跃",
            description = "跃至选定的空地，最远两格；敏捷达到 20 时为三格。踩中陷阱时有 50% 几率自动朝安全空地跃开，不额外耗费回合。",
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
            greatswordAttack = true,
            requiresWeaponTags = {"two-handed", "sword"},
            rangeFunc = leapAimRange,
            effectAreaFunc = singleTargetAreaFunc,
        }),

        gs_brutal_training = createAbilityDefinition({
            id = "gs_brutal_training",
            name = "残酷训练",
            description = "持大剑时暴击率提高 4%，能量上限与坚忍各提高 5。",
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

        gs_edge = createAbilityDefinition({
            id = "gs_edge",
            name = "锐锋之势",
            description = "持大剑时，大剑技能施展可叠加锐锋层数，持续 6 回合、最多 3 层；每层使大剑技能能耗降低 5%。大剑击杀另行叠加防御层，每层使闪避、格挡率各提高 3%。",
            mode = AbilityMode.PASSIVE, targetType = TargetType.SELF, range = 0,
            tags = {"passive", "greatsword"}, passiveBuff = "gs_edge_passive_buff",
            skillPointCost = 1, requiresWeaponTags = {"two-handed", "sword"},
        }),

        gs_lunge = createAbilityDefinition({
            id = "gs_lunge",
            name = "箭步斩",
            description = "冲锋一格，下一回合开始时斩击。伤害为 1.5 倍力量 + 感知 + 2 倍敏捷，并附加冲锋时所受伤害。冲锋中无法行动，减伤 33%，闪避与反击率各 -200%。",
            cooldown = 7, cost = {energy = 14}, targetType = TargetType.AREA,
            range = 2, minRange = 2, maxRange = 2, effects = {},
            tags = {"attack", "greatsword", "charge"}, hotbarSlot = 6, skillPointCost = 1,
            requiresHostileTarget = true, greatswordAttack = true,
            requiresWeaponTags = {"two-handed", "sword"},
            attackMetadata = {
                chargeTurns = 1, advanceTiles = 1, damageReduction = 0.33,
                damageFormula = {basePercent = 0, statScaling = {
                    {stat = "strength", multiplier = 1.5},
                    {stat = "sensing", multiplier = 1},
                    {stat = "agility", multiplier = 2},
                }},
            },
            rangeFunc = makeStraightRangeFunc(2, 2), effectAreaFunc = lungeArea,
        }),

        gs_oath = createAbilityDefinition({
            id = "gs_oath",
            name = "无畏誓言",
            description = "持大剑时坚忍 +5，魔法、自然和邪术抗性各 +5%，英勇率 +10%。生命不高于四分之一时可触发英勇，每局一次，减伤 25%，持续两回合。",
            mode = AbilityMode.PASSIVE, targetType = TargetType.SELF, range = 0,
            tags = {"passive", "greatsword"}, passiveBuff = "gs_oath_buff",
            skillPointCost = 1, requiresWeaponTags = {"two-handed", "sword"},
        }),

        gs_unstoppable = createAbilityDefinition({
            id = "gs_unstoppable",
            name = "所向披靡",
            description = "持大剑击杀敌人时恢复 5 点能量。",
            mode = AbilityMode.PASSIVE, targetType = TargetType.SELF, range = 0,
            tags = {"passive", "greatsword"}, passiveBuff = "gs_unstoppable_passive_buff",
            skillPointCost = 1, requiresWeaponTags = {"two-handed", "sword"},
        }),

        gs_wolf_slash = createAbilityDefinition({
            id = "gs_wolf_slash",
            name = "狼跃斩",
            description = "突进一格斩击，随后向后最多跃两格。伤害额外加 2 倍力量，暴击率加 20% + 2 倍感知 + 敏捷百分点；暴击后闪避、反击率各 +15%，持续 4 回合。大剑技能冷却缩短一回合。",
            cooldown = 8, cost = {energy = 16}, targetType = TargetType.AREA,
            range = 2, minRange = 2, maxRange = 2, effects = {"gs_wolf_slash_damage"},
            tags = {"attack", "greatsword", "mobility"}, hotbarSlot = 6, skillPointCost = 1,
            requiresHostileTarget = true, greatswordAttack = true,
            requiresWeaponTags = {"two-handed", "sword"},
            attackMetadata = {
                damageFormula = {basePercent = 1, statScaling = {{stat = "strength", multiplier = 2}}},
                critBonusFormula = {base = 0.20, sensing = 0.02, agility = 0.01},
                advanceTiles = 1, retreatDistance = 2, critBuffDuration = 4,
            },
            rangeFunc = makeStraightRangeFunc(2, 2), effectAreaFunc = lungeArea,
        }),

        gs_heavy_lunge = createAbilityDefinition({
            id = "gs_heavy_lunge",
            name = "箭步重斩",
            description = "连续两回合各冲锋一格，第二回合结束后斩击。保留箭步斩的伤害公式，并加 20% 武器基础伤害；冲锋减伤提高至 50%。",
            cooldown = 10, cost = {energy = 20}, targetType = TargetType.AREA,
            range = 3, minRange = 3, maxRange = 3, effects = {},
            tags = {"attack", "greatsword", "charge"}, hotbarSlot = 6, skillPointCost = 1,
            requiresHostileTarget = true, greatswordAttack = true,
            requiresWeaponTags = {"two-handed", "sword"},
            attackMetadata = {
                chargeTurns = 2, advanceTiles = 2, damageReduction = 0.50,
                damageFormula = {basePercent = 0.20, statScaling = {
                    {stat = "strength", multiplier = 1.5},
                    {stat = "sensing", multiplier = 1},
                    {stat = "agility", multiplier = 2},
                }},
            },
            rangeFunc = makeStraightRangeFunc(3, 3), effectAreaFunc = lungeArea,
        }),

        gs_grip = createAbilityDefinition({
            id = "gs_grip",
            name = "重持",
            description = "切换大剑握持方式；启用时所有大剑攻击的眩晕率提高 10%、击退率提高 5%。",
            cooldown = 0, cost = {}, targetType = TargetType.SELF,
            range = 0, minRange = 0, maxRange = 0, effects = {},
            tags = {"greatsword", "stance"}, hotbarSlot = 7, skillPointCost = 1,
            castImmediately = true, allowEmptyTargets = true, greatswordAttack = true,
            requiresWeaponTags = {"two-handed", "sword"},
            rangeFunc = selfRange, effectAreaFunc = selfRange,
        }),

        dg_mastery = createAbilityDefinition({
            id = "dg_mastery",
            name = "匕首掌握",
            description = "持匕首时暴击率提高 5%，格挡率与命中率各提高 3%；攻击尚未警觉的目标时最终伤害提高 10%。",
            mode = AbilityMode.PASSIVE, targetType = TargetType.SELF, range = 0,
            tags = {"passive", "dagger"}, passiveBuff = "dg_mastery_buff",
            skillPointCost = 1, requiresWeaponTags = {"dagger"},
        }),

        dg_ambush = createAbilityDefinition({
            id = "dg_ambush",
            name = "攻其不备",
            description = "造成 60% 武器基础伤害 + 2 倍敏捷伤害。穿透目标 20% + 2 倍感知百分点的防御；出血后使目标闪避、格挡率各 -7%，格挡值 -5，持续 3 回合。",
            cooldown = 3, cost = {energy = 6}, targetType = TargetType.SINGLE,
            range = 1, minRange = 1, maxRange = 1, effects = {"dg_ambush_damage"},
            tags = {"attack", "dagger"}, hotbarSlot = 2, unlockedByDefault = true,
            requiresHostileTarget = true, requiresWeaponTags = {"dagger"},
            attackMetadata = {
                damageFormula = {basePercent = 0.6, statScaling = {{stat = "agility", multiplier = 2}}},
                armorPenPercent = {base = 0.20, sensing = 0.02},
                bleedChanceFormula = {base = 0.20, sensing = 0.02, agility = 0.02},
                bleedDuration = 3,
            },
            rangeFunc = adjacentRange, effectAreaFunc = singleTargetAreaFunc,
        }),

        dg_weakness = createAbilityDefinition({
            id = "dg_weakness",
            name = "弱点攻击",
            description = "本次武器伤害降低 40%，命中率 +5%，穿透目标 15% 防御；若命中且未被格挡，追加一次不耗回合的普通攻击。",
            cooldown = 4, cost = {energy = 8}, targetType = TargetType.SINGLE,
            range = 1, minRange = 1, maxRange = 1, effects = {"dg_weakness_damage"},
            tags = {"attack", "dagger"}, hotbarSlot = 3, skillPointCost = 1,
            requiresHostileTarget = true, requiresWeaponTags = {"dagger"},
            attackMetadata = {weaponDamageScale = 0.6, hitBonus = 5, armorPenPercent = 0.15},
            rangeFunc = adjacentRange, effectAreaFunc = singleTargetAreaFunc,
        }),

        dg_bloodlust = createAbilityDefinition({
            id = "dg_bloodlust",
            name = "嗜血",
            description = "每名相邻流血敌人使暴击率提高 2%、武器伤害提高 2%，最多计算五名。",
            mode = AbilityMode.PASSIVE, targetType = TargetType.SELF, range = 0,
            tags = {"passive", "dagger"}, passiveBuff = "dg_bloodlust_buff",
            skillPointCost = 1, requiresWeaponTags = {"dagger"},
        }),

        dg_step = createAbilityDefinition({
            id = "dg_step",
            name = "碎步",
            description = "沿八个方向直线突进最多三格，不穿越障碍。可储存两次，消耗后每 10 回合恢复一次。",
            cooldown = 10, chargeCooldown = 10, maxCharges = 2, cost = {energy = 5},
            targetType = TargetType.SINGLE, range = 3, minRange = 1, maxRange = 3,
            effects = {}, tags = {"dagger", "movement"}, hotbarSlot = 4,
            skillPointCost = 1, allowEmptyTargets = true,
            requiresLineOfSight = true, requiresPassableTarget = true,
            requiresWeaponTags = {"dagger"},
            rangeFunc = daggerDashRange, effectAreaFunc = singleTargetAreaFunc,
        }),

        dg_stance = createAbilityDefinition({
            id = "dg_stance",
            name = "刺客架势",
            description = "维持 15 回合，闪避率 +5%。重装：格挡率 +10%、格挡值 +5、反击率 +7%；轻装：闪避率 +10%、暴击率 +5%、反击率 +10%。闪避或格挡时延长一回合。",
            cooldown = 10, cost = {energy = 10}, targetType = TargetType.SELF,
            range = 0, minRange = 0, maxRange = 0, effects = {},
            tags = {"dagger", "stance"}, hotbarSlot = 5, skillPointCost = 1,
            castImmediately = true, requiresWeaponTags = {"dagger"},
            attackMetadata = {
                duration = 15,
                light = {dodge = 10, critChance = 0.05, counterChance = 0.10},
                heavy = {blockChance = 10, blockPower = 5, counterChance = 0.07},
            },
            rangeFunc = selfRange, effectAreaFunc = selfRange,
        }),

        dg_parry = createAbilityDefinition({
            id = "dg_parry",
            name = "挡反",
            description = "本回合格挡率额外增加 0.5 倍敏捷 + 0.5 倍感知百分点。格挡近身攻击后以 40% 格挡值 + 60% 武器伤害反刺。未准备时，近身格挡也有 50% 几率触发反刺。",
            cooldown = 5, cost = {energy = 6}, targetType = TargetType.SELF,
            range = 0, minRange = 0, maxRange = 0, effects = {},
            tags = {"dagger", "counter"}, hotbarSlot = 6, skillPointCost = 1,
            castImmediately = true, allowEmptyTargets = true,
            requiresWeaponTags = {"dagger"}, rangeFunc = selfRange, effectAreaFunc = selfRange,
        }),

        dg_escape = createAbilityDefinition({
            id = "dg_escape",
            name = "转危为安",
            description = "跃至四格内空地；起跳前每有一名相邻敌人，距离减少一格。落地后闪避率增加敏捷百分点，每名相邻敌人再提供 0.5 倍感知百分点格挡率与 2 倍感知格挡值，持续 2 回合。",
            cooldown = 6, cost = {energy = 8}, targetType = TargetType.SINGLE,
            range = 4, minRange = 1, maxRange = 4, effects = {},
            tags = {"dagger", "movement"}, hotbarSlot = 7, skillPointCost = 1,
            allowEmptyTargets = true, requiresLineOfSight = true, requiresPassableTarget = true,
            requiresWeaponTags = {"dagger"},
            rangeFunc = daggerEscapeRange, effectAreaFunc = singleTargetAreaFunc,
        }),

        dg_hunt = createAbilityDefinition({
            id = "dg_hunt",
            name = "狩猎",
            description = "攻击尚未致残且防御最低的部位，增加肢体伤害、出血与破甲；造成致残时追加一次攻击，击杀时匕首技能冷却缩短 5 回合。",
            cooldown = 5, cost = {energy = 10}, targetType = TargetType.SINGLE,
            range = 1, minRange = 1, maxRange = 1, effects = {"dg_hunt_damage"},
            tags = {"attack", "dagger"}, hotbarSlot = 8, skillPointCost = 1,
            requiresHostileTarget = true, requiresWeaponTags = {"dagger"},
            attackMetadata = {
                armorPenBonusFormula = {base = 10, sensing = 0.5, agility = 0.5},
                bleedChanceFormula = {base = 0, agility = 0.02},
                limbDamageBonusFormula = {limbPercent = 0.20, sensing = 1},
            },
            rangeFunc = adjacentRange, effectAreaFunc = singleTargetAreaFunc,
        }),

        dg_footwork = createAbilityDefinition({
            id = "dg_footwork",
            name = "刺客步伐",
            description = "持匕首时，每次施展碎步后闪避提高 10，持续 2 回合。",
            mode = AbilityMode.PASSIVE, targetType = TargetType.SELF, range = 0,
            tags = {"passive", "dagger"}, passiveBuff = "dg_footwork_passive_buff",
            skillPointCost = 1, requiresWeaponTags = {"dagger"},
        }),
    },
}
