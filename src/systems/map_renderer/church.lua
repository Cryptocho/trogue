local Config = require("src.config")
local StoryChurch = require("src.ui.story_church")
local Common = require("src.systems.map_renderer.common")

local Church = {}
local CHURCH_METADATA_PATH = "assets/church/tileset/metadata.json"
local TILE_FLOOR = 20
local TILE_WALL = 21
local TILE_EMPTY = 30
local drawPosition = Common.drawPosition
local drawPassage = Common.drawPassage
local drawMemory = Common.drawMemory

local function readChurchMetadata()
    local filesystem = love and love.filesystem
    if not filesystem or type(filesystem.read) ~= "function" then return nil end

    local ok, contents = pcall(filesystem.read, CHURCH_METADATA_PATH)
    if ok and type(contents) == "string" then
        return contents
    end
    return nil
end

function Church.loadFloorQuads(self, churchFloorImg)
    self.church.floorQuads = {}
    local jsonStr = readChurchMetadata()
    if not jsonStr then return end

    local pos = 1
    while true do
        local idStart, idEnd = jsonStr:find('"id"%s*:%s*"([^"]+)"', pos)
        if not idStart then break end

        -- Find corners block
        local cornersStart, cornersEnd = jsonStr:find('"corners"%s*:%s*%{[^%}]+%}', idEnd)
        if cornersStart then
            local cornersBlock = jsonStr:sub(cornersStart, cornersEnd)
            local nw = cornersBlock:find('"NW"%s*:%s*"upper"') and 1 or 0
            local ne = cornersBlock:find('"NE"%s*:%s*"upper"') and 1 or 0
            local sw = cornersBlock:find('"SW"%s*:%s*"upper"') and 1 or 0
            local se = cornersBlock:find('"SE"%s*:%s*"upper"') and 1 or 0
            local key = nw + ne * 2 + sw * 4 + se * 8

            -- Find bounding_box
            local bbStart, bbEnd, bb_x, bb_y, bb_w, bb_h = jsonStr:find(
                '"bounding_box"%s*:%s*%{%s*"x"%s*:%s*(%d+)%s*,%s*"y"%s*:%s*(%d+)%s*,%s*"width"%s*:%s*(%d+)%s*,%s*"height"%s*:%s*(%d+)',
                cornersEnd
            )
            if bbStart then
                self.church.floorQuads[key] = love.graphics.newQuad(
                    tonumber(bb_x), tonumber(bb_y), tonumber(bb_w), tonumber(bb_h),
                    churchFloorImg:getDimensions()
                )
                pos = bbEnd
            else
                pos = idEnd
            end
        else
            pos = idEnd
        end
    end
end

function Church.loadAssets(self)
    local churchFloorOk, churchFloorImg = pcall(love.graphics.newImage, "assets/church/tileset/tileset.png")
    if churchFloorOk then
        churchFloorImg:setFilter("nearest", "nearest")
        self.church.floorTilesetImage = churchFloorImg
        Church.loadFloorQuads(self, churchFloorImg)
    end
end

local function resetMap(church)
    church.floorCornerKeys = {}
    church.objectMap = {}
end

function Church.createState()
    local church = {
        floorQuads = {},
        objectImages = {},
    }
    resetMap(church)
    return church
end

function Church.beginMap(self, active, wasActive)
    if active or wasActive then resetMap(self.church) end
end

function Church.tileAt(self, char, x, y)
    if char == "#" then return TILE_WALL end
    if char == "." or char == "E" then return TILE_FLOOR end
    if char == "x" then return TILE_EMPTY end
    self.church.objectMap[y] = self.church.objectMap[y] or {}
    self.church.objectMap[y][x] = char
    return TILE_FLOOR
end

function Church.prepare(self)
    -- lower=0 base floor variant, upper=1 alternate floor variant
    -- For a floor tile, check diagonal neighbors: if NOT floor, set corner bit
    -- NW=bit0, NE=bit1, SW=bit2, SE=bit3
    self.church.floorCornerKeys = {}
    local isFloorTile = function(px, py)
        if px < 1 or px > self.width or py < 1 or py > self.height then
            return false  -- out of bounds = non-floor (use wall variant)
        end
        local t = self.tiles[py][px]
        return t == TILE_FLOOR
    end
    for y = 1, self.height do
        self.church.floorCornerKeys[y] = {}
        for x = 1, self.width do
            if self.tiles[y][x] == TILE_FLOOR then
                -- For floor at (x,y), each corner is shared with a diagonal neighbor.
                -- NW corner: shared with (x-1, y-1), NE: (x, y-1), SW: (x-1, y), SE: (x, y)
                -- If the neighbor is NOT floor, that corner is "upper" (border meeting wall)
                local nw = isFloorTile(x - 1, y - 1) and 0 or 1
                local ne = isFloorTile(x, y - 1) and 0 or 1
                local sw = isFloorTile(x - 1, y) and 0 or 1
                local se = isFloorTile(x, y) and 0 or 1
                self.church.floorCornerKeys[y][x] = nw + ne * 2 + sw * 4 + se * 8
            end
        end
    end
