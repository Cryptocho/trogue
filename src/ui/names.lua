-- Player-facing vocabulary shared by the HUD, combat feed and right docks.
local WeaponDef = require("src.data.definitions.weapon")
local Names = {}

Names.ITEM = {
    weapon_greatsword = "双手大剑", weapon_shortsword = "短剑", weapon_battle_axe = "战斧",
    weapon_dagger = "匕首", weapon_spear = "长矛", weapon_mace = "钉锤",
    weapon_longbow = "长弓", weapon_fire_wand = "火焰法杖", weapon_longsword = "长剑",
    weapon_iron_sword = "铁剑", consumable_bandage = "绷带", consumable_health_potion = "生命药水",
    consumable_energy_potion = "能量药水", equipment_leather_armor = "皮甲",
    equipment_iron_helmet = "铁盔", equipment_chainmail = "锁子甲",
}
Names.RARITY = {common = "普通", uncommon = "精良", rare = "稀有"}
Names.ACTOR = {
    rat = "巨鼠", goblin = "哥布林", orc = "兽人", soul = "游魂", guard = "守卫",
    mad_blue_wolf = "狂怒蓝狼", player = "佣兵",
}
Names.BUFF = {
    bleeding = "流血", stunned = "眩晕", confused = "困惑", shield = "护盾", burning = "燃烧",
    strength = "强健", passive_strength_buff = "力量", gs_stance_buff = "大剑架势",
    gs_stance_heavy_buff = "重装架势", gs_stance_light_buff = "轻装架势",
    gs_brutal_training_buff = "残酷训练",
}
Names.BUFF_ICONS = {
    bleeding = "status_bleed.png", stunned = "status_stun.png", confused = "status_confused.png",
    shield = "status_shield.png", burning = "status_burning.png", strength = "status_strength.png",
    passive_strength_buff = "status_passive_strength.png", gs_stance_buff = "status_stance.png",
    gs_stance_heavy_buff = "status_stance_heavy.png", gs_stance_light_buff = "status_stance_light.png",
    gs_brutal_training_buff = "status_brutal_training.png",
}
Names.BUFF_DESC = {
    bleeding = "每回合损失生命。绷带可立即止血。",
    stunned = "无法行动，命中与闪避各降低 7 点。",
    confused = "移动或近战时有一半几率踉跄。",
    shield = "吸收受到的伤害。",
    burning = "每回合受到火焰伤害。",
    strength = "每层增加 3 点物理伤害。",
    passive_strength_buff = "额外增加 3 点物理伤害。",
    gs_stance_buff = "韧性 +5。每第三次大剑攻击追加顺劈。",
    gs_stance_heavy_buff = "格挡率 +10%，格挡值 +12。",
    gs_stance_light_buff = "闪避 +7，暴击率 +7%。",
    gs_brutal_training_buff = "暴击率 +4%，精力上限与韧性各 +5。",
}
Names.SKILL = {
    basic_attack = "斩击", gs_step_slash = "前踏斩", gs_heavy_cleave = "狠劈",
    gs_stance = "大剑架势", gs_wolf_leap = "狼跃", gs_brutal_training = "残酷训练",
}
Names.SKILL_ICONS = {
    basic_attack = "skill_basic_attack.png", gs_step_slash = "skill_step_slash.png",
    gs_heavy_cleave = "skill_heavy_cleave.png", gs_stance = "skill_gs_stance.png",
    gs_wolf_leap = "skill_wolf_leap.png", gs_brutal_training = "skill_brutal_training.png",
}
-- Two authored lines fit the 320 px skill column without breaking Chinese
-- words or putting punctuation, percentages or turn units on a line alone.
Names.SKILL_DESC = {
    basic_attack = {"攻击一名相邻敌人。", "向敌人所在格移动也能发动。"},
    gs_step_slash = {"扫击前方三格，有机会击退敌人。", "选中空格时先向前踏一步。"},
    gs_heavy_cleave = {"劈砍相邻敌人，额外穿透护甲。", "有机会使其流血 3 回合。"},
    gs_stance = {"持续 10 回合，效果随护甲变化。", "每三次大剑攻击追加一次顺劈。"},
    gs_wolf_leap = {"跃至视线内两格以内的空地。", "敏捷达到 20 时可跃至三格。"},
    gs_brutal_training = {"使用双手剑时，暴击率 +4%。", "精力上限与韧性各 +5。"},
}
Names.ATTRIBUTE = {strength = "力量", agility = "敏捷", sensing = "感知", spirit = "体魄", magic = "魔力"}
Names.DERIVED = {
    hp = "生命", energy = "精力", damage = "伤害", defense = "防御", hitRate = "命中",
    dodge = "闪避", critChance = "暴击", blockChance = "格挡",
}
Names.SLOT = {main_hand = "主手", off_hand = "副手", armor = "护甲", helmet = "头盔"}

