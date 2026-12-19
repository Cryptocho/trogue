-- Rendering for the prologue opening cutscene. The world pass draws the
-- choreography in world units (same transform as StoryArt); the screen pass
-- adds the cinematic letterbox, fade, slate and drifting ash in UI space.
local Images = require('src.ui.story_images')
local Skin = require('src.ui.skin')
local Viewport = require('src.ui.viewport')
local IntroCutscene = require('src.story.intro_cutscene')

local P = Skin.PAL
local TILE = require('src.config').TILE_SIZE
local SCALE = Viewport.WORLD_SCALE
local CutsceneView = {}
local floor, sin, cos, pi, exp, min, max = math.floor, math.sin, math.cos, math.pi, math.exp, math.min, math.max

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

local function stamp(name, x, y, size, frame, alpha, flip, tint)
    local image = Images.get(name)
    local w = frame and image:getHeight() or image:getWidth()
    local s = size / SCALE
    if tint then
        love.graphics.setColor(tint[1], tint[2], tint[3], alpha or 1)
    else
        love.graphics.setColor(1, 1, 1, alpha or 1)
    end
    Images.draw(name, x, y, flip and -s or s, s, frame, nil, w / 2, image:getHeight())
end

local function drawImage(name, x, y, sx, sy, frame, rot, alpha, tint, ox, oy)
    local image = Images.get(name)
    local w, h = image:getDimensions()
    local cw, ch = w, h
    if frame then cw, ch = h, h end
    if tint then
        love.graphics.setColor(tint[1], tint[2], tint[3], alpha or 1)
    else
        love.graphics.setColor(1, 1, 1, alpha or 1)
    end
    Images.draw(name, x, y, sx, sy or sx, frame, rot or 0, ox or cw / 2, oy or ch / 2)
end

local function shade(x, y, w, h, alpha)
    love.graphics.setColor(0.01, 0.02, 0.04, alpha)
    Images.draw('bloom', x - w / 2, y - h / 2, w / 116, h / 116)
end

local function light(x, y, w, h, alpha, blue)
    local g = love.graphics
    g.setBlendMode('add')
    if blue then g.setColor(0.34, 0.88, 1, alpha)
    else g.setColor(1, 0.45, 0.15, alpha) end
    Images.draw('bloom', x - w / 2, y - h / 2, w / 116, h / 116)
    g.setBlendMode('alpha')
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

local function drawSouls(game, t, ox, oy)
    for index, kill in ipairs(IntroCutscene.kills) do
        local sx, sy = IntroCutscene.soulAt(kill, t, index)
        if sx then
            local x, y = feet(sx, sy, ox, oy)
            local charge = clamp01((t - (kill.t - 0.24)) / 0.24)
            local phase = t + index * 1.7
            local bob = (1.4 + 1.1 * sin(phase * 3.1)) * (1 - charge * 0.55)
            y = y - max(0, bob) * 0.6
            shade(x, y - 1, 29, 9, 0.7)
            light(x, y - 10, 68 + 26 * charge, 78 + 26 * charge,
                0.22 + 0.32 * charge, true)
            stamp('soul', x, y, 3, floor((game.storyClock * 8 + index * 2) % 9), 1)
            if charge > 0 then
                drawImage('blade_glint', x, y - 26, 0.11 + 0.06 * charge,
                    0.11 + 0.06 * charge, nil, 0, charge * 0.5, {0.8, 0.95, 1})
            end
        end
    end
end

