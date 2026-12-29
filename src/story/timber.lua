-- The delayed shipment and Solby rebuilding quest.
local Timber = {}
local StoryCommon = require("src.story.common")
local choice = StoryCommon.choice
local setPanel = StoryCommon.setPanel
local appendJournal = StoryCommon.appendJournal
local upsertJournal = StoryCommon.upsertJournal

local SOURCE_QUOTES = {
    carpenter_open = "Those cattles! I was the only carpenter alive, the timber from Erlenbach was supposed to arrived 3 days ago.",
    carpenter_attack = "But we are under attack today, delivers should have been escorted by soldiers, but I suspect they were killed too.",
    carpenter_map = "I know their route, could you please... check out what happened, and bring the timber if possible... Hand me your map please. ",
    carpenter_timber_thanks = "Truely, you have my thanks, and I will tell ereryone your efforts",
    carpenter_empty_handed = "Oh-, back empty-handed, what do you encounter?",
}

local SCENE_FIELDS = {
    "timberStatus", "jobStatus", "shipmentFound", "hasTimber",
    "timberTaken", "timberHandedIn", "convoyReported",
}

function Timber.create()
    return {
        jobStatus = "not_started",
        timberStatus = "unknown",
        shipmentFound = false,
        hasTimber = false,
        timberTaken = false,
        timberHandedIn = false,
        convoyReported = false,
        reportType = nil,
        returnsSinceReport = 0,
        returnsUntilBuild = nil,
        axeReferral = false,
        inspectedBodies = {},
    }
end

