-- MapRenderer System
-- Renders static map tiles from 2D array instead of ECS entities

local Config = require("src.config")
local Coordinates = require("src.core.coordinates")
local Terrain = require("src.core.terrain")
local Viewport = require("src.ui.viewport")
local Autotile = require("src.utils.autotile")
local Thorsby = require("src.data.thorsby")
local Church = require("src.ui.story_church")
local ForestEcology = require("src.utils.forest_ecology")
local Perlin = require("src.utils.perlin")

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
local FOREST_GROUND_KINDS = {"grass", "deep", "dry", "moss", "dirt",
    "leaf", "gravel", "stone", "shallow", "water"}
local FOREST_GROUND_PROPS = {
    mushroom = true, flower = true, fern = true, tuft = true, twig = true,
    roots = true, pebbles = true,
}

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

    -- Optional, forest-only art. Missing or invalid files retain the legacy renderer.
    forestGroundImage = nil,
    forestGroundCounts = {},
    forestGroundSets = {},
    forestGroundQuads = {},
    forestTransitionQuads = {},
    forestPropsImage = nil,
    forestPropVariants = {},
    forestArtActive = false,
    forestPropMap = {},
    forestGroundKinds = {},
    forestGroundVariants = {},
    forestTransitions = {},
    forestPathCells = {},
    forestEcology = nil,
    mapType = nil,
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

local function loadOptionalModule(moduleName)
    local ok, value = pcall(require, moduleName)
    if ok and type(value) == "table" then return value end
    return nil
end

