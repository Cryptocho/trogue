-- Render System
-- Renders dynamic entities (player, enemies) - tiles handled by MapRenderer

local Config = require("src.config")
local Coordinates = require("src.core.coordinates")
local Viewport = require("src.ui.viewport")
local ItemDef = require("src.data.definitions.item")

local MISSING_SPRITE = {}


local RenderSystem = {
    priority = 4,
    name = "RenderSystem",

    tileset = nil,
    playerImage = nil,
    quads = {},
    spriteCache = {},
}

RenderSystem.MISSING_SPRITE = MISSING_SPRITE

function RenderSystem:init(world)
    self.world = world
    self.spriteCache = {}


    local okTileset, tileset = pcall(love.graphics.newImage, "assets/tileset.png")
    self.tileset = okTileset and tileset or nil

    local okPlayer, playerImg = pcall(love.graphics.newImage, "assets/image.png")
    self.playerImage = okPlayer and playerImg or nil
    if self.tileset and type(self.tileset.setFilter) == "function" then
        pcall(self.tileset.setFilter, self.tileset, "nearest", "nearest")
    end
    if self.playerImage and type(self.playerImage.setFilter) == "function" then
        pcall(self.playerImage.setFilter, self.playerImage, "nearest", "nearest")
    end


    if self.playerImage then
        local imgW, imgH = self.playerImage:getDimensions()
        self.playerScale = math.min(Config.TILE_SIZE / imgW, Config.TILE_SIZE / imgH)
        self.playerDrawW = imgW * self.playerScale
        self.playerDrawH = imgH * self.playerScale
        self.playerOffsetX = (Config.TILE_SIZE - self.playerDrawW) / 2
        self.playerOffsetY = Config.TILE_SIZE - self.playerDrawH
    else
        self.playerScale = 1
        self.playerDrawW = Config.TILE_SIZE
        self.playerDrawH = Config.TILE_SIZE
        self.playerOffsetX = 0
        self.playerOffsetY = 0
    end

    self.quads = {}
    if self.tileset then
        for i = 0, 7 do
            local tx = (i % Config.TILES_PER_ROW) * Config.TILE_SIZE
            local ty = math.floor(i / Config.TILES_PER_ROW) * Config.TILE_SIZE
            self.quads[i] = love.graphics.newQuad(tx, ty, Config.TILE_SIZE, Config.TILE_SIZE,
                                                  self.tileset:getDimensions())
        end
    end
end

function RenderSystem:update(world, dt)
    -- Rendering happens in draw()
end

-- Cache both successful loads and misses, so bad paths do not trigger disk
-- loads every frame. Every successful image uses crisp nearest filtering.
function RenderSystem:getSprite(path)
    if type(path) ~= "string" or path == "" then return nil end
    self.spriteCache = self.spriteCache or {}
    local cached = self.spriteCache[path]
    if cached ~= nil then
        if cached == MISSING_SPRITE then return nil end
        return cached
    end

    local graphics = love and love.graphics
    if not graphics or type(graphics.newImage) ~= "function" then
        self.spriteCache[path] = MISSING_SPRITE
        return nil
    end
    local ok, image = pcall(graphics.newImage, path)
    if not ok or image == nil then
        self.spriteCache[path] = MISSING_SPRITE
        return nil
    end
    if type(image.setFilter) == "function" then
        pcall(image.setFilter, image, "nearest", "nearest")
    end
    self.spriteCache[path] = image
    return image
end

local function validDimension(value)
    return type(value) == "number" and value == value
        and value > 0 and value < math.huge
end

local function imageDimensions(image)
    if image and type(image.getDimensions) == "function" then
        local ok, width, height = pcall(image.getDimensions, image)
        if ok and validDimension(width) and validDimension(height) then
            return width, height
        end
    end
    return Config.TILE_SIZE, Config.TILE_SIZE
end

