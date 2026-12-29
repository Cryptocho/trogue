-- Developer-only jump points into real story scenes and gameplay systems.
local Terrain = require("src.core.terrain")
local tileHasBlocker = require("src.core.occupancy").tileHasBlocker
local RothenforstInteriors = require("src.story.rothenforst_interiors")

local Scenarios = {}

local function check(ok, message)
    if not ok then error(message, 2) end
end

local function prepareWorld(game, options)
    options = options or {}
    local story = game.story
    story.phase = "camp"
    story.area = "village"
    story.survivor = options.survivor or "sword"
    story.selectedSurvivor = story.survivor
    story.panel = nil
    story.discovered = {village = true}
    story.gold = options.gold or 120
    story.timeMinutes = options.timeMinutes or 0
    story.deadlineMinutes = options.deadlineMinutes or 3 * 24 * 60
    story.invitationStatus = options.invitationStatus or "offered"
    story.omiPresent = options.omiPresent ~= false
    story.omiAsked = options.omiAsked == true
    local timber = story.timber
    timber.jobStatus = options.jobStatus or "not_started"
    timber.timberStatus = options.timberStatus or "unknown"
    timber.shipmentFound = options.shipmentFound == true
    story.building = options.building == true
    timber.hasTimber = options.hasTimber == true
    timber.timberTaken = options.timberTaken == true
    timber.timberHandedIn = options.timberHandedIn == true
    timber.convoyReported = options.convoyReported == true
    story.noteAvailable = options.noteAvailable == true
    story.omiAtChurch = options.omiAtChurch == true
    story.wolfTrailKnown = options.wolfTrailKnown == true
    timber.reportType = options.reportType
    timber.reportMode = nil
    timber.returnsSinceReport = options.returnsSinceReport or 0
    timber.returnsUntilBuild = options.returnsUntilBuild
    timber.axeReferral = options.axeReferral == true
    timber.inspectedBodies = options.inspectedBodies or {}
    story.journalEntries = options.journalEntries or {}
    if options.oak then
        story.oak = story.oak or {}
        for field, value in pairs(options.oak) do
            story.oak[field] = value
        end
    end
    game.storyIntro.phase = "ready"
    game.storyIntro.elapsed = game.storyIntro.duration
    game.storyIntro.dialogueT = 5
    check(game:startStorySurvivor(story.survivor), "无法启动幸存者场景")
    return story
end

local function setPlayerPosition(game, x, y)
    local playerId = game:getPlayerId()
    check(playerId ~= nil, "缺少可移动的玩家")
    local terrain = assert(Terrain.get(game.world), "当前场景地形不可用")
    check(not terrain:isSolid(x, y), "目标落脚格被地形阻挡")
    check(not tileHasBlocker(game.world, playerId, x, y), "目标落脚格已被占用")
    local position = {x = x, y = y}
    game.world:setComponent(playerId, "Position", position)
    game:_resetPositionTween(playerId, position)
    game.lastCameraX, game.lastCameraY = nil, nil
    game.lastWorldScale, game.lastWorldWidth, game.lastWorldHeight = nil, nil, nil
    local fog = game:getSystem("FogOfWar")
    if fog then fog:update(game.world, 0) end
    game:updateStoryFocus()
    game:updateVisibleBoss()
    return true
end

local function moveBeside(game, id)
    local object
    for _, candidate in ipairs(game.storyScene and game.storyScene.objects or {}) do
        if candidate.id == id then object = candidate; break end
    end
    check(object, "场景里没有互动对象：" .. tostring(id))
    local offsets = {
        {0, 1}, {1, 0}, {0, -1}, {-1, 0},
        {1, 1}, {-1, 1}, {1, -1}, {-1, -1},
    }
    for _, offset in ipairs(offsets) do
        local x, y = object.x + offset[1], object.y + offset[2]
        local terrain = Terrain.get(game.world)
        local playerId = game:getPlayerId()
        if terrain and not terrain:isSolid(x, y)
            and not tileHasBlocker(game.world, playerId, x, y) then
            setPlayerPosition(game, x, y)
            return true
        end
    end
    error("互动对象旁没有安全落脚格：" .. tostring(id), 2)
end

local function interact(game, id)
    moveBeside(game, id)
    check(game:interactStoryObject(id), "无法与场景对象互动：" .. tostring(id))
    check(game.story.panel ~= nil, "互动没有打开故事面板：" .. tostring(id))
end

