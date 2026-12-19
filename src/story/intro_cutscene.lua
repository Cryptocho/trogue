-- Timeline for the prologue opening cutscene: after the shipwreck, Omius
-- clears the last three will-less souls from the ruins of Thorsby before
-- calling out to the survivors. Pure time queries, no love.* here, so the
-- choreography can be tested headlessly and sampled by the render layer.
local Cutscene = {}

Cutscene.DURATION = 8.05
Cutscene.SKIP_AFTER = 0.35
-- Closer cinematic framing: 20/3 world scale keeps 4 screen px per source px.
Cutscene.ZOOM = 4 / 3

-- Feet anchors in fractional tile coordinates. Omius ends exactly on his
-- authored village anchor so the hand-off to the normal scene is seamless.
Cutscene.OMIUS = {x = 20.0, y = 12.0}
Cutscene.HOME_CAMERA = {x = 20.0, y = 13.0}
Cutscene.BAR_HEIGHT = 140

-- Frame indices in assets/story/omi_blade.png (12 cells of 80x80).
Cutscene.POSE = {
    ready = 0, windup1 = 1, slash1 = 2, follow1 = 3,
    windup2 = 4, slash2 = 5, follow2 = 6,
    windup3 = 7, slash3 = 8, follow3 = 9,
    recover = 10, rest = 11, readyA = 12, readyB = 13,
}

-- A slow breathing cycle between the ready-stance cells so the stand-off
-- before the first cut and the pause afterwards never look frozen.
local READY_BREATH = {0, 12, 0, 13}

-- Pose switches: anticipation, strike, follow-through, recovery.
local POSE_KEYS = {
    {0.00, 0}, {2.52, 0}, {2.64, 1}, {2.90, 1}, {2.96, 2}, {3.12, 3}, {3.40, 3},
    {3.54, 4}, {4.02, 4}, {4.12, 5}, {4.28, 6}, {4.54, 6}, {4.68, 7},
    {5.30, 7}, {5.36, 8}, {5.56, 9}, {5.84, 9}, {6.00, 10}, {6.55, 0},
    {7.10, 11}, {7.45, 0},
}

local IDLE_FADE_START = 7.45
local IDLE_FADE_TIME = 0.5

-- Three strikes, one soul each, with distinct approaches and finish weight.
Cutscene.kills = {
    {
        id = 1, t = 3.06,
        spawn = {x = 17.8, y = 10.0}, hover = {x = 18.55, y = 10.72},
        hoverAt = 2.35, to = {x = 19.02, y = 11.28}, lunge = 0.60,
        arcRot = -140, arcScale = 1.0, shake = 0.055, flash = 0.16, wisps = 11,
    },
    {
        id = 2, t = 4.24,
        spawn = {x = 23.4, y = 14.6}, hover = {x = 22.10, y = 13.90},
        hoverAt = 3.45, to = {x = 20.95, y = 12.95}, lunge = 0.56,
        arcRot = 40, arcScale = 0.95, shake = 0.062, flash = 0.18, wisps = 12,
    },
    {
        id = 3, t = 5.48,
        spawn = {x = 24.2, y = 10.9}, hover = {x = 22.85, y = 11.55},
        hoverAt = 4.70, to = {x = 21.55, y = 11.98}, lunge = 0.50,
        arcRot = -34, arcScale = 1.15, shake = 0.10, flash = 0.30, wisps = 18,
    },
}

-- One-shot audio cues fired once as the clock passes them.
Cutscene.cues = {
    {0.18, "intro"},
    {2.50, "blade_draw"},
    {2.96, "blade_slash"},
    {3.06, "soul_shatter"},
    {4.12, "blade_slash"},
    {4.24, "soul_shatter"},
    {5.36, "blade_slash"},
    {5.48, "soul_shatter"},
}

-- Slow camera drift around the ruins; shake is layered on top.
local CAMERA_KEYS = {
    {0.0, 19.70, 12.40},
    {2.4, 19.98, 12.66},
    {3.2, 19.86, 12.56},
    {3.6, 20.02, 12.72},
    {4.4, 20.14, 12.84},
    {5.0, 20.02, 12.74},
    {5.75, 20.20, 12.86},
    {7.2, 20.00, 13.00},
    {8.05, 20.00, 13.00},
}

