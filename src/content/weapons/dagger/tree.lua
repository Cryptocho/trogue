return {
    title = "匕首",
    initialSelection = 2,
    skills = {
        {id = "dg_mastery", name = "匕首掌握", requires = {}},
        {id = "dg_ambush", name = "攻其不备", requires = {}, cost = 0},
        {id = "dg_weakness", name = "弱点攻击", requires = {"dg_mastery"}},
        {id = "dg_bloodlust", name = "嗜血", requires = {"dg_mastery", "dg_ambush"}},
        {id = "dg_step", name = "碎步", requires = {"dg_ambush"}},
        {id = "dg_stance", name = "刺客架势", requires = {"dg_weakness"}},
        {id = "dg_parry", name = "挡反", requires = {"dg_weakness", "dg_bloodlust"}},
        {id = "dg_escape", name = "转危为安", requires = {"dg_stance"}},
        {id = "dg_hunt", name = "狩猎", requires = {"dg_stance", "dg_parry"}},
        {id = "dg_footwork", name = "刺客步伐", requires = {"dg_step"}},
    },
    hotbar = {
        "basic_attack",
        "dg_ambush",
        "dg_weakness",
        "dg_step",
        "dg_stance",
        "dg_parry",
        "dg_escape",
        "dg_hunt",
    },
    layout = {
        tab = {x = 2000, y = 108, w = 236, h = 68},
        -- Dagger.drawio: fit the 80..630 centre span to 600 px, leaving room for names.
        nodes = {
            {x = 1990, y = 218}, {x = 2198, y = 218},
            {x = 1848, y = 370}, {x = 2100, y = 370}, {x = 2350, y = 370},
            {x = 1848, y = 548}, {x = 2056, y = 548},
            {x = 1750, y = 716}, {x = 2056, y = 716}, {x = 2350, y = 716},
        },
    },
}
