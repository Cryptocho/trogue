local function buildMap()
    local width, height = 40, 24
    local cells = {}
    for y = 1, height do
        cells[y] = {}
        for x = 1, width do cells[y][x] = "#" end
    end

    local function carve(x1, y1, x2, y2)
        for y = y1, y2 do
            for x = x1, x2 do cells[y][x] = "." end
        end
    end

    for _, room in ipairs({
        {4, 15, 12, 21},
        {4, 5, 11, 10},
        {16, 8, 23, 14},
        {27, 16, 36, 21},
        {29, 4, 37, 10},
    }) do
        carve(room[1], room[2], room[3], room[4])
    end
    for _, passage in ipairs({
        {7, 10, 8, 15},
        {11, 8, 16, 9},
        {12, 17, 28, 18},
        {19, 14, 20, 17},
        {23, 9, 29, 10},
        {33, 10, 34, 16},
    }) do
        carve(passage[1], passage[2], passage[3], passage[4])
    end

    local rows = {}
    for y = 1, height do rows[y] = table.concat(cells[y]) end
    return rows
end

local gearByLevel = {
    [1] = {
        "weapon_mace", "weapon_spear", "weapon_longsword",
        "weapon_iron_sword", "equipment_leather_armor",
    },
    [2] = {
        "weapon_battle_axe", "weapon_longbow", "weapon_fire_wand",
        "equipment_iron_helmet", "equipment_chainmail",
    },
}

local function makeBodyLoot()
    local questBody = math.random(1, 3)
    local loot = {}
    for index = 1, 3 do
        local level = math.random(1, 2)
        local choices = gearByLevel[level]
        loot[index] = {
            gear = choices[math.random(#choices)],
            level = level,
            gold = math.random(0, 20),
            letter = index == questBody,
        }
    end
    return loot
end

local function bodyObject(id, index, x, y, loot)
    local details = loot[index]
    return {
        id = id, art = "oak_body", x = x, y = y,
        drawWidth = 19.2, drawHeight = 14.4,
        solid = false, interactive = true, label = "村民尸体",
        loot = {
            gear = details.gear,
            level = details.level,
            gold = details.gold,
            letter = details.letter,
        },
    }
end

local function bodyInteraction(id)
    return {
        title = "村民尸体",
        context = "oak_body",
        text = "尸体已经冰冷，衣物上沾着石灰和泥。随身的物品也许还在。",
        choices = {
            {
                id = "search_body", label = "搜查遗物",
                onChoose = function()
                    return {type = "oak_body_loot", bodyId = id}
                end,
            },
            {id = "close", label = "离开"},
        },
    }
end

local function buildScene()
    local loot = makeBodyLoot()
    return {
        mapData = buildMap(),
        spawn = {x = 8, y = 17},
        objects = {
            {id = "hatchet", art = "oak_hatchet", x = 5, y = 19,
                solid = false, interactive = true, label = "伐木斧"},
            {id = "bundle", art = "oak_bundle", x = 35, y = 19,
                solid = false, interactive = true, label = "木柴捆"},
            bodyObject("oak_body_1", 1, 8, 7, loot),
            bodyObject("oak_body_2", 2, 18, 11, loot),
            bodyObject("oak_body_3", 3, 32, 6, loot),
            {
                id = "oak_hidden_door", art = "oak_door", x = 33, y = 3,
                drawWidth = 32, drawHeight = 32,
                solid = false, interactive = true, hidden = true,
                label = "石门",
            },
        },
        traps = {
            {x = 11, y = 19, damage = 12},
            {x = 15, y = 17, damage = 12},
            {x = 21, y = 11, damage = 12},
            {x = 36, y = 8, damage = 12},
        },
        enemies = {
            {x = 10, y = 20, type = "soul"}, {x = 5, y = 8, type = "soul"},
            {x = 8, y = 6, type = "soul"}, {x = 9, y = 9, type = "soul"},
            {x = 10, y = 5, type = "soul"}, {x = 17, y = 9, type = "soul"},
            {x = 20, y = 13, type = "soul"}, {x = 22, y = 12, type = "soul"},
            {x = 28, y = 18, type = "soul"}, {x = 31, y = 18, type = "soul"},
            {x = 35, y = 5, type = "soul"}, {x = 30, y = 9, type = "soul"},
        },
    }
end

return {
    id = "area.oak_hollow",
    areas = {
        oak_hollow = {
            name = "橡木洞地宫",
            mapOrder = 3,
            mapNode = {x = 812, y = 930, w = 336, h = 154, style = "landmark",
                icon = "map_oak_hollow", subtitle = "巨橡树洞", labelWidth = 176},
            mapRoute = "巨橡树洞方向",
            travelCosts = {village = 2 * 60},
            isKnown = function(story) return story.phase == "camp" end,
            objective = "搜查村民遗物，留意地宫陷阱与隐蔽线索。",
            buildScene = buildScene,
            ground = {image = "oak_ground"},
            interactions = {
                hatchet = {
                    title = "伐木斧", context = "oak_hatchet",
                    journal = {
                        id = "oak-hatchet",
                        text = "橡木洞口见到的伐木斧，柄上缠着红麻绳。",
                    },
                    text = "斧刃上还粘着湿木屑。斧柄缠了两圈红麻绳，断头处露出一截白线。",
                },
                bundle = {
                    title = "木柴捆", context = "oak_bundle",
                    journal = {
                        id = "oak-bundle",
                        text = "橡木洞深处的木柴用红麻绳捆着，结只打了一半。",
                    },
                    text = "木柴码得整整齐齐，捆柴的红麻绳里绞着白线。绳结只打了一半。",
                },
                oak_body_1 = bodyInteraction("oak_body_1"),
                oak_body_2 = bodyInteraction("oak_body_2"),
                oak_body_3 = bodyInteraction("oak_body_3"),
                oak_hidden_door = {
                    title = "石门",
                    context = "oak_sealed_door",
                    text = "探查后露出一道严丝合缝的石门。门缝里没有把手，也找不到能推动它的机关；现在还打不开。",
                },
            },
        },
    },
}
