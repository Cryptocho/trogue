local Common = require("src.systems.map_renderer.common")
local Forest = require("src.systems.map_renderer.forest")
local Church = require("src.systems.map_renderer.church")
local Village = require("src.systems.map_renderer.village")

local Drawing = {}
local viewBounds = Common.viewBounds
local drawPosition = Common.drawPosition
local forestTint = Common.forestTint
local forestGroundTint = Common.forestGroundTint
local drawMemory = Common.drawMemory
local drawPassage = Common.drawPassage
local TILE_FLOOR = Common.TILE_FLOOR
local TILE_GRASS = Common.TILE_GRASS
local TILE_TREE = Common.TILE_TREE
local TILE_BUSH = Common.TILE_BUSH

function Drawing.draw(self, cameraX, cameraY, offsetX, offsetY, fogOfWar, game)
    local startX, endX, startY, endY = viewBounds(self, cameraX, cameraY)
    local overworld = self.mapType == "overworld"
    local forestGroundProps = overworld or (self.mapType == "forest" and self.forest.propsImage ~= nil)
    love.graphics.setColor(1, 1, 1, 1)

    if self.isVillageMap then
        Village.draw(self, startX, endX, startY, endY, offsetX, offsetY, fogOfWar)
        return
    end

    if self.isChurchMap then
        Church.draw(self, startX, endX, startY, endY, offsetX, offsetY, fogOfWar)
        return
    end

    -- Tint the terrain only; actors and loot draw in their own palette.
    forestTint()
    for y = startY, endY do
        for x = startX, endX do
            local tileIndex = self.tiles[y][x]
            local screenX, screenY = drawPosition(x, y, offsetX, offsetY)
            local fogAlpha = fogOfWar and fogOfWar:getFogAlpha(x, y) or 0
            if fogAlpha >= 1 then goto nextTile end

            if tileIndex == TILE_FLOOR or tileIndex == TILE_GRASS
                or tileIndex == TILE_TREE or tileIndex == TILE_BUSH then
                Forest.drawGroundTile(self, tileIndex, x, y, screenX, screenY, overworld)
            else
                forestTint()
                local quad = self.quads[tileIndex]
                if quad then love.graphics.draw(self.tileset, quad, screenX, screenY) end
            end

            if self.entrancePos and x == self.entrancePos.x and y == self.entrancePos.y then
                drawPassage(self, screenX, screenY, fogAlpha)
                forestGroundTint(self)
            end
            if self.villageEntrancePos and x == self.villageEntrancePos.x
                and y == self.villageEntrancePos.y then
                drawPassage(self, screenX, screenY, fogAlpha)
                forestTint()
            end

            -- Unknown tiles were skipped; only remembered ground needs fog.
            if fogAlpha > 0 and not forestGroundProps then
                drawMemory(screenX, screenY)
                forestGroundTint(self)
            end
            ::nextTile::
        end
    end

    if forestGroundProps then
        Forest.drawGroundProps(self, startX, endX, startY, endY,
            offsetX, offsetY, fogOfWar, game, overworld)
    end
    love.graphics.setColor(1, 1, 1, 1)
end

function Drawing.getTreePositions(self, cameraX, cameraY, offsetX, offsetY, fogOfWar)
    local startX, endX, startY, endY = viewBounds(self, cameraX, cameraY)
    if Church.matches(self) then
        return Church.foreground(self, startX, endX, startY, endY, offsetX, offsetY)
    end
    if self.isVillageMap then
        return Village.getTreePositions(self, startX, endX, startY, endY, offsetX, offsetY)
    end
    return Forest.getTreePositions(self, startX, endX, startY, endY,
        offsetX, offsetY, fogOfWar)
end

function Drawing.drawSingleTree(self, tree, alpha, keepAnchor, visibilityAlpha)
    if tree.churchFixture then return Church.drawFixture(tree, alpha) end
    if tree.tileType == "village" then return Village.drawObjectTree(self, tree, alpha) end
    return Forest.drawTree(self, tree, alpha, keepAnchor, visibilityAlpha)
end

return Drawing
