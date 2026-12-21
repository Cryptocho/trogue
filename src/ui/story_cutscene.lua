-- Rendering for the prologue opening cutscene. The world pass draws the
-- choreography in world units (same transform as StoryArt); the screen pass
-- adds the cinematic letterbox, fade, slate and drifting ash in UI space.
local Images = require('src.ui.story_images')
local Art = require('src.ui.story_art')
local Skin = require('src.ui.skin')
local Viewport = require('src.ui.viewport')
local IntroCutscene = require('src.story.intro_cutscene')

local P = Skin.PAL
local TILE = require('src.config').TILE_SIZE
local SCALE = Viewport.WORLD_SCALE
local CutsceneView = {}
local floor, sin, pi, min = math.floor, math.sin, math.pi, math.min

local function clamp01(v)
    if v < 0 then return 0 end
    if v > 1 then return 1 end
    return v
end

local function hash(a, b)
    local v = math.sin(a * 127.1 + b * 311.7) * 43758.5453
    return v - floor(v)
end

local function feet(tx, ty, ox, oy)
    return (tx - 0.5) * TILE + ox, ty * TILE + oy
end

local function stamp(name, x, y, frame, alpha)
    local side = Images.get(name):getHeight()
    love.graphics.setColor(1, 1, 1, alpha)
    Images.draw(name, x, y, 3 / SCALE, 3 / SCALE, frame, nil, side / 2, side)
end

local function drawImage(name, x, y, sx, sy, rot, alpha, tint)
    local w, h = Images.get(name):getDimensions()
    if tint then
        love.graphics.setColor(tint[1], tint[2], tint[3], alpha or 1)
    else
        love.graphics.setColor(1, 1, 1, alpha or 1)
    end
    Images.draw(name, x, y, sx, sy, nil, rot, w / 2, h / 2)
end

local function shade(x, y, w, h, alpha)
    love.graphics.setColor(0.01, 0.02, 0.04, alpha)
    Images.draw('bloom', x - w / 2, y - h / 2, w / 116, h / 116)
end

local function easeOut(v)
    v = clamp01(v)
    return 1 - (1 - v) ^ 3
end

local function glowAlpha(t, startAt, finishAt)
    if t <= startAt or t >= finishAt then return 0 end
    local p = (t - startAt) / (finishAt - startAt)
    return math.sin(p * pi) ^ 0.8
end

-- ------------------------------------------------------------------ world

-- In the clearing nobody crosses Omius' row during a strike. Split the
-- figures by their current feet, not by the order in which they are hit.
local function drawSouls(t, ox, oy, front)
    local _, row = IntroCutscene.omiusAt(t)
    for _, kill in ipairs(IntroCutscene.kills) do
        local sx, sy, frame = IntroCutscene.soulAt(kill, t)
        if (sy > row) == front then
            local x, y = feet(sx, sy, ox, oy)
            Art.drawSoul(x, y, kill.id, frame, kill.to.x > IntroCutscene.OMIUS.x)
            local p = (t - kill.t - IntroCutscene.FALL_TIME * 0.68) / 0.35
            if p > 0 and p < 1 then
                drawImage('dust', x, y - 3 - 3 * p, (23 + 15 * p) / 68, (9 + 7 * p) / 50,
                    0, sin(pi * p) * 0.52, {0.81, 0.74, 0.66})
            end
        end
    end
end

-- Pop on alert, then clear the mark as the sword makes contact.
local function drawHostileMarks(t, ox, oy)
    for _, kill in ipairs(IntroCutscene.kills) do
        local age = IntroCutscene.hostileAge(kill, t)
        if age and t < kill.t then
            local sx, sy = IntroCutscene.soulAt(kill, t)
            local x, y = feet(sx, sy, ox, oy)
            local scale = 0.28 + 0.98 * easeOut(age / 0.14) - 0.26 * easeOut((age - 0.14) / 0.16)
            local alpha = clamp01(age / 0.05) * clamp01((kill.t - t - 0.10) / 0.10)
            drawImage('hostile_mark', x, y - 27.5, 0.41 * scale, 0.41 * scale, 0, alpha)
        end
    end
end

-- Small dust puffs kicked up as Omius' boots meet the road.
local function drawFootDust(t, ox, oy)
    for _, step in ipairs(IntroCutscene.footfalls()) do
        local age = t - step.t
        if age >= 0 and age < 0.36 then
            local p = age / 0.36
            local fx, fy = IntroCutscene.omiusAt(step.t)
            local x, y = feet(fx, fy, ox, oy)
            local w, h = 11 + 13 * p, 5 + 5 * p
            drawImage('dust', x + step.side * 3.2, y - 3 - 2.4 * p,
                w / 68, h / 50, 0, (1 - p) ^ 1.5 * 0.42, {0.82, 0.78, 0.72})
        end
    end
end

local function drawOmi(game, t, ox, oy)
    local px, py = IntroCutscene.omiusAt(t)
    local x, y = feet(px, py, ox, oy)
    drawFootDust(t, ox, oy)
    shade(x, y - 1, 35, 10, 0.92)
    local walk = IntroCutscene.walkWeight(t)
    local frame, idle = IntroCutscene.poseAt(t)
    local poseAlpha = (1 - idle) * (1 - walk)
    if poseAlpha > 0.01 then
        stamp('omi_blade', x, y, frame, poseAlpha)
    end
    if walk > 0.01 then
        stamp('omi_walk', x, y, IntroCutscene.walkFrame(t), walk)
    end
    if idle > 0.01 then
        local cycle = floor((game.storyClock or t) * 6 + 8) % 32
        local reach = 7
        local bframe = 0
        if cycle < reach * 2 then bframe = min(cycle, reach * 2 - cycle) end
        stamp('omi', x, y, bframe, idle)
    end
    -- Steel catches the light as the blade comes clear of its rest.
    local glint = glowAlpha(t, 3.98, 4.36)
    if glint > 0 then
        local gx, gy = x + 12.4, y - 21.6
        local size = 0.10 + 0.10 * glint
        drawImage('blade_glint', gx, gy, size, size, t * 1.4,
            0.85 * glint, {0.86, 0.97, 1})
    end
    -- A second, smaller glint on the last follow-through.
    local after = glowAlpha(t, 6.86, 7.3)
    if after > 0 then
        local gx, gy = x + 6, y - 20
        local size = 0.08 + 0.08 * after
        drawImage('blade_glint', gx, gy, size, size, -t * 1.1,
            0.5 * after, {0.8, 0.95, 1})
    end
    return x, y
