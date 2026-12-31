-- Timeline for the prologue opening cutscene: after the shipwreck, Omius
-- walks east into the ruins of Thorsby, the three wandering souls notice him
-- and turn hostile, and he cuts them down one by one before calling out to
-- the survivors. Pure time queries, no love.* here, so the choreography can
-- be tested headlessly and sampled by the render layer.
local Cutscene = {}

-- Lead-in added before the original stand-off: walk-in plus the hostile beat.
Cutscene.SHIFT = 1.4
Cutscene.DURATION = 8.05 + 1.4
Cutscene.SKIP_AFTER = 0.35
-- Closer cinematic framing: 20/3 world scale keeps 4 screen px per source px.
Cutscene.ZOOM = 4 / 3

-- Feet anchors in fractional tile coordinates. Omius starts west of his
-- village anchor and walks right to it so the hand-off is seamless.
Cutscene.OMIUS = {x = 20.0, y = 12.0}
Cutscene.HOME_CAMERA = {x = 20.0, y = 13.0}
Cutscene.BAR_HEIGHT = 140

-- Walk-in: 2.55 s on foot covers three complete 0.85 s cycles, starting with
-- the west foot and landing the last step just as he reaches the anchor.
Cutscene.WALK = {
    from = {x = 17.05, y = 12.18},
    to = {x = 20.0, y = 12.0},
    beginAt = 0.25,
    endAt = 2.80,
    frames = 8,       -- cells in assets/story/omi_walk.png
    cycle = 0.85,     -- full two-step cycle in seconds
    settle = 0.26,    -- cross-fade from the walk pose into the ready guard
}

-- Hostility marks above the three souls, staggered left to right.
Cutscene.HOSTILE_AT = 3.02
Cutscene.HOSTILE_STAGGER = 0.13

-- Frame indices in assets/story/omi_blade.png (12 cells of 80x80) plus the
-- breathing variants; assets/story/omi_walk.png holds the 8 walking cells.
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
    {0.00, 0}, {3.92, 0}, {4.04, 1}, {4.30, 1}, {4.36, 2}, {4.52, 3}, {4.80, 3},
    {4.94, 4}, {5.42, 4}, {5.52, 5}, {5.68, 6}, {5.94, 6}, {6.08, 7},
    {6.70, 7}, {6.76, 8}, {6.96, 9}, {7.24, 9}, {7.40, 10}, {7.95, 0},
    {8.50, 11}, {8.85, 0},
}

local IDLE_FADE_START = 8.85
local IDLE_FADE_TIME = 0.5

-- Three strikes, one soul each, with distinct approaches and finish weight.
-- Each soul drifts in while Omius walks, hovers, turns hostile, then lunges.
-- The villagers shuffle to a stop, then rush him one at a time. Each blade
-- contact has its own landing spot, clear of the next attacker's path.
Cutscene.FALL_TIME = 0.44
Cutscene.kills = {
    {
        id = 1, t = 4.46,
        spawn = {x = 17.8, y = 10.0}, stop = {x = 18.55, y = 10.72},
        stopAt = 2.35, to = {x = 19.22, y = 11.56}, lunge = 0.60,
        down = {x = 18.30, y = 10.97},
        hostileAt = 3.02,
        arcRot = -140, arcScale = 1.0, shake = 0.055, flash = 0.16,
    },
    {
        id = 2, t = 5.64,
        spawn = {x = 23.4, y = 14.6}, stop = {x = 22.10, y = 13.90},
        stopAt = 2.45, to = {x = 20.93, y = 12.48}, lunge = 0.56,
        down = {x = 21.65, y = 13.52},
        hostileAt = 3.15,
        arcRot = 40, arcScale = 0.95, shake = 0.062, flash = 0.18,
    },
    {
        id = 3, t = 6.88,
        spawn = {x = 24.2, y = 10.9}, stop = {x = 22.85, y = 11.55},
        stopAt = 2.56, to = {x = 21.03, y = 11.63}, lunge = 0.50,
        down = {x = 22.36, y = 11.64},
        hostileAt = 3.28,
        arcRot = -34, arcScale = 1.05, shake = 0.10, flash = 0.24,
    },
}

-- One-shot audio cues fired once as the clock passes them.
Cutscene.cues = {
    {0.18, "intro"},
    {0.25, "step"}, {0.675, "step"}, {1.10, "step"}, {1.525, "step"},
    {1.95, "step"}, {2.375, "step"}, {2.80, "step"},
    {3.02, "hostile"},
    {3.90, "blade_draw"},
    {4.36, "blade_slash"}, {4.46, "soul_shatter"},
    {5.52, "blade_slash"}, {5.64, "soul_shatter"},
    {6.76, "blade_slash"}, {6.88, "soul_shatter", {gain = 0.60, pitch = 0.86}},
}

