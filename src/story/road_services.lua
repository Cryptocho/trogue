local RoadServices = {}
local StoryNeutralUnits = require("src.story.neutral_units")

local function appendJournal(story, id, text)
    story.journalEntries = story.journalEntries or {}
    for _, entry in ipairs(story.journalEntries) do
        if entry.id == id then return false end
    end
    story.journalEntries[#story.journalEntries + 1] = {id = id, text = text}
    return true
end

local function choice(id, label, detail, onChoose, extra)
    local option = {id = id, label = label}
    if detail then option.detail = detail end
    if onChoose then option.onChoose = onChoose end
    if extra then
        for key, value in pairs(extra) do option[key] = value end
    end
    return option
end

local function setPanel(story, kind, title, speaker, portrait, text, choices, context)
    story.panel = {
        kind = kind,
        title = title,
        speaker = speaker,
        portrait = portrait,
        text = text,
        choices = choices,
        selected = 1,
        context = context,
        pluginInteraction = true,
    }
end

local function closeChoice()
    return choice("close", "告辞")
end

local function openTavern(story)
    setPanel(story, "dialogue", "酒馆", "酒馆老板", nil,
        "店里有一张空床。睡足一夜要花八小时；你会恢复生命与精力，但旅途期限也会照常过去。",
        {
            choice("tavern_rest", "住一晚（8小时）", "恢复生命与精力；时间照常流逝",
                function()
                    return {
                        type = "rest", minutes = 8 * 60, hp = 100, energy = 50,
                        serviceId = "tavern",
                    }
                end),
            closeChoice(),
        }, "road_service_tavern")
end

local function openGuild(story)
    setPanel(story, "dialogue", "刺客公会分支", "登记员", nil,
        "登记员把访客簿合上：“这是刺客公会在红林前哨设的分支。公会内部事务不对外谈。”",
        {
            choice("guild_note", "记下分支所在", "将公会分支记入札记",
                function(currentStory)
                    appendJournal(currentStory, "rothenforst-guild-branch",
                        "红林前哨有一处分支刺客公会。")
                    setPanel(currentStory, "dialogue", "刺客公会分支", "登记员", nil,
                        "登记员收起访客簿：“记下名字就够了，其余是公会内部事务。”",
                        {closeChoice()}, "road_service_guild_note")
                    return nil
                end),
            closeChoice(),
        }, "road_service_guild")
end

local function openChapel(story)
    setPanel(story, "dialogue", "小教堂", "牧者", nil,
        "小教堂里很安静。牧者愿意替你包扎伤口、陪你祈祷一小时；休息能恢复少量生命与精力。",
        {
            choice("chapel_pray", "祈祷并包扎（一小时）", "恢复少量生命与精力；时间照常流逝",
                function()
                    return {type = "rest", minutes = 60, hp = 12, energy = 6,
                        serviceId = "chapel"}
                end),
            closeChoice(),
        }, "road_service_chapel")
end

local function openGuard(story, id)
    local number = id:match("^town_guard_(%d+)$")
    local text = "守卫把手搭在长枪上：“红林前哨城内由我们巡守。想去老石桥，从西门出去，沿路向西走。”"
    if number == "2" then
        text = "另一名守卫朝西侧城门点点头：“从西门出去便是去老石桥的路。桥上有位骑士，别贸然打扰他。”"
    end
    setPanel(story, "dialogue", "城镇守卫", "守卫", "guard",
        text, {
            choice("guard_directions", "记下巡守与道路", "保存出城方向",
                function(currentStory)
                    appendJournal(currentStory, "rothenforst-guard-directions",
                        "红林前哨守卫说明：西门通往老石桥。")
                    setPanel(currentStory, "dialogue", "守卫的指引", "守卫", "guard",
                        "守卫点了点头：“记清楚就好。”",
                        {closeChoice()}, "road_service_guard_directions")
                    return nil
                end),
            closeChoice(),
        }, "road_service_" .. id)
end

local function openLord(story)
    local alreadyIntroduced = story.rothenforstIntroduced == true
    local body = alreadyIntroduced
        and "领主认出了你，向你点了点头：“欢迎回来。”"
        or "领主起身向你致意：“欢迎来到红林前哨。报上姓名吧，我会记住这位来访者。”"
    setPanel(story, "dialogue", "领主宅邸", "领主", nil,
        body, {
            choice("lord_introduce", alreadyIntroduced and "再次说明来意" or "报上姓名",
                "留下一次来访记录",
                function(currentStory)
                    currentStory.rothenforstIntroduced = true
                    appendJournal(currentStory, "rothenforst-lord-introduction",
                        "你向红林前哨的领主报上姓名。")
                    setPanel(currentStory, "dialogue", "来访记录", "领主", nil,
                        "领主记下你的姓名：“很高兴认识你。”",
                        {closeChoice()}, "road_service_lord_introduction")
                    return nil
                end),
            closeChoice(),
        }, "road_service_lord")
end

local function openFrancis(story)
    story.francisMet = true
    local alreadyGreeted = story.francisGreeted == true
    setPanel(story, "dialogue", "老石桥", "“深红”弗诺西斯", nil,
        alreadyGreeted
            and "弗诺西斯仍靠在桥栏边，神情倦怠，胡茬凌乱。"
            or "一个胡茬凌乱的男人靠在桥边，神情倦怠。他抬眼看了看你：“红林前哨？过了桥，沿着路往东走。看见两座红顶的塔，就到了。”",
        {
            choice(alreadyGreeted and "francis_directions_again" or "francis_greet",
                alreadyGreeted and "再问去红林前哨的路" or "向他道谢并记下方向",
                "把他指的路记入札记",
                function(currentStory)
                    currentStory.francisGreeted = true
                    appendJournal(currentStory, "francis-directions",
                        "你在老石桥遇见深红弗诺西斯。他说过桥后沿路向东走，看见两座红顶的塔便是红林前哨。")
                    setPanel(currentStory, "dialogue", "老石桥的指路", "弗诺西斯", nil,
                        "弗诺西斯抬了抬下巴，你把他的指路记了下来。",
                        {closeChoice()}, "francis_directions")
                    return nil
                end),
            choice("francis_attack", "拔剑攻击", "先手攻击；他会在一回合后还手",
                function()
                    return {type = "attack_story_unit", id = "francis"}
                end),
            closeChoice(),
        }, "road_service_francis")
end

local function openService(story, id)
    if id == "tavern" then return openTavern(story) end
    if id == "guild" then return openGuild(story) end
    if id == "chapel" then return openChapel(story) end
    if id == "lord" then return openLord(story) end
    if id == "francis" then return openFrancis(story) end
    if id:match("^town_guard_%d+$") then
        return openGuard(story, id)
    end
    return false
end

function RoadServices.interact(story, id)
    if type(story) ~= "table" or type(id) ~= "string" or story.panel ~= nil then
        return false
    end
    local neutral = story.neutralUnits and story.neutralUnits[id]
    if neutral and (neutral.dead or neutral.hostile) then return false end

    if id == "francis" then
        if story.area ~= "old_bridge" then return false end
    elseif id:match("^town_guard_%d+$")
        or id == "tavern" or id == "guild"
        or id == "chapel" or id == "lord" then
        if story.area ~= "rothenforst" then return false end
    else
        return false
    end

    openService(story, id)
    return true
end

function RoadServices.francisGreetingTarget(story, scene, position, nearbyThreat)
    if not story or story.area ~= "old_bridge" or story.francisMet or story.panel
        or nearbyThreat or not position then
        return nil
    end
    for _, object in ipairs(scene and scene.objects or {}) do
        if object.id == "francis" and object.interactive == true
            and not StoryNeutralUnits.isHostile(story, object.id)
            and type(object.x) == "number" and type(object.y) == "number"
            and math.max(math.abs(position.x - object.x), math.abs(position.y - object.y)) <= 1 then
            return object
        end
    end
end

return RoadServices
