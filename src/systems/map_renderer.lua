-- MapRenderer System
-- Renders static map tiles from 2D array instead of ECS entities

local Config = require("src.config")
local Coordinates = require("src.core.coordinates")
local Viewport = require("src.ui.viewport")
local Autotile = require("src.utils.autotile")
local Church = require("src.ui.story_church")

local TILE_FLOOR = 0
local TILE_WALL = 1
local TILE_GRASS = 9   -- grass/mushroom (walkable, floor pass)
local TILE_BUSH = 10   -- bush (solid, tree pass)
local TILE_TREE = 8

-- Church tile types
local TILE_CHURCH_FLOOR = 20
local TILE_CHURCH_WALL = 21
local TILE_EMPTY = 30        -- void area: not rendered, solid

local CHURCH_METADATA_PATH = "assets/church/tileset/metadata.json"

local function readChurchMetadata()
    local filesystem = love and love.filesystem
    if not filesystem or type(filesystem.read) ~= "function" then return nil end

    local ok, contents = pcall(filesystem.read, CHURCH_METADATA_PATH)
    if ok and type(contents) == "string" then
        return contents
    end
    return nil
end

local MapRenderer = {
    priority = 0,  -- Run before RenderSystem
    name = "MapRenderer",

    -- 2D tile array
    tiles = {},  -- tiles[y][x] = tileIndex
    width = 0,
    height = 0,

    -- Graphics resources
    tileset = nil,
    floorTilesetImage = nil,
    floorQuads = {},
    floorBitmasks = {},
    quads = {},

    -- Scene tile resources — multiple variants per category
    treeVariants = {},
    treeVariantMap = {},
    grassVariants = {},
    grassVariantMap = {},
    bushVariants = {},
    bushVariantMap = {},

    -- Church tile resources
    isChurchMap = false,
    churchFloorTilesetImage = nil,   -- floor tileset (Wang tiles)
    churchFloorQuads = {},           -- quads[cornerKey] = quad (0-15)
    churchFloorCornerKeys = {},      -- cornerKeys[y][x] = 4-bit key
    churchObjectMap = {},     -- churchObjectMap[y][x] = objectChar
    churchObjectImages = {},  -- images[char] = {image, quad, regionW, regionH}

    -- Entrance/exit tracking
    entrancePos = nil,  -- {x, y} for forest entrance
    exitPos = nil,      -- {x, y} for church exit
}

