-- World sheets are horizontal strips of square cels; UI paintings and props
-- are single images. Cache the quads along with the source, not per actor.
local Images, cache = {}, {}

function Images.get(name)
    if not cache[name] then
        local path = name == 'sword_still' and 'assets/sprites/player_greatsword.png'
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
