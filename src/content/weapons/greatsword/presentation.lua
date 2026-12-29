return {
    itemNames = {weapon_greatsword = "双手大剑"},
    buffs = {
        gs_stance_buff = {
            name = "大剑架势", icon = "status_stance.png",
            description = "坚忍 +5。大剑每第三击横扫前方五格。",
            color = "gold", priority = 5,
        },
        gs_stance_heavy_buff = {
            name = "重装架势", icon = "status_stance_heavy.png",
            description = "格挡率 +10%，格挡值 +12，反击率 +5%。",
            color = "gold", companion = true,
        },
        gs_stance_light_buff = {
            name = "轻装架势", icon = "status_stance_light.png",
            description = "闪避、暴击率、反击率各 +7%。",
            color = "gold", companion = true,
        },
        gs_brutal_training_buff = {
            name = "残酷训练", icon = "status_brutal_training.png",
            description = "暴击率 +4%，精力上限与坚忍各 +5。", color = "gold",
        },
        gs_edge_passive_buff = {
            name = "锐锋之势", icon = "status_edge_passive.png",
            description = "施技叠加锐锋，击杀另行叠加锐锋守势。", color = "gold",
        },
        gs_edge_buff = {
            name = "锐锋", icon = "status_edge.png",
            description = "每层大剑技能能耗 -5%，最多 3 层。", color = "gold",
        },
        gs_edge_kill_buff = {
            name = "锐锋守势", icon = "status_edge_kill.png",
            description = "每层闪避与格挡率各 +3%，最多 3 层。", color = "gold",
        },
        gs_lunge_charge = {
            name = "箭步蓄势", icon = "status_lunge.png",
            description = "冲锋减伤 33%，无法行动；斩击附加所受伤害。",
            color = "gold", priority = 2, chargeMessage = "%s，冲锋中无法行动",
        },
        gs_heavy_lunge_charge = {
            name = "重斩蓄势", icon = "status_heavy_lunge.png",
            description = "冲锋减伤 50%，蓄力后发动重斩。",
            color = "gold", priority = 2, chargeMessage = "%s，冲锋中无法行动",
        },
        gs_oath_buff = {
            name = "无畏誓言", icon = "status_oath.png",
            description = "坚忍与三种抗性各 +5，英勇几率 +10%。", color = "gold",
        },
        gs_unstoppable_passive_buff = {
            name = "所向披靡", icon = "status_unstoppable.png",
            description = "持大剑击杀敌人恢复 5 点精力。", color = "gold",
        },
        gs_wolf_slash_buff = {
            name = "狼跃余势", icon = "status_wolf_slash.png",
            description = "闪避率与反击率各 +15%。", color = "gold",
        },
        gs_grip_buff = {
            name = "重持", icon = "status_grip.png",
            description = "眩晕几率 +10%，击退几率 +5%。", color = "gold",
        },
    },
    skillIcons = {
        gs_step_slash = "skill_step_slash.png",
        gs_heavy_cleave = "skill_heavy_cleave.png",
        gs_stance = "skill_gs_stance.png",
        gs_wolf_leap = "skill_wolf_leap.png",
        gs_brutal_training = "skill_brutal_training.png",
    },
    feedback = {
        energyRestored = {gs_unstoppable = "所向披靡：恢复 %d 点精力"},
        trapEscapes = {gs_wolf_leap = "狼跃避开了猎夹"},
    },
    hotbarIndicators = {gs_grip = "gs_grip_buff"},
    previewTargets = {
        gs_step_slash = function(sourceX, sourceY, targetX, targetY, hasActor)
            if hasActor then return nil end
            local dx, dy = targetX - sourceX, targetY - sourceY
            return targetX, targetY, targetX + dx, targetY + dy
        end,
    },
}
