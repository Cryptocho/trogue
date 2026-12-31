local Prologue = require("src.story.prologue")

local function equal(actual, expected, message)
    if actual ~= expected then
        error((message or "values differ") .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual), 2)
    end
end

local function truthy(value, message)
    if not value then error(message or "expected a truthy value", 2) end
end

local function choiceIndex(story, id)
    truthy(story.panel, "expected an open story panel")
    for index, option in ipairs(story.panel.choices) do
        if option.id == id then return index end
    end
    error("missing choice " .. tostring(id) .. " in " .. tostring(story.panel.context), 2)
end

local function choose(story, id)
    return story:choose(choiceIndex(story, id))
end

local function start(survivor)
    local story = Prologue.create()
    equal(story.area, "village")
    equal(story.phase, "intro")
    equal(story.panel.kind, "intro")
    equal(story:advanceTurn(), false, "intro reading must not spend time")
    equal(story.timeMinutes, 0)
    choose(story, "continue")
    equal(story.panel.kind, "selection")
    equal(story.panel.sourceQuote, "You, what's your name, lad?")
    choose(story, survivor or "sword")
    local command = choose(story, "confirm_survivor")
    equal(command.type, "survivor")
    equal(command.id, survivor or "sword")
    equal(story.survivor, survivor or "sword")
    equal(story.phase, "camp")
    equal(story.panel.kind, "dialogue", "confirmation should leave the intro panel")
    equal(story.invitationStatus, "offered")
    equal(story.deadlineMinutes, 72 * 60)
    choose(story, "camp_leave")
    equal(story.panel, nil)
    return story
end

local function go(story, destination)
    local before = story.timeMinutes
    story:openMap()
    equal(story.panel.kind, "map")
    choose(story, destination)
    equal(story.panel.context, "travel_confirm", "choosing a destination opens a confirmation")
    local result = choose(story, "travel_confirm")
    equal(result.type, "travel")
    equal(result.area, destination)
    equal(story.area == destination, false, "travel command must not commit arrival")
    equal(story.timeMinutes, before, "travel selection is free until arrival")
    truthy(story:arrive(destination), "matching arrival should commit travel")
    return result
end