local function travel(game, area, minutes)
    local story = game.story
    story.pendingTravelArea = area
    story.pendingTravelCostMinutes = minutes or 0
    story.pendingTravelFrom = story.area
    local arrived, reason = game:arriveStoryArea(area)
    check(arrived, reason or ("无法到达：" .. area))
    return true
end

local function addAndEquip(game, itemId)
    local playerId = game:getPlayerId()
    local inventorySystem = game:getSystem("InventorySystem")
    local inventory = game.world:getComponent(playerId, "Inventory")
    local item = inventorySystem:getItemDef(itemId)
    check(inventory and item, "无法加入装备：" .. itemId)
    local itemKey
    for key, existing in pairs(inventory.items) do
        if existing.itemId == itemId then itemKey = key; break end
    end
    if not itemKey then
        local row, col = inventorySystem:findFreeSlot(inventory, item.gridWidth, item.gridHeight)
        check(row, "背包无法容纳装备：" .. itemId)
        itemKey = inventorySystem:placeItem(inventory, itemId, row, col,
            item.gridWidth, item.gridHeight)
        check(itemKey, "无法放入装备：" .. itemId)
    end
    game.events:emit("InventoryEquipItem", {entity = playerId, itemKey = itemKey})
    check(game.world:getComponent(playerId, "Weapon").weaponId == item.weaponId,
        "装备没有交给战斗系统：" .. itemId)
    return true
end

local function giveSkillPoints(game, level, amount)
    local playerId = game:getPlayerId()
    local player = game.world:getComponent(playerId, "Player")
    local ability = game.world:getComponent(playerId, "Ability")
    player.level = level
    player.currentXP = 0
    player.nextLevelXP = level * 30
    player.attributePoints = math.max(player.attributePoints or 0, 4)
    player.skillPoints = amount
    ability.skillPoints = amount
    return playerId
end

local function unlockSkills(game, ids)
    local playerId = game:getPlayerId()
    for _, id in ipairs(ids) do
        if not game.world:getComponent(playerId, "Ability").abilities[id] then
            local ok, reason = game.progression:unlockSkill(playerId, id)
            check(ok, reason or ("无法学习技能：" .. id))
        end
    end
end

local function moveNearBoss(game)
    local boss, bossPosition
    for _, result in ipairs(game.world:query({"Actor", "Position"})) do
        local actor = result.components.Actor
        if actor.isBoss or actor.prototypeId == "bandit_barha" or actor.prototypeId == "bandit_babo" then
            boss, bossPosition = actor, result.components.Position
            break
        end
    end
    check(bossPosition ~= nil, "当前场景没有首领")
    local footprint = boss.footprint or {}
    local width, height = footprint.width or 1, footprint.height or 1
    local left = bossPosition.x - (footprint.anchorX or 0)
    local top = bossPosition.y - (footprint.anchorY or 0)
    local right, bottom = left + width - 1, top + height - 1
    local playerId = game:getPlayerId()
    local terrain = assert(Terrain.get(game.world))
    for radius = 1, 4 do
        for y = top - radius, bottom + radius do
            for x = left - radius, right + radius do
                local distance = math.max(
                    x < left and left - x or x > right and x - right or 0,
                    y < top and top - y or y > bottom and y - bottom or 0)
                if distance == radius
                    and not terrain:isSolid(x, y)
                    and not tileHasBlocker(game.world, playerId, x, y) then
                    setPlayerPosition(game, x, y)
                    return true
                end
            end
        end
    end
    error("首领占地附近没有安全落脚格", 2)
end

local function moveBesideSoul(game)
    local terrain = assert(Terrain.get(game.world), "当前场景地形不可用")
    local playerId = game:getPlayerId()
    for _, result in ipairs(game.world:query({"Actor", "Position"})) do
        if result.components.Actor.prototypeId == "soul" then
            local target = result.components.Position
            for _, offset in ipairs({
                {0, 1}, {1, 0}, {0, -1}, {-1, 0},
                {1, 1}, {-1, 1}, {1, -1}, {-1, -1},
            }) do
                local x, y = target.x + offset[1], target.y + offset[2]
                if not terrain:isSolid(x, y) and not tileHasBlocker(game.world, playerId, x, y) then
                    setPlayerPosition(game, x, y)
                    return true
                end
            end
        end
    end
    error("游魂旁没有安全落脚格", 2)
end

