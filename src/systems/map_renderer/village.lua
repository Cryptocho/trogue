local Config = require("src.config")
local Thorsby = require("src.data.thorsby")
local Common = require("src.systems.map_renderer.common")

local Village = {}
local TILE_TREE = Common.TILE_TREE
local TILE_EMPTY = 30
local TILE_GRASS = 40
local TILE_MUD = 41
local TILE_VILLAGE_GRASS = TILE_GRASS
local TILE_VILLAGE_MUD = TILE_MUD
local VILLAGE_TINT = {0.76, 0.78, 0.88}
local VILLAGE_GLOW_SPAN = 380
local drawPosition = Common.drawPosition
local drawPassage = Common.drawPassage
local drawMemory = Common.drawMemory

function Village.tileAt(self, char, x, y)
    local groundRow = Thorsby.ground[y]
    local groundChar = groundRow and groundRow:sub(x, x) or "."
    if char == "x" or groundChar == "x" then return TILE_EMPTY end
    if char == "^" then return TILE_TREE end
    if Thorsby.objects[char] then
        self.village.objectMap[y] = self.village.objectMap[y] or {}
        self.village.objectMap[y][x] = char
    end
    return groundChar == "," and TILE_MUD or TILE_GRASS
end

function Village.loadAssets(self)
    -- Thorsby village ground: 16-tile Wang set keyed by 4 corner bits.
    self.village.floorQuads = {}
    local okVillageFloor, villageFloorImg = pcall(love.graphics.newImage, "assets/thorsby/tileset/tileset.png")
    if okVillageFloor then
        villageFloorImg:setFilter("nearest", "nearest")
        self.village.floorImage = villageFloorImg
        local okTiles, tileSet = pcall(require, "assets.thorsby.tileset.tileset")
        if okTiles and type(tileSet) == "table" and type(tileSet.tiles) == "table" then
            local sheetW, sheetH = villageFloorImg:getDimensions()
            for key, rect in pairs(tileSet.tiles) do
                self.village.floorQuads[tonumber(key)] = love.graphics.newQuad(
                    rect.x, rect.y, rect.w, rect.h, sheetW, sheetH)
            end
        end
    end

    -- Village props: trimmed sprites anchored bottom-centre on their tile.
    self.village.objectImages = {}
    for char, def in pairs(Thorsby.objects) do
        local ok, img = pcall(love.graphics.newImage, "assets/thorsby/objects/" .. def.sprite .. ".png")
        if ok then
            img:setFilter("nearest", "nearest")
            local imgW, imgH = img:getDimensions()
            self.village.objectImages[char] = {
                image = img,
                quad = love.graphics.newQuad(0, 0, imgW, imgH, imgW, imgH),
                w = imgW,
                h = imgH,
            }
        end
    end

    -- Campfire flicker strip: frame 0 matches objects/campfire.png (40x52).
    self.village.fireQuads = {}
    self.village.fireSheet = nil
    local okFireSheet, fireSheet = pcall(love.graphics.newImage,
        "assets/thorsby/objects/campfire_sheet.png")
    if okFireSheet then
        fireSheet:setFilter("nearest", "nearest")
        self.village.fireSheet = fireSheet
        local sheetW, sheetH = fireSheet:getDimensions()
        for index = 0, 8 do
            self.village.fireQuads[#self.village.fireQuads + 1] = love.graphics.newQuad(
                index * 40, 0, 40, 52, sheetW, sheetH)
        end
    end

    -- Ground scatter quads cropped from the shared Decorations sheet.
    self.village.decals = {}
    local okDecor, decorImg = pcall(love.graphics.newImage, "assets/Decorations.png")
    if okDecor then
        decorImg:setFilter("nearest", "nearest")
        self.village.decorImage = decorImg
        local decorW, decorH = decorImg:getDimensions()
        for _, decal in ipairs(Thorsby.decals) do
            self.village.decals[#self.village.decals + 1] = {
                quad = love.graphics.newQuad(decal.x, decal.y, decal.w, decal.h, decorW, decorH),
                w = decal.w, h = decal.h, ox = decal.ox, oy = decal.oy,
            }
        end
    end

    -- Warm additive halo drawn under the campfire.
    self.village.glowImage = nil
    local okGlow, glowImg = pcall(love.graphics.newImage, "assets/thorsby/fx/fire_glow.png")
    if okGlow then
        glowImg:setFilter("linear", "linear")
        self.village.glowImage = glowImg
    end
