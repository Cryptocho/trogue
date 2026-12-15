-- Three Saints: a single painted stone and velvet floor under the fixed
-- church plan. The apse and the cutaway south stair extend past the map,
-- but each strip of masonry is revealed by its own wall cell.
local Images = require('src.ui.story_images')
local TILE = require('src.config').TILE_SIZE
local Church = {}
local WIDTH, HEIGHT, TOP, BOTTOM = 49, 35, 56, 60
local quads, strips = {}, {}

function Church.matches(map)
    local exit = map.exitPos
    return map.isChurchMap and exit and map.width == WIDTH and map.height == HEIGHT
        and exit.x == 23 and exit.y == 34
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

local fixture = {O = 'pillar', T = 'pulpit', L = 'candelabra'}

-- Hand fixtures to the same occlusion-aware depth pass as trees. Each []
-- pew and four-panel screen is cut by cell so even half-seen pews show
-- every visible blocked square. The hanging lamps do not block movement.
function Church.foreground(map, x1, x2, y1, y2, ox, oy)
    local list = {}
    local function add(name, x, y, strip, shiftY)
        if x < x1 or x > x2 or y < y1 or y > y2 then return end
        local image = Images.get('church/' .. name)
        local w, h = image:getDimensions()
        local quad
        if strip then
            local key = name .. strip
            quad = strips[key] or love.graphics.newQuad(strip * TILE, 0, TILE, h, w, h)
            strips[key], w = quad, TILE
        end
        list[#list + 1] = {
            churchFixture = name, x = x, y = y, quad = quad,
            drawX = ox + (x - 0.5) * TILE - math.floor(w / 2),
            drawY = oy + y * TILE - h + (shiftY or 0), w = w, h = h,
        }
    end
    for y = y1, y2 do
        local row = map.churchObjectMap[y]
        for x = x1, x2 do
            local char = row[x]
            if char == '[' or char == ']' then
                add('bench', x, y, char == '[' and 0 or 1)
            elseif char == 'S' then
                add('stained_glass', x, y, (x - 15) % 4)
            elseif char == 'O' and y > 19 and y < 25 then
                add('plinth', x, y)
            elseif fixture[char] then
                add(fixture[char], x, y)
            end
        end
    end
    add('shrine', 25, 9)
    add('chandelier', 17, 28, nil, -5)
    add('chandelier', 29, 28, nil, -5)
    return list
end

function Church.drawFixture(item, alpha)
    local g = love.graphics
    local name = item.churchFixture
    local x, y, w, h = item.drawX, item.drawY, item.w, item.h
    local cx = x + w / 2
    local glow = Images.get('bloom')
    if name ~= 'chandelier' then
        g.setColor(0.01, 0.02, 0.06, 0.85 * alpha)
        g.draw(glow, cx - w, y + h - 9, 2 * w / 116, 14 / 116)
    end
    g.setColor(1, 1, 1, alpha)
    local image = Images.get('church/' .. name)
    if item.quad then g.draw(image, item.quad, x, y)
    else g.draw(image, x, y) end
    if alpha == 1 and (name == 'chandelier' or name == 'candelabra' or name == 'shrine') then
        local t = love.timer.getTime()
        local warmth = 0.28 + 0.05 * math.sin(7 * t + item.x) + 0.02 * math.sin(13 * t)
        local cy = y + h * (name == 'candelabra' and 0.21 or 0.56)
        g.setBlendMode('add')
        g.setColor(1, 0.54, 0.16, warmth)
        g.draw(glow, cx - w, cy - 44, 2 * w / 116, 88 / 116)
        g.setBlendMode('alpha')
    end
    g.setColor(1, 1, 1, 1)
end

return Church
