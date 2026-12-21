-- Original, offline procedural sound design for the Thorsby prologue.
-- All signals are synthesized locally; no external audio files or services are used.
local Audio = {}

local SAMPLE_RATE = 22050
local TAU = math.pi * 2
local HAMMER_PERIOD = 1.25
local EPSILON = 1e-6

local CLIPS = {
    howl       = {duration = 2.65, gain = 0.56, voices = 3},
    claw       = {duration = 0.42, gain = 0.40, voices = 3},
    pounce     = {duration = 0.72, gain = 0.40, voices = 3},
    distant    = {duration = 3.15, gain = 0.31, voices = 2, pan = 0.52},
    fire       = {duration = 0.42, gain = 0.30, voices = 3},
    hammer     = {duration = 0.34, gain = 0.35, voices = 3},
    page       = {duration = 0.52, gain = 0.36, voices = 2},
    timber     = {duration = 0.68, gain = 0.31, voices = 2},
    reward     = {duration = 0.92, gain = 0.24, voices = 2},
    depart     = {duration = 1.45, gain = 0.22, voices = 2},
    intro      = {duration = 0.72, gain = 0.20, voices = 2},
    step       = {duration = 0.16, gain = 0.16, voices = 3},
    hostile    = {duration = 0.92, gain = 0.32, voices = 2},
    blade_draw = {duration = 0.42, gain = 0.34, voices = 3},
    blade_slash = {duration = 0.40, gain = 0.42, voices = 3},
    soul_shatter = {duration = 0.95, gain = 0.38, voices = 4},
    fire_bed   = {duration = 5.0, gain = 0.34, voices = 1, loop = true},
    forest_bed = {duration = 8.0, gain = 0.29, voices = 1, loop = true},
}

local function clamp(value, low, high)
    if value < low then return low end
    if value > high then return high end
    return value
end

local function fadeIn(t, length)
    if length <= 0 then return 1 end
    return clamp(t / length, 0, 1)
end

local function fadeOut(t, duration, length)
    if length <= 0 then return 1 end
    return clamp((duration - t) / length, 0, 1)
end

local function envelope(t, duration, attack, release)
    return math.min(fadeIn(t, attack), fadeOut(t, duration, release))
end

local function makeNoise(duration, rate, seed, looping)
    local count = math.max(2, math.ceil(duration * rate))
    local values = {}
    local state = seed
    for i = 1, count do
        state = (state * 48271) % 2147483647
        values[i] = (state / 1073741823.5) - 1
    end
    return function(t)
        local position = clamp(t / duration, 0, 1) * count
        local base = math.floor(position)
        local fraction = position - base
        local first = base % count + 1
        local second = first % count + 1
        if not looping and base >= count then return values[count] end
        -- A smooth lattice keeps noise airy instead of digital and makes loops seam-safe.
        fraction = fraction * fraction * (3 - 2 * fraction)
        return values[first] * (1 - fraction) + values[second] * fraction
    end
end

local function wolfVoice(t, duration, noiseLow, noiseMid)
    if t < 0 or t >= duration then return 0 end
    local u = t / duration
    -- A breathy, slightly rough fundamental rises into a hollow call and falls away.
    local cycles = 258 * t + (306 * duration / math.pi) * (1 - math.cos(math.pi * u))
        - 31 * duration * u * u
    local phase = TAU * cycles
    local vibrato = 0.035 * math.sin(TAU * 5.2 * t)
    local voice = math.sin(phase + vibrato)
        + 0.27 * math.sin(2 * phase + 0.31)
        + 0.09 * math.sin(3 * phase + 0.8)
    local breath = noiseLow(t) * 0.07 + noiseMid(t) * 0.06
    return (voice * 0.23 + breath) * envelope(t, duration, 0.26, 0.52)
end

