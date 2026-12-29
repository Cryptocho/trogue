-- Player-facing vocabulary shared by the HUD, combat feed and right docks.
local WeaponDef = require("src.data.definitions.weapon")
local Trees = require("src.data.skill_trees")
local Names = {}

Names.ITEM = {
    weapon_greatsword = "双手大剑", weapon_shortsword = "短剑", weapon_battle_axe = "战斧",
    weapon_dagger = "匕首", weapon_spear = "长矛", weapon_mace = "钉锤",
    weapon_longbow = "长弓", weapon_fire_wand = "火焰法杖", weapon_longsword = "长剑",
    weapon_iron_sword = "铁剑", consumable_bandage = "绷带", consumable_health_potion = "生命药水",
    consumable_energy_potion = "能量药水", equipment_leather_armor = "皮甲",
    equipment_iron_helmet = "铁盔", equipment_chainmail = "锁子甲",
    quest_solby_letter = "索尔比的书信",
    oak_seal_scroll = "破坏封印的卷轴",
}
Names.ITEM_DESC = {
    weapon_iron_sword = "均衡可靠的铁剑，剑刃宽厚。",
    weapon_longbow = "弓身修长的长弓，射程更远、威力更强。",
    equipment_leather_armor = "轻便的皮甲，不妨碍闪转腾挪。",
    equipment_iron_helmet = "结实的铁盔，护住头顶与面门。",
    equipment_chainmail = "厚重的锁子甲，以少许灵活换取坚实防护。",
    consumable_bandage = "止血包扎用的干净布条，可处理流血。",
    consumable_health_potion = "小瓶治疗药剂，可快速恢复生命。",
    consumable_energy_potion = "提神的药剂，可恢复少量精力。",
    oak_seal_scroll = "在橡木洞的石门前使用，可破坏封印。",
}
Names.RARITY = {common = "普通", uncommon = "精良", rare = "稀有"}
Names.ACTOR = {
    rat = "巨鼠", goblin = "哥布林", orc = "兽人", soul = "游魂", guard = "守卫",
    mad_blue_wolf = "狂怒蓝狼", player = "佣兵", oak_godwork = "神造物",
}
Names.BUFF = {
    bleeding = "流血", stunned = "眩晕", confused = "困惑", shield = "护盾", burning = "燃烧",
    strength = "强健", passive_strength_buff = "力量", gs_stance_buff = "大剑架势",
    gs_stance_heavy_buff = "重装架势", gs_stance_light_buff = "轻装架势",
    gs_brutal_training_buff = "残酷训练",
    gs_edge_passive_buff = "锐锋之势", gs_edge_buff = "锐锋", gs_edge_kill_buff = "锐锋守势",
    gs_lunge_charge = "箭步蓄势", gs_heavy_lunge_charge = "重斩蓄势",
    gs_oath_buff = "无畏誓言", gs_unstoppable_passive_buff = "所向披靡",
    heroic = "英勇",
    gs_wolf_slash_buff = "狼跃余势", gs_grip_buff = "重持",
    dg_mastery_buff = "匕首掌握", dg_bloodlust_buff = "嗜血", dg_stance_buff = "刺客架势",
    dg_escape_buff = "转危为安", dg_footwork_passive_buff = "刺客步伐", dg_footwork_buff = "碎步余势",
    dg_bleed_weakness_buff = "创口", dg_parry_buff = "挡反",
}
Names.BUFF_ICONS = {
    bleeding = "status_bleed.png", stunned = "status_stun.png", confused = "status_confused.png",
    shield = "status_shield.png", burning = "status_burning.png", strength = "status_strength.png",
    passive_strength_buff = "status_passive_strength.png", gs_stance_buff = "status_stance.png",
    gs_stance_heavy_buff = "status_stance_heavy.png", gs_stance_light_buff = "status_stance_light.png",
    gs_brutal_training_buff = "status_brutal_training.png",
    gs_edge_passive_buff = "status_edge_passive.png", gs_unstoppable_passive_buff = "status_unstoppable.png",
    gs_edge_buff = "status_edge.png", gs_edge_kill_buff = "status_edge_kill.png",
    gs_lunge_charge = "status_lunge.png",
    gs_heavy_lunge_charge = "status_heavy_lunge.png",
    gs_oath_buff = "status_oath.png", gs_wolf_slash_buff = "status_wolf_slash.png",
    heroic = "status_heroic.png",
    gs_grip_buff = "status_grip.png", dg_mastery_buff = "status_mastery.png",
    dg_bloodlust_buff = "status_bloodlust.png", dg_stance_buff = "status_assassin.png",
    dg_escape_buff = "status_escape.png", dg_footwork_buff = "status_footwork.png",
    dg_footwork_passive_buff = "status_footwork_passive.png",
    dg_bleed_weakness_buff = "status_exposed.png", dg_parry_buff = "status_parry.png",
}
Names.BUFF_DESC = {
    bleeding = "每回合损失生命。绷带可立即止血。",
    stunned = "无法行动，命中与闪避各降低 7 点。",
    confused = "移动或近战时有一半几率踉跄。",
    shield = "吸收受到的伤害。",
    burning = "每回合受到火焰伤害。",
    strength = "每层增加 3 点物理伤害。",
    passive_strength_buff = "额外增加 3 点物理伤害。",
    gs_stance_buff = "坚忍 +5。大剑每第三击横扫前方五格。",
    gs_stance_heavy_buff = "格挡率 +10%，格挡值 +12，反击率 +5%。",
    gs_stance_light_buff = "闪避、暴击率、反击率各 +7%。",
    gs_brutal_training_buff = "暴击率 +4%，精力上限与坚忍各 +5。",
    gs_edge_passive_buff = "施技叠加锐锋，击杀另行叠加锐锋守势。",
    gs_edge_buff = "每层大剑技能能耗 -5%，最多 3 层。",
    gs_edge_kill_buff = "每层闪避与格挡率各 +3%，最多 3 层。",
    gs_lunge_charge = "冲锋减伤 33%，无法行动；斩击附加所受伤害。",
    gs_heavy_lunge_charge = "冲锋减伤 50%，蓄力后发动重斩。",
    gs_oath_buff = "坚忍与三种抗性各 +5，英勇几率 +10%。",
    heroic = "受到的伤害降低 25%。",
    gs_unstoppable_passive_buff = "持大剑击杀敌人恢复 5 点精力。",
    gs_wolf_slash_buff = "闪避率与反击率各 +15%。",
    gs_grip_buff = "眩晕几率 +10%，击退几率 +5%。",
    dg_mastery_buff = "提升暴击、格挡与命中，偷袭伤害提高。",
    dg_bloodlust_buff = "每层使暴击率和兵器伤害各提高 2%。",
    dg_stance_buff = "依护甲强化战斗能力，闪避或格挡时续时。",
    dg_escape_buff = "提升闪避，落点附近有敌人时强化格挡。",
    dg_footwork_passive_buff = "碎步后闪避率 +10%，持续 2 回合。",
    dg_footwork_buff = "闪避率 +10%。",
    dg_bleed_weakness_buff = "闪避与格挡率各降低 7%，格挡值降低 5。",
    dg_parry_buff = "提升格挡几率，成功格挡后反击。",
}
Names.SKILL = {basic_attack = "普通攻击", search = "探查"}
Names.LIMB = {head = "头部", leftArm = "左臂", rightArm = "右臂", leftLeg = "左腿", rightLeg = "右腿"}
Names.SKILL_ICONS = {
    basic_attack = "skill_basic_attack.png", gs_step_slash = "skill_step_slash.png",
    gs_heavy_cleave = "skill_heavy_cleave.png", gs_stance = "skill_gs_stance.png",
    gs_wolf_leap = "skill_wolf_leap.png", gs_brutal_training = "skill_brutal_training.png",
    search = "skill_search.png",
}
for id, name in pairs(Trees.names) do
    Names.SKILL[id] = name
    Names.SKILL_ICONS[id] = Names.SKILL_ICONS[id] or "skill_" .. id .. ".png"
end

function Names.skillCost(engine, playerId, def)
    if engine and engine.getEnergyCost then return engine:getEnergyCost(playerId, def.id) end
    return def.cost and def.cost.energy or 0
end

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
local PRIORITY = {stunned = 1, gs_lunge_charge = 2, gs_heavy_lunge_charge = 2,
    bleeding = 2, confused = 3, burning = 4, gs_stance_buff = 5, dg_stance_buff = 5}
function Names.statuses(buffs)
    local active = {}
    for id, data in pairs(buffs and buffs.activeBuffs or {}) do
        -- Charges own their countdown; the generic buff timer is suspended.
        local remaining = data.turnsRemaining or data.duration
        local permanent = not data.turnsRemaining and (data.permanent or remaining == -1 or remaining == nil)
        if permanent or remaining > 0 then
            local turns = permanent and "常驻" or tostring(math.floor(remaining))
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
    if def.type == "quest" then
        return def.description or ""
    end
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
