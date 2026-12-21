local Audio = require("src.story.audio")

local function makeMockLove()
    local created = {data = {}, sources = {}}
    local sound = {}
    function sound.newSoundData(size, sampleRate, bitDepth, channels)
        local data = {
            size = size,
            sampleRate = sampleRate,
            bitDepth = bitDepth,
            channels = channels,
            sampleCalls = 0,
            nonzeroCalls = 0,
            peak = 0,
            sumSquares = {0, 0},
            deltaSquares = {0, 0},
            previous = {},
            first = {},
            last = {},
        }
        function data:setSample(index, channel, value)
            assert(channel == 1 or channel == 2, "LÖVE 11.5 sample channel must be argument two")
            assert(type(value) == "number", "sample value must be argument three")
            self.sampleCalls = self.sampleCalls + 1
            if value ~= value or value == math.huge or value == -math.huge then
                self.invalid = true
            end
            self.peak = math.max(self.peak, math.abs(value))
            self.sumSquares[channel] = self.sumSquares[channel] + value * value
            if self.previous[channel] ~= nil then
                local delta = value - self.previous[channel]
                self.deltaSquares[channel] = self.deltaSquares[channel] + delta * delta
            end
            self.previous[channel] = value
            if value ~= 0 then self.nonzeroCalls = self.nonzeroCalls + 1 end
            if index == 0 then self.first[channel] = value end
            if index == self.size - 1 then self.last[channel] = value end
        end
        created.data[#created.data + 1] = data
        return data
    end

    local audio = {}
    local function makeSource(data)
        local source = {
            data = data,
            plays = 0,
            stops = 0,
            looping = false,
            volume = 0,
            playing = false,
        }
        function source:clone() return makeSource(self.data) end
        function source:setLooping(value) self.looping = value end
        function source:setVolume(value) self.volume = value end
        function source:play() self.playing = true; self.plays = self.plays + 1 end
        function source:stop() self.playing = false; self.stops = self.stops + 1 end
        function source:isPlaying() return self.playing end
        created.sources[#created.sources + 1] = source
        return source
    end
    function audio.newSource(data, sourceType)
        assert(sourceType == "static")
        return makeSource(data)
    end
    return {sound = sound, audio = audio}, created
end

local function playedForSize(created, sampleCount)
    local total = 0
    for _, source in ipairs(created.sources) do
        if source.data.size == sampleCount then total = total + source.plays end
    end
    return total
end

local function loopingForSize(created, sampleCount)
    local total = 0
    for _, source in ipairs(created.sources) do
        if source.data.size == sampleCount and source.looping then total = total + source.plays end
    end
    return total
end

local function highFrequencyRatio(data)
    local energy = data.sumSquares[1]
    return energy > 0 and math.sqrt(data.deltaSquares[1] / energy) or 0
end

local function withLove(value, run)
    local oldLove = rawget(_G, "love")
    _G.love = value
    local ok, err = pcall(run)
    _G.love = oldLove
    if not ok then error(err, 0) end
end

return function(register)
    register("story audio remains optional without a LÖVE audio backend", function()
        withLove(nil, function()
            local audio = Audio.create()
            assert(not audio.ready, "no backend means no audio readiness")
            assert(audio:play("howl") == false)
            audio:update({story = {area = "forest"}}, 20)
            audio:stop()
        end)
    end)

    register("procedural story clips contain finite, bounded stereo signal", function()
        local mock, created = makeMockLove()
        withLove(mock, function()
            local audio = Audio.create()
            assert(audio.ready, "real audio readiness means core sources exist")
            assert(#created.data == 18, "all one-shots and ambience beds should synthesize")
            for _, data in ipairs(created.data) do
                assert(data.sampleRate == Audio.SAMPLE_RATE and data.bitDepth == 16 and data.channels == 2)
                assert(data.sampleCalls == data.size * 2, "both stereo channels need samples")
                assert(data.nonzeroCalls > data.size, "clip should contain an audible signal")
                assert(not data.invalid, "waveform must not contain NaN or infinity")
                assert(data.peak > 0.001 and data.peak < 0.78, "clip level should be audible without clipping")
                if data.size == 5 * Audio.SAMPLE_RATE or data.size == 8 * Audio.SAMPLE_RATE then
                    assert(math.abs(data.first[1] - data.last[1]) < 0.08, "loop should not pop sharply")
                    assert(math.abs(data.first[2] - data.last[2]) < 0.08, "right loop channel should not pop sharply")
                end
            end
            local fireClick = audio.voices.fire.voices[1].data
            local page = audio.voices.page.voices[1].data
            local fireBed = audio.voices.fire_bed.voices[1].data
            local forestBed = audio.voices.forest_bed.voices[1].data
            assert(highFrequencyRatio(fireClick) > 0.25,
                "fire crackle needs audible high-frequency texture: " .. highFrequencyRatio(fireClick))
            assert(highFrequencyRatio(page) > 0.35,
                "page rustle needs audible high-frequency texture: " .. highFrequencyRatio(page))
            assert(fireBed and highFrequencyRatio(fireBed) > 0.15,
                "fire bed needs crackling texture: " .. highFrequencyRatio(fireBed))
            assert(forestBed and highFrequencyRatio(forestBed) > 0.15,
                "forest bed needs leaf texture: " .. highFrequencyRatio(forestBed))
            assert(audio.voices.hostile and audio.voices.step,
                "the walk-in and hostile-mark cues should synthesize")
            local impact = audio.voices.soul_shatter.voices[1].data
            local slash = audio.voices.blade_slash.voices[1].data
            assert(impact.size <= 0.3 * Audio.SAMPLE_RATE, "body impact should end without a long tail")
            assert(highFrequencyRatio(impact) < highFrequencyRatio(slash),
                "clothed body impact should sound duller than the blade")
            assert(audio:play("howl"))
            assert(not audio:play("unknown-cue"))
        end)
    end)

    register("camp ambience and hammer contacts follow the story clock without duplicate hits", function()
        local mock, created = makeMockLove()
        withLove(mock, function()
            local audio = Audio.create()
            local game = {
                story = {area = "village", phase = "camp", building = true},
                storyClock = 0.016,
                storyScene = {objects = {{id = "fire", x = 19, y = 12}, {id = "carpenter", x = 26, y = 12, working = true}}},
                world = {getComponent = function() return {x = 26, y = 12} end},
                playerId = 1,
            }
            local hammerSamples = math.floor(0.34 * Audio.SAMPLE_RATE)
            local fireSamples = 5 * Audio.SAMPLE_RATE

            audio:update(game, 0.016)
            local firstHit = playedForSize(created, hammerSamples)
            assert(firstHit == 1, "first hammer lands with the initial animation contact")
            assert(loopingForSize(created, fireSamples) == 1, "camp fire bed should loop in the camp")
            assert(audio.ready and audio.voices.howl and audio.voices.hammer and audio.voices.fire_bed)
            local fireSource = audio.voices.fire_bed.voices[1]
            assert(fireSource:isPlaying(), "the live camp loop should report playing")
            assert(audio.loopLevels.fire_bed > 0 and audio.loopLevels.fire_bed < 0.72,
                "loop starts at a partial fade-in level")

            game.storyClock = 0.10
            audio:update(game, 0.016)
            assert(playedForSize(created, hammerSamples) == firstHit, "one hammer contact per animation beat")
            game.storyClock = 1.24
            audio:update(game, 0.016)
            assert(playedForSize(created, hammerSamples) == firstHit, "no contact before the 1.25-second beat")
            game.storyClock = 1.25
            audio:update(game, 0.016)
            assert(playedForSize(created, hammerSamples) == firstHit + 1, "hammer lands at each 1.25-second contact")

            game.story.building = false
            game.storyClock = 2.5
            audio:update(game, 0.016)
            assert(not audio.hammerActive, "hammering stops when construction is inactive")
            audio:stop()
            for _, source in ipairs(created.sources) do assert(not source.playing) end
        end)
    end)

    register("forest ambience and distant wolf clue start and stop with forest presence", function()
        local mock, created = makeMockLove()
        withLove(mock, function()
            local audio = Audio.create()
            local game = {story = {area = "convoy"}, storyClock = 10}
            local forestSamples = 8 * Audio.SAMPLE_RATE
            local distantSamples = math.floor(3.15 * Audio.SAMPLE_RATE)

            audio:update(game, 0)
            assert(loopingForSize(created, forestSamples) == 1, "forest bed extends to the convoy road")
            audio:update(game, 4.5)
            assert(playedForSize(created, distantSamples) == 1, "distant howl offers an optional eastern clue")
            game.visibleBoss = 42
            audio:update(game, 30)
            assert(playedForSize(created, distantSamples) == 1, "visible wolf silences the distant clue")
            game.visibleBoss = nil
            game.bossDefeated = true
            audio:update(game, 30)
            assert(playedForSize(created, distantSamples) == 1, "defeated wolf no longer calls from afar")
            game.story.area = "village"
            audio:update(game, 0.1)
            assert(audio.forestActive == false)
            audio:stop()
        end)
    end)
end