local function render(name, t, duration, noiseLow, noiseMid, noiseHigh)
    local e
    if name == "howl" then
        return wolfVoice(t, duration, noiseLow, noiseMid)
    elseif name == "distant" then
        -- Muffled, softened tail reflections place the clue across the eastern clearing.
        local voice = wolfVoice(t, duration - 0.24, noiseLow, noiseMid) * 0.54
            + wolfVoice(t - 0.12, duration - 0.24, noiseLow, noiseMid) * 0.20
            + wolfVoice(t - 0.25, duration - 0.24, noiseLow, noiseMid) * 0.10
        local lowWind = math.sin(TAU * 78 * t) * 0.026 + noiseLow(t) * 0.018
        return voice + lowWind * envelope(t, duration, 0.55, 0.7)
    elseif name == "claw" then
        e = math.exp(-11 * t) * fadeOut(t, duration, 0.14)
        local scrape = noiseMid(t) * 0.06 + noiseHigh(t) * (t < 0.29 and 0.13 or 0.025)
        return e * (0.19 * math.sin(TAU * (145 * t - 62 * t * t)) + scrape)
    elseif name == "pounce" then
        local travel = clamp(t / 0.48, 0, 1)
        local rush = (noiseMid(t) * 0.055 + noiseHigh(t) * 0.035) * math.sin(math.pi * travel)
            + 0.055 * math.sin(TAU * (210 * t - 95 * t * t)) * (1 - travel)
        local landingTime = t - 0.43
        local landing = 0
        if landingTime >= 0 then
            landing = math.exp(-18 * landingTime) * (0.22 * math.sin(TAU * 78 * landingTime)
                + 0.09 * math.sin(TAU * 410 * landingTime))
        end
        return rush + landing
    elseif name == "fire" then
        local crack = math.exp(-13 * t) * (noiseMid(t) * 0.055 + noiseHigh(t) * 0.15
            + 0.085 * math.sin(TAU * (340 * t + 210 * t * t)))
        local tinyPop = math.exp(-42 * math.max(0, t - 0.19)) * 0.045
            * math.sin(TAU * 720 * t)
        return (crack + tinyPop) * fadeOut(t, duration, 0.08)
    elseif name == "hammer" then
        -- Short wooden impact with a restrained iron resonance; attack begins at contact.
        local decay = math.exp(-16 * t) * fadeOut(t, duration, 0.04)
        return decay * (0.18 * math.sin(TAU * 142 * t)
            + 0.08 * math.sin(TAU * 392 * t) + noiseMid(t) * 0.045 + noiseHigh(t) * 0.11)
    elseif name == "page" then
        e = envelope(t, duration, 0.035, 0.16)
        return e * (0.055 * noiseMid(t) + 0.145 * noiseHigh(t)
            + 0.035 * math.sin(TAU * 540 * t))
    elseif name == "timber" then
        e = math.exp(-7 * t) * fadeOut(t, duration, 0.18)
        local creak = math.sin(TAU * (96 * t - 35 * t * t)) * 0.12
        local thump = math.exp(-24 * math.max(0, t - 0.11)) * 0.08
            * math.sin(TAU * 118 * t)
        return e * (creak + noiseMid(t) * 0.04 + noiseHigh(t) * 0.045) + thump
    elseif name == "reward" or name == "depart" then
        local notes = name == "reward" and {440, 554, 659} or {392, 494, 587}
        local starts = name == "reward" and {0.02, 0.20, 0.38} or {0.06, 0.48, 0.91}
        local signal = 0
        for i, pitch in ipairs(notes) do
            local noteTime = t - starts[i]
            if noteTime >= 0 then
                local decay = math.exp(-(name == "reward" and 4.0 or 2.7) * noteTime)
                signal = signal + (0.12 / i) * decay
                    * (math.sin(TAU * pitch * noteTime)
                        + 0.18 * math.sin(TAU * pitch * 2 * noteTime))
            end
        end
        return signal * fadeOut(t, duration, 0.16)
    elseif name == "intro" then
        e = envelope(t, duration, 0.35, 0.55)
        local low = math.sin(TAU * (92 * t - 13 * t * t)) * 0.09
        local high = math.sin(TAU * 184 * t + 0.7) * 0.025
        return e * (low + high + noiseMid(t) * 0.025)
    elseif name == "step" then
        -- A soft boot on ash and gravel: short low thud with dry grit.
        local decay = math.exp(-24 * t) * fadeOut(t, duration, 0.05)
        local thud = math.sin(TAU * (118 * t - 38 * t * t)) * 0.15
        local grit = noiseMid(t) * 0.07 + noiseHigh(t) * 0.08 * math.exp(-40 * t)
        return (thud + grit) * decay
    elseif name == "hostile" then
        -- Dissonant swell when the shades mark Omius: a low growl under a
        -- beating minor-second pair and a rising breath of cold air.
        e = envelope(t, duration, 0.09, 0.5)
        local u = clamp(t / duration, 0, 1)
        local low = math.sin(TAU * (82 * t - 15 * t * t)) * 0.17
        local dread = (math.sin(TAU * 311 * t) + math.sin(TAU * 329 * t + 0.5)) * 0.055
            + math.sin(TAU * (622 * t + 40 * t * t) + 0.2) * 0.026 * u
        local breath = noiseHigh(t) * 0.075 * (0.35 + u)
        return e * (low + dread + breath + noiseMid(t) * 0.03)
    elseif name == "blade_draw" then
        -- Steel leaving the scabbard: a short bright scrape and a ringing edge.
        local ring = math.sin(TAU * 2480 * t) * 0.075
            + math.sin(TAU * 3720 * t + 0.6) * 0.045
            + math.sin(TAU * 5230 * t + 1.4) * 0.025
        local scrape = noiseHigh(t) * 0.13 * math.exp(-26 * t)
        return (ring * math.exp(-8 * t) + scrape) * fadeOut(t, duration, 0.16)
    elseif name == "blade_slash" then
        -- Fast airy cut with a thin falling ring.
        local p = clamp(t / duration, 0, 1)
        local swish = (noiseMid(t) * 0.10 + noiseHigh(t) * 0.17)
            * math.sin(math.pi * math.min(1, p * 1.08))
        local ring = math.sin(TAU * (1850 * t - 950 * t * t)) * 0.055 * math.exp(-10 * t)
        return (swish + ring) * fadeOut(t, duration, 0.12)
    elseif name == "soul_shatter" then
        -- Glassy shards scattering over a low thump and a fading whisper.
        local decay = math.exp(-4.6 * t) * fadeOut(t, duration, 0.25)
        local shards = math.sin(TAU * (3150 * t - 2500 * t * t)) * 0.062
            + math.sin(TAU * (4650 * t - 3500 * t * t) + 1.1) * 0.042
            + noiseHigh(t) * 0.11 * math.exp(-14 * t)
        local thump = math.exp(-16 * t) * 0.16 * math.sin(TAU * 72 * t)
        local whisper = math.sin(TAU * (520 * t - 180 * t * t)) * 0.045
            * envelope(t, duration, 0.04, 0.5)
        return decay * shards + thump + whisper
    elseif name == "fire_bed" then
        local slow = math.sin(TAU * 0.20 * t) * 0.018 + math.sin(TAU * 0.40 * t + 1.1) * 0.012
        local sparks = (noiseMid(t) * 0.038 + noiseHigh(t) * 0.042)
            * (0.55 + 0.45 * math.max(0, noiseLow(t)))
        local warmth = math.sin(TAU * 57 * t) * 0.018 + math.sin(TAU * 83 * t + 0.4) * 0.009
        return slow + noiseLow(t) * 0.014 + sparks + warmth
    elseif name == "forest_bed" then
        local swell = 0.5 + 0.5 * math.sin(TAU * 0.125 * t + 0.5)
        local wind = (math.sin(TAU * 63 * t) * 0.018 + math.sin(TAU * 91 * t + 1.7) * 0.014)
            * (0.55 + 0.45 * swell)
        local leaves = (noiseMid(t) * 0.028 + noiseHigh(t) * 0.016) * (0.45 + 0.55 * swell)
        local insects = math.sin(TAU * 1540 * t) * 0.0025 * (0.5 + 0.5 * math.sin(TAU * 0.25 * t))
        return wind + noiseLow(t) * 0.012 + leaves + insects
    end
    return 0
