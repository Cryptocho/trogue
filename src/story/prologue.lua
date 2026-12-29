local Story = {}
local Content = require("src.core.content")
local Overworld = require("src.story.overworld")
local RothenforstInteriors = require("src.story.rothenforst_interiors")
local AreaRegistry = require("src.story.areas")
local Timber = require("src.story.timber")
local StoryCommon = require("src.story.common")

local DEADLINE_MINUTES = 72 * 60
local REST_MINUTES = 8 * 60
local CELL_TRAVEL_MINUTES = 60
local TURN_MINUTES = 3
local WELL_COOLDOWN_MINUTES = 4 * 60
local WELL_HP_RESTORE = 4
local WELL_ENERGY_RESTORE = 8

-- What the village smith salvaged from the burned shop. Prices are in gold
-- and details mirror the weapon definitions in src/data/definitions/weapon.lua.
local AREA_NAMES = {
    village = "索尔比",
    village_woods = "村外林地",
    wooded_road = "林间旧路",
    convoy = "木料旧路",
    old_bridge = "老石桥",
    rothenforst = "红林前哨",
    forest = "东侧林地",
    church = "三圣一教堂",
}
local OVERWORLD_AREA_ORDER = {
    "village", "village_woods", "wooded_road", "convoy", "old_bridge", "rothenforst",
}
local OVERWORLD_AREA_INDEX = Overworld.index
local BUILT_IN_AREA_IDS = {
    village = true,
    village_woods = true,
    wooded_road = true,
    convoy = true,
    old_bridge = true,
    rothenforst = true,
    forest = true,
    church = true,
    thorsby = true,
}
for id in pairs(RothenforstInteriors.areas) do
    BUILT_IN_AREA_IDS[id] = true
end
local catalog = Content.get()
local areaRegistry = AreaRegistry.create(catalog, BUILT_IN_AREA_IDS,
    RothenforstInteriors.areas, OVERWORLD_AREA_INDEX)
local pluginAreaIds, contentAreas = areaRegistry.ids, areaRegistry.areas

local function areaName(id)
    local area = contentAreas[id]
    return (area and area.name) or AREA_NAMES[id]
        or RothenforstInteriors.name(id) or id
end

local SOURCE_QUOTES = {
    omi_call = "Come out, anyboby alive?",
    omi_name = "You, what's your name, lad?",
}

local choice = StoryCommon.choice
local setPanel = StoryCommon.setPanel
local appendJournal = StoryCommon.appendJournal

local function interactionChoice(option)
    local result = choice(option.id, option.label, option.detail, option.extra)
    result.id = option.id
    result.label = option.label
    result.detail = option.detail
    result.onChoose = option.onChoose
    return result
end

local function invitationExpired(story)
    if story.phase ~= "camp" or story.invitationStatus ~= "offered"
        or story.timeMinutes < story.deadlineMinutes then
        return false
    end

    story.invitationStatus = "missed"
    story.omiPresent = false
    story.noteAvailable = true
    story.omiAtChurch = true
    appendJournal(story, "omi-missed", "三日期限已过，奥米乌斯独自离开；村中留下了一封字条。")
    return true
end

local function addMinutes(story, minutes)
    story.timeMinutes = story.timeMinutes + minutes
    invitationExpired(story)
end

local function closePanel(story)
    story.panel = nil
end

local function openSmithDialogue(story)
    local text, context
    if story.timber.axeReferral then
        text = "斧子？木匠让你来问的吧。我听清了——可铁匠铺毁在那场火里，铁料和炭火都凑不齐，我拿什么打斧子？手里只剩这几件旧兵器，要防身就挑一件；想打新的，办不到。"
        context = "smith_referral"
    else
        text = "你找我？铁匠铺烧毁在那场火里，铁料和炭也接不上。手里只剩几件旧兵器——要买就挑，要打新的，我办不到。"
        context = "smith_idle"
    end
    setPanel(story, "dialogue", "铁匠铺", "铁匠", "smith", text,
        {choice("smith_buy", "购买武器", "看看剩下的旧兵器"),
            choice("smith_forge", "打造武器", "问问能不能打一件新兵器"),
            choice("close", "告辞")}, nil, context)
end

local function openSmithForgeRefusal(story)
    setPanel(story, "dialogue", "打造武器", "铁匠", "smith",
        "“打造兵器？”铁匠看了一眼坍塌的炉台，“铁匠铺早被那场火烧毁了，铁料和木炭也凑不出。物资这么缺，别说斧子，连一把新刀我都打不了。”\n\n他把旧钳子搁回原处，摇了摇头。",
        {choice("smith_forge_back", "回到铁匠", "问点别的"),
            choice("close", "离开")}, nil, "smith_forge_refusal")