local function spriteDimensions(image, drawWidth, drawHeight)
    local imageWidth, imageHeight = imageDimensions(image)
    if validDimension(drawWidth) and validDimension(drawHeight) then
        return drawWidth, drawHeight, imageWidth, imageHeight
    elseif validDimension(drawWidth) then
        return drawWidth, imageHeight * drawWidth / imageWidth, imageWidth, imageHeight
    elseif validDimension(drawHeight) then
        return imageWidth * drawHeight / imageHeight, drawHeight, imageWidth, imageHeight
    end
    return imageWidth, imageHeight, imageWidth, imageHeight
end

-- Pure pixel-coordinate helper: the sprite bottom-center sits on the tile's
-- bottom-center. Kept public for GUI-free alignment tests.
function RenderSystem.getSpriteDrawPosition(tileX, tileY, drawWidth, drawHeight)
    local worldX, worldY = Coordinates.tileToWorld(tileX, tileY)
    drawWidth = validDimension(drawWidth) and drawWidth or Config.TILE_SIZE
    drawHeight = validDimension(drawHeight) and drawHeight or Config.TILE_SIZE
    return worldX + Config.TILE_SIZE / 2 - drawWidth / 2,
        worldY + Config.TILE_SIZE - drawHeight
end

function RenderSystem:drawSpriteAtTile(image, tileX, tileY, drawWidth, drawHeight, offsetX, offsetY)
    local width, height, imageWidth, imageHeight =
        spriteDimensions(image, drawWidth, drawHeight)
    local x, y = RenderSystem.getSpriteDrawPosition(tileX, tileY, width, height)
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.draw(image, x + (offsetX or 0), y + (offsetY or 0), 0,
        width / imageWidth, height / imageHeight)
    return width, height
end

function RenderSystem:_drawEntityGraphic(tileX, tileY, offsetX, offsetY, renderable, isPlayer)
    renderable = renderable or {}
    local sprite = renderable.sprite and self:getSprite(renderable.sprite)
    if sprite then
        self:drawSpriteAtTile(sprite, tileX, tileY, renderable.drawWidth,
            renderable.drawHeight, offsetX, offsetY)
        return
    end

    if isPlayer and self.playerImage then
        self:drawSpriteAtTile(self.playerImage, tileX, tileY,
            self.playerDrawW, self.playerDrawH, offsetX, offsetY)
    elseif self.tileset and self.quads[renderable.tileIndex] then
        local worldX, worldY = Coordinates.tileToWorld(tileX, tileY)
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.draw(self.tileset, self.quads[renderable.tileIndex],
            worldX + (offsetX or 0), worldY + (offsetY or 0))
    elseif isPlayer then
        local worldX, worldY = Coordinates.tileToWorld(tileX, tileY)
        love.graphics.setColor(0, 1, 1, 1)
        love.graphics.rectangle("fill", worldX + (offsetX or 0),
            worldY + (offsetY or 0), Config.TILE_SIZE, Config.TILE_SIZE)
    else
        local worldX, worldY = Coordinates.tileToWorld(tileX, tileY)
        love.graphics.setColor(1, 0.5, 0.5, 1)
        love.graphics.rectangle("fill", worldX + (offsetX or 0) + 1,
            worldY + (offsetY or 0) + 1, Config.TILE_SIZE - 2, Config.TILE_SIZE - 2)
    end
    love.graphics.setColor(1, 1, 1, 1)
end