end

local function buildSoundData(sound, name, spec)
    local sampleCount = math.max(1, math.floor(spec.duration * SAMPLE_RATE))
    local data = sound.newSoundData(sampleCount, SAMPLE_RATE, 16, 2)
    local seed = 137 + #name * 941
    local noiseLow = makeNoise(spec.duration, 72, seed, spec.loop == true)
    local noiseMid = makeNoise(spec.duration, 1100, seed + 173, spec.loop == true)
    local noiseHigh = makeNoise(spec.duration, 6800, seed + 419, spec.loop == true)
    local pan = spec.pan or (name == "forest_bed" and -0.08 or 0)
    for index = 0, sampleCount - 1 do
        local t = index / SAMPLE_RATE
        local sample = clamp(render(name, t, spec.duration, noiseLow, noiseMid, noiseHigh), -0.78, 0.78)
        local left = clamp(sample * (1 - pan * 0.5), -0.78, 0.78)
        local right = clamp(sample * (1 + pan * 0.5), -0.78, 0.78)
        data:setSample(index, 1, left)
        data:setSample(index, 2, right)
    end
    return data
end

local function audioCall(object, method, ...)
    local kind = type(object)
    if kind ~= "table" and kind ~= "userdata" then return false end
    local fn = object[method]
    if type(fn) ~= "function" then return false end
    fn(object, ...)
    return true
