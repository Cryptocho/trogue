local worldScale = require("src.ui.viewport").WORLD_SCALE
local OakStory = require("src.story.oak_hollow")
local DOOR_X, DOOR_Y = 33, 14

local function buildMap(opened)
    local width, height = 40, 35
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

    -- The five original chambers sit eleven rows lower so the sealed door
    -- can open into its own arena without disturbing their layout.
    for _, room in ipairs({
        {4, 26, 12, 32},
        {4, 16, 11, 21},
        {16, 19, 23, 25},
        {27, 27, 36, 32},
        {29, 15, 37, 21},
        {29, 3, 37, 9},
    }) do
        carve(room[1], room[2], room[3], room[4])
    end
    for _, passage in ipairs({
        {7, 21, 8, 26},
        {11, 19, 16, 20},
        {12, 28, 28, 29},
        {19, 25, 20, 28},
        {23, 20, 29, 21},
        {33, 21, 34, 27},
        {33, 10, 33, 13},
    }) do
        carve(passage[1], passage[2], passage[3], passage[4])
    end
    if opened then
        cells[DOOR_Y][DOOR_X] = "."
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
        visual = {
            scale = 3,
            fogOpacity = true,
            shadow = {width = 64, height = 20, offsetY = -4, alpha = 0.82},
            pick = {x = -48, y = -32, w = 96, h = 72},
        },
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

local function bodyLootResult(story, text)
    story.panel = {
        kind = "inspect",
        title = "村民尸体",
        text = text,
        choices = {{id = "close", label = "离开"}},
        selected = 1,
        context = "oak_body_loot_result",
        inspectArt = {image = "oak_body", scale = 5},
    }
end

