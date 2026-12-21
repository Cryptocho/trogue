local WIDTH, HEIGHT = 40, 24
local CELL_TRAVEL_MINUTES = 60

local function newScene()
    local scene = {mapData = {}, objects = {}, enemies = {}}
    for y = 1, HEIGHT do scene.mapData[y] = ("."):rep(WIDTH) end

    local function block(x1, y1, x2, y2)
        for y = y1, y2 do
            local row = scene.mapData[y]
            scene.mapData[y] = row:sub(1, x1 - 1)
                .. ("#"):rep(x2 - x1 + 1) .. row:sub(x2 + 1)
        end
    end

    block(1, 1, WIDTH, 4)
    block(1, 22, WIDTH, HEIGHT)
    block(1, 5, 3, 21)
    block(38, 5, WIDTH, 21)

    local function place(id, art, x, y, solid, label)
        scene.objects[#scene.objects + 1] = {
            id = id, art = art, x = x, y = y, solid = solid == true,
            interactive = label ~= nil, label = label,
        }
    end
    return scene, block, place
end

local function shuffled(list)
    local out = {}
    for i = 1, #list do out[i] = list[i] end
    for i = #out, 2, -1 do
        local j = math.random(i)
        out[i], out[j] = out[j], out[i]
    end
    return out
end

local function variant(a, b)
    return math.random() < 0.5 and a or b
end

