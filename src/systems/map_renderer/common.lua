local Config = require("src.config")
local Coordinates = require("src.core.coordinates")
local Viewport = require("src.ui.viewport")
local Common = {}

Common.TILE_FLOOR = 0
Common.TILE_WALL = 1
Common.TILE_TREE = 8
Common.TILE_GRASS = 9
Common.TILE_BUSH = 10

local function viewBounds(map, cameraX, cameraY)
    local tilePixels = Config.TILE_SIZE * Viewport.WORLD_SCALE
    local halfWidth = Viewport.WIDTH / tilePixels / 2
    local halfHeight = Viewport.HEIGHT / tilePixels / 2
    return math.max(1, math.floor(cameraX - halfWidth)),
        math.min(map.width, math.ceil(cameraX + halfWidth)),
        math.max(1, math.floor(cameraY - halfHeight)),
        math.min(map.height, math.ceil(cameraY + halfHeight))
end

-- Keep the exact tween offset used by actors, aiming and pointer conversion.
-- Flooring here before the 5x transform displaced the terrain by up to 5 px.
local function drawPosition(x, y, offsetX, offsetY)
    local wx, wy = Coordinates.tileToWorld(x, y)
    return wx + offsetX, wy + offsetY
end

local function forestTint(alpha)
    love.graphics.setColor(0.60, 0.66, 0.80, alpha or 1)
end

local function forestArtTint(alpha)
    love.graphics.setColor(0.72, 0.76, 0.89, alpha or 1)
end

local function forestGroundTint(map)
    if map.forest.artActive then forestArtTint() else forestTint() end
end

local function drawGroundProp(map, prop, tileX, tileY, offsetX, offsetY, fogOfWar)
    local v = prop.variant
    local screenX, screenY = drawPosition(tileX, tileY, offsetX, offsetY)
    local drawX = screenX + Config.TILE_SIZE / 2 - v.regionW / 2 + (prop.offsetX or 0)
    local drawY = screenY + Config.TILE_SIZE - v.regionH + (prop.offsetY or 0)
    if not fogOfWar then
        forestArtTint()
        love.graphics.draw(v.image, v.quad, drawX, drawY)
        return
    end

    if fogOfWar:getFogAlpha(tileX, tileY) >= 1 then return end
    local firstX = math.max(1, math.floor((drawX - (offsetX or 0)) / Config.TILE_SIZE) + 1)
    local firstY = math.max(1, math.floor((drawY - (offsetY or 0)) / Config.TILE_SIZE) + 1)
    local lastX = math.min(map.width,
        math.ceil((drawX + v.regionW - (offsetX or 0)) / Config.TILE_SIZE))
    local lastY = math.min(map.height,
        math.ceil((drawY + v.regionH - (offsetY or 0)) / Config.TILE_SIZE))
    v.sliceQuads = v.sliceQuads or {}
    for y = firstY, lastY do
        for x = firstX, lastX do
            if fogOfWar:getFogAlpha(x, y) < 1 then
                local cellX, cellY = drawPosition(x, y, offsetX, offsetY)
                local left, top = math.max(drawX, cellX), math.max(drawY, cellY)
                local right = math.min(drawX + v.regionW, cellX + Config.TILE_SIZE)
                local bottom = math.min(drawY + v.regionH, cellY + Config.TILE_SIZE)
                local width, height = right - left, bottom - top
                if width > 0 and height > 0 then
                    local sourceX = v.sourceX + left - drawX
                    local sourceY = v.sourceY + top - drawY
                    local key = table.concat({sourceX, sourceY, width, height}, ",")
                    local quad = v.sliceQuads[key]
                    if not quad then
                        quad = love.graphics.newQuad(
                            sourceX, sourceY, width, height, v.imageWidth, v.imageHeight)
                        v.sliceQuads[key] = quad
                    end
                    forestArtTint()
                    love.graphics.draw(v.image, quad, left, top)
                end
            end
        end
    end
end

local function drawMemory(x, y)
    love.graphics.setColor(0.035, 0.06, 0.12, 0.55)
    love.graphics.rectangle("fill", x, y, Config.TILE_SIZE, Config.TILE_SIZE)
end

local function drawPassage(map, x, y, fogAlpha)
    if map.isChurchMap then
        love.graphics.setColor(0.2, 0.8, 0.3, 0.13)
    else
        love.graphics.setColor(0.9, 0.7, 0.2, 0.13)
    end
    love.graphics.rectangle("fill", x, y, Config.TILE_SIZE, Config.TILE_SIZE)
    if fogAlpha == 0 then
        love.graphics.setColor(1, 1, 1, 1)
        map.world:getSystem("RenderSystem"):drawPassageMarker(x, y, map.isChurchMap)
    end
end

Common.viewBounds = viewBounds
Common.drawPosition = drawPosition
Common.forestTint = forestTint
Common.forestArtTint = forestArtTint
Common.forestGroundTint = forestGroundTint
Common.drawGroundProp = drawGroundProp
Common.drawMemory = drawMemory
Common.drawPassage = drawPassage

return Common