end

local function showVillageOmi(story)
    if story.omiAsked then
        setPanel(story, "dialogue", "三日之约", "奥米乌斯", "omi",
            "我会等你三天。准备好了，就到大帐篷来找我。",
            {choice("omi_leave", "我准备好了", "确认后便一同启程"),
                choice("omi_ask", "再问一句", "不作离开的承诺")},
            nil, "omi_village")
    else
        setPanel(story, "dialogue", "三日之约", "奥米乌斯", "omi",
            "风暴一来，背上的旧伤便隐隐作痛。我会在这里等你三天；准备好再来找我。",
            {choice("omi_leave", "我准备好了", "确认后便一同启程"),
                choice("omi_ask", "问问他的伤", "不作离开的承诺")},
            "每逢风暴，我那背上的伤痕就隐隐作痛...", "omi_village")
    end
end

local function showDepartureConfirm(story)
    setPanel(story, "dialogue", "同行启程", "奥米乌斯", "omi",
        "好。收拾一下，我们就动身；前面还有一个城镇。",
        {choice("depart_confirm", "一同启程", "离开索尔比；结束当前序章路线"),
            choice("depart_cancel", "还要考虑", "仍留在索尔比")},
        nil, "depart_confirm")
end

local function showChurchOmi(story)
    local timber = story.timber
    local text
    if story.building then
        text = "这回不用我喊，你就自己走出来了。听说索尔比第一间屋已经立起了？"
    elseif timber.reportType == "timber" then
        text = "这回不用我喊，你就自己走出来了。那批木料在索尔比派上用场了吗？"
    elseif timber.reportType == "news" then
        text = "这回不用我喊，你就自己走出来了。车队的消息，你带回索尔比了吗？"
    else
        text = "这回不用我喊，你就自己走出来了。你在索尔比过得怎样？"
    end
    setPanel(story, "dialogue", "教堂重逢", "奥米乌斯", "omi", text,
        {choice("church_meet", "和他交谈"), choice("close", "稍后再说")},
        SOURCE_QUOTES.omi_call, "church_omi")
end

local function formatDuration(minutes)
    if minutes <= 0 then return "0分钟" end
    local hours = math.floor(minutes / 60)
    local remainder = minutes % 60
    if hours == 0 then return string.format("%d分钟", remainder) end
    if remainder == 0 then return string.format("%d小时", hours) end
    return string.format("%d小时%d分钟", hours, remainder)
end

local function formatTime(minutes)
    local day = math.floor(minutes / 1440) + 1
    local withinDay = minutes % 1440
    local hour = math.floor(withinDay / 60)
    local minute = withinDay % 60
    return string.format("第%d日 %02d:%02d", day, hour, minute)
end

local function currentDeadlineText(story)
    if story.invitationStatus == "departed" then return "已与奥米乌斯一同启程。" end
    if story.invitationStatus == "missed" then
        if story.area == "church" then return "三日期限已过。" end
        if story.noteRead then return "字条指向三圣一教堂。" end
        return "奥米乌斯已离开；去村西的房屋找找他留下的消息。"
    end
    if story.invitationStatus == "reunited" then return "三日期限已过。" end
    if story.invitationStatus == "offered" then
        local remaining = math.max(0, story.deadlineMinutes - story.timeMinutes)
        return "奥米乌斯的期限：还剩" .. formatDuration(remaining) .. "。"
    end
    return "尚未开始计时。"
end

