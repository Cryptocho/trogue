local Prologue = require("src.story.prologue")
local WorldMap = require("src.ui.world_map")
local Layout = require("src.ui.story_layout")

local function equal(actual, expected, message)
    if actual ~= expected then
        error((message or "values differ") .. ": expected " .. tostring(expected)
            .. ", got " .. tostring(actual), 2)
    end
end

local function truthy(value, message)
    if not value then error(message or "expected a truthy value", 2) end
end

local function start()
    local story = Prologue.create()
    story:choose("continue")
    story:choose("sword")
    story:choose("confirm_survivor")
    story:choose("camp_leave")
    return story
end

local function choice(story, id)
    for i, option in ipairs(story.panel.choices) do
        if option.id == id then return story:choose(i) end
    end
    error("missing choice " .. id, 2)
end

local function travel(story, destination)
    if not story.panel or story.panel.kind ~= "map" then story:openMap() end
    choice(story, destination)
    local command = choice(story, "travel_confirm")
    truthy(command and command.type == "travel")
    truthy(story:arrive(command.area))
end

return function(register)
    register("one consumed turn advances three minutes and deadlines use the same clock", function()
        local story = start()
        equal(story.timeMinutes, 0)
        truthy(story:advanceTurn())
        equal(story.timeMinutes, 3)
        truthy(story:advanceTime(6))
        equal(story.timeMinutes, 9)
        equal(story:advanceTime(-3), false)
        equal(story:advanceTime(1.5), false)
        equal(story:advanceTime(math.huge), false)
        truthy(story:advanceTime(story.deadlineMinutes - story.timeMinutes - 3))
        equal(story.invitationStatus, "offered")
        truthy(story:advanceTurn())
        equal(story.timeMinutes, story.deadlineMinutes)
        equal(story.invitationStatus, "missed")
    end)

    register("walking discovers contiguous places without starting or advancing the timber quest", function()
        local story = start()
        for _, id in ipairs({"village_woods", "wooded_road", "convoy", "old_bridge", "rothenforst"}) do
            truthy(story:walkInto(id), "walking into " .. id .. " should update the current location")
            equal(story.area, id)
            equal(story.discovered[id], true)
            equal(story.timber.jobStatus, "not_started", "exploration is independent of the optional timber request")
        end
        equal(story.timeMinutes, 0, "area arrival itself does not double-charge movement turns")
        equal(story:walkInto("not_an_overworld_area"), false)
        equal(WorldMap.sites[WorldMap.home(story.area)].area, "rothenforst",
            "the atlas current-site marker follows the actual story area")

        for _, id in ipairs({"old_bridge", "convoy", "wooded_road", "village_woods", "village"}) do
            truthy(story:walkInto(id))
        end
        story:interact("carpenter")
        equal(story.timber.jobStatus, "requested", "the optional quest still starts after early exploration")
        choice(story, "carpenter_map")
        equal(story.timber.jobStatus, "marked")
        local foundRoute
        for _, option in ipairs(story.panel.choices) do
            if option.destination == "convoy" then foundRoute = option end
        end
        truthy(foundRoute, "the carpenter's marked route survives prior physical discovery")
        equal(foundRoute.travelCostMinutes, 180)
    end)

    register("the convoy can be investigated and reported before the carpenter posts its route", function()
        local story = start()
        truthy(story:walkInto("village_woods"))
        truthy(story:walkInto("wooded_road"))
        truthy(story:walkInto("convoy"))
        equal(story.timber.jobStatus, "not_started")
        story:interact("cart")
        equal(story.panel.context, "cart_offer")
        choice(story, "cart_inspect")
        equal(story.timber.shipmentFound, true)
        equal(story.timber.jobStatus, "at_site")
        choice(story, "timber_leave")
        choice(story, "close")

        truthy(story:walkInto("old_bridge"))
        truthy(story:walkInto("rothenforst"))
        truthy(story:walkInto("old_bridge"))
        truthy(story:walkInto("convoy"))
        truthy(story:walkInto("wooded_road"))
        truthy(story:walkInto("village_woods"))
        truthy(story:walkInto("village"))
        story:interact("carpenter")
        equal(story.panel.context, "carpenter_news_offer")
        choice(story, "report_scene")
        equal(choice(story, "report_done"), nil)
        equal(story.timber.jobStatus, "reported_news")
        equal(story.gold, 50)
        equal(story.reputation, 50)
    end)

    register("walking returns trigger timber construction after one trip and news construction after two", function()
        local timber = start()
        timber:interact("carpenter")
        choice(timber, "carpenter_map")
        travel(timber, "convoy")
        timber:interact("cart")
        choice(timber, "cart_inspect")
        choice(timber, "timber_take")
        choice(timber, "close")
        travel(timber, "village")
        timber:interact("carpenter")
        choice(timber, "report_done")
        equal(timber.timber.reportType, "timber")
        equal(timber.timber.returnsUntilBuild, 1)
        choice(timber, "close")

        truthy(timber:walkInto("village_woods"))
        truthy(timber:walkInto("village"))
        equal(timber.timber.returnsSinceReport, 1)
        equal(timber.timber.returnsUntilBuild, 0)
        equal(timber.building, true)
        equal(timber.timber.jobStatus, "building")
        equal(timber:walkInto("village"), false, "remaining in the same region is not another return")
        equal(timber.timber.returnsSinceReport, 1)

        local function houseFrameCount(story)
            local count = 0
            for _, entry in ipairs(story.journalEntries) do
                if entry.id == "house-frame" then count = count + 1 end
            end
            return count
        end
        equal(houseFrameCount(timber), 1)
        truthy(timber:walkInto("village_woods"))
        truthy(timber:walkInto("village"))
        equal(timber.timber.returnsSinceReport, 1)
        equal(houseFrameCount(timber), 1, "the house journal entry is never duplicated")

        local news = start()
        news:interact("carpenter")
        choice(news, "carpenter_map")
        travel(news, "convoy")
        news:interact("cart")
        choice(news, "cart_inspect")
        choice(news, "timber_leave")
        choice(news, "close")
        travel(news, "village")
        news:interact("carpenter")
        choice(news, "report_scene")
        choice(news, "report_done")
        equal(news.timber.reportType, "news")
        equal(news.timber.returnsUntilBuild, 2)
        equal(news.gold, 50)
        equal(news.reputation, 50)
        choice(news, "close")

        for returnIndex = 1, 2 do
            truthy(news:walkInto("village_woods"))
            truthy(news:walkInto("village"))
            equal(news.timber.returnsSinceReport, returnIndex)
            equal(news.timber.returnsUntilBuild, 2 - returnIndex)
            equal(news.building, returnIndex == 2)
            equal(news:walkInto("village"), false, "same-region updates do not consume a return")
            equal(news.timber.returnsSinceReport, returnIndex)
        end
        equal(houseFrameCount(news), 1)
    end)

    register("discovered chunk fast travel is confirmed, costs one hour per chunk, and retains side routes", function()
        local story = start()
        story:walkInto("village_woods")
        story:walkInto("village")
        story:openMap()

        local discovered, sideRoute
        for _, option in ipairs(story.panel.choices) do
            if option.destination == "village_woods" then discovered = option end
            if option.destination == "oak_hollow" then sideRoute = option end
        end
        truthy(discovered, "a previously visited chunk remains available for fast travel")
        equal(discovered.travelCostMinutes, 60)
        truthy(sideRoute, "the existing dungeon route remains available")
        equal(sideRoute.travelCostMinutes, 120)
        equal(Layout.nodes.village_woods ~= nil, true)
        equal(WorldMap.sites[WorldMap.home("village_woods")].area, "village_woods")

        choice(story, "village_woods")
        equal(story.panel.context, "travel_confirm")
        equal(story.timeMinutes, 0, "selecting a route is free")
        choice(story, "travel_cancel")
        equal(story.pendingTravelArea, nil)
        equal(story.timeMinutes, 0)

        choice(story, "village_woods")
        local command = choice(story, "travel_confirm")
        equal(command.type, "travel")
        equal(command.area, "village_woods")
        equal(story.timeMinutes, 0, "the runtime commits fast-travel time at arrival")
        truthy(story:arrive(command.area))
        equal(story.timeMinutes, 60)
        equal(story.discovered.village_woods, true)
    end)

    register("existing plugin travel retains its cost and restores the overworld entry region", function()
        local story = start()
        story:openMap()
        choice(story, "oak_hollow")
        local command = choice(story, "travel_confirm")
        equal(command.type, "travel")
        truthy(story:arrive(command.area))
        equal(story.timeMinutes, 120, "the existing dungeon fare remains unchanged")
        equal(story.sideReturnArea, "village")
        truthy(story:arrive("village"), "leaving the side area returns to its entry region")
        equal(story.timeMinutes, 120, "walking back through the exit adds no fast-travel fare")
        equal(story.sideReturnArea, nil)
    end)

    register("church passage remains limited to the original forest route", function()
        local story = start()
        story:walkInto("village_woods")
        story.noteRead, story.omiAtChurch = true, true
        equal(story:arrive("church"), false, "the church is not a free direct route from the overworld")
        story.area = "village"
        local beforeForest = story.timeMinutes
        truthy(story:arrive("forest"))
        equal(story.timeMinutes, beforeForest + 240)
        local beforeChurch = story.timeMinutes
        story:discover("old_bridge")
        truthy(story:arrive("church"))
        equal(story.timeMinutes, beforeChurch, "only the existing forest passage is free")
        story:openMap()
        local forest
        local otherChunk
        for _, option in ipairs(story.panel.choices) do
            if option.destination == "forest" then forest = option end
            if option.destination == "old_bridge" then otherChunk = option end
        end
        truthy(forest, "the church map retains its forest return")
        equal(forest.travelCostMinutes, 0)
        equal(otherChunk, nil, "a chunk across the river is not a free church teleport")
        truthy(story:arrive("forest"))
        equal(story.timeMinutes, beforeChurch)
    end)

    register("all discovered destinations fit the scrollable map and still require confirmation", function()
        local story = start()
        for _, id in ipairs({"village", "village_woods", "wooded_road", "convoy", "old_bridge", "rothenforst"}) do
            story:discover(id)
        end
        story.noteRead, story.omiAtChurch = true, true
        story:openMap()
        equal(#story.panel.choices, 9, "all discovered road areas, forest, and both side maps are listed")
        story.panel.selected = 1
        local first, last = Layout.visibleChoiceRange(story.panel)
        equal(first, 1)
        equal(last, 6)
        story.panel.selected = #story.panel.choices
        first, last = Layout.visibleChoiceRange(story.panel)
        equal(first, 4)
        equal(last, 9)
        local controls = Layout.controls({story = story})
        truthy(controls[4] and controls[9], "the final visible page exposes all six row targets")
        equal(controls[3], nil, "rows outside the visible page do not intercept clicks")

        choice(story, "rothenforst")
        equal(story.panel.context, "travel_confirm")
        equal(story.panel.choices[1].id, "travel_confirm")
        choice(story, "travel_cancel")
        equal(story.pendingTravelArea, nil, "cancellation clears the pending route")
        equal(story.timeMinutes, 0)
        choice(story, "rothenforst")
        local command = choice(story, "travel_confirm")
        equal(command.type, "travel")
        equal(command.area, "rothenforst")
        truthy(story:arrive(command.area))
        equal(story.timeMinutes, 300, "the five-chunk trip is charged at 60 minutes per chunk")
    end)

    register("all resident road chunks have distinct current-site map markers", function()
        local ids = {"village", "village_woods", "wooded_road", "convoy", "old_bridge", "rothenforst"}
        for _, id in ipairs(ids) do
            local marker = WorldMap.sites[WorldMap.home(id)]
            equal(marker.area, id, id .. " needs its own atlas location")
        end
        local nodes = Layout.nodes
        equal(nodes.old_bridge.icon, "old_bridge/bridge")
        equal(nodes.rothenforst.icon, "rothenforst/gate_tower")
        equal(nodes.forest.subtitle, nil, "the forest label should not duplicate the road name")
        for i = 1, #ids do
            local a = nodes[ids[i]]
            for j = 1, i - 1 do
                local b = nodes[ids[j]]
                truthy(a.x + a.w <= b.x or b.x + b.w <= a.x
                    or a.y + a.h <= b.y or b.y + b.h <= a.y,
                    ids[i] .. " overlaps " .. ids[j])
            end
        end
    end)
end