local function buildScene()
    local scene, block, place = newScene()
    scene.spawn = {x = 17, y = 15}
    place("bigtent", "btent_big", 21, 9)
    block(19, 8, 23, 9)
    place("tent_a", "btent_a", 12, 11)
    block(11, 10, 13, 11)
    place("tent_b", "btent_b", 29, 10)
    block(28, 9, 30, 10)
    place("shelter", "bshelter", 28, 16)
    block(27, 15, 29, 16)
    place("spikes1", "bspikes", 14, 8)
    block(12, 8, 15, 8)
    place("spikes2", "bspikes", 30, 7)
    block(29, 7, 32, 7)
    place("pal1", "bpalisade", 9, 13)
    block(8, 13, 10, 13)
    place("pal2", "bpalisade", 31, 12)
    block(30, 12, 32, 12)
    place("spikes3", "bspikes", 33, 16)
    block(32, 16, 35, 16)
    place("fire", "bpot", 21, 12, true, "营火")
    block(20, 12, 22, 12)
    place("rack", "bracket", 16, 11, true, "兵器架")
    block(15, 11, 17, 11)
    place("loot", "bloot", 25, 12, true, "赃物堆")
    block(24, 12, 26, 12)
    place("banner", "bbanner", 18, 10)
    block(18, 10, 18, 10)
    for i, t in ipairs({
        {6, 3, "pine"}, {9, 2, "birch"}, {12, 3, "spruce"}, {15, 2, "oak"},
        {18, 3, "pine"}, {21, 2, "spruce"}, {24, 3, "birch"}, {27, 2, "pine"},
        {30, 3, "spruce"}, {33, 2, "oak"}, {36, 3, "birch"},
        {5, 4, "spruce"}, {8, 4, "pine"}, {11, 4, "birch"}, {13, 5, "spruce"},
        {15, 4, "bush"}, {17, 5, "pine"}, {19, 4, "bush"}, {25, 4, "spruce"},
        {27, 5, "bush"}, {29, 4, "birch"}, {31, 5, "pine"}, {34, 4, "spruce"},
        {36, 5, "bush"},
        {4, 7, "birch"}, {5, 10, "pine"}, {5, 13, "boulder"}, {6, 15, "bush"},
        {6, 17, "birch"}, {7, 19, "stump"}, {5, 20, "spruce"},
        {4, 12, "pine"}, {4, 16, "spruce"}, {4, 19, "bush"},
        {9, 22, "spruce"}, {12, 22, "pine"}, {15, 22, "birch"}, {14, 20, "bush"},
        {19, 22, "spruce"}, {22, 22, "pine"}, {25, 22, "birch"}, {28, 22, "spruce"},
        {31, 22, "pine"}, {34, 22, "birch"}, {36, 22, "spruce"},
        {20, 20, "bush"}, {22, 20, "bush"}, {15, 19, "stump"},
        {33, 8, "bush"}, {35, 9, "birch"}, {35, 12, "pine"}, {34, 13, "bush"},
        {35, 15, "spruce"}, {33, 18, "boulder"}, {36, 19, "spruce"},
        {38, 11, "birch"}, {38, 15, "pine"}, {38, 19, "spruce"}, {38, 5, "oak"},
        {37, 5, "bush"}, {37, 17, "bush"}, {2, 10, "bush"}, {2, 14, "spruce"},
        {2, 18, "bush"},
    }) do
        place("wild" .. i, t[3], t[1], t[2], true)
    end

    local enemies = {}
    local meleeOrder = shuffled({{15, 12}, {24, 13}, {24, 15}, {20, 17}, {14, 14}})
    for i = 1, math.random(3, 4) do
        local spot = meleeOrder[i]
        local typeId = i % 2 == 1
            and variant("bandit_spear_a", "bandit_spear_b")
            or variant("bandit_blade_a", "bandit_blade_b")
        enemies[#enemies + 1] = {x = spot[1], y = spot[2], type = typeId}
    end
    local rangedOrder = shuffled({{12, 13}, {29, 13}, {30, 14}})
    for i = 1, math.random(1, 2) do
        local spot = rangedOrder[i]
        enemies[#enemies + 1] = {
            x = spot[1], y = spot[2],
            type = variant("bandit_archer_a", "bandit_archer_b"),
        }
    end
    local bossType = math.random() < 0.5 and "bandit_barha" or "bandit_babo"
    local bossSpot = bossType == "bandit_barha" and {21, 10} or {27, 13}
    enemies[#enemies + 1] = {x = bossSpot[1], y = bossSpot[2], type = bossType}
    scene.enemies = enemies
    return scene
end

return {
    id = "area.bandit_camp",
    requires = {"bandits"},
    areas = {
        bandit_camp = {
            name = "强盗的营地",
            mapOrder = 2,
            mapNode = {x = 404, y = 930, w = 392, h = 154, style = "landmark",
                icon = "map_bandit_camp", subtitle = "林间营地", labelWidth = 218},
            mapRoute = "林间营地方向",
            travelCosts = {village = 2 * CELL_TRAVEL_MINUTES},
            isKnown = function(story) return story.phase == "camp" end,
            objective = "营中盘踞着持械的土匪；可沿来路返回索尔比。",
            buildScene = buildScene,
            ground = {
                image = "camp_ground",
                details = {
                    {image = "hearthstones", x = 21, y = 12.0, size = 3, angle = 0.0, alpha = 0.85},
                    {image = "campcloth", x = 13.3, y = 12.05, size = 3, angle = 0.12, alpha = 0.95},
                    {image = "cloth", x = 20.4, y = 10.05, size = 3, angle = -0.08, alpha = 0.95},
                    {image = "campcloth", x = 26.3, y = 16.9, size = 3, angle = 0.18, alpha = 0.95},
                    {image = "cloth", x = 9.8, y = 14.4, size = 3, angle = -0.25, alpha = 0.9},
                },
            },
            interactions = {
                fire = {
                    title = "营火", context = "bandit_camp_fire",
                    text = "铁锅吊在余烬上，麦粥还温着。火边散着啃剩的骨头和空酒囊，这伙人显然打算长住。",
                },
                rack = {
                    title = "兵器架", context = "bandit_camp_rack",
                    text = "干草叉磨尖了当长矛使，缺口的长刀缠着布条，还架着一张粗削的短弓。都是抢来和凑合出来的家伙。",
                },
                loot = {
                    title = "赃物堆", context = "bandit_camp_loot",
                    text = "破木箱里塞着铜杯、银币和半匹布，麻袋口漏出谷子。都是附近人家被抢走的东西。",
                },
            },
        },
    },
}
