-- MapRenderer System
-- Renders static map tiles from 2D array instead of ECS entities

local Config = require("src.config")
local Coordinates = require("src.core.coordinates")
local Viewport = require("src.ui.viewport")
local Autotile = require("src.utils.autotile")
local Thorsby = require("src.data.thorsby")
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

-- Thorsby village tile types
local TILE_VILLAGE_GRASS = 40
local TILE_VILLAGE_MUD = 41

-- Shared cool dusk tint for the village ground and props; the campfire glow
-- adds warmth back on the ground layer before props and actors are drawn.
local VILLAGE_TINT = {0.76, 0.78, 0.88}
local VILLAGE_GLOW_SPAN = 380  -- world pixels across the additive fire halo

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

    -- Thorsby village resources
    isVillageMap = false,
    villageEntrancePos = nil,        -- forest-only: trailhead tile 'V'
    villageFloorImage = nil,
    villageFloorQuads = {},          -- quads[cornerKey 0-15]
    villageCornerKeys = {},          -- cornerKeys[y][x] = 0-15
    villageObjectMap = {},           -- objectMap[y][x] = anchor char
    villageObjectImages = {},        -- images[char] = { image, quad, w, h }
    villageFireSheet = nil,          -- 9-frame campfire strip
    villageFireQuads = {},
    villageFireFrame = 1,
    villageScenery = {},             -- bottom-centre anchored props, world coords
    villageSolid = {},               -- solid[y][x] = true from prop footprints
    villageDecorImage = nil,
    villageDecals = {},              -- ground scatter quads (Decorations.png)
    villageGlowImage = nil,
    villageGlows = {},               -- campfire anchor tiles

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

    -- Thorsby village ground: 16-tile Wang set keyed by 4 corner bits.
    self.villageFloorQuads = {}
    local okVillageFloor, villageFloorImg = pcall(love.graphics.newImage, "assets/thorsby/tileset/tileset.png")
    if okVillageFloor then
        villageFloorImg:setFilter("nearest", "nearest")
        self.villageFloorImage = villageFloorImg
        local okTiles, tileSet = pcall(require, "assets.thorsby.tileset.tileset")
        if okTiles and type(tileSet) == "table" and type(tileSet.tiles) == "table" then
            local sheetW, sheetH = villageFloorImg:getDimensions()
            for key, rect in pairs(tileSet.tiles) do
                self.villageFloorQuads[tonumber(key)] = love.graphics.newQuad(
                    rect.x, rect.y, rect.w, rect.h, sheetW, sheetH)
            end
        end
    end

    -- Village props: trimmed sprites anchored bottom-centre on their tile.
    self.villageObjectImages = {}
    for char, def in pairs(Thorsby.objects) do
        local ok, img = pcall(love.graphics.newImage, "assets/thorsby/objects/" .. def.sprite .. ".png")
        if ok then
            img:setFilter("nearest", "nearest")
            local imgW, imgH = img:getDimensions()
            self.villageObjectImages[char] = {
                image = img,
                quad = love.graphics.newQuad(0, 0, imgW, imgH, imgW, imgH),
                w = imgW,
                h = imgH,
            }
        end
    end

    -- Campfire flicker strip: frame 0 matches objects/campfire.png (40x52).
    self.villageFireQuads = {}
    self.villageFireSheet = nil
    local okFireSheet, fireSheet = pcall(love.graphics.newImage,
        "assets/thorsby/objects/campfire_sheet.png")
    if okFireSheet then
        fireSheet:setFilter("nearest", "nearest")
        self.villageFireSheet = fireSheet
        local sheetW, sheetH = fireSheet:getDimensions()
        for index = 0, 8 do
            self.villageFireQuads[#self.villageFireQuads + 1] = love.graphics.newQuad(
                index * 40, 0, 40, 52, sheetW, sheetH)
        end
    end

    -- Ground scatter quads cropped from the shared Decorations sheet.
    self.villageDecals = {}
    local okDecor, decorImg = pcall(love.graphics.newImage, "assets/Decorations.png")
    if okDecor then
        decorImg:setFilter("nearest", "nearest")
        self.villageDecorImage = decorImg
        local decorW, decorH = decorImg:getDimensions()
        for _, decal in ipairs(Thorsby.decals) do
            self.villageDecals[#self.villageDecals + 1] = {
                quad = love.graphics.newQuad(decal.x, decal.y, decal.w, decal.h, decorW, decorH),
                w = decal.w, h = decal.h, ox = decal.ox, oy = decal.oy,
            }
        end
    end

    -- Warm additive halo drawn under the campfire.
    self.villageGlowImage = nil
    local okGlow, glowImg = pcall(love.graphics.newImage, "assets/thorsby/fx/fire_glow.png")
    if okGlow then
        glowImg:setFilter("linear", "linear")
        self.villageGlowImage = glowImg
    end