function Timber.sceneSignature(story)
    local parts = {}
    for _, field in ipairs(SCENE_FIELDS) do
        parts[#parts + 1] = field .. "=" .. tostring(story.timber[field])
    end
    return table.concat(parts, "|")
end

local function request(story)
    local timber = story.timber
    if timber.jobStatus ~= "not_started" then return false end
    timber.jobStatus = "requested"
    appendJournal(story, "timber-request", "村里急需那批迟到的木料；村长或木匠请你查明去向。")
    return true
end

local function markRoute(story)
    local timber = story.timber
    if timber.jobStatus == "not_started" then request(story) end
    if timber.jobStatus ~= "requested" then return false end
    timber.jobStatus = "marked"
    story:discover("convoy")
    appendJournal(story, "timber-route", "木匠在地图上标出索尔比外三格、通往红林前哨的旧路。")
    return true
end

local function openCarpenter(story)
    local timber = story.timber
    if story.building then
        local text
        if timber.reportType == "timber" then
            text = "你带回的这批木料只够搭屋架。村里还得多些斧头；去问问铁匠吧。"
        else
            text = "框架已经立起来了，可索尔比仍缺木料。去问问铁匠能不能打几把斧子，让大家继续伐木。"
        end
        setPanel(story, "dialogue", "木屋工地", "木匠", "carpenter", text,
            {choice("axe_referral", "我去问铁匠"), choice("close", "告辞")},
            nil, "carpenter_building")
        return
    end

    if timber.jobStatus == "reported_timber" or timber.jobStatus == "reported_news" then
        local text
        if timber.reportType == "timber" then
            text = "你带回的这批木料只够搭屋架。村里还得多些斧头；去问问铁匠吧。"
        else
            text = "这消息总算让大家不用空等。索尔比还缺木料；去问问铁匠能不能打几把斧子。"
        end
        setPanel(story, "dialogue", "木匠的请求", "木匠", "carpenter", text,
            {choice("axe_referral", "我去问铁匠"), choice("close", "告辞")},
            nil, "carpenter_reported")
        return
    end

    if timber.hasTimber and not timber.timberHandedIn then
        setPanel(story, "dialogue", "木匠的请求", "木匠", "carpenter",
            "太好了，木头回来了！交给我吧；我会把你的努力告诉大家。",
            {choice("report_done", "把木料交给他"), choice("close", "稍后再交")},
            SOURCE_QUOTES.carpenter_timber_thanks, "carpenter_timber_offer")
        return
    end

    if timber.timberStatus == "found" or timber.timberStatus == "left" then
        local choiceLabel = story.wolfTrailKnown and "告诉他现场所见" or "报告车队遭遇"
        setPanel(story, "dialogue", "木匠的请求", "木匠", "carpenter",
            "路上怎么样？护送的人和车夫呢？你看见什么了？",
            {choice("report_scene", choiceLabel), choice("close", "稍后再说")},
            SOURCE_QUOTES.carpenter_empty_handed, "carpenter_news_offer")
        return
    end

    local text = "埃尔伦巴赫那批木料迟了三天。全村会使刨子的，就剩我一个了。村子遭了袭击，护送士兵恐怕也遇难了。我知道路线——帮我去旧路查查，能带回木料最好。把地图给我。"
    local mapChoiceLabel = "把路线标上地图"
    if timber.jobStatus == "marked" or timber.jobStatus == "at_site" then
        text = "旧路已经标在地图上，离索尔比三格。若车队还有活口，先查清他们的遭遇；木料能带回就最好。"
        mapChoiceLabel = "再看地图"
    elseif timber.jobStatus == "requested" then
        text = "埃尔伦巴赫那批木料迟了三天。全村会使刨子的，就剩我一个了。村子遭了袭击，护送士兵恐怕也遇难了。我知道路线——帮我去旧路查查，能带回木料最好。把地图给我。"
    end
    setPanel(story, "dialogue", "木料车的下落", "木匠", "carpenter", text,
        {choice("carpenter_map", mapChoiceLabel, "旧路距索尔比三格"),
            choice("close", "稍后再说")},
        SOURCE_QUOTES.carpenter_open .. "\n" .. SOURCE_QUOTES.carpenter_attack .. "\n"
            .. SOURCE_QUOTES.carpenter_map,
        "carpenter_request")
end

local function openCart(story)
    local timber = story.timber
    if timber.reportType ~= nil then
        setPanel(story, "inspect", "翻倒的木料车", nil, nil,
            "车祸现场仍在旧路上；这趟木料的去向已由你和木匠交代清楚。",
            {choice("close", "离开")}, nil, "cart_resolved")
    elseif timber.timberStatus == "taken" then
        setPanel(story, "inspect", "翻倒的木料车", nil, nil,
            "车厢里的木料已被你带走。翻倒的车和遗体仍留在旧路旁。",
            {choice("timber_return", "把木料放回车旁", "放回后仍可重新决定"),
                choice("close", "离开")}, nil, "cart_carried")
    elseif timber.timberStatus == "found" or timber.timberStatus == "left" then
        setPanel(story, "inspect", "翻倒的木料车", nil, nil,
            "车厢已翻，木料散落在血迹旁。现场的尸体和货物都还留在原处。",
            {choice("timber_take", "带走木料", "装车后回村交给木匠"),
                choice("timber_leave", "暂留原地", "之后仍可再作决定")}, nil, "cart_load")
    else
        setPanel(story, "inspect", "翻倒的木料车", nil, nil,
            "一辆运木车侧翻在路边，车轮断裂；你还看不清这批货物的遭遇。",
            {choice("cart_inspect", "查看车厢", "查明木料车发生了什么"),
                choice("close", "离开")}, nil, "cart_offer")
    end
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

function Timber.interact(story, id)
    local timber = story.timber
    if story.area == "village" and id == "elder" then
        if timber.jobStatus == "not_started" then
            setPanel(story, "dialogue", "村长的请求", "村长", "elder",
                "木料车早该到了，村里没法一直等。去找火堆旁的木匠吧，他知道那支车队走哪条路。",
                {choice("elder_wood", "接下木料差事"), choice("close", "稍后再说")},
                nil, "elder_request")
        else
            local response
            if story.building then
                response = "第一间屋的框架已经立起来了。看见它，我才敢想村子还能重新站起来。"
            elseif timber.jobStatus == "reported_timber" then
                response = "第一批木料回来了，木匠已经告诉大家。村里人总算能动手重建。"
            elseif timber.jobStatus == "reported_news" then
                response = "木匠说，你把车队的消息带回来了。至少村里不用再空等。"
            elseif timber.jobStatus == "requested" then
                response = "火堆旁的木匠熟悉那支车队。去问他路线，让他在地图上标出来。"
            elseif timber.jobStatus == "marked" or timber.jobStatus == "at_site" then
                response = "木匠已经在地图上标出旧路。村里正等你的消息。"
            else
                response = "村里人还在等木匠的安排。"
            end
            local choices, context = {choice("close", "告辞")}, "elder_followup"
            if story.wolfTrailKnown and not story.elderScriptureTold then
                response = response .. " 人们睡前诵读圣典，盼着抵挡诸神低语；可野兽不会祷告。"
                choices = {choice("elder_scripture", "记下这句话"), choice("close", "告辞")}
                context = "elder_scripture"
            end
            setPanel(story, "dialogue", "村长", "村长", "elder", response, choices, nil, context)
        end
        return true
    end
    if story.area == "village" and id == "carpenter" then
        if timber.jobStatus == "not_started" then request(story) end
        openCarpenter(story)
        return true
    end
    if story.area == "convoy" and id == "cart" then
        openCart(story)
        return true
    end
    if story.area == "convoy"
        and (id == "soldier1" or id == "soldier2" or id == "soldier3" or id == "driver") then
        openBody(story, id)
        return true
    end
    return false
end

function Timber.choose(story, panel, id)
    local timber = story.timber
    if panel.kind == "dialogue" and panel.context == "elder_scripture" and id == "elder_scripture" then
        if not story.elderScriptureTold then
            story.elderScriptureTold = true
            appendJournal(story, "scripture-belief", "村长说，人们睡前诵读圣典抵挡诸神低语；野兽却不会祷告。")
        end
        story.panel = nil
        return true
    end
    if panel.kind == "dialogue" and panel.context == "elder_request" and id == "elder_wood" then
        request(story)
        story.panel = nil
        return true
    end
    if panel.kind == "dialogue" and panel.context == "carpenter_request" and id == "carpenter_map" then
        markRoute(story)
        story:openMap()
        return true
    end
    if panel.kind == "inspect" and panel.context == "cart_offer" and id == "cart_inspect" then
        timber.shipmentFound = true
        timber.timberStatus = "found"
        timber.jobStatus = "at_site"
        appendJournal(story, "convoy-found", "翻倒的木料车和散落的货物已找到；三名士兵与车夫都已遇难。")
        setPanel(story, "inspect", "木料车的遭遇", nil, nil,
            "车厢破裂，木料散落在血迹旁；三名士兵和车夫都已遇难。木料仍可带回村里。",
            {choice("timber_take", "带走木料", "带回村交给木匠"),
                choice("timber_leave", "留在原地", "之后仍可再作决定")}, nil, "cart_load")
        return true
    end
    if panel.kind == "inspect" and panel.context == "cart_load" then
        if id == "timber_take" and (timber.timberStatus == "found" or timber.timberStatus == "left") then
            timber.timberStatus = "taken"
            timber.hasTimber = true
            timber.timberTaken = true
            upsertJournal(story, "timber-load", "你从翻倒的车旁收拢可用木料，准备带回索尔比。")
            setPanel(story, "inspect", "带上木料", nil, nil,
                "可用木料已捆好，由你带走；尸体与翻倒的车仍留在旧路上。",
                {choice("close", "离开")}, nil, "cart_taken")
            return true
        elseif id == "timber_leave" and (timber.timberStatus == "found" or timber.timberStatus == "left") then
            timber.timberStatus = "left"
            timber.hasTimber = false
            timber.timberTaken = false
            upsertJournal(story, "timber-load", "木料仍留在翻倒的车旁；你可以再回来取。")
            setPanel(story, "inspect", "留下木料", nil, nil,
                "你没有搬动货物。它仍留在翻倒的车旁，之后还可以回来取。",
                {choice("close", "离开")}, nil, "cart_left")
            return true
        end
    end
    if panel.kind == "inspect" and panel.context == "cart_carried"
        and id == "timber_return" and timber.hasTimber and timber.reportType == nil then
        timber.hasTimber = false
        timber.timberTaken = false
        timber.timberStatus = "found"
        upsertJournal(story, "timber-load", "你把带走的木料放回车旁；仍可带回村，或向木匠报告所见。")
        setPanel(story, "inspect", "放回木料", nil, nil,
            "木料回到翻倒的车旁；现场仍留着三名士兵和车夫的遗体。",
            {choice("timber_take", "重新带走木料", "带回村交给木匠"),
                choice("timber_leave", "仍留在原地"), choice("close", "离开")},
            nil, "cart_load")
        return true
    end
    if panel.kind == "dialogue" and panel.context == "carpenter_timber_offer" and id == "report_done" then
        if timber.hasTimber and timber.reportType == nil then
            timber.hasTimber = false
            timber.timberHandedIn = true
            timber.timberStatus = "handed_in"
            timber.reportType = "timber"
            timber.jobStatus = "reported_timber"
            story.gold = story.gold + 200
            story.reputation = story.reputation + 150
            timber.returnsSinceReport = 0
            timber.returnsUntilBuild = 1
            timber.axeReferral = true
            upsertJournal(story, "timber-load", "木匠已经收下你带回的木料。")
            appendJournal(story, "timber-handed-in", "木匠收下木料：获得200金币与150索尔比声望；木屋将在你离村再返后开工。")
            appendJournal(story, "axe-referral", "木匠说一车木料远远不够，并让你去找铁匠商量斧子。")
            setPanel(story, "dialogue", "木料交接", "木匠", "carpenter",
                "谢了，朋友。我会把你的努力告诉大家。可一车木料不够用太久；去问铁匠能不能打几把斧子。",
                {choice("axe_referral", "我去问铁匠"), choice("close", "告辞")},
                SOURCE_QUOTES.carpenter_timber_thanks, "carpenter_paid")
            story.panel.reward = {gold = 200, reputation = 150}
        end
        return true
    end
    if panel.kind == "dialogue" and panel.context == "carpenter_news_offer" and id == "report_scene" then
        timber.reportMode = "news"
        local reportText
        if story.wolfTrailKnown then
            reportText = "车翻了，护送的人和车夫都遇难了；士兵身上还有爪痕。"
        else
            reportText = "车翻了，护送的人和车夫都遇难了。我没能带回木料。"
        end
        local survivorName = story.survivor == "guard" and "守卫幸存者" or "大剑幸存者"
        setPanel(story, "dialogue", "旧路见闻", survivorName, story.survivor, reportText,
            {choice("report_done", "把消息告诉木匠", "告诉他你看见的经过"),
                choice("close", "暂且不说")}, nil, "carpenter_news_confirm")
        return true
    end
    if panel.kind == "dialogue" and panel.context == "carpenter_news_confirm" and id == "report_done" then
        if timber.reportMode == "news" and timber.reportType == nil then
            timber.reportType = "news"
            timber.convoyReported = true
            timber.timberStatus = "reported"
            timber.jobStatus = "reported_news"
            story.gold = story.gold + 50
            story.reputation = story.reputation + 50
            timber.returnsSinceReport = 0
            timber.returnsUntilBuild = 2
            timber.axeReferral = true
            appendJournal(story, "convoy-reported", "你向木匠报告车队遭遇：获得50金币与50索尔比声望；木屋将在两次返村后开工。")
            appendJournal(story, "axe-referral", "木匠说一车木料远远不够，并让你去找铁匠商量斧子。")
            setPanel(story, "dialogue", "旧路见闻", "木匠", "carpenter",
                "唉……那车木料等不到了。至少我们知道护送的人没能回来。谢谢你把消息带来；村里还得有斧子，去问问铁匠。",
                {choice("axe_referral", "我去问铁匠"), choice("close", "告辞")},
                SOURCE_QUOTES.carpenter_empty_handed, "carpenter_news_paid")
            story.panel.reward = {gold = 50, reputation = 50}
        end
        return true
    end
    if panel.kind == "dialogue"
        and (panel.context == "carpenter_building" or panel.context == "carpenter_reported"
            or panel.context == "carpenter_paid" or panel.context == "carpenter_news_paid")
        and id == "axe_referral" then
        if not timber.axeReferral then
            timber.axeReferral = true
            appendJournal(story, "axe-referral", "木匠说一车木料远远不够，并让你去找铁匠商量打造斧子。")
        end
        setPanel(story, "dialogue", "木匠的嘱托", "木匠", "carpenter",
            "麻烦你替我问问铁匠。村里还得有斧子，才能继续找木料。",
            {choice("close", "我去问问")}, nil, "axe_referred")
        return true
    end
    return false
end

function Timber.arrive(story, area, from)
    local timber = story.timber
    if area == "convoy" and (timber.jobStatus == "marked" or timber.jobStatus == "at_site") then
        timber.jobStatus = "at_site"
    end
    if area ~= "village" or from == "village" or not timber.returnsUntilBuild
        or timber.returnsUntilBuild <= 0 then
        return
    end
    timber.returnsSinceReport = timber.returnsSinceReport + 1
    timber.returnsUntilBuild = math.max(0, timber.returnsUntilBuild - 1)
    if timber.returnsUntilBuild == 0 and not story.building then
        story.building = true
        timber.jobStatus = "building"
        appendJournal(story, "house-frame", "木匠从火堆旁搬到工地，一座木屋的框架在废墟上立起。")
    end
end

function Timber.jobSummary(story)
    local timber = story.timber
    if story.area == "church" then
        if timber.jobStatus == "not_started" then
            return "回到索尔比后，可向村长或木匠打听木料。"
        elseif timber.jobStatus == "requested" then
            return "回到索尔比找木匠，让他在地图上标出旧路。"
        elseif timber.timberStatus == "taken" then
            return "把带走的木料带回索尔比交给木匠。"
        elseif timber.timberStatus == "found" or timber.timberStatus == "left" then
            return "回索尔比向木匠报告，或返回旧路处理木料。"
        elseif timber.jobStatus == "reported_timber" or timber.jobStatus == "reported_news" then
            return "回到索尔比后，留意木屋重建并找木匠问斧子。"
        elseif story.building then
            return "回到索尔比的工地找木匠，再去问铁匠斧子的事。"
        elseif timber.jobStatus == "marked" or timber.jobStatus == "at_site" then
            return "回索尔比外三格的旧路查明木料车下落。"
        end
    end
    if timber.jobStatus == "not_started" then
        return "可向村长或木匠打听那批迟到的木料。"
    elseif timber.jobStatus == "requested" then
        return "村长已说明木料的重要；去找木匠，让他在地图上标出旧路。"
    elseif timber.timberStatus == "taken" then
        return "木料已装上车，回村交给木匠。"
    elseif timber.timberStatus == "found" or timber.timberStatus == "left" then
        return "木料车已找到；你仍可带回木料，或向木匠报告所见。"
    elseif timber.jobStatus == "reported_timber" or timber.jobStatus == "reported_news" then
        return "木匠已听到你的消息；离村再返，看看重建的进展。"
    elseif story.building then
        return "木屋已开始重建；木匠还需要更多木料与斧子。"
    elseif timber.jobStatus == "marked" or timber.jobStatus == "at_site" then
        return "木料车的下落尚未查明；旧路在索尔比外三格。"
    end
    return "木匠的请求已有着落。"
end

function Timber.objective(story)
    local timber = story.timber
    if timber.jobStatus == "not_started" then
        return "向村长或木匠打听迟到的木料。"
    elseif timber.jobStatus == "requested" then
        return "去找木匠，让他在地图上标出旧路。"
    elseif timber.timberStatus == "taken" then
        return "把木料带回村交给木匠。"
    elseif timber.timberStatus == "found" or timber.timberStatus == "left" then
        return "决定是否带回木料，并向木匠报告。"
    elseif timber.jobStatus == "reported_timber" or timber.jobStatus == "reported_news" then
        return "离村再返，看看木屋重建的进展。"
    elseif story.building then
        return "木屋正在重建；可去找铁匠谈谈斧子。"
    elseif timber.jobStatus == "marked" or timber.jobStatus == "at_site" then
        return "查明木料车的下落。"
    elseif timber.axeReferral then
        return "木匠请你去找铁匠问问斧子。"
    end
end

return Timber