function RenderSystem:_drawGroundItem(item, pos, offsetX, offsetY)
    local itemDef = item and ItemDef.builtin[item.itemId]
    local sprite = itemDef and itemDef.dropSprite and self:getSprite(itemDef.dropSprite)
    if sprite then
        self:drawSpriteAtTile(sprite, pos.x, pos.y, Config.TILE_SIZE,
            Config.TILE_SIZE, offsetX, offsetY)
        return true
    end

    local worldX, worldY = Coordinates.tileToWorld(pos.x, pos.y)
    local x, y = worldX + (offsetX or 0), worldY + (offsetY or 0)
    local itemId = tostring(item and item.itemId or "")
    local red, green, blue = 0.95, 0.76, 0.2
    if itemId:find("bandage", 1, true) then
        red, green, blue = 0.88, 0.86, 0.72
    elseif itemId:find("health", 1, true) then
        red, green, blue = 0.9, 0.2, 0.2
    elseif itemId:find("energy", 1, true) then
        red, green, blue = 0.25, 0.55, 1
    end

    love.graphics.setColor(0.05, 0.04, 0.03, 0.95)
    love.graphics.rectangle("fill", x + 3, y + 3, 10, 10)
    love.graphics.setColor(red, green, blue, 1)
    love.graphics.rectangle("fill", x + 4, y + 4, 8, 8)
    if itemId:find("bandage", 1, true) then
        love.graphics.setColor(0.75, 0.12, 0.12, 1)
        love.graphics.rectangle("fill", x + 7, y + 5, 2, 6)
        love.graphics.rectangle("fill", x + 5, y + 7, 6, 2)
    end
    love.graphics.setColor(1, 1, 1, 1)
    return false
end

-- Ground loot is drawn after floor tiles and before y-sorted trees/actors, so
-- trees occlude it naturally. Items outside current fog visibility stay hidden.
function RenderSystem:drawGroundItems(world, offsetX, offsetY, fogOfWar)
    local items = world:query({"Position", "InventoryItem"})
    local drawn = 0

    for _, result in ipairs(items) do
        local pos = result.components.Position
        local item = result.components.InventoryItem
        if pos and item and (not fogOfWar or fogOfWar:isVisible(pos.x, pos.y)) then
            self:_drawGroundItem(item, pos, offsetX, offsetY)
            drawn = drawn + 1
        end
    end

    love.graphics.setColor(1, 1, 1, 1)
    self.lastGroundItemDrawCount = drawn
    return drawn
end

function RenderSystem:drawEntities(world, offsetX, offsetY)
    local entities = world:query({"Position", "Renderable"})

    for _, result in ipairs(entities) do
        local pos = result.components.Position
        local renderable = result.components.Renderable
        local tween = result.components.PositionTween

        if (result.components.Player or result.components.Actor) and pos and renderable then
            local renderX, renderY
            if tween and tween.active then
                renderX, renderY = tween.visualX, tween.visualY
            else
                renderX, renderY = pos.x, pos.y
            end
            self:_drawEntityGraphic(renderX, renderY, offsetX, offsetY,
                renderable, result.components.Player ~= nil)

            if not result.components.Player then
                local worldX, worldY = Coordinates.tileToWorld(renderX, renderY)
                local aiState = result.components.AIState
                if aiState and (aiState.state == "alerted" or aiState.state == "chasing") then
                    self:_drawAlert(worldX + offsetX, worldY + offsetY)
                end
            end
        elseif result.components.InventoryItem and pos then
            self:_drawGroundItem(result.components.InventoryItem, pos, offsetX, offsetY)
        end
    end
end

function RenderSystem:getEntityPositions(world)
    local entityList = {}
    local entities = world:query({"Position", "Renderable"})

    for _, result in ipairs(entities) do
        local pos = result.components.Position
        local renderable = result.components.Renderable
        local tween = result.components.PositionTween

        if (result.components.Player or result.components.Actor) and pos and renderable then
            local renderX, renderY
            if tween and tween.active then
                renderX, renderY = tween.visualX, tween.visualY
            else
                renderX, renderY = pos.x, pos.y
            end
            local aiState = result.components.AIState
            local isAlerted = aiState and (aiState.state == "alerted" or aiState.state == "chasing")
            table.insert(entityList, {
                entityId = result.id,
                renderX = renderX,
                renderY = renderY,
                logicY = pos.y,
                isPlayer = result.components.Player ~= nil,
                tileIndex = renderable.tileIndex,
                sprite = renderable.sprite,
                drawWidth = renderable.drawWidth,
                drawHeight = renderable.drawHeight,
                isAlerted = isAlerted,
            })
        end
    end

    return entityList
