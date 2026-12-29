-- MapRenderer System
-- Renders static map tiles from 2D array instead of ECS entities

local Config = require("src.config")
local Terrain = require("src.core.terrain")
local Autotile = require("src.utils.autotile")
local Common = require("src.systems.map_renderer.common")
local Forest = require("src.systems.map_renderer.forest")
local Village = require("src.systems.map_renderer.village")
local Church = require("src.systems.map_renderer.church")
local Drawing = require("src.systems.map_renderer.drawing")

local TILE_FLOOR = Common.TILE_FLOOR
local TILE_WALL = Common.TILE_WALL
local TILE_GRASS = Common.TILE_GRASS
local TILE_BUSH = Common.TILE_BUSH
local TILE_TREE = Common.TILE_TREE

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

    forest = Forest.createState(),
    mapType = nil,
    isVillageMap = false,
    villageEntrancePos = nil,        -- forest-only: trailhead tile 'V'
    village = Village.createState(),

    isChurchMap = false,
    church = Church.createState(),

    -- Entrance/exit tracking
    entrancePos = nil,  -- {x, y} for forest entrance
    exitPos = nil,      -- {x, y} for church exit
}

function MapRenderer:init(world)
    self.world = world
    if self.terrain then Terrain.set(world, self.terrain) end

    -- Load tileset for non-floor tiles (walls, traps, etc.)
    self.tileset = love.graphics.newImage("assets/tileset.png")
    self.tileset:setFilter("nearest", "nearest")

    -- Load floor tileset for autotile rendering (forest grass)
    self.floorTilesetImage = love.graphics.newImage("assets/TopDownFantasy-Forest/Tiles/Tileset.png")
    self.floorTilesetImage:setFilter("nearest", "nearest")
    local tileset = require("assets.tileset")
    self.floorQuads = Autotile.buildQuads(tileset, self.floorTilesetImage:getDimensions())
    Forest.loadAssets(self)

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
                local imgW, imgH = img:getDimensions()
                local anchorH = math.min(6, r.h)
                local variant = {
                    image = img,
                    quad = quad,
                    canopyH = r.h - anchorH,
                    canopyQuad = love.graphics.newQuad(r.x, r.y, r.w, r.h - anchorH, imgW, imgH),
                    anchorH = anchorH,
                    anchorQuad = love.graphics.newQuad(
                        r.x, r.y + r.h - anchorH, r.w, anchorH, imgW, imgH),
                    regionW = r.w,
                    regionH = r.h,
                    sourceX = r.x,
                    sourceY = r.y,
                    imageWidth = imgW,
                    imageHeight = imgH,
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

    Church.loadAssets(self)

    Village.loadAssets(self)
end

function MapRenderer:loadMap(mapData, mapType, ground)
    local wasWoodland = self.mapType == "forest" or self.mapType == "overworld"
    local wasVillageMap = self.isVillageMap
    local wasChurchMap = self.isChurchMap
    self.mapType = mapType
    self.terrain = Terrain.create(mapData, mapType)
    if self.world then Terrain.set(self.world, self.terrain) end
    self.height = self.terrain.height
    self.width = self.terrain.width
    self.tiles = {}
    self.treeVariantMap = {}
    self.grassVariantMap = {}
    self.bushVariantMap = {}

    local woodland = mapType == "forest" or mapType == "overworld"
    local isVillageMap = self.terrain.isVillageMap
    local isChurchMap = self.terrain.isChurchMap
    Forest.beginMap(self, woodland, wasWoodland)
    Village.beginMap(self, isVillageMap, wasVillageMap)
    Church.beginMap(self, isChurchMap, wasChurchMap)

    local function chooseVariant(count, x, y, tileIndex)
        if woodland then
            return Forest.stableIndex(x, y, count, 800 + tileIndex)
        end
        return math.random(count)
    end

    -- Scene kind and terrain remain authoritative; themed modules only prepare
    -- their own extra data after the shared tile grid has been classified.
    self.isVillageMap = isVillageMap
    self.isChurchMap = isChurchMap
    self.entrancePos = self.terrain.entrancePos
    self.villageEntrancePos = self.terrain.villageEntrancePos
    self.exitPos = self.terrain.exitPos

    for y, row in ipairs(mapData) do
        self.tiles[y] = {}
        for x = 1, #row do
            local char = row:sub(x, x)
            local tileIndex
            if self.isVillageMap then
                tileIndex = Village.tileAt(self, char, x, y)
            elseif self.isChurchMap then
                tileIndex = Church.tileAt(self, char, x, y)
            else
                tileIndex = TILE_FLOOR
                if char == "#" and mapType ~= "overworld" then
                    tileIndex = TILE_WALL
                elseif char == "^" then
                    tileIndex = TILE_TREE
                elseif char == "+" then
                    tileIndex = TILE_BUSH
                elseif char == "," then
                    tileIndex = TILE_GRASS
                end
            end

            self.tiles[y][x] = tileIndex
            if tileIndex == TILE_TREE and #self.treeVariants > 0 then
                self.treeVariantMap[y] = self.treeVariantMap[y] or {}
                self.treeVariantMap[y][x] = chooseVariant(#self.treeVariants, x, y, tileIndex)
            elseif tileIndex == TILE_BUSH and #self.bushVariants > 0 then
                self.bushVariantMap[y] = self.bushVariantMap[y] or {}
                self.bushVariantMap[y][x] = chooseVariant(#self.bushVariants, x, y, tileIndex)
            elseif tileIndex == TILE_GRASS and #self.grassVariants > 0 then
                self.grassVariantMap[y] = self.grassVariantMap[y] or {}
                self.grassVariantMap[y][x] = chooseVariant(#self.grassVariants, x, y, tileIndex)
            end
        end
    end

    self.floorBitmasks = {}
    if self.isVillageMap then
        Village.prepare(self)
    elseif self.isChurchMap then
        Church.prepare(self)
    else
        local matchFn = function(px, py)
            if px < 1 or px > self.width or py < 1 or py > self.height then return false end
            local tile = self.tiles[py][px]
            return tile == TILE_FLOOR or tile == TILE_GRASS
        end
        for y = 1, self.height do
            self.floorBitmasks[y] = {}
            for x = 1, self.width do
                local tile = self.tiles[y][x]
                if tile == TILE_FLOOR or tile == TILE_GRASS then
                    self.floorBitmasks[y][x] = Autotile.computeBitmask(x, y, matchFn)
                elseif tile == TILE_TREE or tile == TILE_BUSH then
                    self.floorBitmasks[y][x] = 15
                end
            end
        end
    end

    if woodland then Forest.prepare(self, mapData, mapType, ground) end
end

function MapRenderer:update(world, dt)
    -- TODO: Dynamic map support
    -- TBD
    -- Dynamically modify map (e.g. open doors, destroy walls), update tiles array here (or as entities?)
end

function MapRenderer:isSolid(x, y)
    return not self.terrain or self.terrain:isSolid(x, y)
end

function MapRenderer:isExitTile(x, y)
    return self.terrain ~= nil and self.terrain:isExitTile(x, y)
end

function MapRenderer:draw(cameraX, cameraY, offsetX, offsetY, fogOfWar, game)
    return Drawing.draw(self, cameraX, cameraY, offsetX, offsetY, fogOfWar, game)
end

function MapRenderer:getTreePositions(cameraX, cameraY, offsetX, offsetY, fogOfWar)
    return Drawing.getTreePositions(self, cameraX, cameraY, offsetX, offsetY, fogOfWar)
end

function MapRenderer:drawSingleTree(tree, alpha, keepAnchor, visibilityAlpha)
    return Drawing.drawSingleTree(self, tree, alpha, keepAnchor, visibilityAlpha)
end

return MapRenderer