end

local function drawArcs(t, fx, fy)
    local g = love.graphics
    for _, kill in ipairs(IntroCutscene.kills) do
        local p = IntroCutscene.arcAt(kill, t)
        if p then
            local appear = min(1, p * 4)
            local alpha = appear * (1 - p) ^ 0.75
            local scale = (kill.arcScale or 1) * (0.86 + 0.26 * easeOut(p))
            local s = 0.245 * scale
            local ax, ay = fx, fy - 11.0
            local rot = math.rad(kill.arcRot)
            g.setBlendMode('add')
            drawImage('sword_arc', ax, ay, s * 1.04, s * 1.04, rot,
                alpha * 0.55, {0.72, 0.90, 1})
            g.setBlendMode('alpha')
            drawImage('sword_arc', ax, ay, s, s, rot, alpha)
        end
    end
    g.setBlendMode('alpha')
end

function CutsceneView.drawWorld(game, ox, oy)
    if not IntroCutscene.isDispatch(game) then return end
    local t = IntroCutscene.elapsed(game)
    local g = love.graphics
    g.setColor(1, 1, 1, 1)
    g.setBlendMode('alpha')

    drawSouls(t, ox, oy, false)
    local fx, fy = drawOmi(game, t, ox, oy)
    drawSouls(t, ox, oy, true)
    drawHostileMarks(t, ox, oy)
    drawArcs(t, fx, fy)
    g.setColor(1, 1, 1, 1)
    g.setBlendMode('alpha')
end

-- ----------------------------------------------------------------- screen

local function fill(x, y, w, h, c, alpha)
    love.graphics.setColor(c[1], c[2], c[3], alpha or 1)
    love.graphics.rectangle('fill', x, y, w, h)
end

local function UItext(s, x, y, w, size, c, align, shadow)
    Skin.text(love.graphics, s, x, y, w, size, c, align, shadow)
end

local function drawMotes(t, topBar)
    local g = love.graphics
    for i = 1, 26 do
        local bx = hash(i, 1.7) * 2560
        local by = 160 + hash(i, 2.3) * 1120
        local speed = 5 + hash(i, 3.1) * 14
        local x = (bx + t * speed) % 2560
        local y = by - sin(t * (0.3 + hash(i, 4.9)) + i) * 14
        if y < topBar + 8 then y = topBar + 8 end
        if y > 1300 then y = 1300 end
        local a = (0.10 + 0.24 * hash(i, 5.7)) * (0.6 + 0.4 * sin(t * 1.3 + i * 2.1))
        if a > 0.015 then
            local s = 2 + floor(hash(i, 6.3) * 3)
            g.setColor(0.78, 0.86, 0.95, a)
            g.rectangle('fill', floor(x), floor(y), s, s)
        end
    end
end

function CutsceneView.drawScreen(game)
    if not IntroCutscene.isDispatch(game) then return end
    local g = love.graphics
    local t = IntroCutscene.elapsed(game)
    g.push('all')

    local bar = floor(IntroCutscene.barHeight(t) + 0.5)

    -- Drifting ash and sparks inside the picture frame.
    drawMotes(t, bar)

    -- Letterbox bars with a thin brass edge.
    if bar > 0 then
        fill(0, 0, 2560, bar, P.void, 1)
        fill(0, 1440 - bar, 2560, bar, P.void, 1)
        g.setColor(P.brassHi[1], P.brassHi[2], P.brassHi[3], 0.30)
        g.rectangle('fill', 0, bar - 2, 2560, 2)
        g.rectangle('fill', 0, 1440 - bar, 2560, 2)
    end

    -- Location slate, drawn on the picture rather than in a box.
    local sa = IntroCutscene.slateAlpha(t)
    if sa > 0.01 then
        local x, y = 170, 198
        fill(x - 26, y - 4, 4, 86, P.danger, sa)
        UItext('序章', x, y - 2, 300, 24,
            {P.textDim[1], P.textDim[2], P.textDim[3], sa * 0.92}, 'left', true)
        UItext('索尔比 · 废墟', x, y + 34, 700, 44,
            {P.brassHi[1], P.brassHi[2], P.brassHi[3], sa}, 'left', true)
    end

    -- Skip hint sits in the lower bar once it has arrived.
    local ha = IntroCutscene.skipHintAlpha(t)
    if ha > 0.01 then
        UItext('点击跳过', 2210, 1344, 220, 24,
            {P.textDim[1], P.textDim[2], P.textDim[3], ha * 0.88}, 'right', true)
    end

    -- Cold flash from the blade impacts.
    local flash = IntroCutscene.flashAt(t)
    if flash > 0.003 then
        g.setColor(0.82, 0.95, 1.0, flash)
        g.rectangle('fill', 0, 0, 2560, 1440)
    end

    -- Fade up from black on the first frame.
    local fade = IntroCutscene.fadeIn(t)
    if fade > 0.003 then fill(0, 0, 2560, 1440, P.void, fade) end

    g.pop()
end

return CutsceneView
