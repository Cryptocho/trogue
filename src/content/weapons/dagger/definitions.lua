local AbilityDef = require("src.data.definitions.ability")
local EffectDef = require("src.data.definitions.effect")
local BuffDef = require("src.data.definitions.buff")
local Geometry = require("src.core.ability_geometry")
local AbilityMode, TargetType = AbilityDef.Mode, AbilityDef.TargetType
local EffectType, DamageType = EffectDef.Type, EffectDef.DamageType
local BuffType, BuffStackType = BuffDef.Type, BuffDef.StackType
local adjacentRange, selfRange = Geometry.adjacentRange, Geometry.selfRange
local daggerDashRange, daggerEscapeRange = Geometry.daggerDashRange, Geometry.daggerEscapeRange
local makeStraightRangeFunc = Geometry.straightRangeFunc
local singleTargetAreaFunc = Geometry.singleTargetArea

return {
    abilities = {
        dg_mastery = AbilityDef.create({
            id = "dg_mastery",
            name = "匕首掌握",
            description = "持匕首时暴击率提高 5%，格挡率与命中率各提高 3%；攻击尚未警觉的目标时最终伤害提高 10%。",
            mode = AbilityMode.PASSIVE, targetType = TargetType.SELF, range = 0,
            tags = {"passive", "dagger"}, passiveBuff = "dg_mastery_buff",
            skillPointCost = 1, requiresWeaponTags = {"dagger"},
        }),
        dg_ambush = AbilityDef.create({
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
        dg_weakness = AbilityDef.create({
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
        dg_bloodlust = AbilityDef.create({
            id = "dg_bloodlust",
            name = "嗜血",
            description = "每名相邻流血敌人使暴击率提高 2%、武器伤害提高 2%，最多计算五名。",
            mode = AbilityMode.PASSIVE, targetType = TargetType.SELF, range = 0,
            tags = {"passive", "dagger"}, passiveBuff = "dg_bloodlust_buff",
            skillPointCost = 1, requiresWeaponTags = {"dagger"},
        }),
        dg_step = AbilityDef.create({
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
        dg_stance = AbilityDef.create({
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
        dg_parry = AbilityDef.create({
            id = "dg_parry",
            name = "挡反",
            description = "本回合格挡率额外增加 0.5 倍敏捷 + 0.5 倍感知百分点。格挡近身攻击后以 40% 格挡值 + 60% 武器伤害反刺。未准备时，近身格挡也有 50% 几率触发反刺。",
            cooldown = 5, cost = {energy = 6}, targetType = TargetType.SELF,
            range = 0, minRange = 0, maxRange = 0, effects = {},
            tags = {"dagger", "counter"}, hotbarSlot = 6, skillPointCost = 1,
            castImmediately = true, allowEmptyTargets = true,
            requiresWeaponTags = {"dagger"}, rangeFunc = selfRange, effectAreaFunc = selfRange,
        }),
        dg_escape = AbilityDef.create({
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
        dg_hunt = AbilityDef.create({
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
        dg_footwork = AbilityDef.create({
            id = "dg_footwork",
            name = "刺客步伐",
            description = "持匕首时，每次施展碎步后闪避提高 10，持续 2 回合。",
            mode = AbilityMode.PASSIVE, targetType = TargetType.SELF, range = 0,
            tags = {"passive", "dagger"}, passiveBuff = "dg_footwork_passive_buff",
            skillPointCost = 1, requiresWeaponTags = {"dagger"},
        }),
    },
    effects = {
        dg_ambush_damage = EffectDef.create({
            id = "dg_ambush_damage", name = "Ambush", type = EffectType.DAMAGE,
            valueFormula = {basePercent = 0.6, statScaling = {{stat = "agility", multiplier = 2}}},
            damageType = DamageType.PHYSICAL,
        }),
        dg_weakness_damage = EffectDef.create({
            id = "dg_weakness_damage", name = "Weakpoint Strike", type = EffectType.DAMAGE,
            valueFormula = {basePercent = 1},
            damageType = DamageType.PHYSICAL,
        }),
        dg_hunt_damage = EffectDef.create({
            id = "dg_hunt_damage", name = "Hunt", type = EffectType.DAMAGE,
            valueFormula = {basePercent = 1},
            damageType = DamageType.PHYSICAL,
        }),
        dg_parry_damage = EffectDef.create({
            id = "dg_parry_damage", name = "Riposte", type = EffectType.DAMAGE,
            valueFormula = {basePercent = 0.6},
            damageType = DamageType.PHYSICAL,
            noWeaponHitProcs = true,
        }),
    },
    buffs = {
        dg_mastery_buff = BuffDef.create({
            id = "dg_mastery_buff", name = "匕首掌握", type = BuffType.BUFF,
            stackType = BuffStackType.REPLACE,
            statModifiers = {critChance = 0.05, blockChance = 3, hitRate = 3},
        }),
        dg_bleed_weakness_buff = BuffDef.create({
            id = "dg_bleed_weakness_buff", name = "创口", type = BuffType.DEBUFF,
            stackType = BuffStackType.REFRESH, defaultDuration = 3,
            statModifiers = {dodge = -7, blockChance = -7, blockPower = -5},
        }),
        dg_bloodlust_buff = BuffDef.create({
            id = "dg_bloodlust_buff", name = "嗜血", type = BuffType.BUFF,
            stackType = BuffStackType.REPLACE,
        }),
        dg_stance_buff = BuffDef.create({
            id = "dg_stance_buff", name = "刺客架势", type = BuffType.BUFF,
            stackType = BuffStackType.REFRESH, defaultDuration = 15,
            statModifiers = {dodge = 5},
        }),
        dg_parry_buff = BuffDef.create({
            id = "dg_parry_buff", name = "挡反", type = BuffType.BUFF,
            stackType = BuffStackType.REPLACE, defaultDuration = 1,
        }),
        dg_escape_buff = BuffDef.create({
            id = "dg_escape_buff", name = "转危为安", type = BuffType.BUFF,
            stackType = BuffStackType.REFRESH, defaultDuration = 2,
        }),
        dg_footwork_passive_buff = BuffDef.create({
            id = "dg_footwork_passive_buff", name = "刺客步伐", type = BuffType.BUFF,
            stackType = BuffStackType.REPLACE,
        }),
        dg_footwork_buff = BuffDef.create({
            id = "dg_footwork_buff", name = "碎步余势", type = BuffType.BUFF,
            stackType = BuffStackType.REFRESH, defaultDuration = 2,
            statModifiers = {dodge = 10},
        }),
    },
}