local function drawOmi(game, t, ox, oy)
    local x, y = feet(IntroCutscene.OMIUS.x, IntroCutscene.OMIUS.y, ox, oy)
    shade(x, y - 1, 35, 10, 0.92)
    local frame, idle = IntroCutscene.poseAt(t)
    if idle < 1 then
        stamp('omi_blade', x, y, 3, frame, 1 - idle)
    end
    if idle > 0 then
        local cycle = floor((game.storyClock or t) * 6 + 8) % 32
        local reach = 7
        local bframe = 0
        if cycle < reach * 2 then bframe = min(cycle, reach * 2 - cycle) end
        stamp('omi', x, y, 3, bframe, idle)
    end
    -- Steel catches the light as the blade comes clear of its rest.
    local glint = glowAlpha(t, 2.58, 2.96)
    if glint > 0 then
        local gx, gy = x + 12.4, y - 21.6
        local size = 0.10 + 0.10 * glint
        drawImage('blade_glint', gx, gy, size, size, nil, t * 1.4,
            0.85 * glint, {0.86, 0.97, 1})
    end
    -- A second, smaller flash when the last soul breaks apart.
    local after = glowAlpha(t, 5.46, 5.9)
    if after > 0 then
        local gx, gy = x + 6, y - 20
        local size = 0.08 + 0.08 * after
        drawImage('blade_glint', gx, gy, size, size, nil, -t * 1.1,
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
            local s = 0.30 * scale
            local ax, ay = fx, fy - 11.0
            local rot = math.rad(kill.arcRot)
            g.setBlendMode('add')
            drawImage('sword_arc', ax, ay, s * 1.04, s * 1.04, nil, rot,
                alpha * 0.55, {0.72, 0.90, 1})
            g.setBlendMode('alpha')
            drawImage('sword_arc', ax, ay, s, s, nil, rot, alpha)
        end
    end
    g.setBlendMode('alpha')
end

local function drawBurst(kill, age, ox, oy)
    local g = love.graphics
    local kx, ky = feet(kill.to.x, kill.to.y, ox, oy)

    if age < 0.55 then
        local grow = min(1, age * 6)
        light(kx, ky - 8, 132 + 150 * grow, 112 + 124 * grow,
            0.55 * exp(-8 * age), true)
    end

    if age < 0.14 then
        local f = age / 0.14
        g.setBlendMode('add')
        stamp('soul', kx, ky - 1, 3 + 0.6 * f, floor(age * 72) % 9,
            (1 - f) * 0.82, false, {0.78, 0.94, 1})
        g.setBlendMode('alpha')
    end

    if age < 0.34 then
        local p = age / 0.34
        local s = 0.16 + 0.48 * easeOut(p)
        g.setBlendMode('add')
        drawImage('soul_ring', kx, ky - 7, s, s, nil, 0,
            (1 - p) ^ 1.3 * 0.80, {0.72, 0.93, 1})
        g.setBlendMode('alpha')
    end

    -- Rising wisps: deterministic particles, no shared mutable state.
    for i = 1, kill.wisps do
        local r1 = hash(kill.id, i * 1.37)
        local r2 = hash(kill.id + 7, i * 2.11)
        local r3 = hash(kill.id + 13, i * 3.7)
        local r4 = hash(kill.id + 29, i * 4.9)
        local life = 0.58 + r1 * 0.55
        if age < life then
            local p = age / life
            local ang = -pi / 2 + (r2 - 0.5) * 3.4
            local speed = 6 + r3 * 16
            local travel = speed * (age - 0.30 * age * age / life)
            local px = kx + cos(ang) * travel + sin(age * 3.2 + i) * 1.6
            local py = ky - 8 + sin(ang) * travel - 5 * age
            local alpha = min(1, age * 14) * (1 - p) ^ 1.1
            local size = 0.26 + r4 * 0.22
            local frame = floor(age * 9 + i) % 4
            g.setBlendMode('add')
            drawImage('soul_wisp', px, py, size, size * 1.15, frame, 0,
                alpha * 0.95, {0.74, 0.93, 1}, 8, 16)
            g.setBlendMode('alpha')
        end
    end

    if age < 0.5 then
        g.setBlendMode('add')
        for i = 1, 8 do
            local r1 = hash(kill.id + 41, i * 1.93)
            local r2 = hash(kill.id + 53, i * 2.63)
            local r3 = hash(kill.id + 67, i * 3.11)
            local life = 0.28 + r1 * 0.22
            if age < life then
                local p = age / life
                local ang = r2 * 2 * pi
                local travel = (8 + r3 * 20) * age
                local px = kx + cos(ang) * travel
                local py = ky - 6 + sin(ang) * travel - 6 * age
                g.setColor(0.86, 0.97, 1, (1 - p) * 0.9)
                g.rectangle('fill', floor(px), floor(py), 1.2, 1.2)
            end
        end
        g.setBlendMode('alpha')
    end
end

function CutsceneView.drawWorld(game, ox, oy)
    if not IntroCutscene.isDispatch(game) then return end
    local t = IntroCutscene.elapsed(game)
    local g = love.graphics
    g.setColor(1, 1, 1, 1)
    g.setBlendMode('alpha')

    drawSouls(game, t, ox, oy)
    local fx, fy = drawOmi(game, t, ox, oy)
    drawArcs(t, fx, fy)
    for _, kill in ipairs(IntroCutscene.kills) do
        local age = IntroCutscene.impactAge(kill, t)
        if age then drawBurst(kill, age, ox, oy) end
    end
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