end

function MapRenderer:loadMap(mapData, mapType)
    self.height = #mapData
    self.width = #mapData[1]
    self.treeVariantMap = {}
    self.grassVariantMap = {}
    self.bushVariantMap = {}
    self.churchObjectMap = {}
    self.villageObjectMap = {}
    self.villageScenery = {}
    self.villageSolid = {}
    self.villageCornerKeys = {}
    self.villageGlows = {}

    -- Callers name the scene; legacy church maps also self-identify by '#'.
    self.isVillageMap = mapType == "thorsby"
    self.isChurchMap = false
    self.entrancePos = nil
    self.villageEntrancePos = nil
    self.exitPos = nil
    if not self.isVillageMap then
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
    end

    for y, row in ipairs(mapData) do
        self.tiles[y] = {}
        self.churchObjectMap[y] = self.churchObjectMap[y] or {}
        self.villageObjectMap[y] = {}
        for x = 1, #row do
            local char = row:sub(x, x)
            local tileIndex

            if self.isVillageMap then
                -- Terrain comes from the ground layer so props standing on
                -- mud keep seamless Wang transitions under their footprints.
                local groundRow = Thorsby.ground[y]
                local groundChar = groundRow and groundRow:sub(x, x) or "."
                if char == "x" or groundChar == "x" then
                    tileIndex = TILE_EMPTY
                elseif char == "^" then
                    tileIndex = TILE_TREE
                else
                    tileIndex = groundChar == "," and TILE_VILLAGE_MUD or TILE_VILLAGE_GRASS
                    if char == "E" then
                        self.exitPos = {x = x, y = y}
                    elseif Thorsby.objects[char] then
                        self.villageObjectMap[y][x] = char
                    end
                end
            elseif self.isChurchMap then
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
                elseif char == "V" then
                    tileIndex = TILE_FLOOR  -- Thorsby trailhead is walkable floor
                    self.villageEntrancePos = {x = x, y = y}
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

    if self.isVillageMap then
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
            self.villageCornerKeys[y] = {}
            for x = 1, self.width do
                local tile = self.tiles[y][x]
                if tile == TILE_VILLAGE_GRASS or tile == TILE_VILLAGE_MUD or tile == TILE_TREE then
                    local nw = isMudTile(x - 1, y - 1) and 1 or 0
                    local ne = isMudTile(x, y - 1) and 1 or 0
                    local sw = isMudTile(x - 1, y) and 1 or 0
                    local se = isMudTile(x, y) and 1 or 0
                    self.villageCornerKeys[y][x] = nw + ne * 2 + sw * 4 + se * 8
                end
            end
        end
    elseif self.isChurchMap then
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

    if self.isVillageMap then
        -- Blocked prop footprints and bottom-centre anchored scenery entries.
        for y = 1, self.height do
            self.villageSolid[y] = {}
        end
        for y = 1, self.height do
            for x = 1, self.width do
                local char = self.villageObjectMap[y] and self.villageObjectMap[y][x]
                if char then
                    local def = Thorsby.objects[char]
                    local visual = self.villageObjectImages[char]
                    for _, cell in ipairs(def.solid or {}) do
                        local solidX, solidY = x + cell[1], y + cell[2]
                        if self.villageSolid[solidY] then
                            self.villageSolid[solidY][solidX] = true
                        end
                    end
                    if visual then
                        local image, quad = visual.image, visual.quad
                        if char == "f" and self.villageFireSheet
                            and #self.villageFireQuads > 0 then
                            image = self.villageFireSheet
                            quad = self.villageFireQuads[1]
                        end
                        self.villageScenery[#self.villageScenery + 1] = {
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
            self.villageGlows[#self.villageGlows + 1] = { x = fire.x, y = fire.y }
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
    if self.isVillageMap then
        if t == TILE_TREE or t == TILE_EMPTY then return true end
        return (self.villageSolid[y] and self.villageSolid[y][x]) == true
    end
    if self.isChurchMap then
        if t == TILE_CHURCH_WALL or t == TILE_EMPTY then return true end
        local obj = self.churchObjectMap[y] and self.churchObjectMap[y][x]
        if obj and obj ~= "E" then return true end  -- objects are solid, exit is not
        return false
    end
    return t == TILE_WALL or t == TILE_TREE or t == TILE_BUSH
end

function MapRenderer:isExitTile(x, y)
    return (self.isChurchMap or self.isVillageMap) and self.exitPos ~= nil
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

-- Thorsby: Wang ground and scatter, additive fire glow, then exit/fog markers.
-- Props and forest-edge trees are returned by getTreePositions() so main can
-- y-sort them together with actors and fade foreground cover.
function MapRenderer:drawVillage(startX, endX, startY, endY, offsetX, offsetY, fogOfWar)
    local tileSize = Config.TILE_SIZE
    local tint = VILLAGE_TINT

    if self.villageFloorImage and next(self.villageFloorQuads) ~= nil then
        love.graphics.setColor(tint[1], tint[2], tint[3], 1)
        for y = startY, endY do
            for x = startX, endX do
                local fogAlpha = fogOfWar and fogOfWar:getFogAlpha(x, y) or 0
                if fogAlpha >= 1 then goto nextVillageGround end
                local tileIndex = self.tiles[y][x]
                if tileIndex == TILE_VILLAGE_GRASS or tileIndex == TILE_VILLAGE_MUD
                    or tileIndex == TILE_TREE then
                    local screenX, screenY = drawPosition(x, y, offsetX, offsetY)
                    local key = self.villageCornerKeys[y] and self.villageCornerKeys[y][x]
                    local quad = key and self.villageFloorQuads[key]
                    if quad then
                        love.graphics.draw(self.villageFloorImage, quad, screenX, screenY)
                    end
                    -- Deterministic scatter keeps the 16px turf from reading flat.
                    if tileIndex ~= TILE_TREE and self.villageDecorImage
                        and #self.villageDecals > 0 then
                        local hash = (x * 73 + y * 151 + x * y * 7) % 100
                        if hash < 11 then
                            local decal = self.villageDecals[(hash % #self.villageDecals) + 1]
                            local decalX = screenX + tileSize / 2 - decal.w / 2 + decal.ox
                            local decalY = screenY + tileSize / 2 - decal.h / 2 + decal.oy
                            love.graphics.draw(self.villageDecorImage, decal.quad, decalX, decalY)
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
    if #self.villageFireQuads > 0 then
        self.villageFireFrame = (math.floor(clock * 9) % #self.villageFireQuads) + 1
    end
    if self.villageGlowImage then
        local glowW, glowH = self.villageGlowImage:getDimensions()
        for _, fire in ipairs(self.villageGlows) do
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
                love.graphics.draw(self.villageGlowImage, glowX, glowY, 0,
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

function MapRenderer:draw(cameraX, cameraY, offsetX, offsetY, fogOfWar)
    local startX, endX, startY, endY = viewBounds(self, cameraX, cameraY)
    love.graphics.setColor(1, 1, 1, 1)

    if self.isVillageMap then
        self:drawVillage(startX, endX, startY, endY, offsetX, offsetY, fogOfWar)
        return
    end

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
            if self.villageEntrancePos and x == self.villageEntrancePos.x
                and y == self.villageEntrancePos.y then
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
    if self.isVillageMap then
        -- Forest-edge trees use the shared forest variants and variant map.
        for y = startY, endY do
            for x = startX, endX do
                if self.tiles[y][x] == TILE_TREE and #self.treeVariants > 0 then
                    local vi = (self.treeVariantMap[y] and self.treeVariantMap[y][x]) or 1
                    local v = self.treeVariants[vi] or self.treeVariants[1]
                    local screenX, screenY = drawPosition(x, y, offsetX, offsetY)
                    local drawX = screenX + Config.TILE_SIZE / 2 - v.regionW / 2 + v.offsetX
                    local drawY = screenY + Config.TILE_SIZE / 2 - v.regionH / 2 + v.offsetY
                    objects[#objects + 1] = {
                        x = x, y = y, drawX = drawX, drawY = drawY,
                        w = v.regionW, h = v.regionH, variant = vi, tileType = TILE_TREE,
                    }
                end
            end
        end
        -- Props can reach several rows above their anchor; include that margin.
        for _, prop in ipairs(self.villageScenery) do
            if prop.x >= startX - 4 and prop.x <= endX + 4
                and prop.y >= startY - 8 and prop.y <= endY + 2 then
                objects[#objects + 1] = {
                    x = prop.x, y = prop.y,
                    drawX = prop.drawX + offsetX, drawY = prop.drawY + offsetY,
                    w = prop.w, h = prop.h,
                    tileType = "village", object = prop,
                }
            end
        end
        return objects
    end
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
    if tree.tileType == "village" then
        local object = tree.object
        if not object or not object.image then return end
        local quad = object.quad
        if object.char == "f" and #self.villageFireQuads > 0 then
            quad = self.villageFireQuads[self.villageFireFrame] or quad
        end
        local tint = VILLAGE_TINT
        love.graphics.setColor(tint[1], tint[2], tint[3], alpha or 1)
        love.graphics.draw(object.image, quad, tree.drawX, tree.drawY)
        love.graphics.setColor(1, 1, 1, 1)
        return
    end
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
