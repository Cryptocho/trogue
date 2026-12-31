-- Render System
-- Renders dynamic entities (player, enemies) - tiles handled by MapRenderer

local Config = require("src.config")
local Coordinates = require("src.core.coordinates")
local Content = require("src.core.content")
local Presentation = require("src.ui.content_presentation")
local ownerOf = require("src.core.occupancy").ownerOf
local Viewport = require("src.ui.viewport")
local ItemDef = require("src.data.definitions.item")

local PREVIEW_TARGETS = Presentation.collect(Content.get().plugins, "previewTargets")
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

function RenderSystem:_setEntityFacing(entityId, facesRight)
    if not entityId or not self.world then return end
    if not self.world:hasComponent(entityId, "Player")
        and not self.world:hasComponent(entityId, "Actor")
        and not self.world:hasComponent(entityId, "Npc") then
        return
    end
    self.world:setComponent(entityId, "Facing", {right = facesRight == true})
end

function RenderSystem:init(world)
    self.world = world
    self.spriteCache = {}
    self._inputSystem, self._mapRenderer = nil, nil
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

    if self.world.eventBus then
        self.world.eventBus:on("MoveSucceeded", function(data)
            if not data or type(data.dx) ~= "number" or data.dx == 0 then
                return
            end
            self:_setEntityFacing(data.entity, data.dx > 0)
        end, 0)
        self.world.eventBus:on("AbilityUsed", function(data)
            if not data or type(data.targetX) ~= "number" then return end
            local position = self.world:getComponent(data.entity, "Position")
            if not position or data.targetX == position.x then return end
            self:_setEntityFacing(data.entity, data.targetX > position.x)
        end, 0)
        self.world.eventBus:on("EntityRelocated", function(data)
            if not data or type(data.fromX) ~= "number"
                or type(data.toX) ~= "number" or data.fromX == data.toX then
                return
            end
            self:_setEntityFacing(data.entity, data.toX > data.fromX)
        end, 0)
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

function RenderSystem:drawSpriteAtTile(
    image, tileX, tileY, drawWidth, drawHeight, offsetX, offsetY, flipX, footPivotX
)
    local width, height, imageWidth, imageHeight =
        spriteDimensions(image, drawWidth, drawHeight)
    local topX, topY = RenderSystem.getSpriteDrawPosition(tileX, tileY, width, height)
    local scale = width / imageWidth
    local pivotX = validDimension(footPivotX) and footPivotX < imageWidth
        and footPivotX or imageWidth / 2
    local x = topX + pivotX * scale + (offsetX or 0)
    local y = topY + height + (offsetY or 0)
    love.graphics.setColor(1, 1, 1, 1)
    local scaleX = flipX and -scale or scale
    love.graphics.draw(image, x, y, 0, scaleX, height / imageHeight,
        pivotX, imageHeight)
    return width, height
end


-- A soft dark ellipse under the feet. It is the cheapest actor-focus cue we
-- have: it separates the sprite from bright grass without touching the art.
function RenderSystem:_drawContactShadow(tileX, tileY, offsetX, offsetY, renderable)
    local worldX, worldY = Coordinates.tileToWorld(tileX, tileY)
    local width = renderable.inkWidth or Config.TILE_SIZE
    local centerX = worldX + (offsetX or 0) + Config.TILE_SIZE / 2
    local centerY = worldY + (offsetY or 0) + Config.TILE_SIZE - 1.6
    love.graphics.setColor(0.015, 0.02, 0.03, 0.5)
    if type(love.graphics.ellipse) == "function" then
        love.graphics.ellipse("fill", centerX, centerY, width * 0.5, 1.8)
    else
        love.graphics.rectangle("fill", centerX - width * 0.42, centerY - 2, width * 0.84, 4)
    end
    love.graphics.setColor(1, 1, 1, 1)
end

