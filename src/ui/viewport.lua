-- One native canvas for the fixed 2K fullscreen composition.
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

-- Fog follows the logical tile. The side panels leave one tile of camera
-- travel, but the boss and console leave no room for vertical lag.
function Viewport.cameraPosition(position, tween)
    local x, y = position.x, position.y
    if not (tween and tween.active) then return x, y end
    return math.max(x - 1, math.min(x + 1, tween.visualX)), y
end

return Viewport
