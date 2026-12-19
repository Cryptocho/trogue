-- One authored 2K composition, aspect-fitted into any drawable size.
local Viewport = {}
local Layout = require("src.ui.layout_2k")

Viewport.WIDTH = Layout.W
Viewport.HEIGHT = Layout.H
Viewport.WORLD_SCALE = Layout.WORLD_SCALE
Viewport.UI_SCALE = Layout.UI_ART

function Viewport.worldScale()
    return Viewport.WORLD_SCALE
end

function Viewport.uiScale()
    return Viewport.UI_SCALE
end

local function validSize(value)
    return type(value) == "number" and value > 0 and value < math.huge
end

-- Returns the single presentation transform from native layout coordinates
-- to drawable coordinates. The native size is an exact identity transform.
function Viewport.presentation(drawableWidth, drawableHeight)
    drawableWidth = validSize(drawableWidth) and drawableWidth or Viewport.WIDTH
    drawableHeight = validSize(drawableHeight) and drawableHeight or Viewport.HEIGHT
    local scale = math.min(drawableWidth / Viewport.WIDTH, drawableHeight / Viewport.HEIGHT)
    local width, height = Viewport.WIDTH * scale, Viewport.HEIGHT * scale
    local x, y = (drawableWidth - width) / 2, (drawableHeight - height) / 2
    local left, top = math.ceil(x), math.ceil(y)
    local right, bottom = math.floor(x + width + 1e-9), math.floor(y + height + 1e-9)
    return {
        scale = scale,
        x = x,
        y = y,
        width = width,
        height = height,
        -- Clip only fully covered drawable pixels, so no world/UI pixel leaks
        -- into a letterbox bar when a fitted edge is subpixel-aligned.
        scissorX = left,
        scissorY = top,
        scissorWidth = math.max(0, right - left),
        scissorHeight = math.max(0, bottom - top),
        drawableWidth = drawableWidth,
        drawableHeight = drawableHeight,
    }
end

-- Inverse of presentation(), returning nil for points in letterbox bars.
function Viewport.toLogical(x, y, drawableWidth, drawableHeight)
    if type(x) ~= "number" or type(y) ~= "number" then return nil, nil end
    local transform = Viewport.presentation(drawableWidth, drawableHeight)
    if x < transform.scissorX or y < transform.scissorY
        or x >= transform.scissorX + transform.scissorWidth
        or y >= transform.scissorY + transform.scissorHeight then
        return nil, nil
    end
    return (x - transform.x) / transform.scale,
        (y - transform.y) / transform.scale
end

-- Map a polled or callback pointer using the current drawable dimensions.
function Viewport.mouseToLogical(x, y, graphics)
    if type(graphics) ~= "table" then
        local loveApi = rawget(_G, "love")
        graphics = type(loveApi) == "table" and loveApi.graphics
    end
    if type(graphics) == "table" and type(graphics.getDimensions) == "function" then
        local width, height = graphics.getDimensions()
        return Viewport.toLogical(x, y, width, height)
    end
    return Viewport.toLogical(x, y, Viewport.WIDTH, Viewport.HEIGHT)
end

-- Fog follows the logical tile. The side panels leave one tile of camera
-- travel, but the boss and console leave no room for vertical lag.
-- Keep the player tile under the centre of the viewport throughout movement.
function Viewport.cameraPosition(position, tween)
    if tween and tween.active then return tween.visualX, tween.visualY end
    return position.x, position.y
end

return Viewport