local ARC_LEAD = 0.13
local ARC_DURATION = 0.30
local floor = math.floor

local function clamp01(v)
    if v < 0 then return 0 end
    if v > 1 then return 1 end
    return v
end

local function smooth(v)
    v = clamp01(v)
    return v * v * (3 - 2 * v)
end

local function easeOut(v)
    v = clamp01(v)
    return 1 - (1 - v) ^ 3
end

local function lerp(a, b, f)
    return a + (b - a) * f
end

function Cutscene.new()
    return {
        phase = "dispatch",
        elapsed = 0,
        duration = Cutscene.DURATION,
        fired = {},
        dialogueT = 0,
    }
end

function Cutscene.elapsed(game)
    local cue = game and game.storyIntro
    return (cue and cue.elapsed) or 0
end

function Cutscene.isDispatch(game)
    local cue = game and game.storyIntro
    return cue ~= nil and cue.phase == "dispatch"
end

-- Despawn the three soul actors that were spawned for the opening scene.
local function clearSouls(game)
    if not (game and game.world) then return end
    local removed = false
    if game.world.query and game.world.despawn then
        local actors = game.world:query({"Actor"})
        for _, result in ipairs(actors or {}) do
            local actor = result.components and result.components.Actor
            if actor and actor.prototypeId == "soul" then
                game.world:despawn(result.id, "intro_dispatch_complete")
                removed = true
            end
        end
    end
    if removed and game.world.processDespawns then game.world:processDespawns() end
end

function Cutscene.complete(game)
    local cue = game and game.storyIntro
    if not cue or cue.phase ~= "dispatch" then return false end
    cue.phase = "ready"
    cue.elapsed = cue.duration or Cutscene.DURATION
    cue.dialogueT = 0
    game.lastCameraX = nil
    game.lastCameraY = nil
    clearSouls(game)
    return true
end

function Cutscene.skip(game)
    local cue = game and game.storyIntro
    if not cue or cue.phase ~= "dispatch" then return false end
    if (cue.elapsed or 0) < Cutscene.SKIP_AFTER then return false end
    return Cutscene.complete(game)
end

-- Advance the dispatch clock, fire cues at their beats and hand off to the
-- dialogue once the choreography has played out.
function Cutscene.update(game, dt)
    local cue = game and game.storyIntro
    if not cue or cue.phase ~= "dispatch" then return end
    dt = math.max(0, tonumber(dt) or 0)
    local duration = cue.duration or Cutscene.DURATION
    cue.elapsed = math.min(duration, (cue.elapsed or 0) + dt)
    cue.fired = cue.fired or {}
    for index, entry in ipairs(Cutscene.cues) do
        if not cue.fired[index] and cue.elapsed >= entry[1] then
            cue.fired[index] = true
            if game.playStoryCue then game:playStoryCue(entry[2]) end
        end
    end
    if cue.elapsed >= duration then Cutscene.complete(game) end
end