local function searchBody(story, id, ctx)
    local scene = ctx and ctx.scene
    local body
    for _, object in ipairs(scene and scene.objects or {}) do
        if object.id == id then body = object; break end
    end
    if not body or not body.loot then return false end
    if body.lootClaimed then
        bodyLootResult(story, "这具尸体已经搜过，身上没有剩下的东西。")
        return true
    end
    if not ctx or type(ctx.giveItems) ~= "function" then
        bodyLootResult(story, "你一时无法收好遗物；尸体上的东西仍未被动过。")
        return true
    end

    local itemIds = {body.loot.gear}
    if body.loot.letter then itemIds[#itemIds + 1] = "quest_solby_letter" end
    local ok, result = ctx.giveItems(itemIds)
    if not ok then
        local text
        if result == "no_space" then
            text = "背包放不下这些遗物。尸体上的物品和金币都还留着；腾出空间后可以再搜一次。"
        elseif result == "unknown_item" then
            text = "遗物的保存方式出了问题；尸体上的东西仍未被动过。"
        else
            text = "你一时无法收好遗物；尸体上的东西仍未被动过。"
        end
        bodyLootResult(story, text)
        return true
    end

    local gear = result[1]
    story.gold = (story.gold or 0) + (body.loot.gold or 0)
    body.lootClaimed = true
    if ctx.playCue then ctx.playCue("loot") end

    local level = gear.level or body.loot.level or 1
    local gearName = require("src.ui.names").item(gear.id)
    local message = "你从尸体上找到" .. gearName .. "（Lv." .. tostring(level) .. "）和 "
        .. tostring(body.loot.gold or 0) .. " G。"
    if body.loot.letter then message = message .. " 还找到了一封索尔比的书信，已经放进背包。" end
    bodyLootResult(story, message)
    return true
end

local function bodyInteraction(id)
    return {
        title = "村民尸体",
        context = "oak_body",
        inspectArt = {image = "oak_body", scale = 5},
        text = "尸体已经冰冷，衣物上沾着石灰和泥。随身的物品也许还在。",
        choices = {
            {
                id = "search_body", label = "搜查遗物",
                onChoose = function(story, _, ctx)
                    return searchBody(story, id, ctx)
                end,
            },
            {id = "close", label = "离开"},
        },
    }
end

local function buildScene(story)
    local loot = makeBodyLoot()
    local oak = story and OakStory.state(story) or nil
    local discovered = oak ~= nil and oak.discovered == true
    local opened = oak ~= nil and oak.opened == true
    local hits = oak and tonumber(oak.hits) or 0
    local door = {
        id = "oak_hidden_door", art = "oak_door", x = DOOR_X, y = DOOR_Y,
        visual = {
            scale = 5,
            fogOpacity = true,
            shadow = false,
            pick = {x = -80, y = -120, w = 160, h = 160},
            hiddenGround = "oak_seal_wall",
            openAnimation = {image = "oak_door_open", frames = 9},
        },
        drawWidth = 32, drawHeight = 32,
        solid = false, interactive = not opened, hidden = not opened and not discovered,
        discovered = discovered or opened, opened = opened,
        hits = hits, hitsRequired = OakStory.requiredDoorHits, door = true,
        label = "石门",
        searchReveal = {label = "石门", unit = "道", cue = "door"},
    }
    for name, callback in pairs(OakStory.doorCallbacks()) do door[name] = callback end
    return {
        mapData = buildMap(opened),
        spawn = {x = 8, y = 28},
        objectLabels = true,
        objects = {
            {id = "oak_entrance", art = "oak_entrance", x = 4, y = 28,
                visual = {baked = true, pick = {x = -300, y = -240, w = 260, h = 280}},
                solid = false, interactive = true, entrance = true, label = "树洞入口",
                onInteract = function(currentStory)
                    return {
                        type = "return_story_area",
                        area = currentStory.sideReturnArea or "village",
                    }
                end},
            {id = "hatchet", art = "oak_hatchet", x = 5, y = 30,
                visual = {scale = 2},
                solid = false, interactive = true, label = "伐木斧"},
            {id = "bundle", art = "oak_bundle", x = 35, y = 30,
                visual = {scale = 2},
                solid = false, interactive = true, label = "木柴捆"},
            bodyObject("oak_body_1", 1, 8, 18, loot),
            bodyObject("oak_body_2", 2, 18, 22, loot),
            bodyObject("oak_body_3", 3, 32, 17, loot),
            door,
        },
        traps = {
            {x = 11, y = 30, damage = 12, art = "oak_trap"},
            {x = 15, y = 28, damage = 12, art = "oak_trap"},
            {x = 21, y = 22, damage = 12, art = "oak_trap"},
            {x = 36, y = 19, damage = 12, art = "oak_trap"},
        },
        enemies = {
            {x = 10, y = 31, type = "soul"}, {x = 5, y = 19, type = "soul"},
            {x = 8, y = 17, type = "soul"}, {x = 9, y = 20, type = "soul"},
            {x = 10, y = 16, type = "soul"}, {x = 17, y = 20, type = "soul"},
            {x = 20, y = 24, type = "soul"}, {x = 22, y = 23, type = "soul"},
            {x = 28, y = 29, type = "soul"}, {x = 31, y = 29, type = "soul"},
            {x = 35, y = 16, type = "soul"}, {x = 30, y = 20, type = "soul"},
            -- Bottom-right anchor tile; the other three footprint cells are
            -- spawned as solid blockers so the boss truly occupies 2x2 cells.
            {x = 33, y = 6, type = "oak_godwork"},
        },
    }
end

local units = 3 / worldScale

return {
    id = "area.oak_hollow",
    prototypes = {
        oak_godwork = {
            Renderable = {
                tileIndex = 5,
                sprite = "assets/sprites/oak_godwork.png",
                drawWidth = 64 * units, drawHeight = 64 * units,
                inkWidth = 56 * units, inkHeight = 61 * units,
                renderOffsetX = -0.5,
            },
            Actor = {
                prototypeId = "oak_godwork", displayName = "神造物", xpReward = 0,
                isBoss = true,
                immobile = true,
                footprint = {width = 2, height = 2, anchorX = 1, anchorY = 1},
            },
            AIState = {state = "idle", alertedTurn = 0, targetX = nil, targetY = nil},
            Weapon = {weaponId = "fists"},
            Stats = {
                base = {strength = 10, agility = 2, sensing = 4, spirit = 8, magic = 10, tenacity = 6},
                current = {hp = 400, energy = 60},
                max = {hp = 400, energy = 60},
                computed = {
                    physicalDamageBonus = 0, blockChance = 0, blockPower = 0, dodge = 0,
                    hitRate = 0, handsPower = 0, critChance = 0.04, critMultiplier = 1.5,
                    fieldOfView = 6, sanPower = 0, naturalResistance = 0, cooling = 0,
                    magicPower = 0, magicDownFloat = 0, magicCooling = 0, magicUpFloat = 0,
                    counterChance = 0, magicResistance = 0, darkResistance = 0,
                    heroicChance = 0, damageAbsorb = 0, armorPenetration = 0,
                    defense = 3, damageReduction = 0.05,
                },
                modifiers = {},
            },
            Ability = {abilities = {punch = true}, cooldowns = {}},
            Buffs = {activeBuffs = {}},
        },
    },
    items = {
        oak_seal_scroll = {
            id = "oak_seal_scroll",
            name = "破坏封印的卷轴",
            description = "在橡木洞的石门前使用，可破坏封印。",
            type = "quest",
            gridWidth = 1, gridHeight = 1,
            icon = "assets/icons/item_oak_seal_scroll.png",
            dropSprite = "assets/icons/ground/item_oak_seal_scroll.png",
            rarity = "rare",
            tags = {"usable", "story"},
        },
    },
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
            objectiveFor = OakStory.objective,
            buildScene = buildScene,
            ground = {image = "oak_ground"},
            interactions = {
                hatchet = {
                    title = "伐木斧", context = "oak_hatchet",
                    inspectArt = {image = "oak_hatchet", scale = 10},
                    journal = {
                        id = "oak-hatchet",
                        text = "橡木洞口见到的伐木斧，柄上缠着红麻绳。",
                    },
                    text = "斧刃上还粘着湿木屑。斧柄缠了两圈红麻绳，断头处露出一截白线。",
                },
                bundle = {
                    title = "木柴捆", context = "oak_bundle",
                    inspectArt = {image = "oak_bundle", scale = 10},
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
                    inspectArt = {image = "oak_door", scale = 5},
                    text = "探查后露出一道严丝合缝的石门。门缝里没有把手：可以直接攻击把它凿开，也可以找来破坏封印的卷轴。",
                },
            },
        },
    },
}
