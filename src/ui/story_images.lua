-- World sheets are horizontal strips of square cels; UI paintings and props
-- are single images. Cache the quads along with the source, not per actor.
local Images, cache = {}, {}

-- Keep the original plates intact for standalone scenes. The road's outermost
-- rows contain a baked-in hedge; dissolve it earlier than the wagon tracks.
local function blendedPlate(name)
    local data = love.image.newImageData('assets/story/' .. name .. '.png')
    local w, h = data:getDimensions()
    local convoy = name == 'road'
    data:mapPixel(function(x, y, r, g, b, a)
        local dx = math.min(x, w - x - 1)
        local dy = math.min(y, h - y - 1)
        local edge = math.min(dx / (convoy and 170 or 104),
            (dy - (convoy and 28 or 0)) / (convoy and 100 or 70))
        if edge <= 0 then return r, g, b, 0 end
        if edge >= 1 then return r, g, b, a end
        local noise = love.math.noise
        local roughness = (noise(x / 29, y / 29) - 0.5) * 0.5
            + (noise(x / 4, y / 4) - 0.5) * 0.23
        local t = edge + 4 * edge * (1 - edge) * roughness
        t = math.max(0, math.min(1, t))
        return r, g, b, a * t * t * (3 - 2 * t)
    end)
    return data
end

function Images.get(name)
    if not cache[name] then
        local plate = name:match('^overworld/(.+)$')
        local path = plate and blendedPlate(plate)
            or name == 'sword_still' and 'assets/sprites/player_greatsword.png'
            or (name:match('^rothenforst/') or name:match('^old_bridge/')
                or name:match('^church/')) and 'assets/' .. name .. '.png'
            or 'assets/story/' .. name .. '.png'
        local image = love.graphics.newImage(path)
        image:setFilter('nearest', 'nearest')
        cache[name] = {image = image}
    end
    return cache[name].image
end

function Images.draw(name, x, y, sx, sy, frame, angle, cx, cy)
    local g = love.graphics
    local image = Images.get(name)
    if frame then
        local entry = cache[name]
        if not entry[frame] then
            local side = image:getHeight()
            entry[frame] = g.newQuad(frame * side, 0, side, side, image:getDimensions())
        end
        g.draw(image, entry[frame], x, y, angle or 0, sx, sy or sx, cx or 0, cy or 0)
    else
        g.draw(image, x, y, angle or 0, sx, sy or sx, cx or 0, cy or 0)
    end
end

return Images