function Names.item(id) return Names.ITEM[id] or "物品" end
function Names.actor(id) return Names.ACTOR[id] or "敌人" end
function Names.buff(id) return Names.BUFF[id] or "状态" end

-- Immediate threats precede stance companions and permanent passives. Preserve
-- the permanent flag instead of leaking the rules engine's -1 sentinel.
local PRIORITY = {stunned = 1, bleeding = 2, confused = 3, burning = 4, gs_stance_buff = 5}
function Names.statuses(buffs)
    local active = {}
    for id, data in pairs(buffs and buffs.activeBuffs or {}) do
        local permanent = data.permanent or data.duration == -1 or data.duration == nil
        if permanent or data.duration > 0 then
            local turns = permanent and "常驻" or tostring(math.floor(data.duration))
            active[#active + 1] = {id = id, name = Names.buff(id), icon = Names.BUFF_ICONS[id],
                duration = turns, stacks = data.stacks or 1, permanent = permanent,
                priority = permanent and 10 or PRIORITY[id] or 6}
        end
    end
    table.sort(active, function(a, b)
        if a.priority == b.priority then return a.id < b.id end
        return a.priority < b.priority
    end)
    return active
end

function Names.itemInfo(def)
    if not def then return "" end
    local weapon = WeaponDef.builtin[def.weaponId]
    if weapon then
        return string.format("基础伤害 %d　物理加成 %+d　穿甲 %d", weapon.baseDamage or 0,
            weapon.physicalDamageBonus or 0, weapon.armorPenetration or 0)
    end
    local stats = def.statModifiers
    if stats then
        local parts = {def.armorWeight == "heavy" and "重装" or "轻装"}
        if stats.defense then parts[#parts + 1] = string.format("防御 %+d", stats.defense) end
        if stats.dodge then parts[#parts + 1] = string.format("闪避 %+d", stats.dodge) end
        if stats.blockPower then parts[#parts + 1] = string.format("格挡值 %+d", stats.blockPower) end
        if stats.damageReduction then parts[#parts + 1] = string.format("减伤 %.0f%%", stats.damageReduction * 100) end
        return table.concat(parts, "　")
    end
    local prefix = def.id == "consumable_bandage" and "解除流血，" or ""
    local resource = def.id == "consumable_energy_potion" and "精力" or "生命"
    return prefix .. string.format("恢复 %d 点%s。", def.effectValue or 0, resource)
end

-- A normal physical strike before target mitigation. Weapon crit/block are
-- fractions, while computed block and hit are percentage points. Do not read
-- these from Stats.max, which only holds the resource caps.
function Names.combatStats(world, id, weaponSystem)
    local stats = world:getComponent(id, "Stats") or {}
    local current, maximum = stats.current or {}, stats.max or {}
    local c, base = stats.computed or {}, stats.base or {}
    local system = weaponSystem or (world.getSystem and world:getSystem("WeaponSystem"))
    local weapon = system and system:getResolvedStats(id) or {}
    local raw = math.floor((weapon.baseDamage or 0) + (weapon.physicalDamageBonus or 0))
    local str = math.max(0.5, 1 + ((base.strength or 10) - 10) * 0.01)
    local damage = math.floor(raw * str + (c.physicalDamageBonus or 0))
    local hit = 80 + (c.hitRate or 0) + (weapon.hitRate or 0)
    local crit = 100 * ((c.critChance or 0) + (weapon.critChance or 0))
    local block = (c.blockChance or 0) + 100 * (weapon.blockChance or 0)
    local function percent(v)
        return (string.format("%.1f", v):gsub("%.0$", "")) .. "%"
    end
    return {
        hp = string.format("%d/%d", current.hp or 0, maximum.hp or 0),
        energy = string.format("%d/%d", current.energy or 0, maximum.energy or 0),
        damage = damage, defense = c.defense or 0, dodge = c.dodge or 0,
        weaponBase = weapon.baseDamage or 0, weaponBonus = weapon.physicalDamageBonus or 0,
        hitRate = percent(math.min(98, math.max(15, hit))),
        critChance = percent(math.min(85, math.max(0, crit))),
        blockChance = percent(math.min(75, math.max(0, block))),
    }
end

return Names
