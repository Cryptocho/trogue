local Story = require("src.story.prologue")
local RoadServices = require("src.story.road_services")

local function makeStory(area)
    local story = Story.create()
    story.area = area
    story.phase = "camp"
    story.panel = nil
    return story
end

return function(register)
    register("road services only open in their own area and close without a cost", function()
        local story = makeStory("old_bridge")
        local handled = RoadServices.interact(story, "market")
        assert(not handled and story.panel == nil)

        story.area = "rothenforst"
        handled = RoadServices.interact(story, "market")
        assert(handled and story.panel.kind == "shop")
        assert(story.panel.pluginInteraction and #story.panel.choices == 3)
        local result = story:choose("close")
        assert(result == nil and story.panel == nil)
        assert(story.gold == 0, "cancelling a service should not spend gold")

        story.area = "old_bridge"
        handled = RoadServices.interact(story, "francis")
        assert(handled and story.panel.kind == "dialogue")
        assert(story.francisMet == true, "Francis should be marked met as his panel opens")
    end)

    register("shop offers remain affordable, return runtime commands, and never charge locally", function()
        local story = makeStory("rothenforst")

        assert(RoadServices.interact(story, "market"))
        local bandage = story.panel.choices[1]
        assert(bandage.id == "market_buy_consumable_bandage")
        assert(bandage.enabled == false, "unaffordable supplies should be disabled")
        assert(story:choose(bandage.id) == nil and story.panel ~= nil)
        assert(story.gold == 0)
        story:choose("close")

        story.gold = 40
        assert(RoadServices.interact(story, "market"))
        local command = story:choose("market_buy_consumable_health_potion")
        assert(command and command.type == "buy_supply")
        assert(command.itemId == "consumable_health_potion" and command.price == 28)
        assert(command.serviceId == "market" and command.name == "治疗药剂")
        assert(story.panel == nil and story.gold == 40,
            "runtime, not the interaction callback, performs the purchase")

        story.gold = 120
        assert(RoadServices.interact(story, "weapons"))
        command = story:choose("weapons_buy_weapon_iron_sword")
        assert(command and command.type == "buy_weapon")
        assert(command.itemId == "weapon_iron_sword" and command.price == 70)
        assert(command.serviceId == "weapons",
            "runtime should return purchase feedback to the weapons store")

        assert(RoadServices.interact(story, "blacksmith"))
        command = story:choose("blacksmith_buy_equipment_iron_helmet")
        assert(command and command.type == "buy_supply")
        assert(command.itemId == "equipment_iron_helmet" and command.serviceId == "blacksmith")

        assert(RoadServices.interact(story, "tailor"))
        command = story:choose("tailor_buy_equipment_leather_armor")
        assert(command and command.type == "buy_supply")
        assert(command.itemId == "equipment_leather_armor" and command.serviceId == "tailor")
    end)

    register("tavern and chapel expose explicit time and recovery costs", function()
        local story = makeStory("rothenforst")
        assert(story:interact("tavern") == nil and story.panel.kind == "dialogue",
            "Story should route the town interaction to the service module")
        local rest = story:choose("tavern_rest")
        assert(rest and rest.type == "rest")
        assert(rest.minutes == 8 * 60 and rest.hp == 100 and rest.energy == 50)
        assert(rest.serviceId == "tavern")

        assert(RoadServices.interact(story, "chapel"))
        local prayer = story:choose("chapel_pray")
        assert(prayer and prayer.type == "rest")
        assert(prayer.minutes == 60 and prayer.hp == 12 and prayer.energy == 6)
        assert(prayer.serviceId == "chapel")
    end)

    register("Francis greeting records directions while attack requests a hostile first strike", function()
        local story = makeStory("old_bridge")
        assert(RoadServices.interact(story, "francis"))
        assert(story.francisMet == true)
        assert(story.panel.portrait == nil, "Francis must not use the unrelated guard portrait")
        assert(story.panel.text:find("红顶的塔", 1, true))
        local greeting = story:choose("francis_greet")
        assert(greeting == nil and story.francisGreeted == true)
        assert(story.panel and story.panel.context == "francis_directions")
        local directions
        for _, entry in ipairs(story.journalEntries) do
            if entry.id == "francis-directions" then directions = entry.text; break end
        end
        assert(directions and directions:find("向东", 1, true)
            and directions:find("红顶的塔", 1, true))
        story:choose("close")

        assert(RoadServices.interact(story, "francis"))
        local attack = story:choose("francis_attack")
        assert(attack and attack.type == "attack_story_unit" and attack.id == "francis")
        assert(not (attack.type == "francis_retaliation"), "Francis must not instantly retaliate")
    end)

    register("hostile or dead neutral units refuse dialogue and services", function()
        local story = makeStory("old_bridge")
        story.neutralUnits = {francis = {hostile = true, dead = false, hp = 40}}
        assert(not RoadServices.interact(story, "francis"))
        assert(story.panel == nil)

        story = makeStory("rothenforst")
        story.neutralUnits = {town_guard_1 = {hostile = true, dead = true, hp = 0}}
        assert(not RoadServices.interact(story, "town_guard_1"))
        assert(story.panel == nil)
    end)

    register("town services, guards, and lord give distinct responses or journal effects", function()
        local story = makeStory("rothenforst")
        local expectedJournal = {
            guild = "rothenforst-guild-branch",
            town_guard_1 = "rothenforst-guard-directions",
            town_guard_2 = "rothenforst-guard-directions",
            lord = "rothenforst-lord-introduction",
        }
        for _, id in ipairs({"guild", "town_guard_1", "town_guard_2", "lord"}) do
            assert(RoadServices.interact(story, id), id .. " should be handled")
            assert(story.panel.pluginInteraction and #story.panel.choices > 0)
            assert(story.panel.text and story.panel.text ~= "")
            if id:match("^town_guard_") then
                assert(story.panel.text:find("西门", 1, true))
                assert(not story.panel.text:find("东门", 1, true))
            end
            local actionable
            for _, option in ipairs(story.panel.choices) do
                if option.id ~= "close" then
                    assert(type(option.onChoose) == "function", id .. " choice must have a callback")
                    actionable = option
                end
            end
            assert(actionable, id .. " should provide a meaningful interaction")
            local result = story:choose(actionable.id)
            assert(result == nil)
            local journalFound = false
            for _, entry in ipairs(story.journalEntries) do
                if entry.id == expectedJournal[id] then journalFound = true; break end
            end
            assert(journalFound, id .. " should preserve its useful interaction")
            assert(story.panel ~= nil, id .. " should provide a response rather than silently close")
            story:choose("close")
        end
        local guardNote
        for _, entry in ipairs(story.journalEntries) do
            if entry.id == "rothenforst-guard-directions" then guardNote = entry.text; break end
        end
        assert(guardNote and guardNote:find("西门", 1, true),
            "the town is east of the old bridge, so guards should point west from town")
    end)
end