local function moveToLakeShore(game)
    local ground = game.storyScene and game.storyScene.ground
    local terrain = assert(Terrain.get(game.world), "当前世界地形不可用")
    local playerId = game:getPlayerId()
    local best, bestDistance
    for y, row in ipairs(ground or {}) do
        for x, kind in ipairs(row) do
            local distance = math.abs(x - 90) + math.abs(y - 35)
            if kind == "shore" and distance <= 22 and not terrain:isSolid(x, y)
                and not tileHasBlocker(game.world, playerId, x, y)
                and (not best or distance < bestDistance) then
                best, bestDistance = {x = x, y = y}, distance
            end
        end
    end
    check(best, "找不到湖岸的安全落脚格")
    setPlayerPosition(game, best.x, best.y)
    return true
end

local existingEntries = {
    {
        group = "序章",
        title = "废墟开场",
        description = "重播奥米乌斯入场与游魂遭遇。",
        activate = function(game)
            return true
        end,
    },
    {
        group = "序章",
        title = "幸存者抉择",
        description = "跳过过场，选择剑士或守卫出发。",
        activate = function(game)
            game.storyIntro.elapsed = require("src.story.intro_cutscene").SKIP_AFTER
            check(game:skipStoryIntro(), "无法完成开场过场")
            check(game:chooseStory(1), "无法回应奥米乌斯")
            check(game.story.panel and game.story.panel.kind == "selection",
                "没有进入幸存者选择")
            return true
        end,
    },
    {
        group = "索尔比营地",
        title = "村长的木料委托",
        description = "与村长交谈并接下木料差事。",
        activate = function(game)
            prepareWorld(game)
            interact(game, "elder")
            return true
        end,
    },
    {
        group = "索尔比营地",
        title = "木匠标记旧路",
        description = "与木匠谈木料；选择标记路线打开周边地图。",
        activate = function(game)
            prepareWorld(game, {jobStatus = "requested"})
            interact(game, "carpenter")
            return true
        end,
    },
    {
        group = "索尔比营地",
        title = "营建与篝火休整",
        description = "查看新屋框架；到篝火安排休息。",
        activate = function(game)
            prepareWorld(game, {
                building = true, jobStatus = "building", reportType = "timber",
                hasTimber = true, timeMinutes = 19 * 60,
            })
            interact(game, "fire")
            return true
        end,
    },
    {
        group = "索尔比营地",
        title = "奥米乌斯的三日之约",
        description = "查看同行邀请与期限，再决定何时启程。",
        activate = function(game)
            prepareWorld(game, {
                invitationStatus = "offered", omiAsked = true,
                timeMinutes = 12 * 60, deadlineMinutes = 3 * 24 * 60,
            })
            interact(game, "omi")
            return true
        end,
    },
    {
        group = "索尔比营地",
        title = "武器存货与井水",
        description = "查看短剑、长矛等存货；井水恢复生命精力。",
        activate = function(game)
            prepareWorld(game, {gold = 160})
            interact(game, "smith")
            check(game:chooseStory(1), "无法打开铁匠存货")
            check(game.shopSession and game.shopSession.shopId == "village_smith",
                "铁匠没有展示武器存货")
            return true
        end,
    },
    {
        group = "徒步世界",
        title = "湖畔与绕行小路",
        description = "沿湖岸查看浅滩；两侧林路都可绕行。",
        activate = function(game)
            prepareWorld(game)
            travel(game, "village_woods", 60)
            moveToLakeShore(game)
            return true
        end,
    },
    {
        group = "徒步世界",
        title = "车队遗址与游魂",
        description = "检查翻倒的货车、遗体与沿途敌人。",
        activate = function(game)
            prepareWorld(game, {jobStatus = "marked"})
            travel(game, "convoy", 3 * 60)
            interact(game, "cart")
            return true
        end,
    },
    {
        group = "徒步世界",
        title = "行程图与旅途札记",
        description = "查看地点与期限；关闭地图后按 J 查任务。",
        activate = function(game)
            prepareWorld(game, {
                jobStatus = "marked", noteAvailable = true,
                journalEntries = {
                    {id = "dev-route", text = "木匠已在地图上标出旧路。"},
                },
            })
            game.story:discover("convoy")
            game.story:discover("old_bridge")
            game.story:discover("rothenforst")
            check(game:openStoryMap(), "无法打开行程地图")
            return true
        end,
    },
    {
        group = "徒步世界",
        title = "老石桥的弗诺西斯",
        description = "近身问路，或试试对中立者先手攻击。",
        activate = function(game)
            prepareWorld(game)
            travel(game, "old_bridge", 4 * 60)
            interact(game, "francis")
            return true
        end,
    },
    {
        group = "徒步世界",
        title = "红林前哨铁匠铺",
        description = "在室内挑选护具；离开商店后从门口返回街道。",
        activate = function(game)
            prepareWorld(game, {gold = 180})
            travel(game, "rothenforst", 5 * 60)
            moveBeside(game, "blacksmith")
            check(game:interactStoryObject("blacksmith"), "无法进入铁匠铺")
            local merchant = RothenforstInteriors.merchantId
            moveBeside(game, merchant)
            check(game:interactStoryObject(merchant), "无法与铁匠交易")
            check(game.shopSession and game.shopSession.shopId == "blacksmith",
                "铁匠没有展示护具存货")
            return true
        end,
    },
    {
        group = "探索与首领",
        title = "东侧林地猎狼",
        description = "探索林地、避开猎夹并迎战蓝狼。",
        activate = function(game)
            prepareWorld(game)
            travel(game, "forest", 4 * 60)
            moveNearBoss(game)
            return true
        end,
    },
    {
        group = "探索与首领",
        title = "三圣一教堂",
        description = "查看教堂圣物；与奥米乌斯重逢。",
        activate = function(game)
            prepareWorld(game, {omiAtChurch = true, wolfTrailKnown = true})
            travel(game, "forest", 4 * 60)
            check(game:arriveStoryArea("church"), "无法进入三圣一教堂")
            interact(game, "omi")
            return true
        end,
    },
    {
        group = "探索与首领",
        title = "橡木洞地宫",
        description = "在热栏使用“探查”揭露陷阱与石门，再搜查遗物。",
        activate = function(game)
            prepareWorld(game)
            travel(game, "oak_hollow", 2 * 60)
            setPlayerPosition(game, 33, 15)
            return true
        end,
    },
    {
        group = "探索与首领",
        title = "强盗营地围攻",
        description = "装备长弓，对付土匪与营地首领。",
        activate = function(game)
            prepareWorld(game)
            addAndEquip(game, "weapon_longbow")
            travel(game, "bandit_camp", 0)
            moveNearBoss(game)
            return true
        end,
    },
    {
        group = "兵器与成长",
        title = "大剑架势与战技树",
        description = "查看大剑战技；K 关闭后贴近游魂试招。",
        activate = function(game)
            prepareWorld(game)
            travel(game, "oak_hollow", 2 * 60)
            moveBesideSoul(game)
            giveSkillPoints(game, 6, 20)
            unlockSkills(game, {
                "gs_heavy_cleave", "gs_brutal_training", "gs_edge", "gs_stance",
                "gs_lunge", "gs_wolf_leap", "gs_oath", "gs_unstoppable",
            })
            check(game:openCharacterModal(), "无法打开大剑战技页")
            game.characterModal:setTab("greatsword")
            return true
        end,
    },
    {
        group = "兵器与成长",
        title = "匕首机动与战技树",
        description = "查看匕首战技；K 关闭后贴近游魂试招。",
        activate = function(game)
            prepareWorld(game)
            addAndEquip(game, "weapon_dagger")
            travel(game, "oak_hollow", 2 * 60)
            moveBesideSoul(game)
            giveSkillPoints(game, 6, 20)
            unlockSkills(game, {
                "dg_mastery", "dg_weakness", "dg_bloodlust", "dg_step",
                "dg_stance", "dg_parry", "dg_escape", "dg_footwork",
            })
            check(game:openCharacterModal(), "无法打开匕首战技页")
            game.characterModal:setTab("dagger")
            return true
        end,
    },
    {
        group = "兵器与成长",
        title = "长剑实战与装备属性",
        description = "装备长剑；K 查看装备，关闭后贴近游魂试打。",
        activate = function(game)
            prepareWorld(game)
            addAndEquip(game, "weapon_longsword")
            travel(game, "oak_hollow", 2 * 60)
            moveBesideSoul(game)
            check(game:openCharacterModal(), "无法打开长剑装备页")
            game.characterModal:setTab("attributes")
            return true
        end,
    },
}

function Scenarios.create()
    local result = {}
    local helpers = {
        addAndEquip = addAndEquip,
        check = check,
        moveBeside = moveBeside,
        moveNearBoss = moveNearBoss,
        prepareWorld = prepareWorld,
        setPlayerPosition = setPlayerPosition,
        travel = travel,
    }
    for _, moduleName in ipairs({
        "src.dev_scenarios.interiors",
        "src.dev_scenarios.search",
        "src.dev_scenarios.oak_hollow",
    }) do
        for _, entry in ipairs(require(moduleName).create(helpers)) do
            result[#result + 1] = entry
        end
    end
    for _, entry in ipairs(existingEntries) do result[#result + 1] = entry end
    return result
end

return Scenarios