local function addTests(register)
    register("scene signatures read grouped quest state and omit location only from layout", function()
        local story = Prologue.create()
        local scene = Prologue.sceneSignature(story)
        local layout = Prologue.layoutSignature(story)
        equal(Prologue.sceneSignature(story), scene, "signatures are stable for unchanged story state")
        equal(story.jobStatus, nil, "timber state has a single nested owner")
        truthy(scene:find("invitationStatus=not_started|timberStatus=unknown|jobStatus=not_started", 1, true),
            "the composed signature keeps its historical field names and order")
        equal(scene:find("timber.timberStatus", 1, true), nil,
            "Timber contributes named flat fields without generic group prefixes")
        story.area = "convoy"
        truthy(Prologue.sceneSignature(story) ~= scene, "scene signature includes location")
        equal(Prologue.layoutSignature(story), layout, "layout signature excludes location")
        story.timber.timberTaken = true
        truthy(Prologue.layoutSignature(story) ~= layout,
            "layout signature includes scene-affecting timber state")
    end)

    register("survivor selection preserves both identities and starting descriptions", function()
        local story = Prologue.create()
        equal(story.panel.sourceQuote, "Come out, anyboby alive?")
        choose(story, "continue")
        equal(story.panel.kind, "selection")
        equal(story.panel.choices[1].id, "sword")
        equal(story.panel.choices[2].id, "guard")
        truthy(story.panel.choices[1].detail:find("50点精力", 1, true))
        truthy(story.panel.choices[1].detail:find("比守卫多10点精力", 1, true))
        truthy(story.panel.choices[2].detail:find("40点精力", 1, true))
        truthy(story.panel.choices[2].detail:find("物理伤害+3", 1, true))
        equal(choose(story, "confirm_survivor"), nil, "must choose a survivor first")
        equal(story.phase, "intro")
        choose(story, "guard")
        local result = choose(story, "confirm_survivor")
        equal(result.type, "survivor")
        equal(result.id, "guard")
        equal(story.phase, "camp")
        equal(story.panel.kind, "dialogue")
        equal(story.survivor, "guard")
        equal(story.omiPresent, true)

        local sword = start("sword")
        equal(sword.survivor, "sword")
        equal(sword.phase, "camp")
        truthy(sword:advanceTurn())
        equal(sword.timeMinutes, 3, "one world turn advances three minutes")
    end)

    register("elder and carpenter independently start the marked timber request", function()
        local viaElder = start("sword")
        viaElder:interact("elder")
        equal(viaElder.panel.context, "elder_request")
        choose(viaElder, "elder_wood")
        equal(viaElder.timber.jobStatus, "requested")
        equal(#viaElder.journalEntries, 2, "invitation and timber request are recorded once")
        viaElder:openMap()
        local markedRouteShown = false
        for _, option in ipairs(viaElder.panel.choices) do
            if option.id == "convoy" then markedRouteShown = true end
        end
        equal(markedRouteShown, false, "the elder directs to the carpenter but does not mark his route")
        viaElder:back()
        viaElder:interact("elder")
        choose(viaElder, "close")
        equal(#viaElder.journalEntries, 2)
        viaElder:interact("carpenter")
        truthy(viaElder.panel.sourceQuote:find("Those cattles!", 1, true))
        truthy(viaElder.panel.sourceQuote:find("But we are under attack today, delivers should have been escorted by soldiers", 1, true))
        choose(viaElder, "carpenter_map")
        equal(viaElder.timber.jobStatus, "marked")
        viaElder:back()

        local direct = start("guard")
        direct:interact("carpenter")
        equal(direct.timber.jobStatus, "requested", "talking to the carpenter starts the same job")
        equal(direct.panel.context, "carpenter_request")
        truthy(direct.panel.sourceQuote:find("Those cattles!", 1, true))
        truthy(direct.panel.sourceQuote:find("Hand me your map please. ", 1, true))
        choose(direct, "carpenter_map")
        equal(direct.timber.jobStatus, "marked", "the carpenter marks the route on the map")
        equal(direct.panel.kind, "map")
        local convoy
        for _, option in ipairs(direct.panel.choices) do
            if option.id == "convoy" then convoy = option end
        end
        truthy(convoy)
        equal(convoy.destination, "convoy")
        equal(convoy.travelCostMinutes, 180)
        truthy(convoy.detail:find("3小时", 1, true))
        equal(direct.timeMinutes, 0)
    end)

    register("map confirmation is cancellable and travel charges only at arrival", function()
        local story = start("sword")
        story:interact("carpenter")
        choose(story, "carpenter_map")
        choose(story, "convoy")
        equal(story.panel.context, "travel_confirm")
        equal(story.timeMinutes, 0)
        choose(story, "travel_cancel")
        equal(story.panel.context, "map")
        equal(story.timeMinutes, 0)
        equal(story.pendingTravelCostMinutes, nil)
        choose(story, "convoy")
        choose(story, "travel_confirm")
        equal(story.area, "village")
        equal(story.timeMinutes, 0)
        equal(story:arrive("forest"), false, "wrong destination cannot commit")
        truthy(story:arrive("convoy"))
        equal(story.area, "convoy")
        equal(story.timeMinutes, 180)
        equal(story:arrive("convoy"), false, "duplicate arrival cannot charge twice")
        equal(story.timeMinutes, 180)

        local summary = story:summary()
        equal(type(summary.time), "string")
        equal(type(summary.deadline), "string")
        equal(type(summary.objective), "string")
        equal(summary.location, "木料旧路")
    end)

    register("convoy inspection, optional east clue, reconsidered cargo, and timber reward", function()
        local story = start("guard")
        story:interact("carpenter")
        choose(story, "carpenter_map")
        go(story, "convoy")

        story:interact("cart")
        equal(story.panel.context, "cart_offer")
        equal(story.timber.shipmentFound, false)
        choose(story, "cart_inspect")
        equal(story.timber.shipmentFound, true)
        equal(story.timber.timberStatus, "found")
        equal(story.timber.hasTimber, false, "investigating is not taking")
        truthy(story:summary().objective:find("决定是否", 1, true),
            "journal objective must distinguish finding from carrying")
        choose(story, "timber_leave")
        equal(story.timber.timberStatus, "left")
        equal(story.timber.hasTimber, false)
        choose(story, "close")

        story:interact("cart")
        choose(story, "timber_take")
        equal(story.timber.timberStatus, "taken")
        equal(story.timber.timberTaken, true)
        equal(story.timber.hasTimber, true)
        truthy(story:summary().objective:find("带回村", 1, true))
        choose(story, "close")
        story:interact("cart")
        equal(story.panel.context, "cart_carried")
        choose(story, "timber_return")
        equal(story.timber.timberStatus, "found")
        equal(story.timber.timberTaken, false)
        equal(story.timber.hasTimber, false)
        local cargoEntry
        for _, entry in ipairs(story.journalEntries) do
            if entry.id == "timber-load" then cargoEntry = entry end
        end
        truthy(cargoEntry)
        truthy(cargoEntry.text:find("放回", 1, true))
        choose(story, "timber_take")
        equal(story.timber.timberStatus, "taken")
        equal(story.timber.timberTaken, true)
        equal(story.timber.hasTimber, true)
        truthy(cargoEntry.text:find("收拢", 1, true), "journal reflects the retaken load")
        choose(story, "close")

        local journalCount = #story.journalEntries
        story:interact("soldier1")
        truthy(story.panel.text:find("爪痕", 1, true))
        truthy(story.panel.text:find("低嚎", 1, true))
        equal(story.wolfTrailKnown, true)
        choose(story, "close")
        story.wolfDefeated = true
        story:interact("soldier2")
        truthy(story.panel.text:find("爪痕", 1, true))
        equal(story.panel.text:find("低嚎", 1, true), nil,
            "soldier inspection must not claim the defeated wolf is howling")
        choose(story, "close")
        story:interact("soldier1")
        choose(story, "close")
        local eastClueCount = 0
        for _, entry in ipairs(story.journalEntries) do
            if entry.id == "east-claw-trail" then eastClueCount = eastClueCount + 1 end
        end
        equal(eastClueCount, 1, "re-inspection cannot duplicate the clue")
        truthy(#story.journalEntries >= journalCount)

        local beforeForest = story.timeMinutes
        go(story, "forest")
        equal(story.timeMinutes, beforeForest + 60)
        go(story, "convoy")
        go(story, "village")
        story:interact("elder")
        truthy(story.panel.text:find("圣典", 1, true))
        truthy(story.panel.text:find("野兽不会祷告", 1, true))
        choose(story, "elder_scripture")
        equal(story.elderScriptureTold, true)
        story:interact("carpenter")
        equal(story.panel.context, "carpenter_timber_offer")
        equal(story.panel.sourceQuote, "Truely, you have my thanks, and I will tell ereryone your efforts")
        equal(story.panel.choices[1].label, "把木料交给他")
        choose(story, "report_done")
        equal(story.gold, 200)
        equal(story.reputation, 150)
        equal(story.timber.timberHandedIn, true)
        equal(story.timber.timberStatus, "handed_in")
        equal(story.timber.hasTimber, false)
        equal(story.panel.reward.gold, 200)
        equal(story.timber.axeReferral, true, "the axe referral follows the reward immediately")
        equal(story.building, false, "the house appears after a later village return")
        choose(story, "close")
        story:interact("carpenter")
        equal(story.panel.context, "carpenter_reported")
        choose(story, "close")
        equal(story.gold, 200, "repeated conversation cannot repeat rewards")

        go(story, "convoy")
        go(story, "village")
        equal(story.building, true)
        equal(story.timber.jobStatus, "building")
        story:interact("carpenter")
        equal(story.panel.context, "carpenter_building")
        truthy(story.panel.text:find("斧头", 1, true))
        choose(story, "axe_referral")
        equal(story.timber.axeReferral, true)
        choose(story, "close")
        story:interact("smith")
        equal(story.panel.context, "smith_referral")
        choose(story, "close")
        equal(story.gold, 200)
        equal(story.reputation, 150)
    end)

    register("news-only report pays once and builds only on the second later return", function()
        local story = start("sword")
        story:interact("elder")
        choose(story, "elder_wood")
        equal(story.timber.jobStatus, "requested")
        story:interact("carpenter")
        choose(story, "carpenter_map")
        go(story, "convoy")
        story:interact("cart")
        choose(story, "cart_inspect")
        choose(story, "timber_leave")
        choose(story, "close")
        story:interact("cart")
        choose(story, "timber_take")
        choose(story, "close")
        story:interact("cart")
        equal(story.panel.context, "cart_carried")
        choose(story, "timber_return")
        equal(story.timber.timberTaken, false)
        equal(story.timber.hasTimber, false)
        choose(story, "close")
        equal(story.timber.timberStatus, "found")
        go(story, "village")

        story:interact("carpenter")
        equal(story.panel.sourceQuote, "Oh-, back empty-handed, what do you encounter?")
        choose(story, "report_scene")
        equal(story.gold, 0, "report confirmation is separate")
        equal(story.panel.text:find("爪痕", 1, true), nil, "do not report uninspected claw marks")
        choose(story, "close")
        equal(story.timber.jobStatus, "at_site")
        story:interact("carpenter")
        choose(story, "report_scene")
        choose(story, "report_done")
        equal(story.gold, 50)
        equal(story.reputation, 50)
        equal(story.timber.reportType, "news")
        equal(story.timber.convoyReported, true)
        equal(story.timber.timberHandedIn, false)
        equal(story.timber.timberStatus, "reported")
        equal(story.timber.jobStatus, "reported_news")
        equal(story.building, false)
        equal(story.timber.axeReferral, true, "the axe referral follows the news reward immediately")
        equal(story.panel.reward.gold, 50)
        choose(story, "close")
        story:interact("carpenter")
        equal(story.panel.context, "carpenter_reported")
        choose(story, "close")
        equal(story.gold, 50, "repeated report cannot award twice")

        go(story, "convoy")
        story:interact("cart")
        equal(story.panel.context, "cart_resolved")
        for _, option in ipairs(story.panel.choices) do
            equal(option.id == "timber_take" or option.id == "timber_return", false,
                "cargo cannot be reclaimed after the report payout")
        end
        choose(story, "close")
        go(story, "village")
        equal(story.timber.returnsSinceReport, 1)
        equal(story.building, false, "news branch needs two actual returns")
        story:interact("carpenter")
        choose(story, "close")
        equal(story.timber.returnsSinceReport, 1, "conversation does not count as a return")
        go(story, "convoy")
        go(story, "village")
        equal(story.timber.returnsSinceReport, 2)
        equal(story.building, true)
        equal(story.gold, 50)
        equal(story.reputation, 50)
        story:interact("elder")
        truthy(story.panel.text:find("框架", 1, true), "the elder acknowledges rebuilding")
    end)

    register("rest deadline, note, church reunion, and timber branch remain independent", function()
        local story = start("guard")
        story:interact("omi")
        equal(story:advanceTurn(), false, "dialogue time is free")
        story:back()
        story:openMap()
        story:back()
        story:openJournal()
        truthy(story.panel.invitation)
        truthy(story.panel.job)
        truthy(story.panel.time)
        story:back()
        equal(story.timeMinutes, 0, "reading the map and journal is free")

        local journalCountBeforeRest = #story.journalEntries
        for _ = 1, (72 * 60 - 8 * 60) / 3 do truthy(story:advanceTurn()) end
        equal(story.invitationStatus, "offered")
        equal(story.timeMinutes, 72 * 60 - 8 * 60)
        story:interact("fire")
        truthy(story.panel.text:find("越过", 1, true), "rest should warn about deadline")
        choose(story, "rest_cancel")
        equal(story.timeMinutes, 72 * 60 - 8 * 60)
        story:interact("fire")
        choose(story, "rest_confirm")
        equal(story.timeMinutes, 72 * 60)
        equal(#story.journalEntries, journalCountBeforeRest + 1,
            "deadline entry is recorded but resting itself does not spam the journal")
        equal(story.journalEntries[#story.journalEntries].id, "omi-missed")
        equal(story.invitationStatus, "missed")
        equal(story.omiPresent, false)
        equal(story.noteAvailable, true)
        equal(story.omiAtChurch, true)
        truthy(story:summary().objective:find("村西", 1, true))
        equal(story:summary().deadline:find("三圣一教堂", 1, true), nil,
            "the journal must not reveal Omi's destination before reading the note")
        story:openMap()
        local prematureChurch = false
        local prematureForest = false
        for _, option in ipairs(story.panel.choices) do
            if option.id == "church" then prematureChurch = true end
            if option.id == "forest" then prematureForest = true end
        end
        equal(prematureChurch, false)
        equal(prematureForest, false)
        story:back()

        story:interact("note")
        equal(story.panel.kind, "note")
        choose(story, "note_read")
        equal(story.noteRead, true)
        story:interact("note")
        choose(story, "note_read")
        local noteCount = 0
        for _, entry in ipairs(story.journalEntries) do
            if entry.id == "omi-note-read" then noteCount = noteCount + 1 end
        end
        equal(noteCount, 1, "re-reading the note does not duplicate journal entries")
        local beforeForest = story.timeMinutes
        go(story, "forest")
        equal(story.timeMinutes, beforeForest + 4 * 60, "note route reaches the forest in four cells")
        local beforeChurch = story.timeMinutes
        go(story, "church")
        equal(story.timeMinutes, beforeChurch, "forest-to-church passage is free")
        story:interact("omi")
        equal(story.panel.context, "church_omi")
        choose(story, "church_meet")
        equal(story.invitationStatus, "reunited")
        equal(story.churchReunion, true)
        local reunionCount = 0
        for _, entry in ipairs(story.journalEntries) do
            if entry.id == "omi-reunited" then reunionCount = reunionCount + 1 end
        end
        choose(story, "close")
        story:interact("omi")
        choose(story, "church_meet")
        local reunionCountAfter = 0
        for _, entry in ipairs(story.journalEntries) do
            if entry.id == "omi-reunited" then reunionCountAfter = reunionCountAfter + 1 end
        end
        equal(reunionCount, 1)
        equal(reunionCountAfter, 1)
        equal(story.invitationStatus, "reunited")

        choose(story, "close")
        truthy(story:arrive("forest"), "passage return works without a pending map cost")
        equal(story.timeMinutes, beforeChurch)
        go(story, "village")
        story:interact("carpenter")
        equal(story.timber.jobStatus, "requested", "expired invitation does not block the timber request")
        equal(story.noteRead, true)
    end)

    register("church remains discoverable by exploration before reading the note", function()
        local story = start("sword")
        for _ = 1, (72 * 60) / 3 do truthy(story:advanceTurn()) end
        equal(story.invitationStatus, "missed")
        equal(story.noteRead, false)
        local startTime = story.timeMinutes
        truthy(story:arrive("forest"), "the trail can be found without a map shortcut")
        equal(story.timeMinutes, startTime + 4 * 60)
        local forestTime = story.timeMinutes
        truthy(story:arrive("church"), "the forest passage is discoverable by exploration")
        equal(story.timeMinutes, forestTime, "forest↔church passage is free")
        equal(story:arrive("village"), false, "the village is not a free church teleport")
        local beforeMeeting = story:summary()
        truthy(beforeMeeting.objective:find("在教堂里找奥米乌斯", 1, true))
        equal(beforeMeeting.objective:find("村长或木匠", 1, true), nil,
            "church summary must not give a stale village objective")
        equal(beforeMeeting.deadline:find("重逢", 1, true), nil)
        story:interact("omi")
        equal(story.panel.context, "church_omi")
        truthy(story.panel.text:find("不用我喊", 1, true))
        choose(story, "church_meet")
        equal(story.churchReunion, true)
        equal(story.noteRead, false, "exploration does not falsely mark the note read")
        choose(story, "close")
        story:openMap()
        local returnPath
        for _, option in ipairs(story.panel.choices) do
            if option.id == "forest" then returnPath = option end
        end
        truthy(returnPath, "church map should show its free forest return")
        equal(returnPath.travelCostMinutes, 0)
        story:back()
        local afterMeeting = story:summary()
        truthy(afterMeeting.objective:find("这回不用我喊", 1, true))
        truthy(afterMeeting.objective:find("返回林地", 1, true))
        truthy(afterMeeting.objective:find("选择索尔比", 1, true))
        equal(afterMeeting.objective:find("村长或木匠", 1, true), nil)
        equal(afterMeeting.deadline:find("重逢", 1, true), nil,
            "the deadline summary must not repeat the church reunion")
    end)

    register("travel can independently expire the invitation and departure is explicit", function()
        local late = start("sword")
        local story = late
        story:interact("elder")
        choose(story, "elder_wood")
        story:interact("carpenter")
        choose(story, "carpenter_map")
        story:back()
        for _ = 1, (72 * 60 - 30) / 3 do truthy(story:advanceTurn()) end
        equal(story.invitationStatus, "offered")
        story:openMap()
        choose(story, "convoy")
        truthy(story.panel.text:find("越过", 1, true), "map must warn before a late journey")
        choose(story, "travel_cancel")
        equal(story.timeMinutes, 72 * 60 - 30)
        go(story, "convoy")
        equal(story.timeMinutes, 72 * 60 + 150)
        equal(story.invitationStatus, "missed", "journey time counts toward the offer")
        equal(story.noteAvailable, true)

        local timely = start("guard")
        timely:interact("omi")
        choose(timely, "omi_ask")
        equal(timely.timeMinutes, 0)
        truthy(timely.panel.text:find("风暴", 1, true))
        choose(timely, "omi_leave")
        equal(timely.panel.context, "depart_confirm")
        choose(timely, "depart_cancel")
        equal(timely.phase, "camp")
        equal(timely.invitationStatus, "offered")
        timely:interact("omi")
        choose(timely, "omi_leave")
        local command = choose(timely, "depart_confirm")
        equal(command.type, "depart")
        equal(timely.phase, "departed")
        equal(timely.invitationStatus, "departed")
        equal(timely.panel.kind, "ending")
        equal(timely:choose("depart_confirm"), nil, "departure cannot execute twice")
        equal(choose(timely, "restart").type, "restart")
        equal(choose(timely, "quit").type, "quit")
    end)
end

return addTests