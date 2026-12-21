local function buildScene()
    return {
        -- Each cell covers 16×16 pixels of oak_ground. The southwest
        -- mouth forks around a long root; both routes reach the far loop.
        mapData = {
            "########################################",
            "########################################",
            "#############.....######################",
            "##########..........####################",
            "#######..............########.......####",
            "####.......########...######..........##",
            "###.......#########...........###.....##",
            "###......##########..........#####....##",
            "####.....##########....####.#######..###",
            "######.....#######...######.#######..###",
            "##########....###....######.#######..###",
            "###########..........######..####...####",
            "##########....###....#######.......#####",
            "#########...#######..############..#####",
            "#####.......########....#########..#####",
            "####........#########.....#####.....####",
            "###..........#########...............###",
            "###...............####..............####",
            "####.....................####......#####",
            "#####.......##..........######....######",
            "######...#######.......#################",
            "#######.#########....###################",
            "########################################",
            "########################################",
        },
        spawn = {x = 8, y = 17},
        objects = {
            {id = "hatchet", art = "oak_hatchet", x = 10, y = 15,
                solid = false, interactive = true, label = "伐木斧"},
            {id = "bundle", art = "oak_bundle", x = 34, y = 5,
                solid = false, interactive = true, label = "木柴捆"},
        },
        enemies = {
            {x = 15, y = 12, type = "soul"}, {x = 19, y = 11, type = "soul"},
            {x = 8, y = 8, type = "soul"}, {x = 12, y = 5, type = "soul"},
            {x = 18, y = 20, type = "soul"}, {x = 21, y = 19, type = "soul"},
            {x = 22, y = 7, type = "soul"}, {x = 25, y = 8, type = "soul"},
            {x = 28, y = 17, type = "soul"}, {x = 32, y = 18, type = "soul"},
            {x = 31, y = 6, type = "soul"}, {x = 37, y = 8, type = "soul"},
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
            objective = "橡木洞里留着伐木者的物件；可继续探查，也可沿来路返回索尔比。",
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
            },
        },
    },
}