-- Sword pose for the elapsed time: discrete pixel-art frame switches plus a
-- late cross-fade back to Omius's normal idle art.
function Cutscene.poseAt(t)
    local frame = POSE_KEYS[1][2]
    for _, key in ipairs(POSE_KEYS) do
        if t >= key[1] then frame = key[2] else break end
    end
    if frame == 0 then
        frame = READY_BREATH[floor(t / 0.24) % #READY_BREATH + 1]
    end
    local idle = clamp01((t - IDLE_FADE_START) / IDLE_FADE_TIME)
    return frame, smooth(idle)
end

-- Position of a soul before it is cut down; nil once the blade lands.
-- index is used only for a stable phase offset between the three souls.
function Cutscene.soulAt(kill, t, index)
    if t >= kill.t then return nil end
    index = index or kill.id or 1
    local arrive = kill.hoverAt or 2.4
    local f = smooth(t / arrive)
    local x = lerp(kill.spawn.x, kill.hover.x, f)
    local y = lerp(kill.spawn.y, kill.hover.y, f)
    local calm = 1 - smooth((t - (kill.hoverAt or 2.4)) / 0.6)
    x = x + 0.16 * math.sin(t * 1.25 + index * 2.7) * calm
    y = y + 0.13 * math.sin(t * 2.4 + index * 1.9) * calm
    local lungeStart = kill.t - (kill.lunge or 0.55)
    if t > lungeStart then
        local p = clamp01((t - lungeStart) / (kill.lunge or 0.55))
        local ease = p * p
        x = lerp(x, kill.to.x, ease)
        y = lerp(y, kill.to.y, ease)
    end
    return x, y
end

-- Progress 0..1 of the crescent slash effect for a kill, or nil when idle.
function Cutscene.arcAt(kill, t)
    local start = kill.t - ARC_LEAD
    local p = (t - start) / ARC_DURATION
    if p < 0 or p > 1 then return nil end
    return p
end

-- Age in seconds since a soul was struck, or nil before it happens.
function Cutscene.impactAge(kill, t)
    local age = t - kill.t
    if age < 0 then return nil end
    return age
end

-- Black veil opacity while fading up from the dark.
function Cutscene.fadeIn(t)
    return 1 - smooth(t / 1.05)
end

-- Letterbox bars animate in at the start and stay for the dialogue.
function Cutscene.barHeight(t)
    return Cutscene.BAR_HEIGHT * easeOut(t / 0.82)
end

-- Location slate (top-left) fades in, holds, fades out before the first cut.
function Cutscene.slateAlpha(t)
    local fadeIn = smooth((t - 0.55) / 0.5)
    local fadeOut = 1 - smooth((t - 2.35) / 0.5)
    return math.min(fadeIn, fadeOut)
end

function Cutscene.skipHintAlpha(t)
    return smooth((t - 0.9) / 0.4)
end

-- Brief screen-wide cold flash on each strike.
function Cutscene.flashAt(t)
    local total = 0
    for _, kill in ipairs(Cutscene.kills) do
        local age = t - kill.t
        if age >= 0 and age < 0.4 then
            total = total + (kill.flash or 0.2) * math.exp(-13 * age)
        end
    end
    return math.min(0.6, total)
end

-- Weighted camera shake right after each impact.
function Cutscene.shakeAt(t)
    local dx, dy = 0, 0
    for _, kill in ipairs(Cutscene.kills) do
        local age = t - kill.t
        if age >= 0 and age < 0.30 then
            local amp = (kill.shake or 0.05) * math.exp(-13 * age)
            dx = dx + amp * math.sin(age * 92 + kill.id)
            dy = dy + amp * 0.65 * math.sin(age * 77 + kill.id * 2.1 + 1.3)
        end
    end
    return dx, dy
end

local function cameraBase(t)
    local keys = CAMERA_KEYS
    if t <= keys[1][1] then return keys[1][2], keys[1][3] end
    for index = 1, #keys - 1 do
        local a, b = keys[index], keys[index + 1]
        if t >= a[1] and t <= b[1] then
            local f = smooth((t - a[1]) / (b[1] - a[1]))
            return lerp(a[2], b[2], f), lerp(a[3], b[3], f)
        end
    end
    local last = keys[#keys]
    return last[2], last[3]
end

function Cutscene.cameraAt(t)
    local x, y = cameraBase(t)
    local dx, dy = Cutscene.shakeAt(t)
    return x + dx, y + dy
end

-- Camera used by the world pass while the cutscene is running.
function Cutscene.camera(game)
    if not Cutscene.isDispatch(game) then return nil end
    return Cutscene.cameraAt(Cutscene.elapsed(game))
end

-- World scale multiplier: the closer framing eases back to the normal map
-- view as the dialogue box rises after the hand-off.
function Cutscene.zoomScale(game)
    local cue = game and game.storyIntro
    if not cue then return 1 end
    if cue.phase == "dispatch" then return Cutscene.ZOOM end
    if cue.phase == "ready" and type(cue.dialogueT) == "number" and cue.dialogueT < 0.42 then
        return 1 + (Cutscene.ZOOM - 1) * (1 - smooth(cue.dialogueT / 0.42))
    end
    return 1
end

return Cutscene