local function makeJournalText(story)
    local lines = {
        "时间：" .. formatTime(story.timeMinutes),
        currentDeadlineText(story),
        "木料：" .. Timber.jobSummary(story),
        "记录：",
    }
    if #story.journalEntries == 0 then
        lines[#lines + 1] = "暂时没有新的记录。"
    else
        for _, entry in ipairs(story.journalEntries) do
            lines[#lines + 1] = "· " .. entry.text
        end
    end
    return table.concat(lines, "\n")
end

local function destinationKnown(story, destination)
    if OVERWORLD_AREA_INDEX[destination] ~= nil then
        return destination == story.area or (story.discovered and story.discovered[destination] == true)
    end
    local area = contentAreas[destination]
    if area then return areaRegistry:pluginDestinationKnown(story, destination) end
    local source = contentAreas[story.area]
    if AREA_NAMES[destination] and source and source.travelCosts
        and source.travelCosts[destination] ~= nil then
        return true
    end
    if destination == "village" then return story.area ~= "village" end
    if destination == "convoy" then
        local timber = story.timber
        return timber.jobStatus == "marked" or timber.jobStatus == "at_site"
            or timber.jobStatus == "reported_timber" or timber.jobStatus == "reported_news"
            or timber.jobStatus == "building"
    end
    if destination == "forest" then
        return story.area == "church"
            or (story.area == "convoy" and (story.wolfTrailKnown or story.noteRead))
            or (story.area == "village" and (story.wolfTrailKnown or story.noteRead))
    end
    if destination == "church" then
        return story.omiAtChurch and story.noteRead and story.area == "forest"
    end
    return false
end

local function mapChoice(story, destination)
    local area = contentAreas[destination]
    local cost = areaRegistry:destinationCost(story.area, destination)
    local label = area and area.name or AREA_NAMES[destination] or destination
    local detail
    if destination == story.area then
        detail = "当前位置"
    elseif cost == 0 then
        detail = "林间教堂通道 · 不耗时"
    else
        local route
        if destination == "convoy" and story.area == "village" then
            route = "红林前哨方向"
        elseif destination == "convoy" and story.area == "forest" then
            route = "回木料旧路"
        elseif destination == "forest" and story.area == "convoy" then
            route = "向东一格"
        elseif destination == "forest" and story.area == "village" then
            route = "经旧路入林"
        elseif area then
            route = area.mapRoute or "林间道路"
        elseif destination == "village" then
            route = "返索尔比"
        else
            route = "林间道路"
        end
        detail = string.format("%s · %d格 · %s", route,
            math.floor(cost / CELL_TRAVEL_MINUTES), formatDuration(cost))
    end
    return choice(destination, label, detail, {
        destination = destination,
        travelCostMinutes = cost or 0,
        enabled = destination == story.area or destinationKnown(story, destination),
    })
end

local function openMapPanel(story)
    local order = {}
    for index, id in ipairs(OVERWORLD_AREA_ORDER) do order[id] = index end
    order.forest, order.church = 7, 8
    for index, id in ipairs(pluginAreaIds) do
        local area = contentAreas[id]
        order[id] = area.mapOrder or (8 + index)
    end
    local destinations = {}
    for id, position in pairs(order) do
        destinations[#destinations + 1] = {id = id, position = position}
    end
    table.sort(destinations, function(a, b)
        if a.position == b.position then return a.id < b.id end
        return a.position < b.position
    end)

    local choices = {}
    for _, entry in ipairs(destinations) do
        local id = entry.id
        if id == story.area or (destinationKnown(story, id)
            and areaRegistry:destinationCost(story.area, id) ~= nil) then
            choices[#choices + 1] = mapChoice(story, id)
        end
    end
    if #choices == 0 then choices[1] = mapChoice(story, story.area) end

    local text = "地图只列出已发现的地点；步行仍可沿路继续探索。确认前仍可返回。"
    setPanel(story, "map", "周边地图", nil, nil, text, choices, nil, "map")
end

local function openTravelConfirm(story, destination)
    local cost = areaRegistry:destinationCost(story.area, destination)
    if cost == nil or not destinationKnown(story, destination) then return false end
    local destinationName = areaName(destination)
    local journeyText
    if cost == 0 then
        journeyText = "沿林间通道前往" .. destinationName .. "，不耗时。"
    else
        journeyText = string.format("前往%s需要%s；途中会计入三日期限。", destinationName, formatDuration(cost))
    end
    local crossesDeadline = cost > 0 and story.invitationStatus == "offered"
        and story.timeMinutes < story.deadlineMinutes
        and story.timeMinutes + cost >= story.deadlineMinutes
    if crossesDeadline then journeyText = journeyText .. "此行将越过奥米乌斯的期限。" end
    setPanel(story, "map", "确认行程", nil, nil, journeyText,
        {choice("travel_confirm", "确认出发", journeyText),
            choice("travel_cancel", "返回地图", "不出发、不耗时")},
        nil, "travel_confirm")
    story.panel.destination = destination
    story.panel.warning = crossesDeadline and "途中将越过奥米乌斯的三日期限。" or nil
    story._selectedTravelArea = destination
    story._selectedTravelMinutes = cost
    return true
end

local function openJournalPanel(story)
    setPanel(story, "journal", "旅途札记", nil, nil, makeJournalText(story),
        {choice("close", "合上札记")}, nil, "journal")
    story.panel.time = formatTime(story.timeMinutes)
    story.panel.invitation = currentDeadlineText(story)
    story.panel.job = Timber.jobSummary(story)
end

local function openBody(story, id)
    local text
    if id == "driver" then
        text = "车夫的衣着与护送士兵不同。他已死在车旁，身上没有可辨认的遗物。"
    else
        local soldierDetails = {
            soldier1 = "士兵胸甲被几道深爪痕划开，血迹拖向东边。",
            soldier2 = "士兵肩甲凹陷，护臂上留着撕裂的爪痕。",
            soldier3 = "士兵腰侧甲片碎裂，皮革上有深深的抓痕。",
        }
        text = soldierDetails[id] or "士兵已死，护甲上留着深深的爪痕。"
        if not story.wolfDefeated then
            text = text .. "东侧林地传来一声低嚎。"
        end
        if not story.wolfTrailKnown then
            story.wolfTrailKnown = true
            local clue = story.wolfDefeated
                and "士兵护甲上的爪痕很深，伤痕指向东侧林地。"
                or "士兵护甲上的爪痕很深；东侧林地传来一声低嚎。"
            appendJournal(story, "east-claw-trail", clue)
        end
    end
    story.timber.inspectedBodies[id] = true
    setPanel(story, "inspect", id == "driver" and "车夫遗体" or "士兵遗体", nil, nil, text,
        {choice("close", "离开")}, nil, "body_" .. id)
end

local function openFire(story)
    local crossesDeadline = story.invitationStatus == "offered"
        and story.timeMinutes < story.deadlineMinutes
        and story.timeMinutes + REST_MINUTES >= story.deadlineMinutes
    local text
    if crossesDeadline then
        text = "休息八小时会越过奥米乌斯的三日期限；他可能独自离开。仍要休息吗？"
    elseif story.invitationStatus == "offered" then
        local remaining = story.deadlineMinutes - story.timeMinutes
        text = "火边可以安睡八小时；奥米乌斯的期限还剩" .. formatDuration(remaining) .. "。要休息吗？"
    else
        text = "火堆旁暂时安稳。休息八小时。"
    end
    setPanel(story, "dialogue", "营火", nil, nil, text,
        {choice("rest_confirm", "休息八小时", crossesDeadline and "将错过三日期限" or nil),
            choice("rest_cancel", "现在不睡")}, nil, "fire_rest")
end

local function showIntroduction(story)
    setPanel(story, "intro", "废墟中的呼唤", "奥米乌斯", "omi",
        "有人还活着吗？出来吧！",
        {choice("continue", "回应他")}, SOURCE_QUOTES.omi_call, "intro_call")
end

local function showSelection(story)
    local selected = story.selectedSurvivor
    local choices = {
        choice("sword", "大剑幸存者", "50点精力   ·   比守卫多10点精力", {
            portrait = "sword", description = "踏过碎瓦，久战后仍有余力挥剑开路。",
        }),
        choice("guard", "守卫幸存者", "40点精力   ·   被动：物理伤害+3", {
            portrait = "guard", description = "守在村民身前，寻常一剑也有分量。",
        }),
        choice("confirm_survivor", "以此身份出发", nil, {enabled = selected ~= nil}),
    }
    setPanel(story, "selection", "幸存者", "奥米乌斯", selected or nil,
        "你叫什么名字，年轻人？选择一位幸存者，从索尔比的废墟中站出来。",
        choices, SOURCE_QUOTES.omi_name, "survivor_selection")
    if selected == "sword" then story.panel.selected = 1
    elseif selected == "guard" then story.panel.selected = 2 end
end

function Story.create()
    local story = {
        area = "village",
        discovered = {village = true},
        phase = "intro",
        survivor = nil,
        selectedSurvivor = nil,
        building = false,
        omiPresent = true,
        noteAvailable = false,
        noteRead = false,
        omiAtChurch = false,
        churchReunion = false,
        gold = 0,
        reputation = 0,
        merchantStocks = {},
        panel = nil,

        invitationStatus = "not_started",
        timeMinutes = 0,
        deadlineMinutes = DEADLINE_MINUTES,
        omiAsked = false,
        timber = Timber.create(),
        wellLastDrinkMinutes = nil,
        elderScriptureTold = false,
        wolfTrailKnown = false,
        wolfDefeated = false,
        journalEntries = {},

        pendingTravelCostMinutes = nil,
        pendingTravelArea = nil,
        pendingTravelFrom = nil,

        interact = Story.interact,
        openMap = Story.openMap,
        openJournal = Story.openJournal,
        choose = Story.choose,
        back = Story.back,
        advanceTurn = Story.advanceTurn,
        arrive = Story.arrive,
        walkInto = Story.walkInto,
        discover = Story.discover,
        advanceTime = Story.advanceTime,
        summary = Story.summary,
    }
    showIntroduction(story)
    return story
end

local SCENE_PREFIX_FIELDS = {
    "area", "phase", "survivor", "building", "omiPresent",
    "noteAvailable", "omiAtChurch", "invitationStatus",
}
local SCENE_SUFFIX_FIELDS = {"churchReunion", "wolfDefeated"}

local function sceneSignature(story, includeArea)
    local parts = {}
    for _, field in ipairs(SCENE_PREFIX_FIELDS) do
        if includeArea or field ~= "area" then
            parts[#parts + 1] = field .. "=" .. tostring(story[field])
        end
    end
    parts[#parts + 1] = Timber.sceneSignature(story)
    for _, field in ipairs(SCENE_SUFFIX_FIELDS) do
        parts[#parts + 1] = field .. "=" .. tostring(story[field])
    end
    return table.concat(parts, "|")
end

function Story.sceneSignature(story)
    return sceneSignature(story, true)
end

function Story.layoutSignature(story)
    return sceneSignature(story, false)
end

function Story:interact(id)
    if type(id) ~= "string" or self.panel ~= nil or self.phase == "departed" then return nil end
    local neutral = self.neutralUnits and self.neutralUnits[id]
    if neutral and (neutral.dead or neutral.hostile) then return nil end

    if RothenforstInteriors.isInterior(self.area) then
        return RothenforstInteriors.interact(self, id)
    end
    if self.area == "rothenforst" then
        local interior = RothenforstInteriors.areaForBuilding(id)
        if interior then return {type = "enter_interior", area = interior} end
        if id == RothenforstInteriors.marketVendorId then
            return {type = "open_shop", shopId = RothenforstInteriors.marketShopId}
        end
    end

    local handled, command = Timber.interact(self, id)
    if handled then return command end

    if id == "omi" and (self.area == "village" or self.area == "church") then
        if self.area == "village" and self.omiPresent then
            showVillageOmi(self)
        elseif self.area == "church" and self.omiAtChurch then
            showChurchOmi(self)
        end
        return nil
    end

    if id == "smith" and self.area == "village" then
        openSmithDialogue(self)
        return nil
    end

    if id == "well" and self.area == "village" then
        local ready = self.wellLastDrinkMinutes == nil
            or self.timeMinutes - self.wellLastDrinkMinutes >= WELL_COOLDOWN_MINUTES
        if not ready then
            setPanel(self, "inspect", "水井", nil, nil,
                "井绳还搭在辘轳上。你不久前才喝过井水，歇一阵再来吧。",
                {choice("close", "离开")}, nil, "well")
            return nil
        end
        self.wellLastDrinkMinutes = self.timeMinutes
        setPanel(self, "inspect", "水井", nil, nil,
            "你摇起辘轳，掬起一捧清凉的井水喝下。",
            {choice("close", "离开")}, nil, "well")
        return {type = "drink_well", hp = WELL_HP_RESTORE, energy = WELL_ENERGY_RESTORE}
    end

    if id == "fire" and self.area == "village" then
        openFire(self)
        return nil
    end

    if id == "church_portal" and self.area == "village" then
        return {type = "church_portal"}
    end

    if id == "note" and self.area == "village" and self.noteAvailable then
        setPanel(self, "note", "桌上的字条", nil, nil,
            "字迹匆忙：“我先走一步。若想再谈，请到三圣一教堂找我。”",
            {choice("note_read", "读完字条"), choice("close", "稍后再读")},
            nil, "omi_note")
        return nil
    end

    if self.area == "convoy" and (id == "soldier1" or id == "soldier2" or id == "soldier3" or id == "driver") then
        openBody(self, id)
        return nil
    end

    local area = Content.get().areas[self.area]
    local interaction = area and area.interactions and area.interactions[id]
    if interaction then
        if interaction.journal then
            appendJournal(self, interaction.journal.id, interaction.journal.text)
        end
        local choices = {}
        local options = interaction.choices or {{id = "close", label = "离开"}}
        for i, option in ipairs(options) do
            choices[i] = interactionChoice(option)
        end
        setPanel(self, interaction.kind or "inspect", interaction.title or area.name, nil, nil,
            interaction.text, choices, interaction.sourceQuote, interaction.context)
        self.panel.pluginInteraction = true
        return nil
    end

    local handled, command = require("src.story.road_services").interact(self, id)
    if handled then return command end
    return nil
end

function Story:openMap()
    if self.phase == "departed" or RothenforstInteriors.isInterior(self.area) then return nil end
    openMapPanel(self)
end

function Story:openJournal()
    if self.phase == "departed" then return nil end
    openJournalPanel(self)
end

local function finishDeparture(story)
    story.phase = "departed"
    story.invitationStatus = "departed"
    story.omiPresent = false
    story.omiAtChurch = false
    story.panel = {
        kind = "ending",
        title = "同行启程",
        speaker = "奥米乌斯",
        portrait = "omi",
        text = "你与奥米乌斯一同离开索尔比，朝下一个城镇前行。",
        choices = {
            choice("restart", "重新开始"),
            choice("quit", "结束游戏"),
        },
        selected = 1,
        context = "departure_ending",
    }
    appendJournal(story, "omi-departed", "你在期限内答应与奥米乌斯同行，离开索尔比。")
end

function Story:choose(index, ctx)
    local panel = self.panel
    if not panel then return nil end

    local selectedIndex = index
    if type(index) == "string" then
        selectedIndex = nil
        for i, option in ipairs(panel.choices) do
            if option.id == index then selectedIndex = i; break end
        end
    end
    if type(selectedIndex) ~= "number" or selectedIndex < 1 or selectedIndex > #panel.choices then return nil end

    local option = panel.choices[selectedIndex]
    if option.enabled == false then return nil end
    panel.selected = selectedIndex
    local id = option.id

    if panel.pluginInteraction or type(option.onChoose) == "function" then
        if id == "close" then
            closePanel(self)
            return nil
        end
        local onChoose = option.onChoose
        if not onChoose then return nil end
        closePanel(self)
        return onChoose(self, option, ctx)
    end

    if panel.kind == "intro" and id == "continue" then
        showSelection(self)
        return nil
    end

    if panel.kind == "selection" then
        if id == "sword" or id == "guard" then
            self.selectedSurvivor = id
            showSelection(self)
            return nil
        elseif id == "confirm_survivor" and self.selectedSurvivor then
            local survivor = self.selectedSurvivor
            self.survivor = survivor
            self.phase = "camp"
            self.invitationStatus = "offered"
            self.timeMinutes = 0
            self.deadlineMinutes = DEADLINE_MINUTES
            appendJournal(self, "omi-invitation", "奥米乌斯请求你帮助他，并给你三天考虑。准备好后，可在大帐篷找到他。")
            setPanel(self, "dialogue", "三日之约", "奥米乌斯", "omi",
                "我需要你的帮助。你有三天时间考虑；准备好后，到大帐篷来找我。",
                {choice("camp_leave", "先看看村子"), choice("omi_ask", "问问他的伤")},
                nil, "omi_offer")
            return {type = "survivor", id = survivor}
        end
        return nil
    end

    if panel.kind == "map" then
        if panel.context == "travel_confirm" then
            if id == "travel_cancel" then
                self._selectedTravelArea = nil
                self._selectedTravelMinutes = nil
                openMapPanel(self)
            elseif id == "travel_confirm" then
                local destination = self._selectedTravelArea
                local cost = self._selectedTravelMinutes
                if not destination or cost == nil or not destinationKnown(self, destination) then
                    self._selectedTravelArea = nil
                    self._selectedTravelMinutes = nil
                    openMapPanel(self)
                    return nil
                end
                self.pendingTravelCostMinutes = cost
                self.pendingTravelArea = destination
                self.pendingTravelFrom = self.area
                self._selectedTravelArea = nil
                self._selectedTravelMinutes = nil
                closePanel(self)
                return {type = "travel", area = destination}
            end
            return nil
        end
        if option.destination and option.destination ~= self.area and destinationKnown(self, option.destination) then
            openTravelConfirm(self, option.destination)
        end
        return nil
    end

    if panel.kind == "ending" then
        if id == "restart" then return {type = "restart"} end
        if id == "quit" then return {type = "quit"} end
        return nil
    end

    if id == "close" or id == "camp_leave" or id == "rest_cancel" then
        closePanel(self)
        return nil
    end

    if panel.kind == "dialogue" and id == "smith_buy" then
        closePanel(self)
        return {type = "open_shop", shopId = "village_smith"}
    end
    if panel.kind == "dialogue" and id == "smith_forge" then
        openSmithForgeRefusal(self)
        return nil
    end
    if panel.kind == "dialogue" and id == "smith_forge_back" then
        openSmithDialogue(self)
        return nil
    end

    if panel.kind == "dialogue" and panel.context == "omi_offer" and id == "omi_ask" then
        self.omiAsked = true
        setPanel(self, "dialogue", "风暴旧伤", "奥米乌斯", "omi",
            "每逢风暴，我那背上的伤痕就隐隐作痛。除此之外，我也只是个在海难后活下来的人。",
            {choice("camp_leave", "我知道了"), choice("omi_leave", "我准备好了", "确认后便一同启程")},
            "每逢风暴，我那背上的伤痕就隐隐作痛...", "omi_answer")
        return nil
    end

    if panel.kind == "dialogue" and panel.context == "omi_village" and id == "omi_ask" then
        self.omiAsked = true
        setPanel(self, "dialogue", "风暴旧伤", "奥米乌斯", "omi",
            "每逢风暴，我那背上的伤痕就隐隐作痛。我也曾在海难后独自漂泊。",
            {choice("camp_leave", "我知道了"), choice("omi_leave", "我准备好了", "确认后便一同启程")},
            "每逢风暴，我那背上的伤痕就隐隐作痛...", "omi_answer_short")
        return nil
    end

    if panel.kind == "dialogue"
        and (panel.context == "omi_village" or panel.context == "omi_answer"
            or panel.context == "omi_answer_short") and id == "omi_leave" then
        showDepartureConfirm(self)
        return nil
    end
    if panel.kind == "dialogue" and panel.context == "depart_confirm" then
        if id == "depart_cancel" then
            showVillageOmi(self)
            return nil
        elseif id == "depart_confirm" and self.invitationStatus == "offered" and self.omiPresent then
            finishDeparture(self)
            return {type = "depart"}
        end
    end

    if panel.kind == "dialogue" and panel.context == "elder_scripture" and id == "elder_scripture" then
        if not self.elderScriptureTold then
            self.elderScriptureTold = true
            appendJournal(self, "scripture-belief", "村长说，人们睡前诵读圣典抵挡诸神低语；野兽却不会祷告。")
        end
        closePanel(self)
        return nil
    end

    local timberHandled, timberCommand = Timber.choose(self, panel, id)
    if timberHandled then return timberCommand end

    if panel.kind == "note" and panel.context == "omi_note" and id == "note_read" then
        if not self.noteRead then
            self.noteRead = true
            appendJournal(self, "omi-note-read", "读过奥米乌斯留下的字条；可到三圣一教堂找他。")
        end
        closePanel(self)
        return nil
    end

    if panel.kind == "dialogue" and panel.context == "church_omi" and id == "church_meet" then
        if self.invitationStatus ~= "reunited" then
            self.invitationStatus = "reunited"
            appendJournal(self, "omi-reunited", "你在三圣一教堂再次见到奥米乌斯。")
        end
        self.churchReunion = true
        local timber = self.timber
        local response
        if self.building then
            response = "第一间屋的框架立起来了？很好。索尔比的人终于能动手重建。"
        elseif timber.reportType == "timber" then
            response = "你把木料带回去了？木匠总算能开工。索尔比的人可还好？"
        elseif timber.reportType == "news" then
            response = "你把车队的消息带回去了。至少大家不用再空等那批木料。"
        else
            response = "谢谢你来找我。索尔比的火堆还亮着吗？"
        end
        setPanel(self, "dialogue", "教堂重逢", "奥米乌斯", "omi",
            response,
            {choice("close", "告辞")}, nil, "church_met")
        return nil
    end

    if panel.kind == "dialogue" and panel.context == "fire_rest" and id == "rest_confirm" then
        self:advanceTime(REST_MINUTES)
        closePanel(self)
        return nil
    end

    if id == "close" then
        closePanel(self)
        return nil
    end
    return nil
end

function Story:back()
    if not self.panel then return false end
    if self.panel.kind == "map" and self.panel.context == "travel_confirm" then
        self:choose("travel_cancel")
        return true
    end
    if self.panel.kind == "ending" then return false end
    if self.panel.kind == "intro" then return false end
    if self.panel.kind == "selection" then
        self.selectedSurvivor = nil
        showIntroduction(self)
        return true
    end
    if self.panel.context == "smith_forge_refusal" then
        openSmithDialogue(self)
        return true
    end
    closePanel(self)
    return true
end

function Story:advanceTurn()
    if self.phase ~= "camp" or self.panel ~= nil then return false end
    return self:advanceTime(TURN_MINUTES)
end

function Story:advanceTime(minutes)
    if self.phase ~= "camp" or type(minutes) ~= "number" or minutes ~= minutes
        or minutes < 0 or minutes >= math.huge or minutes % 1 ~= 0 then
        return false
    end
    addMinutes(self, minutes)
    return true
end

function Story:discover(area)
    if type(area) ~= "string" or area == "" then return false end
    self.discovered = self.discovered or {}
    local alreadyKnown = self.discovered[area] == true
    self.discovered[area] = true
    return not alreadyKnown
end

local function applyArrivalEffects(story, area, from)
    story.area = area
    if not RothenforstInteriors.isInterior(area) then story:discover(area) end
    Timber.arrive(story, area, from)
    invitationExpired(story)
end

function Story:walkInto(area)
    if OVERWORLD_AREA_INDEX[area] == nil then return false end
    if area == self.area then return false end
    local from = self.area
    applyArrivalEffects(self, area, from)
    return true
end

function Story:arrive(area)
    if type(area) ~= "string" or area == self.area then return false end
    local from = self.area
    local travelMinutes
    if self.pendingTravelArea ~= nil then
        if area ~= self.pendingTravelArea or self.pendingTravelCostMinutes == nil then return false end
        from = self.pendingTravelFrom or self.area
        travelMinutes = self.pendingTravelCostMinutes
        self.pendingTravelCostMinutes = nil
        self.pendingTravelArea = nil
        self.pendingTravelFrom = nil
    elseif RothenforstInteriors.isInterior(area) then
        if RothenforstInteriors.parent(area) ~= from then return false end
        travelMinutes = 0
    elseif RothenforstInteriors.isInterior(from) then
        if area ~= RothenforstInteriors.parent(from) then return false end
        travelMinutes = 0
    elseif (from == "forest" and area == "church")
        or (from == "church" and area == "forest") then
        travelMinutes = 0
    elseif contentAreas[from] ~= nil
        and OVERWORLD_AREA_INDEX[area] ~= nil and area == self.sideReturnArea then
        travelMinutes = 0
    elseif from == "village" and area == "forest" and self.omiAtChurch then
        travelMinutes = 4 * CELL_TRAVEL_MINUTES
    elseif from == "convoy" and area == "forest"
        and self.timber.jobStatus ~= "not_started" and self.timber.jobStatus ~= "requested" then
        travelMinutes = CELL_TRAVEL_MINUTES
    else
        return false
    end

    self.timeMinutes = self.timeMinutes + travelMinutes
    if RothenforstInteriors.isInterior(area) then
        -- Interior visits keep the current overworld return route untouched.
    elseif RothenforstInteriors.isInterior(from) then
        self.sideReturnArea = nil
    elseif area == "church" and from == "forest" then
        self.sideReturnArea = "forest"
    elseif from == "church" and area == "forest" then
        self.sideReturnArea = nil
    elseif contentAreas[area] ~= nil and OVERWORLD_AREA_INDEX[from] ~= nil then
        self.sideReturnArea = from
    elseif OVERWORLD_AREA_INDEX[area] ~= nil and from ~= area then
        self.sideReturnArea = nil
    end
    applyArrivalEffects(self, area, from)
    return true
end

function Story:summary()
    local objectiveParts = {}
    if RothenforstInteriors.isInterior(self.area) then
        objectiveParts[1] = RothenforstInteriors.areas[self.area].objective
            or "看看店里有什么，或从门口离开。"
    elseif self.area == "church" then
        if self.invitationStatus == "reunited" then
            objectiveParts[1] = "“这回不用我喊，你就自己走出来了。”经林间通道返回林地，再在地图上选择索尔比。"
        elseif self.omiAtChurch then
            objectiveParts[1] = "在教堂里找奥米乌斯。谈过之后，可经林间通道回到林地。"
        else
            objectiveParts[1] = "经林间通道返回林地，再在地图上选择索尔比。"
        end
    else
        local area = Content.get().areas[self.area]
        if area and area.objective then
            objectiveParts[#objectiveParts + 1] = area.objective
        else
            local objective = Timber.objective(self)
            if objective then objectiveParts[#objectiveParts + 1] = objective end
        end

        if self.invitationStatus == "offered" then
            objectiveParts[#objectiveParts + 1] = "三日期限内可去大帐篷回应奥米乌斯。"
        elseif self.invitationStatus == "missed" then
            objectiveParts[#objectiveParts + 1] = self.noteRead and "前往三圣一教堂找奥米乌斯。"
                or "去村西的房屋找找奥米乌斯留下的字条。"
        elseif self.invitationStatus == "reunited" then
            objectiveParts[#objectiveParts + 1] = "你已在教堂与奥米乌斯重逢。"
        elseif self.invitationStatus == "departed" then
            objectiveParts[#objectiveParts + 1] = "你已与奥米乌斯一同启程。"
        end
    end

    local objective = #objectiveParts > 0 and table.concat(objectiveParts, " ") or "暂时没有新的目标。"
    local deadline
    if self.invitationStatus == "offered" then
        deadline = "三日期限：还剩" .. formatDuration(math.max(0, self.deadlineMinutes - self.timeMinutes))
    elseif self.invitationStatus == "missed" then
        deadline = "三日期限已过"
    elseif self.invitationStatus == "departed" then
        deadline = "已在期限内答应同行"
    elseif self.invitationStatus == "reunited" then
        deadline = "三日期限已过"
    else
        deadline = "奥米乌斯的期限尚未开始"
    end

    return {
        time = formatTime(self.timeMinutes),
        deadline = deadline,
        objective = objective,
        location = areaName(self.area),
    }
end

return Story