end

local function resetMap(village)
    village.cornerKeys = {}
    village.objectMap = {}
    village.scenery = {}
    village.glows = {}
end

function Village.createState()
    local village = {
        floorQuads = {},
        objectImages = {},
        fireQuads = {},
        fireFrame = 1,
        decals = {},
    }
    resetMap(village)
    return village
end

function Village.beginMap(self, active, wasActive)
    if active or wasActive then resetMap(self.village) end
end

function Village.prepare(self)
    -- Village ground: corner-based Wang tiles, mud is the upper terrain.
    -- Each corner takes the terrain of the cell above-left of that corner
    -- (the same rule as the church floor), so adjacent tiles agree.
    local isMudTile = function(px, py)
        if px < 1 or px > self.width or py < 1 or py > self.height then
            return false
        end
        return self.tiles[py][px] == TILE_VILLAGE_MUD
    end
    for y = 1, self.height do
        self.village.cornerKeys[y] = {}
        for x = 1, self.width do
            local tile = self.tiles[y][x]
            if tile == TILE_VILLAGE_GRASS or tile == TILE_VILLAGE_MUD or tile == TILE_TREE then
                local nw = isMudTile(x - 1, y - 1) and 1 or 0
                local ne = isMudTile(x, y - 1) and 1 or 0
                local sw = isMudTile(x - 1, y) and 1 or 0
                local se = isMudTile(x, y) and 1 or 0
                self.village.cornerKeys[y][x] = nw + ne * 2 + sw * 4 + se * 8
            end
        end
    end

    -- Blocked prop footprints and bottom-centre anchored scenery entries.
    for y = 1, self.height do
        for x = 1, self.width do
            local char = self.village.objectMap[y] and self.village.objectMap[y][x]
            if char then
                local visual = self.village.objectImages[char]
                if visual then
                    local image, quad = visual.image, visual.quad
                    if char == "f" and self.village.fireSheet
                        and #self.village.fireQuads > 0 then
                        image = self.village.fireSheet
                        quad = self.village.fireQuads[1]
                    end
                    self.village.scenery[#self.village.scenery + 1] = {
                        char = char,
                        x = x, y = y,
                        drawX = (x - 0.5) * Config.TILE_SIZE - visual.w / 2,
                        drawY = y * Config.TILE_SIZE - visual.h,
                        w = visual.w, h = visual.h,
                        image = image,
                        quad = quad,
                    }
                end
            end
        end
    end
    for _, fire in ipairs(Thorsby.fires or {}) do
        self.village.glows[#self.village.glows + 1] = { x = fire.x, y = fire.y }
    end
end

function Village.draw(self, startX, endX, startY, endY, offsetX, offsetY, fogOfWar)
    local tileSize = Config.TILE_SIZE
    local tint = VILLAGE_TINT

    if self.village.floorImage and next(self.village.floorQuads) ~= nil then
        love.graphics.setColor(tint[1], tint[2], tint[3], 1)
        for y = startY, endY do
            for x = startX, endX do
                local fogAlpha = fogOfWar and fogOfWar:getFogAlpha(x, y) or 0
                if fogAlpha >= 1 then goto nextVillageGround end
                local tileIndex = self.tiles[y][x]
                if tileIndex == TILE_VILLAGE_GRASS or tileIndex == TILE_VILLAGE_MUD
                    or tileIndex == TILE_TREE then
                    local screenX, screenY = drawPosition(x, y, offsetX, offsetY)
                    local key = self.village.cornerKeys[y] and self.village.cornerKeys[y][x]
                    local quad = key and self.village.floorQuads[key]
                    if quad then
                        love.graphics.draw(self.village.floorImage, quad, screenX, screenY)
                    end
                    -- Deterministic scatter keeps the 16px turf from reading flat.
                    if tileIndex ~= TILE_TREE and self.village.decorImage
                        and #self.village.decals > 0 then
                        local hash = (x * 73 + y * 151 + x * y * 7) % 100
                        if hash < 11 then
                            local decal = self.village.decals[(hash % #self.village.decals) + 1]
                            local decalX = screenX + tileSize / 2 - decal.w / 2 + decal.ox
                            local decalY = screenY + tileSize / 2 - decal.h / 2 + decal.oy
                            love.graphics.draw(self.village.decorImage, decal.quad, decalX, decalY)
                        end
                    end
                end
                ::nextVillageGround::
            end
        end
    end
    love.graphics.setColor(1, 1, 1, 1)

    -- Campfire halo: additive warm light on the ground, with a small flicker.
    local clock = love.timer and love.timer.getTime and love.timer.getTime() or 0
    if #self.village.fireQuads > 0 then
        self.village.fireFrame = (math.floor(clock * 9) % #self.village.fireQuads) + 1
    end
    if self.village.glowImage then
        local glowW, glowH = self.village.glowImage:getDimensions()
        for _, fire in ipairs(self.village.glows) do
            local fogAlpha = fogOfWar and fogOfWar:getFogAlpha(fire.x, fire.y) or 0
            if fogAlpha < 1 then
                local flicker = 0.9 + 0.08 * math.sin(clock * 6.7 + fire.x * 0.7)
                    + 0.04 * math.sin(clock * 11.3 + fire.y)
                local pulse = 1 + 0.035 * math.sin(clock * 5.2 + fire.x)
                local screenX, screenY = drawPosition(fire.x, fire.y, offsetX, offsetY)
                local glowX = screenX + tileSize / 2
                local glowY = screenY + tileSize * 0.45
                local span = VILLAGE_GLOW_SPAN * pulse
                love.graphics.setBlendMode("add")
                love.graphics.setColor(1, 1, 1, (1 - fogAlpha) * flicker)
                love.graphics.draw(self.village.glowImage, glowX, glowY, 0,
                    span / glowW, span / glowH, glowW / 2, glowH / 2)
                love.graphics.setBlendMode("alpha")
                love.graphics.setColor(1, 1, 1, 1)
            end
        end
    end

    -- Exit marker and remembered-ground fog.
    for y = startY, endY do
        for x = startX, endX do
            local fogAlpha = fogOfWar and fogOfWar:getFogAlpha(x, y) or 0
            if fogAlpha >= 1 then goto nextVillageMarker end
            local screenX, screenY = drawPosition(x, y, offsetX, offsetY)
            if self:isExitTile(x, y) then
                drawPassage(self, screenX, screenY, fogAlpha)
            end
            if fogAlpha > 0 then
                drawMemory(screenX, screenY)
            end
            ::nextVillageMarker::
        end
    end
    love.graphics.setColor(1, 1, 1, 1)
end

function Village.getTreePositions(self, startX, endX, startY, endY, offsetX, offsetY)
    local objects = {}
    for y = startY, endY do
        for x = startX, endX do
            if self.tiles[y][x] == TILE_TREE and #self.treeVariants > 0 then
                local vi = (self.treeVariantMap[y] and self.treeVariantMap[y][x]) or 1
                local variant = self.treeVariants[vi] or self.treeVariants[1]
                local screenX, screenY = drawPosition(x, y, offsetX, offsetY)
                local drawX = screenX + Config.TILE_SIZE / 2 - variant.regionW / 2 + variant.offsetX
                local drawY = screenY + Config.TILE_SIZE / 2 - variant.regionH / 2 + variant.offsetY
                objects[#objects + 1] = {
                    x = x, y = y, drawX = drawX, drawY = drawY,
                    w = variant.regionW, h = variant.regionH, variant = vi, tileType = TILE_TREE,
                }
            end
        end
    end
    for _, prop in ipairs(self.village.scenery) do
        if prop.x >= startX - 4 and prop.x <= endX + 4
            and prop.y >= startY - 8 and prop.y <= endY + 2 then
            objects[#objects + 1] = {
                x = prop.x, y = prop.y,
                drawX = prop.drawX + offsetX, drawY = prop.drawY + offsetY,
                w = prop.w, h = prop.h, tileType = "village", object = prop,
            }
        end
    end
    return objects
end

function Village.drawObjectTree(self, tree, alpha)
    local object = tree.object
    if not object or not object.image then return end
    local quad = object.quad
    if object.char == "f" and #self.village.fireQuads > 0 then
        quad = self.village.fireQuads[self.village.fireFrame] or quad
    end
    love.graphics.setColor(VILLAGE_TINT[1], VILLAGE_TINT[2], VILLAGE_TINT[3], alpha or 1)
    love.graphics.draw(object.image, quad, tree.drawX, tree.drawY)
    love.graphics.setColor(1, 1, 1, 1)
end

return Village