function RenderSystem:_drawEntityGraphic(tileX, tileY, offsetX, offsetY, renderable, isPlayer)
    renderable = renderable or {}
    local sprite = renderable.sprite and self:getSprite(renderable.sprite)
    if sprite then
        self:_drawContactShadow(tileX, tileY, offsetX, offsetY, renderable)
        self:drawSpriteAtTile(sprite, tileX, tileY, renderable.drawWidth,
            renderable.drawHeight, offsetX, offsetY, renderable.flipX,
            renderable.footPivotX)
        return
    end

    -- A neutral, visibly different enemy token if a custom sprite is missing.
    -- Do not substitute another monster's identity. The atlas remains the
    -- last image fallback if the token is unavailable as well.
    if not isPlayer then
        local token = self:getSprite("assets/ui/insignia_helmet.png")
        if token then
            local size = 32 * 2 / Viewport.WORLD_SCALE
            self:drawSpriteAtTile(token, tileX, tileY, size, size, offsetX, offsetY,
                renderable.flipX)
            return
        end
    end
    if isPlayer and self.playerImage then
        self:drawSpriteAtTile(self.playerImage, tileX, tileY,
            self.playerDrawW, self.playerDrawH, offsetX, offsetY, renderable.flipX)
    elseif self.tileset and self.quads[renderable.tileIndex] then
        local worldX, worldY = Coordinates.tileToWorld(tileX, tileY)
        local drawX = worldX + (offsetX or 0)
        local scaleX = 1
        if renderable.flipX then
            drawX = drawX + Config.TILE_SIZE
            scaleX = -1
        end
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.draw(self.tileset, self.quads[renderable.tileIndex],
            drawX, worldY + (offsetY or 0), 0, scaleX, 1)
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
    if not sprite and itemDef and itemDef.legacySprite then
        -- Only a missing, corrupt or unknown dedicated icon falls back to the
        -- categorized legacy ground sprite.
        sprite = self:getSprite(itemDef.legacySprite)
    end
    if sprite then
        local w, h = imageDimensions(sprite)
        local scale = (w == 24 and 2 or 3) / Viewport.WORLD_SCALE
        self:_drawContactShadow(pos.x, pos.y, offsetX, offsetY, {inkWidth = w * scale})
        self:drawSpriteAtTile(sprite, pos.x, pos.y, w * scale, h * scale, offsetX, offsetY)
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