end

function RenderSystem:drawSingleEntity(entity, offsetX, offsetY, fogOfWar)
    if fogOfWar and not entity.isPlayer then
        if not entity.renderX or not entity.renderY then return end
        if not fogOfWar:isVisible(entity.renderX, entity.renderY) then return end
    end

    self:_drawEntityGraphic(entity.renderX, entity.renderY, offsetX, offsetY,
        entity, entity.isPlayer)

    if not entity.isPlayer and entity.isAlerted then
        local worldX, worldY = Coordinates.tileToWorld(entity.renderX, entity.renderY)
        self:_drawAlert(worldX + offsetX, worldY + offsetY)
    end
end

function RenderSystem:_drawAlert(x, y)
    local centerX = x + Config.TILE_SIZE / 2
    local topY = y - 8

    -- Red circle background
    love.graphics.setColor(0.9, 0.15, 0.15, 1)
    love.graphics.circle("fill", centerX, topY, 5)

    -- White "!"
    love.graphics.setColor(1, 1, 1, 1)
    local font = love.graphics.getFont()
    local text = "!"
    local tw = font:getWidth(text)
    love.graphics.print(text, centerX - tw / 2, topY - 5)
end

function RenderSystem:drawHealthBars(world, offsetX, offsetY, fogOfWar)
    local entities = world:query({"Position", "Stats", "Renderable"})

    for _, result in ipairs(entities) do
        local pos = result.components.Position
        local stats = result.components.Stats
        local renderable = result.components.Renderable
        local tween = result.components.PositionTween
        local isPlayer = result.components.Player ~= nil

        if (isPlayer or result.components.Actor) and pos and stats and renderable then
            local maxHp = stats.max and stats.max.hp or 0
            local currentHp = stats.current and stats.current.hp or 0
            if maxHp > 0 and (not fogOfWar or isPlayer or fogOfWar:isVisible(pos.x, pos.y)) then
                local renderX, renderY = pos.x, pos.y
                if tween and tween.active then
                    renderX, renderY = tween.visualX, tween.visualY
                end

                local drawWidth, drawHeight = Config.TILE_SIZE, Config.TILE_SIZE
                local sprite = renderable.sprite and self:getSprite(renderable.sprite)
                if sprite then
                    drawWidth, drawHeight = spriteDimensions(sprite,
                        renderable.drawWidth, renderable.drawHeight)
                elseif isPlayer and self.playerImage then
                    drawWidth, drawHeight = self.playerDrawW, self.playerDrawH
                end

                local worldX, worldY = Coordinates.tileToWorld(renderX, renderY)
                local barWidth = math.max(Config.TILE_SIZE, drawWidth)
                local barX = worldX + offsetX + Config.TILE_SIZE / 2 - barWidth / 2
                local barY = worldY + offsetY + Config.TILE_SIZE - drawHeight - 4
                local healthPercent = math.max(0, math.min(1, currentHp / maxHp))

                love.graphics.setColor(0.08, 0.06, 0.05, 0.9)
                love.graphics.rectangle("fill", barX - 1, barY - 1, barWidth + 2, 5)
                love.graphics.setColor(0.3, 0.3, 0.3, 1)
                love.graphics.rectangle("fill", barX, barY, barWidth, 3)

                if healthPercent > 0.5 then
                    love.graphics.setColor(0, 0.8, 0, 1)
                elseif healthPercent > 0.25 then
                    love.graphics.setColor(1, 0.8, 0, 1)
                else
                    love.graphics.setColor(1, 0, 0, 1)
                end
                love.graphics.rectangle("fill", barX, barY, barWidth * healthPercent, 3)
            end
        end
    end
    love.graphics.setColor(1, 1, 1, 1)