function MapRenderer:_loadForestGround()
    self.forestGroundImage = nil
    self.forestGroundCounts = {}
    self.forestGroundSets = {}
    self.forestGroundQuads = {}
    self.forestTransitionQuads = {}

    local metadata = loadOptionalModule("assets.forest.ground")
    if not metadata then return end
    local ok, image = pcall(love.graphics.newImage, "assets/forest/ground.png")
    if not ok or not image then return end
    if type(image.setFilter) == "function" then image:setFilter("nearest", "nearest") end
    local imageWidth, imageHeight = image:getDimensions()
    local tileSize = Config.TILE_SIZE
    self.forestGroundCounts = metadata.counts
    self.forestGroundSets = {}

    for row, kind in ipairs(FOREST_GROUND_KINDS) do
        local quads = {}
        for variant = 1, metadata.counts[kind] do
            quads[variant] = love.graphics.newQuad(
                (variant - 1) * tileSize, (row - 1) * tileSize, tileSize, tileSize,
                imageWidth, imageHeight
            )
        end
        self.forestGroundQuads[kind] = quads
    end

    local pairGroups = {}
    for index, pair in ipairs(metadata.sets) do
        local quads = {}
        local row = 10 + index - 1
        for mask = 0, 15 do
            quads[mask] = love.graphics.newQuad(
                mask * tileSize, row * tileSize, tileSize, tileSize, imageWidth, imageHeight
            )
        end
        self.forestTransitionQuads[index] = quads

        local key = pair[1] .. "\0" .. pair[2]
        local group = pairGroups[key]
        if not group then
            group = {lower = pair[1], upper = pair[2], rows = {}}
            pairGroups[key] = group
            self.forestGroundSets[#self.forestGroundSets + 1] = group
        end
        group.rows[#group.rows + 1] = index
    end
    self.forestGroundImage = image
end

function MapRenderer:_loadForestProps()
    self.forestPropsImage = nil
    self.forestPropVariants = {}
    local metadata = loadOptionalModule("assets.forest.props")
    if not metadata then return end

    local ok, image = pcall(love.graphics.newImage, "assets/forest/props.png")
    if not ok or not image then return end
    if type(image.setFilter) == "function" then image:setFilter("nearest", "nearest") end
    local imageWidth, imageHeight = image:getDimensions()
    for _, prop in ipairs(metadata) do
        local anchorH = math.min(6, prop.h)
        self.forestPropVariants[prop.kind] = self.forestPropVariants[prop.kind] or {}
        self.forestPropVariants[prop.kind][#self.forestPropVariants[prop.kind] + 1] = {
            image = image,
            quad = love.graphics.newQuad(prop.x, prop.y, prop.w, prop.h, imageWidth, imageHeight),
            canopyH = prop.h - anchorH,
            canopyQuad = love.graphics.newQuad(
                prop.x, prop.y, prop.w, prop.h - anchorH, imageWidth, imageHeight),
            anchorH = anchorH,
            anchorQuad = love.graphics.newQuad(
                prop.x, prop.y + prop.h - anchorH, prop.w, anchorH, imageWidth, imageHeight),
            regionW = prop.w,
            regionH = prop.h,
            sourceX = prop.x,
            sourceY = prop.y,
            imageWidth = imageWidth,
            imageHeight = imageHeight,
            kind = prop.kind,
        }
    end
    self.forestPropsImage = image
end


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
    self:_loadForestGround()
    self:_loadForestProps()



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

-- The road is authored, not a shortest path to a randomly placed entrance.
-- Use one continuous noise field (including over chunk edges) and the same
-- Wang corners, scatter and tree variants as the eastern forest.
local function overworldEcology(rows, ground)
    local noise = Perlin.new()
    local kinds, fields, pathCells = {}, {}, {}
    for y, row in ipairs(rows) do
        kinds[y], fields[y] = {}, {}
        local lake = false
        for x = 1, #row do
            local moisture = Perlin.perlin(noise, x / 9, y / 9)
            local trees, verge = 0, false
            for j = math.max(1, y - 1), math.min(#rows, y + 1) do
                for i = math.max(1, x - 1), math.min(#row, x + 1) do
                    if rows[j]:sub(i, i) == "^" then trees = trees + 1 end
                    if ground[j][i] ~= "grass" then verge = true end
                end
            end
            local surface = ground[y][x]
            -- The lake is ringed with shallows. The old river has no such
            -- rim: keep its grass underpainting beneath the bridge plate.
            if surface ~= "water" then lake = surface == "shallows" end
            fields[y][x] = {moisture = moisture, canopy = trees / 9, density = trees / 9,
                crop = surface == "crop", shore = surface == "shore"}
            local kind = "grass"
            if surface ~= "grass" then
                pathCells[y .. "," .. x] = true
                if surface == "stone" then kind = "stone"
                elseif surface == "shallows" then kind = "shallow"
                elseif surface == "water" and lake then kind = "water"
                elseif surface ~= "water" then kind = "dirt" end
            elseif not verge then
                -- Leave a grass shoulder: the atlas has dirt/grass and
                -- stone/grass edges but no three-way dirt/leaf/grass tile.
                if moisture > 0.59 then kind = "deep"
                elseif moisture < 0.34 then kind = "leaf" end
            end
            kinds[y][x] = kind
        end
    end
    return {kinds = kinds, fields = fields, pathCells = pathCells, seed = 57}
end

-- The lake sheet uses the same Wang columns as the forest. Its first eight
-- rows are shallows against mud, the next eight open water against shallows.
local function lakeTile(ecology, x, y, lower, mask)
    local lake = ecology.lake or {left = x, right = x, top = y, bottom = y}
    ecology.lake = lake
    lake.left, lake.right = math.min(lake.left, x), math.max(lake.right, x)
    lake.bottom = y
    lake[y] = lake[y] or {}
    local row = ForestEcology.stableIndex(x, y, 8, 1381 + x * y) - 1
    if lower == "water" then row = row + 8 end
    lake[y][x] = row * 16 + mask
end

function MapRenderer:loadMap(mapData, mapType, ground)
    self.mapType = mapType
    self.terrain = Terrain.create(mapData, mapType)
    if self.world then Terrain.set(self.world, self.terrain) end
    self.height = self.terrain.height
    self.width = self.terrain.width
    self.treeVariantMap = {}
    self.grassVariantMap = {}
    self.bushVariantMap = {}
    self.churchObjectMap = {}
    local woodland = mapType == "forest" or mapType == "overworld"
    self.forestArtActive = woodland and self.forestGroundImage ~= nil
    self.forestPropMap = {}
    self.forestGroundKinds = {}
    self.forestGroundVariants = {}
    self.forestTransitions = {}
    self.forestPathCells = {}
    self.forestEcology = nil
    local function chooseVariant(count, x, y, tileIndex)
        if woodland then
            return ForestEcology.stableIndex(x, y, count, 800 + tileIndex)
        end
        return math.random(count)
    end
    self.villageObjectMap = {}
    self.villageScenery = {}
    self.villageCornerKeys = {}
    self.villageGlows = {}

    -- Explicit scene type wins; unnamed legacy maps retain '#'-based detection.
    self.isVillageMap = self.terrain.isVillageMap
    self.isChurchMap = self.terrain.isChurchMap
    self.entrancePos = self.terrain.entrancePos
    self.villageEntrancePos = self.terrain.villageEntrancePos
    self.exitPos = self.terrain.exitPos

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
                    if Thorsby.objects[char] then
                        self.villageObjectMap[y][x] = char
                    end
                end
            elseif self.isChurchMap then
                if char == "#" then
                    tileIndex = TILE_CHURCH_WALL
                elseif char == "." or char == "E" then
                    tileIndex = TILE_CHURCH_FLOOR
                elseif char == "x" then
                    tileIndex = TILE_EMPTY
                else
                    -- Object tile (A, P, C, S, L, T, O) — floor underneath
                    tileIndex = TILE_CHURCH_FLOOR
                    self.churchObjectMap[y][x] = char
                end
            else
                tileIndex = TILE_FLOOR  -- default floor
                if char == "#" and mapType ~= "overworld" then
                    tileIndex = TILE_WALL
                elseif char == "^" then
                    tileIndex = TILE_TREE
                elseif char == "+" then
                    tileIndex = TILE_BUSH
                elseif char == "," then
                    tileIndex = TILE_GRASS
                elseif char == "E" then
                    tileIndex = TILE_FLOOR  -- entrance is walkable floor
                elseif char == "V" then
                    tileIndex = TILE_FLOOR  -- Thorsby trailhead is walkable floor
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
            for x = 1, self.width do
                local char = self.villageObjectMap[y] and self.villageObjectMap[y][x]
                if char then
                    local visual = self.villageObjectImages[char]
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

    if woodland then
        if mapType == "overworld" then
            self.forestEcology = overworldEcology(mapData, ground)
        else
            self.forestEcology = ForestEcology.build(mapData, self.entrancePos)
        end
        self.forestGroundKinds = self.forestEcology.kinds
        self.forestPathCells = self.forestEcology.pathCells
        self:_buildForestProps(mapData, self.forestEcology)
        if self.forestArtActive then
            for y = 1, self.height do
                self.forestGroundVariants[y] = {}
                self.forestTransitions[y] = {}
                local row = self.forestGroundKinds[y]
                local above = self.forestGroundKinds[y - 1] or row
                for x = 1, self.width do
                    local kind = row[x]
                    if kind then
                        -- A uniform cell needs no scan of the Wang atlas.
                        local left = math.max(1, x - 1)
                        local transition
                        if row[left] ~= kind or above[left] ~= kind or above[x] ~= kind then
                            transition = ForestEcology.transitionAt(
                                self.forestGroundKinds, x, y, self.width, self.height,
                                self.forestGroundSets, self.forestEcology.seed)
                        end
                        local lower = transition and transition.lower or kind
                        if mapType == "overworld" and (lower == "water" or lower == "shallow") then
                            lakeTile(self.forestEcology, x, y, lower, transition and transition.mask or 0)
                        else
                            self.forestTransitions[y][x] = transition
                        end
                        local count = self.forestGroundCounts[kind]
                        if count then
                            self.forestGroundVariants[y][x] = ForestEcology.stableIndex(
                                x, y, count, 1200 + #kind * 97 + self.forestEcology.seed)
                        end
                    end
                end
            end
        end
    end
end

local function forestPropVariant(self, kind, x, y)
    local variants = self.forestPropVariants[kind]
    if not variants or #variants == 0 then return nil end
    local seed = self.forestEcology and self.forestEcology.seed or 0
    local index = ForestEcology.stableIndex(x, y, #variants, 2600 + #kind * 131 + seed)
    local offsetX, offsetY = 0, 0
    if FOREST_GROUND_PROPS[kind] then
        local jitter = ForestEcology.stableIndex(x, y, 9, 3300 + seed) - 1
        offsetX, offsetY = jitter % 3 - 1, math.floor(jitter / 3) - 1
    end
    return {kind = kind, variant = variants[index], offsetX = offsetX, offsetY = offsetY}
end

local function nearestSolidVegetation(mapData, x, y)
    for _, direction in ipairs({{1, 0}, {-1, 0}, {0, 1}, {0, -1}}) do
        local nx, ny = x + direction[1], y + direction[2]
        local row = mapData[ny]
        local char = row and nx >= 1 and nx <= #row and row:sub(nx, nx) or nil
        if char == "^" or char == "+" then return true end
    end
    return false
end

function MapRenderer:_buildForestProps(mapData, ecology)
    self.forestPropMap = {}
    if not self.forestPropsImage then return end

    for y = 1, self.height do
        self.forestPropMap[y] = {}
        for x = 1, self.width do
            local char = mapData[y]:sub(x, x)
            local field = ecology.fields[y][x]
            local ground = ecology.kinds[y][x]
            local roll = (ForestEcology.stableIndex(
                x, y, 1000, 2301 + ecology.seed) - 1) / 1000
            local kind

            if char == "^" or char == "+" then
                if ground == "water" or ground == "shallow" then
                    self.forestPropMap[y][x] = forestPropVariant(self, "rock", x, y)
                        or forestPropVariant(self, "bush", x, y)
                elseif char == "^" then
                    if field.moisture < 0.27 and roll > 0.67 then
                        kind = "snag"
                    elseif field.canopy < 0.20 and roll > 0.67 then
                        kind = "sapling"
                    elseif field.moisture > 0.58 and roll > 0.40 then
                        kind = "pine"
                    elseif roll < 0.42 then
                        kind = "oak"
                    elseif roll < 0.70 then
                        kind = "pine"
                    elseif roll < 0.86 then
                        kind = "sapling"
                    else
                        kind = "snag"
                    end
                    local prop = forestPropVariant(self, kind, x, y)
                        or forestPropVariant(self, "oak", x, y)
                        or forestPropVariant(self, "pine", x, y)
                        or forestPropVariant(self, "sapling", x, y)
                        or forestPropVariant(self, "snag", x, y)
                    self.forestPropMap[y][x] = prop
                else
                    if roll < 0.68 then
                        kind = "bush"
                    elseif roll < 0.79 then
                        kind = "rock"
                    elseif roll < 0.90 then
                        kind = "log"
                    else
                        kind = "stump"
                    end
                    self.forestPropMap[y][x] = forestPropVariant(self, kind, x, y)
                        or forestPropVariant(self, "bush", x, y)
                        or forestPropVariant(self, "rock", x, y)
                        or forestPropVariant(self, "log", x, y)
                        or forestPropVariant(self, "stump", x, y)
                end
            elseif field.crop then
                -- Plant in straight drills, changing varieties by bed rather
                -- than by tile. The last three ferns are low leafy rosettes.
                kind = math.floor(y / 3) % 2 == 0 and "fern" or "flower"
                local variants = self.forestPropVariants[kind]
                local index = ForestEcology.stableIndex(x, y, 3, 411)
                self.forestPropMap[y][x] = {kind = kind,
                    variant = variants[kind == "fern" and #variants - 3 + index or index]}
            elseif field.shore and char ~= "#" and roll < 0.26 then
                self.forestPropMap[y][x] = forestPropVariant(self, "pebbles", x, y)
            elseif char ~= "#" and not ecology.pathCells[y .. "," .. x] then
                local nearPath = false
                for dy = -1, 1 do
                    for dx = -1, 1 do
                        if ecology.pathCells[(y + dy) .. "," .. (x + dx)] then
                            nearPath = true
                            break
                        end
                    end
                    if nearPath then break end
                end

                if not nearPath then
                    if (ground == "deep" or ground == "moss") and roll < 0.18 then
                        kind = "mushroom"
                    elseif ground == "deep" or ground == "moss" then
                        if field.moisture > 0.68 and roll < 0.38 then kind = "fern" end
                    elseif ground == "gravel" or ground == "stone" then
                        if roll < 0.28 then kind = "pebbles" end
                    elseif ground == "leaf" then
                        if field.density > 0.20 and roll < 0.35 then
                            kind = "shade"
                        elseif roll < 0.12 then kind = "litter"
                        elseif roll < 0.25 then kind = "twig"
                        end
                    elseif ground == "dry" then
                        if roll < 0.14 then kind = "tuft"
                        elseif roll < 0.26 then kind = "twig" end
                    elseif ground == "grass" then
                        if field.moisture > 0.52 and field.canopy > 0.20 and roll < 0.22 then
                            kind = "fern"
                        elseif roll < 0.13 then
                            kind = "flower"
                        elseif roll < 0.24 then
                            kind = "tuft"
                        end
                    elseif ground == "dirt" then
                        if nearestSolidVegetation(mapData, x, y) and roll < 0.30 then
                            kind = "roots"
                        elseif roll < 0.12 then
                            kind = "litter"
                        elseif roll < 0.22 then
                            kind = "twig"
                        end
                    end
                    if kind then self.forestPropMap[y][x] = forestPropVariant(self, kind, x, y) end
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
    return not self.terrain or self.terrain:isSolid(x, y)
end

function MapRenderer:isExitTile(x, y)
    return self.terrain ~= nil and self.terrain:isExitTile(x, y)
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

local function forestArtTint(alpha)
    love.graphics.setColor(0.72, 0.76, 0.89, alpha or 1)
end

local function forestGroundTint(map)
    if map.forestArtActive then forestArtTint() else forestTint() end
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

function MapRenderer:draw(cameraX, cameraY, offsetX, offsetY, fogOfWar, game)
    local startX, endX, startY, endY = viewBounds(self, cameraX, cameraY)
    local overworld = self.mapType == "overworld"
    local forestGroundProps = overworld or (self.mapType == "forest" and self.forestPropsImage ~= nil)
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
                local kind = self.forestGroundKinds[y] and self.forestGroundKinds[y][x]
                if overworld and (kind == "water" or kind == "shallow") then kind = "dirt" end
                local transition = self.forestTransitions[y] and self.forestTransitions[y][x]
                local variant = self.forestGroundVariants[y] and self.forestGroundVariants[y][x]
                local groundQuad = kind and variant and self.forestGroundQuads[kind]
                    and self.forestGroundQuads[kind][variant]
                local transitionQuad = transition and self.forestTransitionQuads[transition.setIndex]
                    and self.forestTransitionQuads[transition.setIndex][transition.mask]
                if self.forestArtActive and transitionQuad then
                    forestArtTint()
                    love.graphics.draw(self.forestGroundImage, transitionQuad, screenX, screenY)
                elseif self.forestArtActive and groundQuad then
                    forestArtTint()
                    love.graphics.draw(self.forestGroundImage, groundQuad, screenX, screenY)
                else
                    forestTint()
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

                    if tileIndex == TILE_GRASS then
                        local vi = self.grassVariantMap[y] and self.grassVariantMap[y][x]
                        local v = self.grassVariants[vi]
                        if v then
                            local drawX = screenX + Config.TILE_SIZE / 2 - v.regionW / 2 + v.offsetX
                            local drawY = screenY + Config.TILE_SIZE / 2 - v.regionH / 2 + v.offsetY
                            love.graphics.draw(v.image, v.quad, drawX, drawY)
                        end
                    end
                end
            else
                forestTint()
                local quad = self.quads[tileIndex]
                if quad then
                    love.graphics.draw(self.tileset, quad, screenX, screenY)
                end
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
        local padding = math.ceil(64 / Config.TILE_SIZE)
        local propStartX, propEndX = math.max(1, startX - padding), math.min(self.width, endX + padding)
        local propStartY, propEndY = math.max(1, startY - padding), math.min(self.height, endY + padding)
        for y = propStartY, propEndY do
            for x = propStartX, propEndX do
                local tile = self.tiles[y][x]
                local prop = self.forestPropMap[y] and self.forestPropMap[y][x]
                local fogAlpha = fogOfWar and fogOfWar:getFogAlpha(x, y) or 0
                if prop and prop.variant and (tile == TILE_FLOOR or tile == TILE_GRASS)
                    and fogAlpha < 1 then
                    drawGroundProp(self, prop, x, y, offsetX, offsetY, fogOfWar)
                end
            end
        end

        if overworld then
            require("src.ui.story_art").drawOverworldGround(game, offsetX, offsetY, fogOfWar,
                startX, endX, startY, endY, self.forestEcology.lake)
        end
        for y = propStartY, propEndY do
            for x = propStartX, propEndX do
                local fogAlpha = fogOfWar and fogOfWar:getFogAlpha(x, y) or 0
                if fogAlpha > 0 and fogAlpha < 1 then
                    local screenX, screenY = drawPosition(x, y, offsetX, offsetY)
                    drawMemory(screenX, screenY)
                    forestGroundTint(self)
                end
            end
        end
    end
    love.graphics.setColor(1, 1, 1, 1)
end

function MapRenderer:getTreePositions(cameraX, cameraY, offsetX, offsetY, fogOfWar)
    local startX, endX, startY, endY = viewBounds(self, cameraX, cameraY)
    if Church.matches(self) then
        return Church.foreground(self, startX, endX, startY, endY, offsetX, offsetY)
    end
    if self.forestEcology and self.forestPropsImage then
        local padding = math.ceil(64 / Config.TILE_SIZE)
        startX, endX = math.max(1, startX - padding), math.min(self.width, endX + padding)
        startY, endY = math.max(1, startY - padding), math.min(self.height, endY + padding)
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
            local prop = self.forestPropMap[y] and self.forestPropMap[y][x]
            local anchorVisible = not fogOfWar or fogOfWar:getFogAlpha(x, y) < 1
            if prop and prop.variant and anchorVisible
                and (tile == TILE_TREE or tile == TILE_BUSH) then
                local v = prop.variant
                local screenX, screenY = drawPosition(x, y, offsetX, offsetY)
                local drawX = screenX + Config.TILE_SIZE / 2 - v.regionW / 2
                    + (prop.offsetX or 0)
                local drawY = screenY + Config.TILE_SIZE - v.regionH + (prop.offsetY or 0)
                objects[#objects + 1] = {
                    x = x, y = y, drawX = drawX, drawY = drawY,
                    w = v.regionW, h = v.regionH, anchorH = v.anchorH,
                    forestProp = true, solidVegetation = true, kind = prop.kind,
                    variant = prop.variant,
                }
            end
            local variants, variantMap
            if not prop and anchorVisible and tile == TILE_TREE then
                variants = self.treeVariants
                variantMap = self.treeVariantMap
            elseif not prop and anchorVisible and tile == TILE_BUSH then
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
                    w = v.regionW, h = v.regionH, anchorH = v.anchorH,
                    variant = vi, tileType = tile, solidVegetation = true,
                }
            end
        end
    end
    return objects
end

function MapRenderer:drawSingleTree(tree, alpha, keepAnchor, visibilityAlpha)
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
    local variant
    if tree.forestProp then
        variant = tree.variant
    else
        local variants = tree.tileType == TILE_BUSH and self.bushVariants or self.treeVariants
        variant = variants[tree.variant] or variants[1]
        if not variant then return end
    end
    local drawSplit = tree.solidVegetation and keepAnchor
        and (visibilityAlpha or 0) > (alpha or 0)
        and variant.anchorQuad and variant.anchorH and variant.canopyQuad
    if drawSplit then
        if tree.forestProp then forestArtTint(alpha) else forestTint(alpha) end
        love.graphics.draw(variant.image, variant.canopyQuad, tree.drawX, tree.drawY)
        if tree.forestProp then forestArtTint(visibilityAlpha) else forestTint(visibilityAlpha) end
        love.graphics.draw(variant.image, variant.anchorQuad, tree.drawX,
            tree.drawY + tree.h - variant.anchorH)
    else
        if tree.forestProp then forestArtTint(alpha) else forestTint(alpha) end
        love.graphics.draw(variant.image, variant.quad, tree.drawX, tree.drawY)
    end
    love.graphics.setColor(1, 1, 1, 1)
end

return MapRenderer
