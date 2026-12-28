-- Offline playback for authored game audio. Missing assets or an unavailable
-- LÖVE audio backend are harmless; gameplay never depends on audio.
local Audio = {}

local FX_ROOT = "assets/audio/fx/"
local VOICE_ROOT = "assets/audio/voice/"
local VOICE_GAIN = 0 -- Keep playback timing while dialogue is muted.
local AMBIENCE_GAIN = 0.18
local MISSING = {}

-- Keep the original procedural clip mix levels. Newly authored one-shots use
-- a restrained common level; ambience and voices have their own mix targets.
local FX = {
    howl = {gain = 0.56, voices = 3}, claw = {gain = 0.40, voices = 3},
    pounce = {gain = 0.40, voices = 3}, distant = {gain = 0.31, voices = 2},
    fire = {gain = 0.30, voices = 3}, hammer = {gain = 0.35, voices = 3},
    page = {gain = 0.36, voices = 2}, timber = {gain = 0.31, voices = 2},
    reward = {gain = 0.24, voices = 2}, depart = {gain = 0.22, voices = 2},
    intro = {gain = 0.20, voices = 2}, step = {gain = 0.16, voices = 3},
    hostile = {gain = 0.32, voices = 2}, blade_draw = {gain = 0.34, voices = 3},
    blade_slash = {gain = 0.42, voices = 3}, soul_shatter = {gain = 0.38, voices = 4},
    hit = {gain = 0.40, voices = 3}, miss = {gain = 0.30, voices = 2},
    bow = {gain = 0.40, voices = 2}, shield = {gain = 0.40, voices = 2},
    heal = {gain = 0.40, voices = 2}, fireball = {gain = 0.40, voices = 2},
    dash = {gain = 0.40, voices = 2}, heavy = {gain = 0.40, voices = 2},
    drink = {gain = 0.40, voices = 2}, loot = {gain = 0.40, voices = 2},
    equip = {gain = 0.40, voices = 2}, death = {gain = 0.40, voices = 2},
    door = {gain = 0.40, voices = 2},
    fire_bed = {gain = AMBIENCE_GAIN, loop = true},
    forest_bed = {gain = AMBIENCE_GAIN, loop = true},
    church_bed = {gain = AMBIENCE_GAIN, loop = true},
    village_bed = {gain = AMBIENCE_GAIN, loop = true},
}

local FX_CUES = {
    "howl", "claw", "pounce", "distant", "fire", "hammer", "page", "timber",
    "reward", "depart", "intro", "step", "hostile", "blade_draw", "blade_slash",
    "soul_shatter", "hit", "miss", "bow", "shield", "heal", "fireball", "dash",
    "heavy", "drink", "loot", "equip", "death", "door", "fire_bed", "forest_bed",
    "church_bed", "village_bed",
}

local function call(object, method, ...)
    if object == nil then return false end
    local ok, result = pcall(function(...) return object[method](object, ...) end, ...)
    return ok, result
end

local function newSource(loveApi, path)
    local audio = loveApi and loveApi.audio
    if type(audio) ~= "table" or type(audio.newSource) ~= "function" then return nil end
    local ok, source = pcall(audio.newSource, path, "static")
    if ok and source then return source end
    return nil
end