function MapRenderer:_loadChurchFloorQuads(churchFloorImg)
    self.churchFloorQuads = {}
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
                self.churchFloorQuads[key] = love.graphics.newQuad(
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


function MapRenderer:init(world)
    self.world = world

    -- Load tileset for non-floor tiles (walls, traps, etc.)
    self.tileset = love.graphics.newImage("assets/tileset.png")
    self.tileset:setFilter("nearest", "nearest")

    -- Load floor tileset for autotile rendering (forest grass)
    self.floorTilesetImage = love.graphics.newImage("assets/TopDownFantasy-Forest/Tiles/Tileset.png")
    self.floorTilesetImage:setFilter("nearest", "nearest")
    local tileset = require("assets.tileset")
    self.floorQuads = Autotile.buildQuads(tileset, self.floorTilesetImage:getDimensions())



    -- Pre-create quads for each tile (walls, traps use tileset)
    for i = 0, 8 do
        local tx = (i % Config.TILES_PER_ROW) * Config.TILE_SIZE
        local ty = math.floor(i / Config.TILES_PER_ROW) * Config.TILE_SIZE
        self.quads[i] = love.graphics.newQuad(tx, ty, Config.TILE_SIZE, Config.TILE_SIZE,
                                              self.tileset:getDimensions())
    end

    -- Load scene tiles (tree/grass/bush variants) from tileset.lua
    self.treeVariants = {}
    self.grassVariants = {}
    self.bushVariants = {}
    local imageCache = {}
    if tileset.scene_tiles and #tileset.scene_tiles > 0 then
        for _, tile in ipairs(tileset.scene_tiles) do
            local path = "assets/" .. tile.texture_path
            if not imageCache[path] then
                local ok, img = pcall(love.graphics.newImage, path)
                if ok then
                    img:setFilter("nearest", "nearest")
                    imageCache[path] = img
                end
            end
            local img = imageCache[path]
            if img then
                local r = tile.region
                local quad = love.graphics.newQuad(r.x, r.y, r.w, r.h, img:getDimensions())
                local variant = {
                    image = img,
                    quad = quad,
                    regionW = r.w,
                    regionH = r.h,
                    offsetX = tile.offset.x,
                    offsetY = tile.offset.y,
                }
                local category = tile.scene_category
                if category == "grass" or category == "mushroom" then
                    table.insert(self.grassVariants, variant)
                elseif category == "bush" then
                    table.insert(self.bushVariants, variant)
                else
                    table.insert(self.treeVariants, variant)
                end
            end
        end
    end

    -- Load church floor tileset (Wang tiles - wood floor with stone border edges)
    local churchFloorOk, churchFloorImg = pcall(love.graphics.newImage, "assets/church/tileset/tileset.png")
    if churchFloorOk then
        churchFloorImg:setFilter("nearest", "nearest")
        self.churchFloorTilesetImage = churchFloorImg

        -- Build Wang tile quads from metadata read through LÖVE's virtual filesystem.
        self:_loadChurchFloorQuads(churchFloorImg)
    end

    -- Load church object sprites
    local churchObjectDefs = {
        A = { file = "altar.png",        targetW = 64, targetH = 64 },
        P = { file = "pew_bench.png",    targetW = 32, targetH = 32 },
        C = { file = "cross.png",        targetW = 64, targetH = 64 },
        S = { file = "stained_glass.png",targetW = 32, targetH = 32 },
        L = { file = "candelabra.png",   targetW = 32, targetH = 32 },
        T = { file = "pulpit.png",       targetW = 32, targetH = 32 },
        O = { file = "pillar.png",       targetW = 64, targetH = 64 },
    }
    for char, def in pairs(churchObjectDefs) do
        local ok, img = pcall(love.graphics.newImage, "assets/church/objects/" .. def.file)
        if ok then
            img:setFilter("nearest", "nearest")
            local srcW = img:getWidth()
            local srcH = img:getHeight()
            local scaleX = def.targetW / srcW
            local scaleY = def.targetH / srcH
            self.churchObjectImages[char] = {
                image = img,
                regionW = def.targetW,
                regionH = def.targetH,
                scaleX = scaleX,
                scaleY = scaleY,
            }
        end
    end

end

function MapRenderer:loadMap(mapData)
    self.height = #mapData
    self.width = #mapData[1]
    self.treeVariantMap = {}
    self.grassVariantMap = {}
    self.bushVariantMap = {}
    self.churchObjectMap = {}

    -- Detect if this is a church map (contains '#' and '.')
    self.isChurchMap = false
    self.entrancePos = nil
    self.exitPos = nil
    for y, row in ipairs(mapData) do
        for x = 1, #row do
            local char = row:sub(x, x)
            if char == "#" then
                self.isChurchMap = true
                break
            end
        end
        if self.isChurchMap then break end
    end

    for y, row in ipairs(mapData) do
        self.tiles[y] = {}
        self.churchObjectMap[y] = self.churchObjectMap[y] or {}
        for x = 1, #row do
            local char = row:sub(x, x)
            local tileIndex

            if self.isChurchMap then
                if char == "#" then
                    tileIndex = TILE_CHURCH_WALL
                elseif char == "." or char == "E" then
                    tileIndex = TILE_CHURCH_FLOOR
                    if char == "E" then self.exitPos = {x = x, y = y} end
                elseif char == "x" then
                    tileIndex = TILE_EMPTY
                else
                    -- Object tile (A, P, C, S, L, T, O) — floor underneath
                    tileIndex = TILE_CHURCH_FLOOR
                    self.churchObjectMap[y][x] = char
                end
            else
                tileIndex = TILE_FLOOR  -- default floor
                if char == "#" then
                    tileIndex = TILE_WALL
                elseif char == "^" then
                    tileIndex = TILE_TREE
                elseif char == "+" then
                    tileIndex = TILE_BUSH
                elseif char == "," then
                    tileIndex = TILE_GRASS
                elseif char == "E" then
                    tileIndex = TILE_FLOOR  -- entrance is walkable floor
                    self.entrancePos = {x = x, y = y}
                end
            end

            self.tiles[y][x] = tileIndex

            if tileIndex == TILE_TREE and #self.treeVariants > 0 then
                self.treeVariantMap[y] = self.treeVariantMap[y] or {}
                self.treeVariantMap[y][x] = math.random(#self.treeVariants)
            elseif tileIndex == TILE_BUSH and #self.bushVariants > 0 then
                self.bushVariantMap[y] = self.bushVariantMap[y] or {}
                self.bushVariantMap[y][x] = math.random(#self.bushVariants)
            elseif tileIndex == TILE_GRASS and #self.grassVariants > 0 then
                self.grassVariantMap[y] = self.grassVariantMap[y] or {}
                self.grassVariantMap[y][x] = math.random(#self.grassVariants)
            end
        end
    end

    self.floorBitmasks = {}

    if self.isChurchMap then
        -- Church: corner-based Wang tile matching for FLOOR tiles
        -- lower=0 base floor variant, upper=1 alternate floor variant
        -- For a floor tile, check diagonal neighbors: if NOT floor, set corner bit
        -- NW=bit0, NE=bit1, SW=bit2, SE=bit3
        self.churchFloorCornerKeys = {}
        local isFloorTile = function(px, py)
            if px < 1 or px > self.width or py < 1 or py > self.height then
                return false  -- out of bounds = non-floor (use wall variant)
            end
            local t = self.tiles[py][px]
            return t == TILE_CHURCH_FLOOR
        end
        for y = 1, self.height do
            self.churchFloorCornerKeys[y] = {}
            for x = 1, self.width do
                if self.tiles[y][x] == TILE_CHURCH_FLOOR then
                    -- For floor at (x,y), each corner is shared with a diagonal neighbor.
                    -- NW corner: shared with (x-1, y-1), NE: (x, y-1), SW: (x-1, y), SE: (x, y)
                    -- If the neighbor is NOT floor, that corner is "upper" (border meeting wall)
                    local nw = isFloorTile(x - 1, y - 1) and 0 or 1
                    local ne = isFloorTile(x, y - 1) and 0 or 1
                    local sw = isFloorTile(x - 1, y) and 0 or 1
                    local se = isFloorTile(x, y) and 0 or 1
                    self.churchFloorCornerKeys[y][x] = nw + ne * 2 + sw * 4 + se * 8
                end
            end
        end
    else
        -- Forest: edge-based bitmask matching
        local matchFn = function(px, py)
            if px < 1 or px > self.width or py < 1 or py > self.height then
                return false
            end
            local t = self.tiles[py][px]
            return t == TILE_FLOOR or t == TILE_GRASS
        end
        for y = 1, self.height do
            self.floorBitmasks[y] = {}
            for x = 1, self.width do
                local t = self.tiles[y][x]
                if t == TILE_FLOOR or t == TILE_GRASS then
                    self.floorBitmasks[y][x] = Autotile.computeBitmask(x, y, matchFn)
                elseif t == TILE_TREE or t == TILE_BUSH then
                    -- Solid vegetation still needs an opaque grass floor when
                    -- its canopy fades. Use the atlas centre without changing
                    -- the edge masks on neighbouring walkable ground.
                    self.floorBitmasks[y][x] = 15
                end
            end
        end
    end
end

function MapRenderer:update(world, dt)
    -- TODO: Dynamic map support
    -- TBD
    -- Dynamically modify map (e.g. open doors, destroy walls), update tiles array here (or as entities?)
end

function MapRenderer:isSolid(x, y)
    if not Coordinates.isInBounds(x, y, self.width, self.height) then
        return true
    end
    local t = self.tiles[y][x]
    if self.isChurchMap then
        if t == TILE_CHURCH_WALL or t == TILE_EMPTY then return true end
        local obj = self.churchObjectMap[y] and self.churchObjectMap[y][x]
        if obj and obj ~= "E" then return true end  -- objects are solid, exit is not
        return false
    end
    return t == TILE_WALL or t == TILE_TREE or t == TILE_BUSH
end

function MapRenderer:isExitTile(x, y)
    return self.isChurchMap and self.exitPos ~= nil
        and self.exitPos.x == x and self.exitPos.y == y
end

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

function MapRenderer:draw(cameraX, cameraY, offsetX, offsetY, fogOfWar)
    local startX, endX, startY, endY = viewBounds(self, cameraX, cameraY)
    love.graphics.setColor(1, 1, 1, 1)

    if self.isChurchMap then
        if Church.matches(self) then
            -- Hand-painted nave: retain the exact same explored cells and
            -- exit marker. Its solid fixtures share the actor depth pass.
            for y = startY, endY do
                for x = startX, endX do
                    local fog = fogOfWar and fogOfWar:getFogAlpha(x, y) or 0
                    if fog < 1 and self.tiles[y][x] ~= TILE_EMPTY then
                        local sx, sy = drawPosition(x, y, offsetX, offsetY)
                        Church.drawTile(x, y, sx, sy, fog)
                        if self:isExitTile(x, y) then
                            drawPassage(self, sx, sy, fog)
                            love.graphics.setColor(1, 1, 1, 1)
                        end
                    end
                end
            end
            return
        end
        -- Keep the floor, sorted objects and fog in separate passes.
        -- Pass 1: floors, walls, empty (all ground layer)
        for y = startY, endY do
            for x = startX, endX do
                if fogOfWar and fogOfWar:getFogAlpha(x, y) >= 1 then goto nextFloor end
                local tileIndex = self.tiles[y][x]
                local screenX, screenY = drawPosition(x, y, offsetX, offsetY)

                if tileIndex == TILE_CHURCH_FLOOR then
                    -- Draw wooden floor using Wang tile corner matching
                    local key = self.churchFloorCornerKeys[y] and self.churchFloorCornerKeys[y][x]
                    if key and self.churchFloorQuads[key] then
                        love.graphics.draw(self.churchFloorTilesetImage, self.churchFloorQuads[key], screenX, screenY)
                    else
                        -- Fallback: dark wood color
                        love.graphics.setColor(0.30, 0.22, 0.16, 1)
                        love.graphics.rectangle("fill", screenX, screenY, Config.TILE_SIZE, Config.TILE_SIZE)
                        love.graphics.setColor(1, 1, 1, 1)
                    end
                elseif tileIndex == TILE_CHURCH_WALL then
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
                local obj = self.churchObjectMap[y] and self.churchObjectMap[y][x]
                if obj and obj ~= "E" and (not fogOfWar or fogOfWar:getFogAlpha(x, y) < 1) then
                    local objData = self.churchObjectImages[obj]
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

    -- Tint the terrain only; actors and loot draw in their own palette.
    forestTint()
    for y = startY, endY do
        for x = startX, endX do
            local tileIndex = self.tiles[y][x]
            local screenX, screenY = drawPosition(x, y, offsetX, offsetY)
            local fogAlpha = fogOfWar and fogOfWar:getFogAlpha(x, y) or 0
            if fogAlpha >= 1 then goto nextTile end

            -- Always draw floor autotile for floor, grass, tree, and bush tiles
            if tileIndex == TILE_FLOOR or tileIndex == TILE_GRASS or tileIndex == TILE_TREE or tileIndex == TILE_BUSH then
                local bm = self.floorBitmasks[y] and self.floorBitmasks[y][x]
                local floorQuad = bm and self.floorQuads[bm]
                if floorQuad then
                    -- Grass transitions have transparent notches. Keep the
                    -- authored edging but show turf, not the void, through it.
                    local turf = self.floorQuads[15]
                    if turf and bm ~= 15 and bm ~= 11 and bm ~= 14 then
                        love.graphics.draw(self.floorTilesetImage, turf, screenX, screenY)
                    end
                    love.graphics.draw(self.floorTilesetImage, floorQuad, screenX, screenY)
                end

                -- Draw grass/mushroom decoration on top of floor
                if tileIndex == TILE_GRASS then
                    local vi = self.grassVariantMap[y] and self.grassVariantMap[y][x]
                    local v = self.grassVariants[vi]
                    if v then
                        local drawX = screenX + Config.TILE_SIZE / 2 - v.regionW / 2 + v.offsetX
                        local drawY = screenY + Config.TILE_SIZE / 2 - v.regionH / 2 + v.offsetY
                        love.graphics.draw(v.image, v.quad, drawX, drawY)
                    end
                end
            else
                local quad = self.quads[tileIndex]
                if quad then
                    love.graphics.draw(self.tileset, quad, screenX, screenY)
                end
            end

            if self.entrancePos and x == self.entrancePos.x and y == self.entrancePos.y then
                drawPassage(self, screenX, screenY, fogAlpha)
                forestTint()
            end

            -- Unknown tiles were skipped; only remembered ground needs fog.
            if fogAlpha > 0 then
                drawMemory(screenX, screenY)
                forestTint()
            end
            ::nextTile::
        end
    end
    love.graphics.setColor(1, 1, 1, 1)
end

function MapRenderer:getTreePositions(cameraX, cameraY, offsetX, offsetY)
    local startX, endX, startY, endY = viewBounds(self, cameraX, cameraY)
    if Church.matches(self) then
        return Church.foreground(self, startX, endX, startY, endY, offsetX, offsetY)
    end

    local objects = {}
    for y = startY, endY do
        for x = startX, endX do
            local tile = self.tiles[y][x]
            local variants, variantMap
            if tile == TILE_TREE then
                variants = self.treeVariants
                variantMap = self.treeVariantMap
            elseif tile == TILE_BUSH then
                variants = self.bushVariants
                variantMap = self.bushVariantMap
            end

            if variants and #variants > 0 then
                local vi = (variantMap[y] and variantMap[y][x]) or 1
                local v = variants[vi] or variants[1]
                local screenX, screenY = drawPosition(x, y, offsetX, offsetY)
                local drawX = screenX + Config.TILE_SIZE / 2 - v.regionW / 2 + v.offsetX
                local drawY = screenY + Config.TILE_SIZE / 2 - v.regionH / 2 + v.offsetY
                objects[#objects + 1] = {
                    x = x, y = y, drawX = drawX, drawY = drawY,
                    w = v.regionW, h = v.regionH, variant = vi, tileType = tile,
                }
            end
        end
    end
    return objects
end

function MapRenderer:drawSingleTree(tree, alpha)
    if tree.churchFixture then return Church.drawFixture(tree, alpha) end
    local variants
    if tree.tileType == TILE_BUSH then
        variants = self.bushVariants
    else
        variants = self.treeVariants
    end
    local v = variants[tree.variant] or variants[1]
    if not v then return end
    forestTint(alpha)
    love.graphics.draw(v.image, v.quad, tree.drawX, tree.drawY)
    love.graphics.setColor(1, 1, 1, 1)
end

return MapRenderer