-- Ground props stay below feet at every point in a movement tween. Return
-- the visible footprints to the canopy pass, never the hidden fog cells.
function RenderSystem:drawGroundItems(world, offsetX, offsetY, fogOfWar)
    local items = world:query({"Position", "InventoryItem"})
    local tile = Config.TILE_SIZE
    local drawn, protected = 0, {}

    for _, result in ipairs(items) do
        local pos = result.components.Position
        local item = result.components.InventoryItem
        if pos and item and (not fogOfWar or fogOfWar:isVisible(pos.x, pos.y)) then
            self:_drawGroundItem(item, pos, offsetX, offsetY)
            local x, y = Coordinates.tileToWorld(pos.x, pos.y)
            protected[#protected + 1] = {x = x + offsetX, y = y + offsetY, w = tile, h = tile}
            drawn = drawn + 1
        end
    end
    for _, result in ipairs(world:query({"Position", "Trap"})) do
        local pos = result.components.Position
        local trap = result.components.Trap
        if not result.components.ShouldDespawn
            and (trap.hidden ~= true or trap.detected == true)
            and (not fogOfWar or fogOfWar:isVisible(pos.x, pos.y)) then
            local path = trap.art and ("assets/story/" .. trap.art .. ".png")
                or "assets/sprites/forest_snare.png"
            local sprite = self:getSprite(path)
            if sprite then
                -- Three screen pixels per authored art pixel, set just
                -- below the tile centre rather than upright at its front edge.
                local scale = trap.art and 3 or 2
                scale = scale / Viewport.WORLD_SCALE
                local size = 16 * scale
                local x, y = Coordinates.tileToWorld(pos.x, pos.y)
                x = x + offsetX + (tile - size) / 2
                y = y + offsetY + tile * 0.6 - size / 2
                protected[#protected + 1] = {x = x, y = y, w = size, h = size, trap = true}
                love.graphics.setColor(1, 1, 1, 1)
                love.graphics.draw(sprite, x, y, 0, scale, scale)
            end
        end
    end

    love.graphics.setColor(1, 1, 1, 1)
    self.lastGroundItemDrawCount = drawn
    return drawn, protected
end

function RenderSystem:getEntityPositions(world)
    local entityList = {}
    local entities = world:query({"Position", "Renderable"})
    local players = world:query({"Player", "Position"})
    local playerPosition = players[1] and players[1].components.Position

    for _, result in ipairs(entities) do
        local pos = result.components.Position
        local renderable = result.components.Renderable
        local tween = result.components.PositionTween
        local isPlayer = result.components.Player ~= nil
        local facing = result.components.Facing

        if (result.components.Player or result.components.Actor or result.components.Npc)
            and pos and renderable then
            local renderX, renderY
            if tween and tween.active then
                renderX, renderY = tween.visualX, tween.visualY
            else
                renderX, renderY = pos.x, pos.y
            end
            renderX = renderX + (renderable.renderOffsetX or 0)
            renderY = renderY + (renderable.renderOffsetY or 0)
            local faceRight
            if facing and type(facing.right) == "boolean" then
                faceRight = facing.right
            elseif isPlayer then
                faceRight = false
            end
            if result.components.Npc and not result.components.Actor and playerPosition then
                local dx, dy = playerPosition.x - pos.x, playerPosition.y - pos.y
                if dx ~= 0 and math.max(math.abs(dx), math.abs(dy)) <= 1 then
                    local facesRight = dx > 0
                    if not facing or facing.right ~= facesRight then
                        self:_setEntityFacing(result.id, facesRight)
                    end
                    faceRight = facesRight
                end
            end
            local flipX = faceRight ~= nil
                and (faceRight ~= (renderable.nativeFacingRight == true))
                or false
            table.insert(entityList, {
                entityId = result.id,
                renderX = renderX,
                renderY = renderY,
                logicX = pos.x,
                logicY = pos.y,
                isPlayer = isPlayer,
                isNpc = result.components.Npc ~= nil,
                flipX = flipX,
                faceRight = faceRight,
                tileIndex = renderable.tileIndex,
                sprite = renderable.sprite,
                drawWidth = renderable.drawWidth,
                drawHeight = renderable.drawHeight,
                footPivotX = renderable.footPivotX,
                inkWidth = renderable.inkWidth,
                inkHeight = renderable.inkHeight,
            })
        end
    end

    return entityList
end

function RenderSystem:drawSingleEntity(entity, offsetX, offsetY, fogOfWar)
    if fogOfWar and not entity.isPlayer then
        if not entity.renderX or not entity.renderY then return end
        if not fogOfWar:isVisible(entity.logicX or entity.renderX, entity.logicY or entity.renderY) then return end
    end

    self:_drawEntityGraphic(entity.renderX, entity.renderY, offsetX, offsetY,
        entity, entity.isPlayer)
end

-- MapRenderer calls this only on a currently visible transition, below
-- entities. A lamp and a small chevron, not a solid square or a loot glyph.
function RenderSystem:drawPassageMarker(x, y, isChurch)
    local g = love.graphics
    local lamp = self:getSprite("assets/sprites/passage.png")
    local unit = 1 / Viewport.WORLD_SCALE
    local cx = x + Config.TILE_SIZE / 2
    g.setColor(0.03, 0.025, 0.025, 0.42)
    g.ellipse("fill", cx, y + 12.3, 5, 1.2)
    if lamp then
        g.setColor(1, 1, 1, 1)
        g.draw(lamp, cx - 32 * unit, y, 0, unit * 2, unit * 2)
    else
        g.setColor(1, 0.8, 0.4, 1)
        g.rectangle("fill", cx - 2, y + 5, 4, 6)
    end
    for i = 0, 3 do
        local step = y + (isChurch and (67 + i * 2) or (73 - i * 2)) * unit
        for _, side in ipairs({-1, 1}) do
            local offset = cx + (3 * i * side - 2) * unit
            g.setColor(0.08, 0.05, 0.02, 1)
            g.rectangle("fill", offset - unit, step - unit, 6 * unit, 6 * unit)
            g.setColor(1, 0.84, 0.45, 1)
            g.rectangle("fill", offset, step, 4 * unit, 4 * unit)
        end
    end
    g.setColor(1, 1, 1, 1)
end

function RenderSystem:drawAimPreview(
    offsetX, offsetY, cameraX, cameraY, scale, screenW, screenH, pointerX, pointerY
)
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

    if type(pointerX) ~= "number" or type(pointerY) ~= "number" then return end
    screenW = screenW or love.graphics.getWidth()
    screenH = screenH or love.graphics.getHeight()
    scale = type(scale) == "number" and scale > 0 and scale
        or Viewport.worldScale(screenW, screenH)
    local tileX, tileY = Coordinates.screenToTile(
        pointerX, pointerY, cameraX, cameraY, screenW, screenH, scale
    )

    local sx, sy = playerPos.x, playerPos.y
    local rangeTiles = abilityDef.rangeFunc(sx, sy, tileX, tileY, mapRenderer.width, mapRenderer.height)
    local hooks = ruleEngine.abilityHooks and ruleEngine.abilityHooks[abilityId]
    local fog = self.world:getSystem("FogOfWar")
    local function visible(x, y) return not fog or fog:isVisible(x, y) end
    local function valid(x, y)
        if mapRenderer:isSolid(x, y) then return false end
        -- The combat validators are read-only. Use the same ones as casting
        -- rather than guessing about occupied landings or a missing enemy.
        if hooks and hooks.validate then
            return hooks.validate(ruleEngine, {source = players[1].id, abilityId = abilityId,
                ability = abilityDef, targetX = x, targetY = y})
        end
        return true
    end
    local function outline(x, y, inset, thickness)
        local wx, wy = Coordinates.tileToWorld(x, y)
        local bx, by = wx + offsetX + inset / scale, wy + offsetY + inset / scale
        local w, t = Config.TILE_SIZE - 2 * inset / scale, thickness / scale
        love.graphics.rectangle("fill", bx, by, w, t)
        love.graphics.rectangle("fill", bx, by + w - t, w, t)
        love.graphics.rectangle("fill", bx, by + t, t, w - 2 * t)
        love.graphics.rectangle("fill", bx + w - t, by + t, t, w - 2 * t)
    end
    local leap = abilityDef.requiresPassableTarget and abilityDef.allowEmptyTargets
    local targetValid = false
    for _, tile in ipairs(rangeTiles) do
        local seen = visible(tile.x, tile.y)
        local selected = seen and tile.x == tileX and tile.y == tileY
        local allowed = seen and valid(tile.x, tile.y)
        if selected then targetValid = allowed end
        if allowed then
            love.graphics.setColor(0.93, 0.8, 0.48, selected and 1 or 0.76)
            outline(tile.x, tile.y, 2, selected and 3 or 2)
        elseif selected then
            love.graphics.setColor(0.87, 0.35, 0.25, 0.82)
            outline(tile.x, tile.y, 2, 2)
        elseif seen and not leap and abilityDef.range == 1 then
            love.graphics.setColor(0.83, 0.76, 0.63, 0.36)
            outline(tile.x, tile.y, 2, 2)
        end
    end
    if not targetValid then return end
    if leap then
        local steps = math.max(math.abs(tileX - sx), math.abs(tileY - sy)) * 6
        love.graphics.setColor(1, 0.87, 0.51, 0.87)
        for i = 3, steps - 1 do
            local wx, wy = Coordinates.tileToWorld(sx + (tileX - sx) * i / steps, sy + (tileY - sy) * i / steps)
            love.graphics.rectangle("fill", wx + offsetX + 7.5, wy + offsetY + 7.5, 1, 1)
        end
        return
    end
    local adjust = PREVIEW_TARGETS[abilityId]
    if adjust then
        local hasActor = false
        local spatialHash = self.world.getSpatialHash and self.world:getSpatialHash()
        for _, id in ipairs(spatialHash and spatialHash:getAt(tileX, tileY) or {}) do
            local owner = ownerOf(self.world, id)
            if self.world:getComponent(owner, "Actor") then hasActor = true; break end
        end
        local nextSx, nextSy, nextTx, nextTy = adjust(sx, sy, tileX, tileY, hasActor)
        if nextSx ~= nil then
            sx, sy, tileX, tileY = nextSx, nextSy, nextTx, nextTy
        end
    end
    local advance = abilityDef.attackMetadata and abilityDef.attackMetadata.advanceTiles
    if advance then
        local dx, dy = (tileX - sx) / (advance + 1), (tileY - sy) / (advance + 1)
        for _ = 1, advance do
            sx, sy = sx + dx, sy + dy
            love.graphics.setColor(0.93, 0.8, 0.48, 0.76)
            outline(sx, sy, 6, 2)
        end
    end
    local effectTiles = abilityDef.effectAreaFunc(sx, sy, tileX, tileY, mapRenderer.width, mapRenderer.height)
    local function solid(x, y) return mapRenderer:isSolid(x, y) end
    for _, tile in ipairs(effectTiles) do
        if visible(tile.x, tile.y) and not solid(tile.x, tile.y)
            and Coordinates.hasLineOfSight(sx, sy, tile.x, tile.y, solid) then
            love.graphics.setColor(0.99, 0.43, 0.32, 0.95)
            -- Trace the perimeter, never the eyes of a full-sized actor.
            outline(tile.x, tile.y, 0, 2)
        end
    end
end

return RenderSystem