local function makeEntry(loveApi, path, spec)
    local first = newSource(loveApi, path)
    if not first then return nil end
    local sources = {first}
    for _ = 2, (spec.voices or 1) do
        local ok, clone = call(first, "clone")
        if not ok or not clone then clone = newSource(loveApi, path) end
        if clone then sources[#sources + 1] = clone end
    end
    for _, source in ipairs(sources) do
        if spec.loop then call(source, "setLooping", true) end
    end
    return {sources = sources, cursor = 0, spec = spec}
end

local function isPhysical(data)
    return data.damageType == "physical" or data.damageType == "Physical"
end

local function voiceForPanel(story)
    local panel = type(story) == "table" and story.panel or nil
    local context = panel and panel.context
    if type(context) ~= "string" then return nil end

    if context == "intro_call" or context == "survivor_selection" or context == "omi_offer"
        or context == "omi_answer" or context == "omi_answer_short" or context == "omi_village"
        or context == "omi_village_short" or context == "depart_confirm"
        or context == "church_omi" or context == "church_met" or context == "elder_request"
        or context == "elder_followup" or context == "elder_scripture"
        or context == "smith_idle" or context == "smith_referral" or context == "smith_shop"
        or context == "smith_forge_refusal" or context == "carpenter_request"
        or context == "carpenter_timber_offer" or context == "carpenter_news_offer"
        or context == "carpenter_news_confirm" or context == "carpenter_paid"
        or context == "carpenter_news_paid" or context == "carpenter_building"
        or context == "carpenter_reported" or context == "axe_referred" then
        -- Contexts that have no branch-specific recording retain their own ID.
    else
        return nil
    end

    if context == "omi_village" then
        return story.omiAsked and "omi_village_short" or "omi_village"
    elseif context == "omi_answer" or context == "omi_answer_short" then
        return context
    elseif context == "church_omi" or context == "church_met" then
        local prefix = context
        if story.building then return prefix .. "_building" end
        if story.reportType == "timber" then return prefix .. "_timber" end
        if story.reportType == "news" then return prefix .. "_news" end
        return prefix
    elseif context == "elder_followup" then
        if story.building then return "elder_followup_building" end
        if story.reportType == "timber" then return "elder_followup_timber" end
        if story.reportType == "news" then return "elder_followup_news" end
        if story.jobStatus == "requested" then return "elder_followup_requested" end
        if story.jobStatus == "marked" or story.jobStatus == "at_site" then
            return "elder_followup_marked"
        end
        return "elder_followup"
    elseif context == "carpenter_request" then
        if story.jobStatus == "marked" or story.jobStatus == "at_site" then
            return "carpenter_request_marked"
        end
    elseif context == "carpenter_news_confirm" then
        local portrait = panel.portrait == "guard" and "guard" or "sword"
        return portrait .. "_report" .. (story.wolfTrailKnown and "_claw" or "")
    elseif context == "carpenter_building" or context == "carpenter_reported" then
        if story.reportType == "timber" then return "carpenter_timber" end
    end
    return context
end

local function abilityCue(abilityId)
    if type(abilityId) ~= "string" then return nil end
    local id = abilityId:lower()
    if id:find("howl", 1, true) then return "howl" end
    if id:find("claw", 1, true) then return "claw" end
    if id:find("bow", 1, true) then return "bow" end
    if id:find("fireball", 1, true) then return "fireball" end
    if id:find("heavy", 1, true) then return "heavy" end
    if id:find("pounce", 1, true) then return "pounce" end
    if id:find("lunge", 1, true) or id:find("dash", 1, true) then return "dash" end
    return nil
end

function Audio.create()
    local loveApi = rawget(_G, "love")
    if type(loveApi) ~= "table" then loveApi = nil end
    local self = {
        voices = {},
        loops = {},
        voiceCache = {},
        loopLevels = {},
        voicePanel = nil,
        voiceStartedPanel = nil,
        voiceId = nil,
        activeVoice = nil,
        introVoice = nil,
        ready = false,
        lastHammerBeat = nil,
        hammerActive = false,
        forestActive = false,
        distantRemaining = 0,
        boundEvents = nil,
    }

    if loveApi then
        for _, name in ipairs(FX_CUES) do
            local spec = FX[name]
            local entry = makeEntry(loveApi, FX_ROOT .. name .. ".ogg", spec)
            if entry then
                self.voices[name] = entry
                if spec.loop then self.loops[name] = entry end
            end
        end
    end
    self.ready = self.voices.intro ~= nil and self.voices.howl ~= nil
        and self.voices.fire_bed ~= nil

    function self:play(name, options)
        local entry = self.voices[name]
        if not entry then return false end
        local multiplier, absoluteGain, pitch = 1, nil, nil
        if type(options) == "number" then
            multiplier = options
        elseif type(options) == "table" then
            absoluteGain = options.gain
            pitch = options.pitch
        end
        entry.cursor = entry.cursor % #entry.sources + 1
        local source = entry.sources[entry.cursor]
        call(source, "stop")
        local gain = type(absoluteGain) == "number" and absoluteGain
            or entry.spec.gain * multiplier
        call(source, "setVolume", math.max(0, math.min(1, gain)))
        if type(pitch) == "number" then call(source, "setPitch", pitch) end
        local ok = call(source, "play")
        return ok
    end

    function self:playVoice(id)
        if type(id) ~= "string" or not id:match("^[%w_%-]+$") then return false end
        local entry = self.voiceCache[id]
        if entry == MISSING then return false end
        if not entry then
            entry = makeEntry(loveApi, VOICE_ROOT .. id .. ".ogg", {gain = VOICE_GAIN, voices = 1})
            self.voiceCache[id] = entry or MISSING
            if not entry then return false end
        end
        if self.activeVoice then call(self.activeVoice, "stop") end
        local source = entry.sources[1]
        call(source, "stop")
        call(source, "setVolume", VOICE_GAIN)
        call(source, "setPitch", 1)
        self.activeVoice = source
        return call(source, "play")
    end

    local function stopVoice()
        if self.activeVoice then call(self.activeVoice, "stop") end
        if self.activeVoice == self.introVoice then self.introVoice = nil end
        self.activeVoice = nil
    end

    local function updateVoice(game)
        local story = type(game) == "table" and game.story or nil
        local panel = story and story.panel or nil
        if panel ~= self.voicePanel then
            local nextId = panel and voiceForPanel(story) or nil
            local sameLine = panel and self.voicePanel
                and panel.context == self.voicePanel.context
                and self.voiceStartedPanel == self.voicePanel
                and nextId == self.voiceId
            if not sameLine then stopVoice() end
            self.voicePanel = panel
            self.voiceStartedPanel = sameLine and panel or nil
            self.voiceId = sameLine and nextId or nil
        end
        if not panel or self.voiceStartedPanel == panel then return end
        local context = panel.context
        if context == "intro_call" then
            local phase = game.storyIntro and game.storyIntro.phase
            if phase ~= "ready" then return end
        end
        local id = self.voiceId or voiceForPanel(story)
        self.voiceStartedPanel = panel
        self.voiceId = id
        if id then
            local started = self:playVoice(id)
            if started and id == "intro_call" then self.introVoice = self.activeVoice end
        end
    end

    local function isIntroVoicePlaying()
        if not self.introVoice then return false end
        local ok, playing = call(self.introVoice, "isPlaying")
        if ok and playing then return true end
        self.introVoice = nil
        return false
    end

    local function setLoop(name, target, dt)
        local entry = self.loops[name]
        if not entry then return end
        local source = entry.sources[1]
        target = math.max(0, math.min(1, target or 0))
        local current = self.loopLevels[name] or 0
        local fadeTime = target > current and 0.85 or 0.65
        local change = math.max(0, dt or 0) / fadeTime
        if target > current then current = math.min(target, current + change)
        else current = math.max(target, current - change) end
        self.loopLevels[name] = current
        call(source, "setVolume", entry.spec.gain * current)
        if target <= 0.001 and current <= 0.001 then
            call(source, "stop")
            return
        end
        local ok, playing = call(source, "isPlaying")
        if not ok or not playing then
            call(source, "setVolume", 0)
            call(source, "play")
            call(source, "setVolume", entry.spec.gain * current)
        end
    end

    function self:attach(game)
        local events = game and game.events
        if type(events) ~= "table" or type(events.on) ~= "function" then return false end
        if self.boundEvents == events then return true end
        self.boundEvents = events

        events:on("DamageDealt", function(data)
            if type(data) == "table" and isPhysical(data) and not data.isDot
                and not data.isSecondary and not data.isCollision then
                self:play("hit")
            end
        end)
        events:on("AttackMissed", function(data)
            if type(data) == "table" and not data.isSecondary then self:play("miss") end
        end)
        events:on("AttackBlocked", function(data)
            if type(data) == "table" and not data.isSecondary then self:play("shield") end
        end)
        events:on("HealingApplied", function(data)
            if type(data) == "table" and (data.amount or data.actualHeal or 0) > 0
                and data.effectId ~= "heal_potion" then
                self:play("heal")
            end
        end)
        events:on("BuffAdded", function(data)
            if type(data) == "table" and data.buffId == "shield" then self:play("shield") end
        end)
        events:on("AbilityUsed", function(data)
            local cue = type(data) == "table" and abilityCue(data.abilityId) or nil
            if cue then self:play(cue) end
        end)
        events:on("ItemUsed", function(data)
            if type(data) == "table" and type(data.itemId) == "string"
                and data.itemId:find("potion", 1, true) then
                self:play("drink")
            end
        end)
        events:on("PickupSucceeded", function() self:play("loot") end)
        events:on("ItemEquipped", function() self:play("equip") end)
        events:on("EntityDied", function() self:play("death") end)
        return true
    end

    function self:update(game, dt)
        dt = type(dt) == "number" and math.max(0, dt) or 0
        updateVoice(game)
        local story = type(game) == "table" and game.story or nil
        local area = story and story.area
        local scene = type(game) == "table" and game.storyScene or nil
        local fireTarget, villageTarget, churchTarget, forestTarget = 0, 0, 0, 0

        if area == "village" then
            villageTarget = 1
            if story.phase == "camp" then
                local fire = nil
                for _, object in ipairs(scene and scene.objects or {}) do
                    if object.id == "fire" then fire = object; break end
                end
                local px, py
                if game.world and game.world.getComponent and game.playerId then
                    local position = game.world:getComponent(game.playerId, "Position")
                    if position then px, py = position.x, position.y end
                end
                local d
                if px and py then
                    local dx, dy = px - (fire and fire.x or 19), py - (fire and fire.y or 12)
                    d = math.sqrt(dx * dx + dy * dy)
                end
                local attenuation = d and math.max(0, math.min(1, (17 - math.max(0, d - 1)) / 17)) or 0.7
                fireTarget = attenuation
            end
        elseif area == "church" then
            churchTarget = 1
        end
        local roadToForest = area == "convoy" or area == "forest"
        if roadToForest then forestTarget = 1 end
        local openingDispatch = game and game.storyIntro
            and game.storyIntro.phase == "dispatch"
        if openingDispatch or isIntroVoicePlaying() then
            fireTarget, villageTarget, churchTarget, forestTarget = 0, 0, 0, 0
        end
        setLoop("village_bed", villageTarget, dt)
        setLoop("church_bed", churchTarget, dt)
        setLoop("fire_bed", fireTarget, dt)
        setLoop("forest_bed", forestTarget, dt)

        local worksite = area == "village" and story.building == true
        if worksite then
            local clock = type(game.storyClock) == "number" and math.max(0, game.storyClock) or nil
            if clock then
                local beat = math.floor((clock + 1e-6) / 1.25)
                local phase = clock - beat * 1.25
                if self.lastHammerBeat == nil then
                    if phase <= dt + 0.025 then self:play("hammer") end
                    self.lastHammerBeat = beat
                elseif beat > self.lastHammerBeat then
                    self:play("hammer")
                    self.lastHammerBeat = beat
                elseif beat < self.lastHammerBeat then
                    self.lastHammerBeat = beat
                end
            end
            self.hammerActive = true
        else
            self.hammerActive = false
            self.lastHammerBeat = nil
        end

        local visibleBoss = type(game) == "table" and game.visibleBoss ~= nil
            and game.visibleBoss ~= false
        local defeatedBoss = type(game) == "table" and game.bossDefeated == true
        local wolfAllowed = roadToForest and not visibleBoss and not defeatedBoss
        if wolfAllowed then
            if not self.forestActive then self.distantRemaining = 4.5 end
            self.forestActive = true
            self.distantRemaining = self.distantRemaining - dt
            if self.distantRemaining <= 0 then
                self:play("distant", 0.72)
                self.distantRemaining = 29
            end
        else
            self.forestActive = false
            self.distantRemaining = 0
        end
    end

    function self:stopTransient()
        for name, entry in pairs(self.voices) do
            if not entry.spec.loop then
                for _, source in ipairs(entry.sources) do call(source, "stop") end
            end
        end
        stopVoice()
    end

    function self:stop()
        for _, entry in pairs(self.voices) do
            for _, source in ipairs(entry.sources) do call(source, "stop") end
        end
        for _, entry in pairs(self.voiceCache) do
            if entry ~= MISSING then
                for _, source in ipairs(entry.sources) do call(source, "stop") end
            end
        end
        stopVoice()
        self.lastHammerBeat = nil
        self.hammerActive = false
        self.forestActive = false
        self.distantRemaining = 0
        self.loopLevels = {}
        self.voicePanel = nil
        self.voiceStartedPanel = nil
        self.voiceId = nil
        self.introVoice = nil
    end

    return self
end

Audio.CUES = FX_CUES
Audio.VOICE_GAIN = VOICE_GAIN
Audio.AMBIENCE_GAIN = AMBIENCE_GAIN
Audio.voiceForPanel = voiceForPanel
return Audio
