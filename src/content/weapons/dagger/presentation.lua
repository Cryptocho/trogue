return {
    itemNames = {weapon_dagger = "匕首"},
    buffs = {
        dg_mastery_buff = {
            name = "匕首掌握", icon = "status_mastery.png",
            description = "提升暴击、格挡与命中，偷袭伤害提高。", color = "steel",
        },
        dg_bloodlust_buff = {
            name = "嗜血", icon = "status_bloodlust.png",
            description = "每层使暴击率和兵器伤害各提高 2%。", color = "steel",
        },
        dg_stance_buff = {
            name = "刺客架势", icon = "status_assassin.png",
            description = "依护甲强化战斗能力，闪避或格挡时续时。",
            color = "steel", priority = 5,
        },
        dg_escape_buff = {
            name = "转危为安", icon = "status_escape.png",
            description = "提升闪避，落点附近有敌人时强化格挡。", color = "steel",
        },
        dg_footwork_passive_buff = {
            name = "刺客步伐", icon = "status_footwork_passive.png",
            description = "碎步后闪避率 +10%，持续 2 回合。", color = "steel",
        },
        dg_footwork_buff = {
            name = "碎步余势", icon = "status_footwork.png",
            description = "闪避率 +10%。", color = "steel",
        },
        dg_bleed_weakness_buff = {
            name = "创口", icon = "status_exposed.png",
            description = "闪避与格挡率各降低 7%，格挡值降低 5。", color = "red",
        },
        dg_parry_buff = {
            name = "挡反", icon = "status_parry.png",
            description = "提升格挡几率，成功格挡后反击。", color = "steel",
        },
    },
}
