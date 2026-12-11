-- Shared logical-drawable sizing for the pixel-art world and user interface.
-- Keep viewport policy here so render and input use the same scale contract.
local Viewport = {}
local Config = require("src.config")

local function validDimension(value)
    return type(value) == "number" and value == value and value > 0 and value < math.huge
end

function Viewport.worldScale(width, height)
    if not validDimension(width) or not validDimension(height) then return Config.SCALE end
    return math.max(1, math.floor(math.min(width / 320, height / 240)))
end

function Viewport.uiScale(width, height)
    if not validDimension(width) or not validDimension(height) then return 1 end
    return math.max(0.5, math.min(3, width / 640, height / 480))
end

-- Choose a centered, windowed startup size. Very small displays use a 4:3
-- shape; larger displays get a 16:9 window capped by 85% margins and aspect.
function Viewport.startupSize(desktopWidth, desktopHeight)
    if not validDimension(desktopWidth) or not validDimension(desktopHeight) then
        return 640, 480
    end

    local maxWidth = math.floor(desktopWidth * 0.85)
    local maxHeight = math.floor(desktopHeight * 0.85)
    if desktopWidth < 1280 or desktopHeight < 720 then
        local height = math.min(maxHeight, math.floor(maxWidth * 3 / 4))
        local width = math.floor(height * 4 / 3)
        return math.max(320, width), math.max(240, height)
    end

    local width = math.min(maxWidth, math.floor(maxHeight * 16 / 9))
    local height = math.floor(width * 9 / 16)
    return math.max(320, width), math.max(240, height)
end


return Viewport
