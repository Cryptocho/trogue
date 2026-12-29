-- Omi's invitation, its deadline, and the conversations that advance that arc.
local Invitation = {}
local StoryCommon = require("src.story.common")

local DEADLINE_MINUTES = 72 * 60
local TURN_MINUTES = 3
local choice = StoryCommon.choice
local setPanel = StoryCommon.setPanel
local appendJournal = StoryCommon.appendJournal

local SOURCE_QUOTES = {
    omi_call = "Come out, anyboby alive?",
}

function Invitation.formatDuration(minutes)
    if minutes <= 0 then return "0分钟" end
    local hours = math.floor(minutes / 60)
    local remainder = minutes % 60
    if hours == 0 then return string.format("%d分钟", remainder) end
    if remainder == 0 then return string.format("%d小时", hours) end
    return string.format("%d小时%d分钟", hours, remainder)
end

function Invitation.formatTime(minutes)
    local day = math.floor(minutes / 1440) + 1
    local withinDay = minutes % 1440
    local hour = math.floor(withinDay / 60)
    local minute = withinDay % 60
    return string.format("第%d日 %02d:%02d", day, hour, minute)
end

function Invitation.invitationExpired(story)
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

function Invitation.addMinutes(story, minutes)
    story.timeMinutes = story.timeMinutes + minutes
    Invitation.invitationExpired(story)
end

function Invitation.currentDeadlineText(story)
    if story.invitationStatus == "departed" then return "已与奥米乌斯一同启程。" end
    if story.invitationStatus == "missed" then
        if story.area == "church" then return "三日期限已过。" end
        if story.noteRead then return "字条指向三圣一教堂。" end
        return "奥米乌斯已离开；去村西的房屋找找他留下的消息。"
    end
    if story.invitationStatus == "reunited" then return "三日期限已过。" end
    if story.invitationStatus == "offered" then
        local remaining = math.max(0, story.deadlineMinutes - story.timeMinutes)
        return "奥米乌斯的期限：还剩" .. Invitation.formatDuration(remaining) .. "。"
    end
    return "尚未开始计时。"
end

function Invitation.summaryDeadline(story)
    if story.invitationStatus == "offered" then
        return "三日期限：还剩"
            .. Invitation.formatDuration(math.max(0, story.deadlineMinutes - story.timeMinutes))
    elseif story.invitationStatus == "missed" then
        return "三日期限已过"
    elseif story.invitationStatus == "departed" then
        return "已在期限内答应同行"
    elseif story.invitationStatus == "reunited" then
        return "三日期限已过"
    end
    return "奥米乌斯的期限尚未开始"
end

function Invitation.offer(story, survivor)
    story.survivor = survivor
    story.phase = "camp"
    story.invitationStatus = "offered"
    story.timeMinutes = 0
    story.deadlineMinutes = DEADLINE_MINUTES
    appendJournal(story, "omi-invitation", "奥米乌斯请求你帮助他，并给你三天考虑。准备好后，可在大帐篷找到他。")
    setPanel(story, "dialogue", "三日之约", "奥米乌斯", "omi",
        "我需要你的帮助。你有三天时间考虑；准备好后，到大帐篷来找我。",
        {choice("camp_leave", "先看看村子"), choice("omi_ask", "问问他的伤")},
        nil, "omi_offer")
    return {type = "survivor", id = survivor}
end

function Invitation.showIntroduction(story)
    setPanel(story, "intro", "废墟中的呼唤", "奥米乌斯", "omi",
        "有人还活着吗？出来吧！",
        {choice("continue", "回应他")}, SOURCE_QUOTES.omi_call, "intro_call")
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

function Invitation.interact(story, id)
    if id == "omi" then
        if story.area == "village" and story.omiPresent then
            showVillageOmi(story)
            return true
        elseif story.area == "church" and story.omiAtChurch then
            showChurchOmi(story)
            return true
        end
    end
    return false
end

function Invitation.choose(story, panel, id)
    if panel.kind == "dialogue" and panel.context == "omi_offer" and id == "omi_ask" then
        story.omiAsked = true
        setPanel(story, "dialogue", "风暴旧伤", "奥米乌斯", "omi",
            "每逢风暴，我那背上的伤痕就隐隐作痛。除此之外，我也只是个在海难后活下来的人。",
            {choice("camp_leave", "我知道了"), choice("omi_leave", "我准备好了", "确认后便一同启程")},
            "每逢风暴，我那背上的伤痕就隐隐作痛...", "omi_answer")
        return true
    end
    if panel.kind == "dialogue" and panel.context == "omi_village" and id == "omi_ask" then
        story.omiAsked = true
        setPanel(story, "dialogue", "风暴旧伤", "奥米乌斯", "omi",
            "每逢风暴，我那背上的伤痕就隐隐作痛。我也曾在海难后独自漂泊。",
            {choice("camp_leave", "我知道了"), choice("omi_leave", "我准备好了", "确认后便一同启程")},
            "每逢风暴，我那背上的伤痕就隐隐作痛...", "omi_answer_short")
        return true
    end

    if panel.kind == "dialogue"
        and (panel.context == "omi_village" or panel.context == "omi_answer"
            or panel.context == "omi_answer_short") and id == "omi_leave" then
        showDepartureConfirm(story)
        return true
    end
    if panel.kind == "dialogue" and panel.context == "depart_confirm" then
        if id == "depart_cancel" then
            showVillageOmi(story)
            return true
        elseif id == "depart_confirm" and story.invitationStatus == "offered" and story.omiPresent then
            finishDeparture(story)
            return true, {type = "depart"}
        end
        return id == "depart_confirm"
    end

    if panel.kind == "dialogue" and panel.context == "church_omi" and id == "church_meet" then
        if story.invitationStatus ~= "reunited" then
            story.invitationStatus = "reunited"
            appendJournal(story, "omi-reunited", "你在三圣一教堂再次见到奥米乌斯。")
        end
        story.churchReunion = true
        local timber = story.timber
        local response
        if story.building then
            response = "第一间屋的框架立起来了？很好。索尔比的人终于能动手重建。"
        elseif timber.reportType == "timber" then
            response = "你把木料带回去了？木匠总算能开工。索尔比的人可还好？"
        elseif timber.reportType == "news" then
            response = "你把车队的消息带回去了。至少大家不用再空等那批木料。"
        else
            response = "谢谢你来找我。索尔比的火堆还亮着吗？"
        end
        setPanel(story, "dialogue", "教堂重逢", "奥米乌斯", "omi",
            response, {choice("close", "告辞")}, nil, "church_met")
        return true
    end

    return false
end

function Invitation.advanceTurn(story)
    if story.phase ~= "camp" or story.panel ~= nil then return false end
    return Invitation.advanceTime(story, TURN_MINUTES)
end

function Invitation.advanceTime(story, minutes)
    if story.phase ~= "camp" or type(minutes) ~= "number" or minutes ~= minutes
        or minutes < 0 or minutes >= math.huge or minutes % 1 ~= 0 then
        return false
    end
    Invitation.addMinutes(story, minutes)
    return true
end

Invitation.deadlineMinutes = DEADLINE_MINUTES
return Invitation
