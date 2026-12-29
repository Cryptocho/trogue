local Skin = require('src.ui.skin')
local Images = require('src.ui.story_images')
local Layout = require('src.ui.story_layout')
local P = Skin.PAL
local Draw = {}
local floor = math.floor
local lines = Skin.wrap
local art = Skin.drawArt

function Draw.fill(x, y, w, h, c, alpha)
    local g = love.graphics
    g.setColor(c[1], c[2], c[3], alpha or 1)
    g.rectangle('fill', x, y, w, h)
end

function Draw.text(s, x, y, w, size, c, align, shadow)
    Skin.text(love.graphics, s, x, y, w, size, c or P.text, align, shadow)
end

function Draw.paragraph(s, x, y, w, height, size, c, gap, align)
    local rows = lines(s, w, size)
    while #rows * (size + gap) - gap > height and size > 18 do
        size = size - 1
        rows = lines(s, w, size)
    end
    for i, line in ipairs(rows) do
        Draw.text(line, x, y + (i - 1) * (size + gap), w, size, c, align)
    end
end

function Draw.image(name, x, y, scale, frame, opacity)
    love.graphics.setColor(1, 1, 1, opacity or 1)
    Images.draw(name, x, y, scale, scale, frame)
end

function Draw.centered(name, x, y, scale, frame)
    local w, h = Images.get(name):getDimensions()
    if frame then w = h end
    Draw.image(name, floor(x - w * scale / 2), floor(y - h * scale / 2), scale, frame)
end

function Draw.button(r, label, detail, selected, hovered, disabled, centeredLabel)
    local active = (selected or hovered) and not disabled
    local ink = disabled and P.textDim or active and P.focus or P.text
    local size = r.h < 85 and 24 or 32
    local top = floor(r.y + (r.h - size - (detail and 40 or 0)) / 2)
    local x = centeredLabel and floor(r.x + (r.w - Skin.getFont(size):getWidth(label)) / 2) or r.x + 64
    if hovered and not disabled then
        Skin.drawSoftPlate(r.x, r.y, r.w, r.h, 0.76)
        x = x + 6
    end
    if selected and r.w >= 320 then
        local left = centeredLabel and r.x + floor((r.w - 320) / 2) or x - 26
        art('vermilion', left, top, 1, disabled and 0.58 or hovered and 1 or 0.73)
    end
    if r.h >= 85 or active or selected then
        local opacity = selected and disabled and 0.58
            or active and (selected and 1 or 0.80) or 0.43
        art('dart', x - 42, top + floor((size - 32) / 2), 1, opacity)
    end
    Draw.text(label, x, top, r.w - 64, size, ink, 'left', true)
    if detail then
        Draw.paragraph(detail, centeredLabel and r.x or x, top + size + 14,
            centeredLabel and r.w or r.w - 82, 28, 23,
            active and P.text or P.textDim, 4, centeredLabel and 'center' or 'left')
    end
end

function Draw.actionButtons(v, start)
    local p = v.panel
    local first, last = Layout.visibleChoiceRange(p)
    for i = math.max(first, start or first), last do
        local option = p.choices[i]
        local detail, disabled = option.detail, option.enabled == false
        if option.id == 'travel_confirm' then detail = nil end
        local middle = p.kind == 'selection' or p.kind == 'journal' or p.kind == 'note'
        Draw.button(v.controls[i], option.label, detail, i == p.selected, i == v.hover, disabled, middle)
    end
    if v.controls.back then
        local label = p.kind == 'selection' and 'Esc  退出' or 'Esc  返回'
        Draw.button(v.controls.back, label, nil, false, v.hover == 'back', false, true)
    end
end

return Draw