end

function RenderSystem:drawAimPreview(offsetX, offsetY, cameraX, cameraY, scale, screenW, screenH)
    local inputSystem = self._inputSystem
    if not inputSystem then
        self._inputSystem = self.world:getSystem("InputSystem")
        inputSystem = self._inputSystem
    end
    if not inputSystem or not inputSystem.isInAimMode or not inputSystem:isInAimMode() then return end

    local ruleEngine = inputSystem.ruleEngine
    if not ruleEngine then return end

    local abilityId = inputSystem:getPendingAbility()
    if not abilityId then return end

    local abilityDef = ruleEngine:getAbilityDef(abilityId)
    if not abilityDef or not abilityDef.rangeFunc or not abilityDef.effectAreaFunc then return end

    local players = self.world:query({"Player", "Position"})
    if #players == 0 then return end
    local playerPos = players[1].components.Position

    local mapRenderer = self._mapRenderer
    if not mapRenderer then
        self._mapRenderer = self.world:getSystem("MapRenderer")
        mapRenderer = self._mapRenderer
    end
    if not mapRenderer then return end

    local mx, my = love.mouse.getPosition()
    screenW = screenW or love.graphics.getWidth()
    screenH = screenH or love.graphics.getHeight()
    scale = type(scale) == "number" and scale > 0 and scale
        or Viewport.worldScale(screenW, screenH)
    local tileX, tileY = Coordinates.screenToTile(
        mx, my, cameraX, cameraY, screenW, screenH, scale
    )

    local rangeTiles = abilityDef.rangeFunc(playerPos.x, playerPos.y, tileX, tileY, mapRenderer.width, mapRenderer.height)
    local mouseInRange = false
    local mouseBlocked = false

    local function isSolid(x, y) return mapRenderer:isSolid(x, y) end

    for _, tile in ipairs(rangeTiles) do
        local blocked = mapRenderer:isSolid(tile.x, tile.y)
            or not Coordinates.hasLineOfSight(playerPos.x, playerPos.y, tile.x, tile.y, isSolid)
        if tile.x == tileX and tile.y == tileY then
            mouseInRange = true
            mouseBlocked = blocked
        end
        local wx, wy = Coordinates.tileToWorld(tile.x, tile.y)
        if blocked then
            love.graphics.setColor(1, 0, 0, 0.5)
        else
            love.graphics.setColor(0.3, 0.5, 1, 0.5)
        end
        love.graphics.rectangle("fill", wx + offsetX, wy + offsetY, Config.TILE_SIZE, Config.TILE_SIZE)
    end

    if not mouseInRange or mouseBlocked then return end

    local mwx, mwy = Coordinates.tileToWorld(tileX, tileY)
    love.graphics.setColor(1, 1, 0, 0.5)
    love.graphics.rectangle("fill", mwx + offsetX, mwy + offsetY, Config.TILE_SIZE, Config.TILE_SIZE)

    local effectTiles = abilityDef.effectAreaFunc(playerPos.x, playerPos.y, tileX, tileY, mapRenderer.width, mapRenderer.height)
    local halfTile = Config.TILE_SIZE / 2
    local quarterTile = Config.TILE_SIZE / 4
    for _, tile in ipairs(effectTiles) do
        local blocked = mapRenderer:isSolid(tile.x, tile.y)
            or not Coordinates.hasLineOfSight(tileX, tileY, tile.x, tile.y, isSolid)
        if not blocked then
            local ewx, ewy = Coordinates.tileToWorld(tile.x, tile.y)
            love.graphics.setColor(1, 1, 0, 0.5)
            love.graphics.rectangle("fill", ewx + offsetX + quarterTile, ewy + offsetY + quarterTile, halfTile, halfTile)
        end
    end
end

return RenderSystem
