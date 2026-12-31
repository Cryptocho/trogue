local Config = require("src.config")
local ForestEcology = require("src.utils.forest_ecology")
local Perlin = require("src.utils.perlin")
local Common = require("src.systems.map_renderer.common")

local Forest = {}
Forest.stableIndex = ForestEcology.stableIndex
local FOREST_GROUND_KINDS = {"grass", "deep", "dry", "moss", "dirt",
    "leaf", "gravel", "stone", "shallow", "water"}
local FOREST_GROUND_PROPS = {
    mushroom = true, flower = true, fern = true, tuft = true, twig = true,
    roots = true, pebbles = true,
}
local TILE_FLOOR = Common.TILE_FLOOR
local TILE_TREE = Common.TILE_TREE
local TILE_GRASS = Common.TILE_GRASS
local TILE_BUSH = Common.TILE_BUSH
local drawPosition = Common.drawPosition
local forestTint = Common.forestTint
local forestArtTint = Common.forestArtTint
local forestGroundTint = Common.forestGroundTint
local drawGroundProp = Common.drawGroundProp
local drawMemory = Common.drawMemory

local function loadOptionalModule(moduleName)
    local ok, value = pcall(require, moduleName)
    if ok and type(value) == "table" then return value end
    return nil
end

function Forest.loadGround(self)
    self.forest.groundImage = nil
    self.forest.groundCounts = {}
    self.forest.groundSets = {}
    self.forest.groundQuads = {}
    self.forest.transitionQuads = {}

    local metadata = loadOptionalModule("assets.forest.ground")
    if not metadata then return end
    local ok, image = pcall(love.graphics.newImage, "assets/forest/ground.png")
    if not ok or not image then return end
    if type(image.setFilter) == "function" then image:setFilter("nearest", "nearest") end
    local imageWidth, imageHeight = image:getDimensions()
    local tileSize = Config.TILE_SIZE
    self.forest.groundCounts = metadata.counts
    self.forest.groundSets = {}

    for row, kind in ipairs(FOREST_GROUND_KINDS) do
        local quads = {}
        for variant = 1, metadata.counts[kind] do
            quads[variant] = love.graphics.newQuad(
                (variant - 1) * tileSize, (row - 1) * tileSize, tileSize, tileSize,
                imageWidth, imageHeight
            )
        end
        self.forest.groundQuads[kind] = quads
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
        self.forest.transitionQuads[index] = quads

        local key = pair[1] .. "\0" .. pair[2]
        local group = pairGroups[key]
        if not group then
            group = {lower = pair[1], upper = pair[2], rows = {}}
            pairGroups[key] = group
            self.forest.groundSets[#self.forest.groundSets + 1] = group
        end
        group.rows[#group.rows + 1] = index
    end
    self.forest.groundImage = image
end

function Forest.loadProps(self)
    self.forest.propsImage = nil
    self.forest.propVariants = {}
    local metadata = loadOptionalModule("assets.forest.props")
    if not metadata then return end

    local ok, image = pcall(love.graphics.newImage, "assets/forest/props.png")
    if not ok or not image then return end
    if type(image.setFilter) == "function" then image:setFilter("nearest", "nearest") end
    local imageWidth, imageHeight = image:getDimensions()
    for _, prop in ipairs(metadata) do
        local anchorH = math.min(6, prop.h)
        self.forest.propVariants[prop.kind] = self.forest.propVariants[prop.kind] or {}
        self.forest.propVariants[prop.kind][#self.forest.propVariants[prop.kind] + 1] = {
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
    self.forest.propsImage = image
end

function Forest.loadAssets(self)
    Forest.loadGround(self)
    Forest.loadProps(self)
end

local function resetMap(forest, artActive)
    forest.artActive = artActive
    forest.propMap = {}
    forest.groundKinds = {}
    forest.groundVariants = {}
    forest.transitions = {}
    forest.pathCells = {}
    forest.ecology = nil
end

function Forest.createState()
    local forest = {
        groundCounts = {},
        groundSets = {},
        groundQuads = {},
        transitionQuads = {},
        propVariants = {},
    }
    resetMap(forest, false)
    return forest
end

function Forest.beginMap(self, active, wasActive)
    if active then
        resetMap(self.forest, self.forest.groundImage ~= nil)
    elseif wasActive then
        resetMap(self.forest, false)
    end
end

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

function Forest.prepare(self, mapData, mapType, ground)
    if mapType == "overworld" then
        self.forest.ecology = overworldEcology(mapData, ground)
    else
        self.forest.ecology = ForestEcology.build(mapData, self.entrancePos)
    end
    self.forest.groundKinds = self.forest.ecology.kinds
    self.forest.pathCells = self.forest.ecology.pathCells
    Forest.buildProps(self, mapData, self.forest.ecology)
    if self.forest.artActive then
        for y = 1, self.height do
            self.forest.groundVariants[y] = {}
            self.forest.transitions[y] = {}
            local row = self.forest.groundKinds[y]
            local above = self.forest.groundKinds[y - 1] or row
            for x = 1, self.width do
                local kind = row[x]
                if kind then
                    -- A uniform cell needs no scan of the Wang atlas.
                    local left = math.max(1, x - 1)
                    local transition
                    if row[left] ~= kind or above[left] ~= kind or above[x] ~= kind then
                        transition = ForestEcology.transitionAt(
                            self.forest.groundKinds, x, y, self.width, self.height,
                            self.forest.groundSets, self.forest.ecology.seed)
                    end
                    local lower = transition and transition.lower or kind
                    if mapType == "overworld" and (lower == "water" or lower == "shallow") then
                        lakeTile(self.forest.ecology, x, y, lower, transition and transition.mask or 0)
                    else
                        self.forest.transitions[y][x] = transition
                    end
                    local count = self.forest.groundCounts[kind]
                    if count then
                        self.forest.groundVariants[y][x] = ForestEcology.stableIndex(
                            x, y, count, 1200 + #kind * 97 + self.forest.ecology.seed)
                    end
                end
            end
        end
    end
end

local function forestPropVariant(self, kind, x, y)
    local variants = self.forest.propVariants[kind]
    if not variants or #variants == 0 then return nil end
    local seed = self.forest.ecology and self.forest.ecology.seed or 0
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

function Forest.buildProps(self, mapData, ecology)
    self.forest.propMap = {}
    if not self.forest.propsImage then return end

    for y = 1, self.height do
        self.forest.propMap[y] = {}
        for x = 1, self.width do
            local char = mapData[y]:sub(x, x)
            local field = ecology.fields[y][x]
            local ground = ecology.kinds[y][x]
            local roll = (ForestEcology.stableIndex(
                x, y, 1000, 2301 + ecology.seed) - 1) / 1000
            local kind

            if char == "^" or char == "+" then
                if ground == "water" or ground == "shallow" then
                    self.forest.propMap[y][x] = forestPropVariant(self, "rock", x, y)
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
                    self.forest.propMap[y][x] = prop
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
                    self.forest.propMap[y][x] = forestPropVariant(self, kind, x, y)
                        or forestPropVariant(self, "bush", x, y)
                        or forestPropVariant(self, "rock", x, y)
                        or forestPropVariant(self, "log", x, y)
                        or forestPropVariant(self, "stump", x, y)
                end
            elseif field.crop then
                -- Plant in straight drills, changing varieties by bed rather
                -- than by tile. The last three ferns are low leafy rosettes.
                kind = math.floor(y / 3) % 2 == 0 and "fern" or "flower"
                local variants = self.forest.propVariants[kind]
                local index = ForestEcology.stableIndex(x, y, 3, 411)
                self.forest.propMap[y][x] = {kind = kind,
                    variant = variants[kind == "fern" and #variants - 3 + index or index]}
            elseif field.shore and char ~= "#" and roll < 0.26 then
                self.forest.propMap[y][x] = forestPropVariant(self, "pebbles", x, y)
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
                    if kind then self.forest.propMap[y][x] = forestPropVariant(self, kind, x, y) end
                end
            end
        end
    end
end

function Forest.drawGroundTile(self, tileIndex, x, y, screenX, screenY, overworld)
    local kind = self.forest.groundKinds[y] and self.forest.groundKinds[y][x]
    if overworld and (kind == "water" or kind == "shallow") then kind = "dirt" end
    local transition = self.forest.transitions[y] and self.forest.transitions[y][x]
    local variant = self.forest.groundVariants[y] and self.forest.groundVariants[y][x]
    local groundQuad = kind and variant and self.forest.groundQuads[kind]
        and self.forest.groundQuads[kind][variant]
    local transitionQuad = transition and self.forest.transitionQuads[transition.setIndex]
        and self.forest.transitionQuads[transition.setIndex][transition.mask]
    if self.forest.artActive and transitionQuad then
        forestArtTint()
        love.graphics.draw(self.forest.groundImage, transitionQuad, screenX, screenY)
    elseif self.forest.artActive and groundQuad then
        forestArtTint()
        love.graphics.draw(self.forest.groundImage, groundQuad, screenX, screenY)
    else
        forestTint()
        local bm = self.floorBitmasks[y] and self.floorBitmasks[y][x]
        local floorQuad = bm and self.floorQuads[bm]
        if floorQuad then
            local turf = self.floorQuads[15]
            if turf and bm ~= 15 and bm ~= 11 and bm ~= 14 then
                love.graphics.draw(self.floorTilesetImage, turf, screenX, screenY)
            end
            love.graphics.draw(self.floorTilesetImage, floorQuad, screenX, screenY)
        end
        if tileIndex == TILE_GRASS then
            local vi = self.grassVariantMap[y] and self.grassVariantMap[y][x]
            local grass = self.grassVariants[vi]
            if grass then
                local drawX = screenX + Config.TILE_SIZE / 2 - grass.regionW / 2 + grass.offsetX
                local drawY = screenY + Config.TILE_SIZE / 2 - grass.regionH / 2 + grass.offsetY
                love.graphics.draw(grass.image, grass.quad, drawX, drawY)
            end
        end
    end
end

function Forest.drawGroundProps(self, startX, endX, startY, endY,
        offsetX, offsetY, fogOfWar, game, overworld)
    local padding = math.ceil(64 / Config.TILE_SIZE)
    local propStartX, propEndX = math.max(1, startX - padding), math.min(self.width, endX + padding)
    local propStartY, propEndY = math.max(1, startY - padding), math.min(self.height, endY + padding)
    for y = propStartY, propEndY do
        for x = propStartX, propEndX do
            local tile = self.tiles[y][x]
            local prop = self.forest.propMap[y] and self.forest.propMap[y][x]
            local fogAlpha = fogOfWar and fogOfWar:getFogAlpha(x, y) or 0
            if prop and prop.variant and (tile == TILE_FLOOR or tile == TILE_GRASS)
                and fogAlpha < 1 then
                drawGroundProp(self, prop, x, y, offsetX, offsetY, fogOfWar)
            end
        end
    end
    if overworld then
        require("src.ui.story_art").drawOverworldGround(game, offsetX, offsetY, fogOfWar,
            startX, endX, startY, endY, self.forest.ecology.lake)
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

function Forest.getTreePositions(self, startX, endX, startY, endY,
        offsetX, offsetY, fogOfWar)
    if self.forest.ecology and self.forest.propsImage then
        local padding = math.ceil(64 / Config.TILE_SIZE)
        startX, endX = math.max(1, startX - padding), math.min(self.width, endX + padding)
        startY, endY = math.max(1, startY - padding), math.min(self.height, endY + padding)
    end
    local objects = {}
    for y = startY, endY do
        for x = startX, endX do
            local tile = self.tiles[y][x]
            local prop = self.forest.propMap[y] and self.forest.propMap[y][x]
            local anchorVisible = not fogOfWar or fogOfWar:getFogAlpha(x, y) < 1
            if prop and prop.variant and anchorVisible
                and (tile == TILE_TREE or tile == TILE_BUSH) then
                local variant = prop.variant
                local screenX, screenY = drawPosition(x, y, offsetX, offsetY)
                local drawX = screenX + Config.TILE_SIZE / 2 - variant.regionW / 2
                    + (prop.offsetX or 0)
                local drawY = screenY + Config.TILE_SIZE - variant.regionH + (prop.offsetY or 0)
                objects[#objects + 1] = {
                    x = x, y = y, drawX = drawX, drawY = drawY,
                    w = variant.regionW, h = variant.regionH, anchorH = variant.anchorH,
                    forestProp = true, solidVegetation = true, kind = prop.kind,
                    variant = variant,
                }
            end
            local variants, variantMap
            if not prop and anchorVisible and tile == TILE_TREE then
                variants, variantMap = self.treeVariants, self.treeVariantMap
            elseif not prop and anchorVisible and tile == TILE_BUSH then
                variants, variantMap = self.bushVariants, self.bushVariantMap
            end
            if variants and #variants > 0 then
                local vi = (variantMap[y] and variantMap[y][x]) or 1
                local variant = variants[vi] or variants[1]
                local screenX, screenY = drawPosition(x, y, offsetX, offsetY)
                local drawX = screenX + Config.TILE_SIZE / 2 - variant.regionW / 2 + variant.offsetX
                local drawY = screenY + Config.TILE_SIZE / 2 - variant.regionH / 2 + variant.offsetY
                objects[#objects + 1] = {
                    x = x, y = y, drawX = drawX, drawY = drawY,
                    w = variant.regionW, h = variant.regionH, anchorH = variant.anchorH,
                    variant = vi, tileType = tile, solidVegetation = true,
                }
            end
        end
    end
    return objects
end

function Forest.drawTree(self, tree, alpha, keepAnchor, visibilityAlpha)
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

return Forest
