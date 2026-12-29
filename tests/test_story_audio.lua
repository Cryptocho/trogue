local Audio = require("src.story.audio")
local IntroCutscene = require("src.story.intro_cutscene")
local Prologue = require("src.story.prologue")

local function makeMockLove(options)
    options = options or {}
    local created = {sources = {}, requests = {}}
    local audio = {}

    local function makeSource(path)
        local source = {path = path, plays = 0, stops = 0, volume = 0, pitch = 1,
            looping = false, playing = false}
        function source:clone() return makeSource(self.path) end
        function source:setLooping(value) self.looping = value end
        function source:setVolume(value) self.volume = value end
        function source:setPitch(value) self.pitch = value end
        function source:play() self.playing = true; self.plays = self.plays + 1 end
        function source:stop() self.playing = false; self.stops = self.stops + 1 end
        function source:isPlaying() return self.playing end
        created.sources[#created.sources + 1] = source
        return source
    end

    function audio.newSource(path, sourceType)
        assert(type(path) == "string" and path:match("%.ogg$"), "playback must use an OGG asset path")
        assert(sourceType == "static", "short sound assets should load as static sources")
        created.requests[#created.requests + 1] = path
        if options.missing and options.missing(path) then error("asset not found") end
        return makeSource(path)
    end
    return {audio = audio}, created
end

local function withLove(value, run)
    local oldLove = rawget(_G, "love")
    _G.love = value
    local ok, err = pcall(run)
    _G.love = oldLove
    if not ok then error(err, 0) end
end

local function count(created, path, field)
    local total = 0
    for _, source in ipairs(created.sources) do
        if source.path == path then total = total + (source[field] or 0) end
    end
    return total
end

local function sourceFor(created, path)
    local match
    for _, source in ipairs(created.sources) do
        if source.path == path then
            match = match or source
            if source.plays > 0 then match = source end
        end
    end
    return match
end

local function makeEvents()
    local handlers = {}
    return {
        handlers = handlers,
        on = function(self, name, callback)
            handlers[name] = handlers[name] or {}
            handlers[name][#handlers[name] + 1] = callback
        end,
        emit = function(self, name, data)
            for _, callback in ipairs(handlers[name] or {}) do callback(data or {}) end
        end,
    }
end

local function fx(name) return "assets/audio/fx/" .. name .. ".ogg" end
local function voice(name) return "assets/audio/voice/" .. name .. ".ogg" end

return function(register)
    register("story audio stays optional without an audio backend or individual assets", function()
        withLove(nil, function()
            local audio = Audio.create()
            assert(not audio.ready and not audio:play("intro"))
            assert(not audio:playVoice("intro_call"))
            audio:update({story = {area = "forest"}}, 20)
            audio:stop()
        end)
        local mock = makeMockLove({missing = function(path)
            return path == fx("intro") or path == voice("intro_call")
        end})
        withLove(mock, function()
            local audio = Audio.create()
            assert(not audio.ready and not audio:play("intro"))
            assert(audio:play("hit"), "one absent clip must not disable other loaded sounds")
            local panel = {context = "intro_call"}
            audio:update({story = {panel = panel}, storyIntro = {phase = "ready"}}, 0)
            audio:update({story = {panel = panel}, storyIntro = {phase = "ready"}}, 0)
            assert(not audio:playVoice("intro_call"), "missing voice should fail quietly")
            audio:stop()
        end)
    end)

    register("offline audio uses authored files, preserves FX mix and applies voice and environment levels", function()
        local mock, created = makeMockLove()
        withLove(mock, function()
            local audio = Audio.create()
            assert(audio.ready, "the primary offline audio sources should initialize")
            assert(count(created, fx("intro"), "plays") == 0)
            assert(audio:play("soul_shatter"))
            assert(sourceFor(created, fx("soul_shatter")).volume == 0.38,
                "legacy FX gain should be preserved")
            assert(audio:play("soul_shatter", {gain = 0.60, pitch = 0.86}))
            local hit = sourceFor(created, fx("soul_shatter"))
            assert(hit.volume == 0.60 and hit.pitch == 0.86,
                "the third opening contact has its authored absolute gain and pitch")
            assert(audio:playVoice("intro_call"))
            local spoken = sourceFor(created, voice("intro_call"))
            assert(spoken and spoken.volume == 0, "dialogue should be muted")

            local camp = {story = {area = "village", phase = "camp"}, storyScene = {
                objects = {{id = "fire", x = 19, y = 12}},
            }, playerId = 1, world = {getComponent = function() return {x = 19, y = 12} end}}
            audio:update(camp, 0.85)
            local villageBed = sourceFor(created, fx("village_bed"))
            local fireBed = sourceFor(created, fx("fire_bed"))
            assert(villageBed and villageBed.looping and villageBed.volume == 0.18)
            assert(fireBed and fireBed.looping and fireBed.volume == 0.18)
            audio:stop()
        end)
    end)

    register("voice variants follow panel context and a panel speaks once without overlap", function()
        assert(Audio.voiceForPanel({panel = {context = "church_omi"}, building = true})
            == "church_omi_building")
        assert(Audio.voiceForPanel({panel = {context = "church_met"}, timber = {reportType = "timber"}})
            == "church_met_timber")
        assert(Audio.voiceForPanel({panel = {context = "elder_followup"}}) == "elder_followup")
        assert(Audio.voiceForPanel({panel = {context = "elder_followup"}, timber = {reportType = "news"}})
            == "elder_followup_news")
        assert(Audio.voiceForPanel({panel = {context = "elder_followup"}, timber = {jobStatus = "marked"}})
            == "elder_followup_marked")
        assert(Audio.voiceForPanel({panel = {context = "carpenter_request"}, timber = {jobStatus = "marked"}})
            == "carpenter_request_marked")
        assert(Audio.voiceForPanel({panel = {context = "carpenter_news_confirm", portrait = "guard"},
            wolfTrailKnown = true}) == "guard_report_claw")
        assert(Audio.voiceForPanel({panel = {context = "carpenter_reported"}, timber = {reportType = "timber"}})
            == "carpenter_timber")
        assert(Audio.voiceForPanel({panel = {context = "omi_answer_short"}}) == "omi_answer_short")
        assert(Audio.voiceForPanel({panel = {context = "elder_scripture"}}) == "elder_scripture")
        assert(Audio.voiceForPanel({panel = {context = "smith_shop"}}) == "smith_shop")
        assert(Audio.voiceForPanel({panel = {context = "journal"}}) == nil)

        local scripture = Prologue.create()
        scripture.panel = nil
        scripture.timber.jobStatus = "requested"
        scripture.wolfTrailKnown = true
        assert(scripture:interact("elder") == nil)
        assert(scripture.panel.context == "elder_scripture")
        assert(Audio.voiceForPanel(scripture) == "elder_scripture",
            "the wolf-trail elder branch must reach its standalone recording")

        local mock, created = makeMockLove()
        withLove(mock, function()
            local audio = Audio.create()
            local first = {context = "intro_call"}
            local game = {story = {panel = first}, storyIntro = {phase = "dispatch"}}
            audio:update(game, 0)
            assert(count(created, voice("intro_call"), "plays") == 0,
                "the opening call is withheld until the choreography is ready")
            game.storyIntro.phase = "ready"
            audio:update(game, 0)
            audio:update(game, 0)
            assert(count(created, voice("intro_call"), "plays") == 1)
            game.story.panel = {context = "intro_call"}
            audio:update(game, 0)
            assert(count(created, voice("intro_call"), "plays") == 1,
                "rebuilding the same dialogue panel must not replay its voice")

            local second = {context = "omi_village"}
            game.story = {panel = second, omiAsked = true}
            audio:update(game, 0)
            audio:update(game, 0)
            assert(count(created, voice("omi_village_short"), "plays") == 1)
            assert(not sourceFor(created, voice("intro_call")).playing,
                "a new panel stops any prior voice before it starts")
            audio:stop()
        end)
    end)

    register("opening silence suppresses ambience through intro_call, then restores the current area's bed", function()
        local mock, created = makeMockLove()
        withLove(mock, function()
            local audio = Audio.create()
            local game = {
                story = {area = "village", phase = "intro", panel = {context = "intro_call"}},
                storyIntro = {phase = "dispatch"},
            }
            audio:update(game, 0.85)
            assert(count(created, fx("village_bed"), "plays") == 0,
                "no village ambience should overlap the opening choreography")

            game.storyIntro.phase = "ready"
            audio:update(game, 0)
            assert(count(created, voice("intro_call"), "plays") == 1)
            game.story.area = "church"
            audio:update(game, 2)
            assert(count(created, fx("church_bed"), "plays") == 0,
                "a travel/area change cannot start a bed over the call")

            sourceFor(created, voice("intro_call")).playing = false
            audio:update(game, 0.85)
            assert(count(created, fx("village_bed"), "plays") == 0)
            local church = sourceFor(created, fx("church_bed"))
            assert(church and church.looping and church.volume == 0.18,
                "the current area's ambience fades back in after the call ends")
            audio:stop()
        end)
    end)

    register("skipping and restarting stop stale transient sound", function()
        local mock, created = makeMockLove()
        withLove(mock, function()
            local audio = Audio.create()
            local panel = {context = "intro_call"}
            local game = {story = {panel = panel}, storyIntro = {phase = "dispatch", elapsed = 0.5},
                storyAudio = audio}
            assert(audio:play("intro"))
            assert(audio:playVoice("intro_call"))
            assert(IntroCutscene.skip(game))
            assert(not sourceFor(created, fx("intro")).playing)
            assert(not sourceFor(created, voice("intro_call")).playing)

            assert(audio:play("hit"))
            assert(audio:playVoice("omi_offer"))
            audio:stop()
            assert(not sourceFor(created, fx("hit")).playing)
            assert(not sourceFor(created, voice("omi_offer")).playing)
        end)
    end)

    register("combat, ability, inventory and death events trigger their FX once", function()
        local mock, created = makeMockLove()
        withLove(mock, function()
            local audio = Audio.create()
            local events = makeEvents()
            local game = {events = events}
            assert(audio:attach(game) and audio:attach(game))
            events:emit("DamageDealt", {damageType = "physical", actualDamage = 4})
            events:emit("DamageDealt", {damageType = "fire", actualDamage = 4})
            events:emit("DamageDealt", {damageType = "physical", isSecondary = true})
            events:emit("AttackMissed", {})
            events:emit("AttackMissed", {isSecondary = true})
            events:emit("AttackBlocked", {})
            events:emit("HealingApplied", {amount = 3, effectId = "heal_minor"})
            events:emit("HealingApplied", {amount = 8, effectId = "heal_potion"})
            events:emit("BuffAdded", {buffId = "shield"})
            events:emit("AbilityUsed", {abilityId = "fireball"})
            events:emit("AbilityUsed", {abilityId = "bandit_bow_shot"})
            events:emit("AbilityUsed", {abilityId = "gs_heavy_cleave"})
            events:emit("AbilityUsed", {abilityId = "gs_lunge"})
            events:emit("AbilityUsed", {abilityId = "wolf_howl"})
            events:emit("AbilityUsed", {abilityId = "wolf_claw"})
            events:emit("ItemUsed", {itemId = "consumable_health_potion"})
            events:emit("PickupSucceeded", {})
            events:emit("ItemEquipped", {})
            events:emit("EntityDied", {})
            assert(count(created, fx("hit"), "plays") == 1)
            assert(count(created, fx("miss"), "plays") == 1)
            assert(count(created, fx("shield"), "plays") == 2)
            assert(count(created, fx("heal"), "plays") == 1)
            assert(count(created, fx("fireball"), "plays") == 1)
            assert(count(created, fx("bow"), "plays") == 1)
            assert(count(created, fx("heavy"), "plays") == 1)
            assert(count(created, fx("dash"), "plays") == 1)
            assert(count(created, fx("howl"), "plays") == 1)
            assert(count(created, fx("claw"), "plays") == 1)
            assert(count(created, fx("drink"), "plays") == 1)
            assert(count(created, fx("loot"), "plays") == 1)
            assert(count(created, fx("equip"), "plays") == 1)
            assert(count(created, fx("death"), "plays") == 1)
        end)
    end)

    register("ambience, worksite contacts and distant wolf cues follow world state", function()
        local mock, created = makeMockLove()
        withLove(mock, function()
            local audio = Audio.create()
            local game = {
                story = {area = "village", phase = "camp", building = true},
                storyClock = 0.016,
                storyScene = {objects = {{id = "fire", x = 19, y = 12}}},
                world = {getComponent = function() return {x = 19, y = 12} end},
                playerId = 1,
            }
            audio:update(game, 0.016)
            assert(count(created, fx("hammer"), "plays") == 1,
                "the opening construction contact should be retained")
            game.storyClock = 1.25
            audio:update(game, 0.016)
            assert(count(created, fx("hammer"), "plays") == 2)
            game.story.building = false
            game.story.area = "convoy"
            audio:update(game, 0)
            audio:update(game, 4.5)
            assert(count(created, fx("distant"), "plays") == 1)
            assert(sourceFor(created, fx("forest_bed")).looping)
            game.visibleBoss = 42
            audio:update(game, 30)
            assert(count(created, fx("distant"), "plays") == 1,
                "a visible boss silences the distant wolf cue")
            game.visibleBoss = nil
            game.bossDefeated = true
            game.story.wolfDefeated = false
            audio:update(game, 4.5)
            assert(count(created, fx("distant"), "plays") == 2,
                "defeating a different boss must not silence the wolf")
            game.bossDefeated = false
            game.story.wolfDefeated = true
            audio:update(game, 30)
            assert(count(created, fx("distant"), "plays") == 2,
                "defeating the wolf silences the distant cue")
            game.story.area = "church"
            audio:update(game, 1)
            assert(sourceFor(created, fx("church_bed")).looping)
            audio:stop()
        end)
    end)
end