-- Slow camera drift around the ruins; shake is layered on top. The first
-- keys pan with Omius as he walks in from the west.
local CAMERA_KEYS = {
    {0.00, 18.45, 12.30},
    {0.95, 18.88, 12.44},
    {1.85, 19.40, 12.60},
    {2.80, 19.92, 12.74},
    {3.40, 19.90, 12.62},
    {3.80, 19.98, 12.66},
    {4.60, 19.86, 12.56},
    {5.00, 20.02, 12.72},
    {5.80, 20.14, 12.84},
    {6.40, 20.02, 12.74},
    {7.15, 20.20, 12.86},
    {8.60, 20.00, 13.00},
    {9.45, 20.00, 13.00},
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
    if game.storyAudio and game.storyAudio.stopTransient then
        game.storyAudio:stopTransient()
    end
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
            if game.playStoryCue then game:playStoryCue(entry[2], entry[3]) end
        end
    end
    if cue.elapsed >= duration then Cutscene.complete(game) end
end

-- Feet position of Omius during the walk-in, in fractional tile coordinates.
function Cutscene.omiusAt(t)
    local walk = Cutscene.WALK
    local f = clamp01((t - walk.beginAt) / (walk.endAt - walk.beginAt))
    local s = smooth(f)
    return lerp(walk.from.x, walk.to.x, s), lerp(walk.from.y, walk.to.y, s)
end

-- Cross-fade weight of the walking art (0 before/after, 1 while on foot).
function Cutscene.walkWeight(t)
    local walk = Cutscene.WALK
    if t <= walk.beginAt - 0.12 or t >= walk.endAt + walk.settle then return 0 end
    local rampIn = smooth((t - (walk.beginAt - 0.12)) / 0.12)
    local rampOut = 1 - smooth((t - walk.endAt) / walk.settle)
    return math.min(rampIn, rampOut)
end

-- Cell index in the 8-frame walk strip at the given time.
function Cutscene.walkFrame(t)
    local walk = Cutscene.WALK
    local step = walk.cycle / walk.frames
    return floor(math.max(0, t - walk.beginAt) / step) % walk.frames
end

-- Footfall beats (seconds) and leading foot side (+1 right, -1 left) during
-- the walk-in; every half cycle a boot meets the dust.
function Cutscene.footfalls()
    local walk = Cutscene.WALK
    local list = {}
    local k = 0
    while true do
        local at = walk.beginAt + k * walk.cycle / 2
        if at > walk.endAt + 0.001 then break end
        list[#list + 1] = {t = at, side = (k % 2 == 0) and 1 or -1}
        k = k + 1
    end
    return list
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
-- Feet anchor and cel in one villager's 16-cell strip. Three cels per
-- step; hold each plant briefly so the trailing foot has to catch up.
function Cutscene.soulAt(kill, t)
    if t >= kill.t then
        local p = clamp01((t - kill.t) / Cutscene.FALL_TIME)
        -- Hold the contact for the first cel, then recoil and settle.
        local f = smooth((p - 0.125) / 0.75)
        return lerp(kill.to.x, kill.down.x, f), lerp(kill.to.y, kill.down.y, f),
            8 + math.min(7, floor(p * 8))
    end
    if t >= kill.t - kill.lunge then
        local p = clamp01(1 - (kill.t - t) / kill.lunge)
        return lerp(kill.stop.x, kill.to.x, p * p), lerp(kill.stop.y, kill.to.y, p * p),
            2 + floor(p * 6)
    end
    if t >= kill.stopAt then
        return kill.stop.x, kill.stop.y, t < kill.hostileAt and 1 or 0
    end
    local steps = 4 * clamp01(t / kill.stopAt)
    local f = (floor(steps) + smooth((steps % 1) / 0.78)) / 4
    return lerp(kill.spawn.x, kill.stop.x, f), lerp(kill.spawn.y, kill.stop.y, f),
        2 + floor(steps * 3) % 6
end

-- Age in seconds since the hostility mark popped over this soul, or nil
-- before it notices Omius.
-- before it happens (and while the soul is still a calm drifting shade).
function Cutscene.hostileAge(kill, t, index)
    index = index or kill.id or 1
    local at = kill.hostileAt or (Cutscene.HOSTILE_AT + (index - 1) * Cutscene.HOSTILE_STAGGER)
    local age = t - at
    if age < 0 then return nil end
    return age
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

-- Location slate (top-left) fades in, holds through the walk and clears
-- before the hostility marks pop.
function Cutscene.slateAlpha(t)
    local fadeIn = smooth((t - 0.55) / 0.5)
    local fadeOut = 1 - smooth((t - 2.30) / 0.5)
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