end

local function makeVoices(loveApi, name, spec)
    local sound = loveApi.sound
    local audio = loveApi.audio
    if type(sound) ~= "table" or type(sound.newSoundData) ~= "function"
        or type(audio) ~= "table" or type(audio.newSource) ~= "function" then
        return nil
    end
    local data = buildSoundData(sound, name, spec)
    local voices = {}
    for index = 1, (spec.loop and 1 or spec.voices or 1) do
        local sourceOk, source = pcall(audio.newSource, data, "static")
        if sourceOk and source then
            audioCall(source, "setLooping", spec.loop == true)
            voices[#voices + 1] = source
        elseif index == 1 then
            return nil
        end
    end
    if #voices == 0 then return nil end
    return {voices = voices, cursor = 0, spec = spec}
end

local function distance(x1, y1, x2, y2)
    local dx, dy = x1 - x2, y1 - y2
    return math.sqrt(dx * dx + dy * dy)
end

local function attenuate(distanceValue, near, far)
    if not distanceValue then return 0.7 end
    return clamp((far - math.max(0, distanceValue - near)) / far, 0, 1)
end

local function playerPosition(game)
    if type(game) ~= "table" or type(game.world) ~= "table"
        or type(game.world.getComponent) ~= "function" or game.playerId == nil then
        return nil, nil
    end
    local position = game.world:getComponent(game.playerId, "Position")
    if type(position) == "table" and type(position.x) == "number" and type(position.y) == "number" then
        return position.x, position.y
    end
    return nil, nil
end

local function sceneObject(game, id)
    local scene = type(game) == "table" and game.storyScene or nil
    for _, object in ipairs(type(scene) == "table" and scene.objects or {}) do
        if object.id == id then return object end
    end
    return nil
end

local function isWorksiteActive(story)
    return story ~= nil and story.building == true
end

function Audio.create()
    local loveApi = rawget(_G, "love")
    if type(loveApi) ~= "table" then loveApi = nil end
    local self = {
        voices = {},
        loops = {},
        lastHammerBeat = nil,
        hammerActive = false,
        forestActive = false,
        distantRemaining = 0,
        loopLevels = {},
        ready = false,
    }

    -- A missing module/device is normal in headless tools; retain a harmless API.
    if loveApi then
        for name, spec in pairs(CLIPS) do
            local entry = makeVoices(loveApi, name, spec)
            if entry then
                self.voices[name] = entry
                if spec.loop then self.loops[name] = entry end
            end
        end
    end
    self.ready = self.voices.howl ~= nil and self.voices.hammer ~= nil
        and self.voices.fire_bed ~= nil

    local function play(name, multiplier)
        local entry = self.voices[name]
        if not entry then return false end
        entry.cursor = entry.cursor % #entry.voices + 1
        local source = entry.voices[entry.cursor]
        audioCall(source, "stop")
        audioCall(source, "setVolume", entry.spec.gain * (multiplier or 1))
        return audioCall(source, "play")
    end

    function self:play(name)
        if type(name) ~= "string" then return false end
        return play(name, 1)
    end

    local function setLoop(name, multiplier, dt)
        local entry = self.loops[name]
        if not entry then return end
        local source = entry.voices[1]
        local target = clamp(multiplier or 0, 0, 1)
        local current = self.loopLevels[name] or 0
        local fadeTime = target > current and 0.85 or 0.65
        local change = (dt or 0) / fadeTime
        if target > current then
            current = math.min(target, current + change)
        else
            current = math.max(target, current - change)
        end
        self.loopLevels[name] = current
        local volume = entry.spec.gain * current
        audioCall(source, "setVolume", volume)
        if target <= 0.001 and current <= 0.001 then
            audioCall(source, "stop")
            return
        end
        if not source:isPlaying() then
            audioCall(source, "setVolume", 0)
            audioCall(source, "play")
            audioCall(source, "setVolume", volume)
        end
    end

    function self:update(game, dt)
        dt = type(dt) == "number" and math.max(0, dt) or 0
        local story = type(game) == "table" and game.story or nil
        local area = story and story.area
        local scene = type(game) == "table" and game.storyScene or nil
        local px, py = playerPosition(game)

        local fireTarget = 0
        if area == "village" and story.phase == "camp" then
            local fire = sceneObject(game, "fire")
            local fx = fire and fire.x or 19
            local fy = fire and fire.y or 12
            local d = px and py and distance(px, py, fx, fy) or nil
            fireTarget = 0.72 * attenuate(d, 1, 17)
        end
        setLoop("fire_bed", fireTarget, dt)

        local roadToForest = area == "convoy" or area == "forest"
        local forestTarget = roadToForest and 0.82 or 0
        setLoop("forest_bed", forestTarget, dt)

        local worksite = area == "village" and isWorksiteActive(story)
        if worksite then
            local carpenter = sceneObject(game, "carpenter")
            local cx = carpenter and carpenter.x or 26
            local cy = carpenter and carpenter.y or 12
            local d = px and py and distance(px, py, cx, cy) or nil
            self.hammerVolume = 0.52 * attenuate(d, 2, 18)
            local clock = type(game.storyClock) == "number" and math.max(0, game.storyClock) or nil
            if clock then
                local beat = math.floor((clock + EPSILON) / HAMMER_PERIOD)
                local phase = clock - beat * HAMMER_PERIOD
                if self.lastHammerBeat == nil then
                    -- The animation's first hammer contact is at clock zero.
                    if phase <= dt + 0.025 then play("hammer", self.hammerVolume) end
                    self.lastHammerBeat = beat
                elseif beat > self.lastHammerBeat then
                    play("hammer", self.hammerVolume)
                    self.lastHammerBeat = beat
                elseif beat < self.lastHammerBeat then
                    -- The animation clock restarted; don't inherit the old cadence.
                    self.lastHammerBeat = beat
                end
            end
            self.hammerActive = true
        else
            self.hammerActive = false
            self.lastHammerBeat = nil
            self.hammerVolume = 0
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
                play("distant", 0.72)
                self.distantRemaining = 29
            end
        else
            self.forestActive = false
            self.distantRemaining = 0
        end
    end

    function self:stop()
        for _, entry in pairs(self.voices) do
            for _, source in ipairs(entry.voices) do audioCall(source, "stop") end
        end
        self.lastHammerBeat = nil
        self.hammerActive = false
        self.forestActive = false
        self.distantRemaining = 0
        self.loopLevels = {}
    end

    return self
end

Audio.CUES = {
    "howl", "claw", "pounce", "distant", "fire", "hammer", "page",
    "timber", "reward", "depart", "intro", "step", "hostile",
    "blade_draw", "blade_slash", "soul_shatter",
}
Audio.SAMPLE_RATE = SAMPLE_RATE

return Audio
