local Story = {}
local Content = require("src.core.content")
local RothenforstInteriors = require("src.story.rothenforst_interiors")
local Timber = require("src.story.timber")
local StoryCommon = require("src.story.common")
local Invitation = require("src.story.prologue_invitation")
local Village = require("src.story.prologue_village")
local Travel = require("src.story.prologue_travel")

local catalog = Content.get()
local navigation = Travel.create(catalog)
local contentAreas = navigation.contentAreas

local SOURCE_QUOTES = {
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

local function openPluginInteraction(story, id)
    local area = contentAreas[story.area]
    local interaction = area and area.interactions and area.interactions[id]
    if not interaction then return false end

    if interaction.journal then
        appendJournal(story, interaction.journal.id, interaction.journal.text)
    end
    local choices = {}
    local options = interaction.choices or {{id = "close", label = "离开"}}
    for i, option in ipairs(options) do
        choices[i] = interactionChoice(option)
    end
    setPanel(story, interaction.kind or "inspect", interaction.title or area.name, nil, nil,
        interaction.text, choices, interaction.sourceQuote, interaction.context)
    story.panel.pluginInteraction = true
    story.panel.inspectArt = interaction.inspectArt
    return true
end

local function closePanel(story)
    story.panel = nil
end

local function openAmandaDialogue(story)
    if story.oakDoorOpened then
        setPanel(story, "dialogue", "阿曼达", "阿曼达", nil,
            "石门已经打开了？那股沉重的封印气息消散了。地宫深处的神造物，恐怕不会轻易放你离开。",
            {choice("close", "告辞")}, nil, "amanda_oak_done")
    else
        local text = story.oakDoorDiscovered
            and "你找到了那道被封印的石门？寻常刀剑只能一点点凿开它。把这张卷轴带去，站在石门前展开，封印便会碎裂。"
            or "橡木洞地宫深处若有被封印的石门，寻常办法打不开。把这张破坏封印的卷轴带去，发现石门后站在门前展开，封印便会碎裂。"
        local accept = choice("amanda_scroll", "收下卷轴")
        accept.onChoose = function() return {type = "oak_scroll_grant"} end
        setPanel(story, "dialogue", "破坏封印的卷轴", "阿曼达", nil, text,
            {accept, choice("close", "告辞")},
            nil, "amanda_oak_scroll")
    end
    if story.panel then
        story.panel.inspectArt = {image = "church/amanda", scale = 5}
    end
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
        deadlineMinutes = Invitation.deadlineMinutes,
        omiAsked = false,
        timber = Timber.create(),
        wellLastDrinkMinutes = nil,
        elderScriptureTold = false,
        wolfTrailKnown = false,
        wolfDefeated = false,
        oakDoorDiscovered = false,
        oakDoorHits = 0,
        oakDoorOpened = false,
        oakScrollGranted = false,
        oakScrollUsed = false,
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
    Invitation.showIntroduction(story)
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
    if openPluginInteraction(self, id) then return nil end

    local neutral = self.neutralUnits and self.neutralUnits[id]
    if neutral and (neutral.dead or neutral.hostile) then return nil end

    if id == "amanda" and self.area == "church" then
        openAmandaDialogue(self)
        return nil
    end
    if id == "oak_entrance" and self.area == "oak_hollow" then
        return {type = "exit_oak_hollow"}
    end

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

    handled, command = Invitation.interact(self, id)
    if handled then return command end
    handled, command = Village.interact(self, id)
    if handled then return command end

    handled, command = require("src.story.road_services").interact(self, id)
    if handled then return command end
    return nil
end

function Story:openMap()
    if self.phase == "departed" or RothenforstInteriors.isInterior(self.area) then return nil end
    navigation.openMapPanel(self)
end

function Story:openJournal()
    if self.phase == "departed" then return nil end
    local lines = {
        "时间：" .. Invitation.formatTime(self.timeMinutes),
        Invitation.currentDeadlineText(self),
        "木料：" .. Timber.jobSummary(self),
        "记录：",
    }
    if #self.journalEntries == 0 then
        lines[#lines + 1] = "暂时没有新的记录。"
    else
        for _, entry in ipairs(self.journalEntries) do
            lines[#lines + 1] = "· " .. entry.text
        end
    end
    setPanel(self, "journal", "旅途札记", nil, nil, table.concat(lines, "\n"),
        {choice("close", "合上札记")}, nil, "journal")
    self.panel.time = Invitation.formatTime(self.timeMinutes)
    self.panel.invitation = Invitation.currentDeadlineText(self)
    self.panel.job = Timber.jobSummary(self)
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
            return Invitation.offer(self, self.selectedSurvivor)
        end
        return nil
    end

    if panel.kind == "map" then
        local _, command = navigation.choose(self, panel, option)
        return command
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

    local handled, command = Invitation.choose(self, panel, id)
    if handled then return command end

    handled, command = Timber.choose(self, panel, id)
    if handled then return command end
    handled, command = Village.choose(self, panel, id)
    if handled then return command end
    return nil
end

function Story:back()
    if not self.panel then return false end
    if self.panel.kind == "map" and self.panel.context == "travel_confirm" then
        self:choose("travel_cancel")
        return true
    end
    if self.panel.kind == "ending" or self.panel.kind == "intro" then return false end
    if self.panel.kind == "selection" then
        self.selectedSurvivor = nil
        Invitation.showIntroduction(self)
        return true
    end
    if Village.back(self) then return true end
    closePanel(self)
    return true
end

function Story:advanceTurn()
    return Invitation.advanceTurn(self)
end

function Story:advanceTime(minutes)
    return Invitation.advanceTime(self, minutes)
end

function Story:discover(area)
    if type(area) ~= "string" or area == "" then return false end
    self.discovered = self.discovered or {}
    local alreadyKnown = self.discovered[area] == true
    self.discovered[area] = true
    return not alreadyKnown
end

function Story:walkInto(area)
    return navigation.walkInto(self, area)
end

function Story:arrive(area)
    return navigation.arrive(self, area)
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
        local area = contentAreas[self.area]
        if self.area == "oak_hollow" and self.oakDoorOpened then
            objectiveParts[#objectiveParts + 1] = "石门后的石室中盘踞着神造物。"
        elseif self.area == "oak_hollow" and self.oakDoorDiscovered then
            objectiveParts[#objectiveParts + 1] =
                "点击攻击石门将其凿开，或去三圣一教堂找阿曼达要破坏封印的卷轴。"
        elseif area and area.objective then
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
    return {
        time = Invitation.formatTime(self.timeMinutes),
        deadline = Invitation.summaryDeadline(self),
        objective = objective,
        location = navigation.areaName(self.area),
    }
end

return Story