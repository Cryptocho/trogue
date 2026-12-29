-- Three Saints Cathedral: a single painted plate under the fixed church plan.
-- The tall north wall holds three new stained-glass lancets and the Three
-- Saints murals (Father centered, Son and Holy Spirit to the right). Solid
-- pillars, pews and the high altar share the real map collision; hanging and
-- floor fixtures join the occlusion-aware depth pass with actors.
local Images = require('src.ui.story_images')
local TILE = require('src.config').TILE_SIZE
local Church = {}
local WIDTH, HEIGHT, TOP, BOTTOM = 49, 35, 96, 96
local quads = {}

function Church.adjustCameraY(cameraY)
    local t = math.max(0, math.min(1, (18 - cameraY) / 10))
    t = t * t * (3 - 2 * t)
    return math.max(3.25, cameraY - 5.5 * t)
end

function Church.matches(map)
    local exit = map.exitPos
    return map.isChurchMap and exit and map.width == WIDTH and map.height == HEIGHT
        and exit.x == 25 and exit.y == 34
end

function Church.drawTile(x, y, sx, sy, fogAlpha)
    local g = love.graphics
    local floor = Images.get('church/nave')
    local up = y == 1 and TOP or 0
    local down = y == HEIGHT and BOTTOM or 0
    local index = (y - 1) * WIDTH + x
    local quad = quads[index]
    if not quad then
        quad = g.newQuad((x - 1) * TILE, TOP + (y - 1) * TILE - up,
            TILE, TILE + up + down, floor:getDimensions())
        quads[index] = quad
    end
    if fogAlpha > 0 then g.setColor(0.45, 0.5, 0.58, 1) end
    g.draw(floor, quad, sx, sy - up)
    if fogAlpha > 0 then g.setColor(1, 1, 1, 1) end
end

-- Side lancets sit on the narrow outer wall columns. They stay in the ground
-- pass (behind actors) so walking past the aisle never fades the glass.
local sideWindows = {
    {x = 7, y = 16}, {x = 7, y = 26},
    {x = 43, y = 16}, {x = 43, y = 26},
}

function Church.drawOverlay(map, x1, x2, y1, y2, ox, oy, fogOfWar)
    local g = love.graphics
    local image = Images.get('church/side_window')
    local w, h = image:getDimensions()
    for _, window in ipairs(sideWindows) do
        if window.x >= x1 - 3 and window.x <= x2 + 3
            and window.y >= y1 - 5 and window.y <= y2 + 1 then
            local fog = fogOfWar and fogOfWar:getFogAlpha(window.x, window.y) or 0
            if fog < 1 then
                local px = ox + (window.x - 0.5) * TILE - math.floor(w / 2)
                local py = oy + window.y * TILE - h
                g.setColor(1, 1, 1, 1 - fog)
                g.draw(image, px, py)
            end
        end
    end
    g.setColor(1, 1, 1, 1)
end

local fixture = {O = 'pillar', T = 'pulpit', L = 'candelabra'}

function Church.foreground(map, x1, x2, y1, y2, ox, oy)
    local list = {}
    local function add(name, x, y, shiftY)
        -- Tall art anchored just outside the camera can still reach into view.
        if x < x1 - 6 or x > x2 + 6 or y < y1 - 8 or y > y2 + 2 then return end
        local image = Images.get('church/' .. name)
        local w, h = image:getDimensions()
        list[#list + 1] = {
            churchFixture = name, x = x, y = y,
            drawX = ox + (x - 0.5) * TILE - math.floor(w / 2),
            drawY = oy + y * TILE - h + (shiftY or 0), w = w, h = h,
        }
    end
    for y = y1, y2 do
        local row = map.church.objectMap[y]
        if row then
            for x = x1, x2 do
                local char = row[x]
                if fixture[char] then
                    add(fixture[char], x, y)
                end
            end
        end
    end
    add('altar', 25, 6)
    return list
end

function Church.drawFixture(item, alpha)
    local g = love.graphics
    local name = item.churchFixture
    local x, y, w, h = item.drawX, item.drawY, item.w, item.h
    local cx = x + w / 2
    local glow = Images.get('bloom')
    local sw, sh = w * 1.35, 14
    if name == 'altar' then sw, sh = w * 1.05, 16
    elseif name == 'pillar' then sw, sh = w * 1.25, 12
    elseif name == 'pulpit' then sw, sh = w * 1.6, 11
    elseif name == 'candelabra' then sw, sh = w * 1.7, 11 end
    g.setColor(0.01, 0.02, 0.06, 0.82 * alpha)
    g.draw(glow, cx - sw / 2, y + h - sh / 2, sw / 116, sh / 116)
    g.setColor(1, 1, 1, alpha)
    g.draw(Images.get('church/' .. name), x, y)
    if alpha == 1 and (name == 'candelabra' or name == 'altar' or name == 'pulpit') then
        local t = love.timer.getTime()
        local warmth = 0.88 + 0.08 * math.sin(7 * t + item.x) + 0.04 * math.sin(13 * t)
        g.setBlendMode('add')
        if name == 'candelabra' then
            local ww, hh = w * 2.1, 86
            g.setColor(1, 0.54, 0.16, 0.36 * warmth)
            g.draw(glow, cx - ww / 2, y + h * 0.20 - hh / 2, ww / 116, hh / 116)
        elseif name == 'altar' then
            for _, offset in ipairs({-34, 34}) do
                local ww, hh = 46, 42
                g.setColor(1, 0.58, 0.2, 0.25 * warmth)
                g.draw(glow, cx + offset - ww / 2, y + h * 0.17 - hh / 2,
                    ww / 116, hh / 116)
            end
        elseif name == 'pulpit' then
            local ww, hh = 52, 44
            g.setColor(1, 0.62, 0.24, 0.18 * warmth)
            g.draw(glow, cx - ww / 2, y + h * 0.28 - hh / 2, ww / 116, hh / 116)
        end
        g.setBlendMode('alpha')
    end
    g.setColor(1, 1, 1, 1)
end

return Church
