local Cutscene = require("src.story.intro_cutscene")
local Controls = require("src.core.story_controls")
local StoryLayout = require("src.ui.story_layout")
local Prologue = require("src.story.prologue")

local function truthy(value, message)
    if not value then error(message or "expected a truthy value", 2) end
end

local function near(a, b, eps, message)
    eps = eps or 0.001
    if type(a) ~= "number" or type(b) ~= "number" or math.abs(a - b) > eps then
        error((message or "values differ") .. ": expected " .. tostring(b) .. ", got " .. tostring(a), 2)
    end
end

local function makeMockGame()
    local souls = {{id = 11}, {id = 12}, {id = 13}}
    local despawned, processed = {}, 0
    local game = {
        story = {area = "village", phase = "intro", panel = {kind = "intro", choices = {{id = "continue"}}}},
        storyIntro = Cutscene.new(),
        cues = {},
        world = {
            query = function(_, names)
                assert(names[1] == "Actor")
                local result = {}
                for _, soul in ipairs(souls) do
                    if not soul.gone then
                        result[#result + 1] = {
                            id = soul.id,
                            components = {Actor = {prototypeId = "soul"}},
                        }
                    end
                end
                return result
            end,
            despawn = function(_, id, reason)
                for _, soul in ipairs(souls) do
                    if soul.id == id then soul.gone = reason end
                end
                despawned[#despawned + 1] = id
            end,
            processDespawns = function() processed = processed + 1 end,
        },
        lastCameraX = 19.8,
        lastCameraY = 12.5,
    }
    function game:playStoryCue(name) self.cues[#self.cues + 1] = name end
    return game, despawned, function() return processed end
end

local function addTests(register)
    register("opening cutscene stages three separate kills and settles on the home camera", function()
        truthy(Cutscene.DURATION >= 5, "the opening needs room to breathe")
        local last = -1
        for _, kill in ipairs(Cutscene.kills) do
            truthy(kill.t > last + 0.6, "each kill needs its own beat")
            last = kill.t
            local x0, y0 = Cutscene.soulAt(kill, 0.2)
            truthy(x0 and y0, "soul alive before its cut")
            local x1, y1 = Cutscene.soulAt(kill, kill.t - 0.01)
            truthy(x1 and y1, "soul still present right before the blade lands")
            local homeX, homeY = Cutscene.OMIUS.x, Cutscene.OMIUS.y
            truthy(math.abs(x1 - homeX) < math.abs(x0 - homeX)
                and math.abs(y1 - homeY) < math.abs(y0 - homeY),
                "soul should close in before the strike")
            local hitX, hitY, hit = Cutscene.soulAt(kill, kill.t)
            near(hitX, kill.to.x)
            near(hitY, kill.to.y)
            truthy(hit == 8, "the blade starts the knockdown at contact")
            local fallX, _, falling = Cutscene.soulAt(kill, kill.t + Cutscene.FALL_TIME / 2)
            truthy(math.abs(fallX - homeX) > math.abs(hitX - homeX)
                and falling > hit and falling < 15, "the impact drives the villager away")
            for _, at in ipairs({kill.t + Cutscene.FALL_TIME, Cutscene.DURATION}) do
                local x, y, fallen = Cutscene.soulAt(kill, at)
                near(x, kill.down.x)
                near(y, kill.down.y)
                truthy(fallen == 15, "the body stays down through the hand-off")
            end
            truthy(Cutscene.arcAt(kill, kill.t - 0.5) == nil, "no arc before windup")
            truthy(Cutscene.arcAt(kill, kill.t) ~= nil, "arc active on the cut")
            truthy(Cutscene.arcAt(kill, kill.t + 0.5) == nil, "arc fades out")
            local age = Cutscene.impactAge(kill, kill.t + 0.1)
            near(age, 0.1, 0.0001)
            truthy(Cutscene.impactAge(kill, kill.t - 0.05) == nil)
        end
        local frame = Cutscene.poseAt(0)
        truthy(frame == Cutscene.POSE.ready)
        truthy(select(1, Cutscene.poseAt(Cutscene.kills[1].t - 0.02)) == Cutscene.POSE.slash1)
        truthy(select(1, Cutscene.poseAt(Cutscene.kills[2].t + 0.02)) == Cutscene.POSE.slash2)
        truthy(select(1, Cutscene.poseAt(Cutscene.kills[3].t + 0.02)) == Cutscene.POSE.slash3)
        local _, idle = Cutscene.poseAt(Cutscene.DURATION)
        near(idle, 1, 0.0001, "cross-fade back to the normal idle is complete")
        near(Cutscene.fadeIn(0), 1, 0.0001)
        near(Cutscene.fadeIn(1.2), 0, 0.0001)
        near(Cutscene.barHeight(0), 0, 0.0001)
        truthy(Cutscene.barHeight(1.2) > 130, "letterbox settles at full height")
        truthy(Cutscene.slateAlpha(1.8) > 0.9)
        near(Cutscene.slateAlpha(3.2), 0, 0.0001)
        truthy(Cutscene.flashAt(Cutscene.kills[1].t) > 0.1)
        local dx, dy = Cutscene.shakeAt(Cutscene.kills[3].t + 0.02)
        truthy(math.abs(dx) + math.abs(dy) > 0.005, "impact shakes the frame")
        local cx, cy = Cutscene.cameraAt(0)
        near(cx, 18.45, 0.02)
        near(cy, 12.30, 0.02)
        local ex, ey = Cutscene.cameraAt(Cutscene.DURATION)
        near(ex, Cutscene.HOME_CAMERA.x, 0.0001)
        near(ey, Cutscene.HOME_CAMERA.y, 0.0001)
        near(Cutscene.zoomScale({storyIntro = {phase = "dispatch"}}), Cutscene.ZOOM, 0.0001)
        near(Cutscene.zoomScale({storyIntro = {phase = "ready", dialogueT = 0}}), Cutscene.ZOOM, 0.0001)
        near(Cutscene.zoomScale({storyIntro = {phase = "ready", dialogueT = 0.21}}), 1 + (Cutscene.ZOOM - 1) * 0.5, 0.0001)
        near(Cutscene.zoomScale({storyIntro = {phase = "ready", dialogueT = 0.6}}), 1, 0.0001)
        near(Cutscene.zoomScale({storyIntro = {phase = "ready"}}), 1, 0.0001)
    end)

    register("the opening starts with Omius walking right to his anchor", function()
        local walk = Cutscene.WALK
        truthy(walk.from.x < walk.to.x, "he walks toward the right")
        truthy(walk.endAt > walk.beginAt + 2, "the walk-in gets real screen time")
        truthy(walk.endAt < Cutscene.HOSTILE_AT, "the hostile beat follows the walk")
        local startX, startY = Cutscene.omiusAt(0)
        near(startX, walk.from.x, 0.0001)
        near(startY, walk.from.y, 0.0001)
        local endX, endY = Cutscene.omiusAt(walk.endAt)
        near(endX, Cutscene.OMIUS.x, 0.0001)
        near(endY, Cutscene.OMIUS.y, 0.0001)
        local lastX = -math.huge
        for step = 0, 24 do
            local t = walk.beginAt + (walk.endAt - walk.beginAt) * step / 24
            local x = Cutscene.omiusAt(t)
            truthy(x >= lastX, "position advances monotonically during the walk")
            lastX = x
        end
        local midX = Cutscene.omiusAt((walk.beginAt + walk.endAt) / 2)
        truthy(midX > walk.from.x and midX < walk.to.x, "midway he is between start and anchor")

        near(Cutscene.walkWeight(0), 0, 0.0001, "standing ready before the walk")
        near(Cutscene.walkWeight((walk.beginAt + walk.endAt) / 2), 1, 0.0001)
        near(Cutscene.walkWeight(walk.endAt + walk.settle + 0.01), 0, 0.0001,
            "walk art fades out after he stops")
        local settling = Cutscene.walkWeight(walk.endAt + walk.settle * 0.5)
        truthy(settling > 0.01 and settling < 0.99, "smooth hand-off into the ready guard")
        truthy(Cutscene.walkWeight(Cutscene.kills[1].t - 0.1) == 0,
            "no walk art once the fight begins")

        local cells = walk.cycle / walk.frames
        truthy(Cutscene.walkFrame(walk.beginAt) == 0)
        truthy(Cutscene.walkFrame(walk.beginAt + cells * 1.5) == 1)
        truthy(Cutscene.walkFrame(walk.beginAt + walk.cycle) == 0,
            "the walk cycle loops every 0.85 seconds")
        for step = 0, 30 do
            local frame = Cutscene.walkFrame(walk.beginAt + step * 0.09)
            truthy(frame >= 0 and frame < walk.frames)
        end

        local falls = Cutscene.footfalls()
        truthy(#falls == 7, "six steps and the final plant while crossing 2.55 seconds")
        near(falls[1].t, walk.beginAt, 0.0001)
        truthy(falls[#falls].t <= walk.endAt + 0.001)
        for i = 2, #falls do
            truthy(falls[i].t > falls[i - 1].t, "footfalls are ordered")
            truthy(falls[i].side == -falls[i - 1].side, "left and right feet alternate")
        end
    end)

    register("three villagers shuffle in, plant their feet, mark hostile and lunge", function()
        local previous = -math.huge
        for index, kill in ipairs(Cutscene.kills) do
            local at = kill.hostileAt or (Cutscene.HOSTILE_AT + (index - 1) * Cutscene.HOSTILE_STAGGER)
            truthy(at > Cutscene.WALK.endAt, "a soul never turns hostile mid-walk")
            truthy(at > previous, "hostile marks pop in sequence")
            previous = at
            truthy(Cutscene.hostileAge(kill, at - 0.01, index) == nil, "no mark before its beat")
            near(Cutscene.hostileAge(kill, at + 0.2, index), 0.2, 0.0001)
            truthy(at > kill.stopAt and at < kill.t - kill.lunge,
                "the mark appears while the villager is planted, before the lunge")
            local _, _, walk = Cutscene.soulAt(kill, kill.stopAt / 3)
            truthy(walk >= 2 and walk < 8, "uses a walking pose while closing in")
            for _, t in ipairs({kill.stopAt, at, kill.t - kill.lunge - 0.01}) do
                local x, y, pose = Cutscene.soulAt(kill, t)
                near(x, kill.stop.x)
                near(y, kill.stop.y)
                truthy(pose == (t < at and 1 or 0), "head rises on alert without moving the feet")
            end
            truthy(at < kill.t - 0.8, "there is a stand-off beat before the first cut")
        end
        truthy(Cutscene.kills[3].hostileAt < Cutscene.kills[1].t - 0.8,
            "all three marks are up before the blade answers")
    end)

    register("cutscene update fires every audio cue once and clears the souls at the hand-off", function()
        local game, despawned, processed = makeMockGame()
        local steps = 0
        while game.storyIntro.phase == "dispatch" and steps < 400 do
            Cutscene.update(game, 0.05)
            steps = steps + 1
        end
        truthy(game.storyIntro.phase == "ready", "clock should reach the dialogue")
        truthy(game.storyIntro.dialogueT == 0, "dialogue clock restarts at the hand-off")
        truthy(#despawned == 3 and processed() >= 1, "all three souls are retired from ECS")
        local counts = {}
        for _, name in ipairs(game.cues) do counts[name] = (counts[name] or 0) + 1 end
        for _, entry in ipairs(Cutscene.cues) do
            truthy(counts[entry[2]], "missing cue " .. entry[2])
        end
        truthy(counts.blade_slash == 3 and counts.soul_shatter == 3)
        truthy(counts.intro == 1 and counts.blade_draw == 1)
        truthy(counts.hostile == 1, "one dread swell when the marks pop")
        truthy(counts.step == #Cutscene.footfalls(), "one soft boot per footfall")
        local total = #game.cues
        Cutscene.update(game, 0.5)
        truthy(#game.cues == total, "ready state must not replay cues")
        truthy(game.lastCameraX == nil and game.lastCameraY == nil,
            "camera resets so the dialogue view uses the authored framing")
    end)

    register("skipping the cutscene needs the minimum beat and keeps the dialogue pending", function()
        local game = makeMockGame()
        truthy(Cutscene.skip(game) == false, "skip is ignored on the first frame")
        Cutscene.update(game, Cutscene.SKIP_AFTER + 0.05)
        truthy(game.storyIntro.phase == "dispatch")
        truthy(Cutscene.skip(game) == true)
        truthy(game.storyIntro.phase == "ready")
        truthy(game.storyIntro.dialogueT == 0)
        truthy(game.story.panel and game.story.panel.kind == "intro")
        truthy(Cutscene.skip(game) == false, "skipping twice is harmless")
    end)

    register("enter or space can skip the choreography but never dismiss the intro panel", function()
        local game = {
            storyIntro = {phase = "dispatch", elapsed = 0.5, duration = Cutscene.DURATION},
            story = {panel = {kind = "intro", selected = 1, choices = {{id = "continue"}}}},
            skipped = 0,
        }
        function game:skipStoryIntro() self.skipped = self.skipped + 1 end
        local chosen = 0
        function game:chooseStory() chosen = chosen + 1 end
        Controls.attach(game)
        game:handleStoryPanelKey("w")
        game:handleStoryPanelKey("enter")
        truthy(game.skipped == 1 and chosen == 0)
        game:handleStoryPanelKey("space")
        truthy(game.skipped == 2 and chosen == 0)
        game.storyIntro.phase = "ready"
        game:handleStoryPanelKey("enter")
        truthy(game.skipped == 2 and chosen == 1,
            "once the dialogue is up, Enter advances the story")
    end)

    register("intro dialogue accepts a click anywhere and still reaches survivor selection", function()
        local story = Prologue.create()
        truthy(story.panel.kind == "intro")
        local game = {
            story = story,
            storyIntro = {phase = "ready", elapsed = Cutscene.DURATION, duration = Cutscene.DURATION, dialogueT = 2},
        }
        local kind, index = StoryLayout.hitTest(game, 120, 120)
        truthy(kind == "choice" and index == 1, "clicking the scene continues the intro")
        kind, index = StoryLayout.hitTest(game, 1280, 720)
        truthy(kind == "choice" and index == 1)
        story:choose(index)
        truthy(story.panel.kind == "selection")
        truthy(story.panel.sourceQuote == "You, what's your name, lad?")

        game.storyIntro.phase = "dispatch"
        truthy(next(StoryLayout.controls(game)) == nil,
            "controls stay hidden while the cutscene is playing")
    end)

    register("the dialogue ignores stray clicks right after the hand-off, then accepts them", function()
        local game = {
            storyIntro = {phase = "ready", dialogueT = 0.05},
            story = {panel = {kind = "intro", selected = 1, choices = {{id = "continue"}}}},
            chosen = 0,
        }
        function game:chooseStory() self.chosen = self.chosen + 1; return true end
        Controls.attach(game)
        truthy(game:storyPanelMouse("choice", 1) == false and game.chosen == 0,
            "a leftover click from skipping must not skip the line")
        game:handleStoryPanelKey("enter")
        truthy(game.chosen == 0, "the same lock covers Enter")
        game.storyIntro.dialogueT = 0.5
        truthy(game:storyPanelMouse("choice", 1) == true and game.chosen == 1,
            "after the guard window the click continues the dialogue")
    end)
end

return addTests