end

Church.matches = StoryChurch.matches
Church.foreground = StoryChurch.foreground
Church.drawFixture = StoryChurch.drawFixture

function Church.draw(self, startX, endX, startY, endY, offsetX, offsetY, fogOfWar)
    if StoryChurch.matches(self) then
        -- Hand-painted nave: retain the exact same explored cells and
        -- exit marker. Its solid fixtures share the actor depth pass.
        for y = startY, endY do
            for x = startX, endX do
                local fog = fogOfWar and fogOfWar:getFogAlpha(x, y) or 0
                if fog < 1 and self.tiles[y][x] ~= TILE_EMPTY then
                    local sx, sy = drawPosition(x, y, offsetX, offsetY)
                    StoryChurch.drawTile(x, y, sx, sy, fog)
                    if self:isExitTile(x, y) then
                        drawPassage(self, sx, sy, fog)
                        love.graphics.setColor(1, 1, 1, 1)
                    end
                end
            end
        end
        StoryChurch.drawOverlay(self, startX, endX, startY, endY,
            offsetX, offsetY, fogOfWar)
        return
    end
    -- Keep the floor, sorted objects and fog in separate passes.
    -- Pass 1: floors, walls, empty (all ground layer)
    for y = startY, endY do
        for x = startX, endX do
            if fogOfWar and fogOfWar:getFogAlpha(x, y) >= 1 then goto nextFloor end
            local tileIndex = self.tiles[y][x]
            local screenX, screenY = drawPosition(x, y, offsetX, offsetY)

            if tileIndex == TILE_FLOOR then
                -- Draw wooden floor using Wang tile corner matching
                local key = self.church.floorCornerKeys[y] and self.church.floorCornerKeys[y][x]
                if key and self.church.floorQuads[key] then
                    love.graphics.draw(self.church.floorTilesetImage, self.church.floorQuads[key], screenX, screenY)
                else
                    -- Fallback: dark wood color
                    love.graphics.setColor(0.30, 0.22, 0.16, 1)
                    love.graphics.rectangle("fill", screenX, screenY, Config.TILE_SIZE, Config.TILE_SIZE)
                    love.graphics.setColor(1, 1, 1, 1)
                end
            elseif tileIndex == TILE_WALL then
                -- Draw wall: solid dark grey stone
                love.graphics.setColor(0.35, 0.32, 0.30, 1)
                love.graphics.rectangle("fill", screenX, screenY, Config.TILE_SIZE, Config.TILE_SIZE)
                love.graphics.setColor(1, 1, 1, 1)
            end
            ::nextFloor::
        end
    end

    -- Pass 2: objects sorted by y (larger objects drawn first at same y, smaller on top)
    local objectDrawList = {}
    for y = startY, endY do
        for x = startX, endX do
            local obj = self.church.objectMap[y] and self.church.objectMap[y][x]
            if obj and obj ~= "E" and (not fogOfWar or fogOfWar:getFogAlpha(x, y) < 1) then
                local objData = self.church.objectImages[obj]
                if objData then
                    local screenX, screenY = drawPosition(x, y, offsetX, offsetY)
                    local drawX = screenX + Config.TILE_SIZE / 2 - objData.regionW / 2
                    local drawY = screenY + Config.TILE_SIZE / 2 - objData.regionH / 2
                    objectDrawList[#objectDrawList + 1] = {
                        x = drawX, y = drawY,
                        sortY = screenY + Config.TILE_SIZE / 2,
                        sortH = objData.regionH,
                        image = objData.image,
                        scaleX = objData.scaleX,
                        scaleY = objData.scaleY,
                    }
                end
            end
        end
    end
    table.sort(objectDrawList, function(a, b)
        if a.sortY ~= b.sortY then return a.sortY < b.sortY end
        return a.sortH > b.sortH
    end)
    for _, objDraw in ipairs(objectDrawList) do
        love.graphics.draw(objDraw.image, objDraw.x, objDraw.y, 0, objDraw.scaleX, objDraw.scaleY)
    end

    -- Pass 3: exit markers and fog
    for y = startY, endY do
        for x = startX, endX do
            local fogAlpha = fogOfWar and fogOfWar:getFogAlpha(x, y) or 0
            if fogAlpha >= 1 then goto nextMarker end
            local screenX, screenY = drawPosition(x, y, offsetX, offsetY)

            if self:isExitTile(x, y) then
                drawPassage(self, screenX, screenY, fogAlpha)
                love.graphics.setColor(1, 1, 1, 1)
            end

            if fogAlpha > 0 then
                drawMemory(screenX, screenY)
                love.graphics.setColor(1, 1, 1, 1)
            end
            ::nextMarker::
        end
    end
    return
end

return Church
