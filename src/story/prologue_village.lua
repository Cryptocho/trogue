-- Solby's local services and their panel transitions.
local Village = {}
local StoryCommon = require("src.story.common")
local Invitation = require("src.story.prologue_invitation")

local WELL_COOLDOWN_MINUTES = 4 * 60
local WELL_HP_RESTORE = 4
local WELL_ENERGY_RESTORE = 8
local REST_MINUTES = 8 * 60
local choice = StoryCommon.choice
local setPanel = StoryCommon.setPanel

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

function Village.interact(story, id)
    if id == "smith" and story.area == "village" then
        openSmithDialogue(story)
        return true
    end
    if id == "well" and story.area == "village" then
        local ready = story.wellLastDrinkMinutes == nil
            or story.timeMinutes - story.wellLastDrinkMinutes >= WELL_COOLDOWN_MINUTES
        if not ready then
            setPanel(story, "inspect", "水井", nil, nil,
                "井绳还搭在辘轳上。你不久前才喝过井水，歇一阵再来吧。",
                {choice("close", "离开")}, nil, "well")
            return true
        end
        story.wellLastDrinkMinutes = story.timeMinutes
        setPanel(story, "inspect", "水井", nil, nil,
            "你摇起辘轳，掬起一捧清凉的井水喝下。",
            {choice("close", "离开")}, nil, "well")
        return true, {type = "drink_well", hp = WELL_HP_RESTORE, energy = WELL_ENERGY_RESTORE}
    end
    if id == "fire" and story.area == "village" then
        local crossesDeadline = story.invitationStatus == "offered"
            and story.timeMinutes < story.deadlineMinutes
            and story.timeMinutes + REST_MINUTES >= story.deadlineMinutes
        local text
        if crossesDeadline then
            text = "休息八小时会越过奥米乌斯的三日期限；他可能独自离开。仍要休息吗？"
        elseif story.invitationStatus == "offered" then
            local remaining = story.deadlineMinutes - story.timeMinutes
            text = "火边可以安睡八小时；奥米乌斯的期限还剩"
                .. Invitation.formatDuration(remaining) .. "。要休息吗？"
        else
            text = "火堆旁暂时安稳。休息八小时。"
        end
        setPanel(story, "dialogue", "营火", nil, nil, text,
            {choice("rest_confirm", "休息八小时", crossesDeadline and "将错过三日期限" or nil),
                choice("rest_cancel", "现在不睡")},
            nil, "fire_rest")
        return true
    end
    if id == "church_portal" and story.area == "village" then
        return true, {type = "church_portal"}
    end
    if id == "note" and story.area == "village" and story.noteAvailable then
        setPanel(story, "note", "桌上的字条", nil, nil,
            "字迹匆忙：“我先走一步。若想再谈，请到三圣一教堂找我。”",
            {choice("note_read", "读完字条"), choice("close", "稍后再读")},
            nil, "omi_note")
        return true
    end
    return false
end

function Village.choose(story, panel, id)
    if panel.kind == "dialogue" and id == "smith_buy" then
        story.panel = nil
        return true, {type = "open_shop", shopId = "village_smith"}
    end
    if panel.kind == "dialogue" and id == "smith_forge" then
        openSmithForgeRefusal(story)
        return true
    end
    if panel.kind == "dialogue" and id == "smith_forge_back" then
        openSmithDialogue(story)
        return true
    end
    if panel.kind == "dialogue" and panel.context == "fire_rest" and id == "rest_confirm" then
        story:advanceTime(REST_MINUTES)
        story.panel = nil
        return true
    end
    if panel.kind == "note" and panel.context == "omi_note" and id == "note_read" then
        if not story.noteRead then
            story.noteRead = true
            StoryCommon.appendJournal(story, "omi-note-read", "读过奥米乌斯留下的字条；可到三圣一教堂找他。")
        end
        story.panel = nil
        return true
    end
    return false
end

function Village.back(story)
    if story.panel.context ~= "smith_forge_refusal" then return false end
    openSmithDialogue(story)
    return true
end

return Village
