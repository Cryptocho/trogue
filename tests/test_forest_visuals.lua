local function assertEqual(actual, expected, message)
    if actual ~= expected then
        error((message or "values differ") .. ": expected " .. tostring(expected)
            .. ", got " .. tostring(actual), 2)
    end
end

local function makeForestMap(seed)
    local generator = require("src.utils.map_generator")
    local passage = require("src.core.forest_passage")
    local mapData, enemies = generator.generateMap("forest", 60, 60, {
        treeMinDist = 2.24,
        densityThreshold = 0.5,
        fbmOctaves = 6,
        fbmPersistence = 0.5,
        fbmScale = 4,
        poissonMaxAttempts = 5,
        poissonSeed = seed or 1337,
        enemyDensity = 0,
        itemDensity = 0,
    })
    local entrance = passage.placeEntrance(mapData, enemies)
    assert(entrance, "the fixture forest has a safe entrance")
    return mapData, entrance
end

local function makeRenderer(MapRenderer)
    return {
        loadMap = MapRenderer.loadMap,
        draw = MapRenderer.draw,
        isSolid = MapRenderer.isSolid,
        getTreePositions = MapRenderer.getTreePositions,
        drawSingleTree = MapRenderer.drawSingleTree,
        treeVariants = {{}, {}, {}},
        grassVariants = {{}, {}},
        bushVariants = {{}, {}},
        forest = require("src.systems.map_renderer.forest").createState(),
        village = require("src.systems.map_renderer.village").createState(),
        church = require("src.systems.map_renderer.church").createState(),
        tiles = {},
        floorBitmasks = {},
        quads = {},
    }
end

local function loadRealForestAssets(renderer, check)
    local previousLove = rawget(_G, "love")
    local groundModule, propsModule = "assets.forest.ground", "assets.forest.props"
    local oldGround, oldProps = package.loaded[groundModule], package.loaded[propsModule]
    local ForestRenderer = require("src.systems.map_renderer.forest")
    local groundMetadata = assert(loadfile("src/assets/forest/ground.lua"))()
    local propsMetadata = assert(loadfile("src/assets/forest/props.lua"))()
    package.loaded[groundModule], package.loaded[propsModule] = groundMetadata, propsMetadata
    local groundImage = {
        getDimensions = function() return 256, 1152 end,
        setFilter = function() end,
    }
    local propsImage = {
        getDimensions = function() return 512, 560 end,
        setFilter = function() end,
    }
    _G.love = {graphics = {
        newImage = function(path)
            if path == "assets/forest/ground.png" then return groundImage end
            if path == "assets/forest/props.png" then return propsImage end
            error("unexpected image path " .. tostring(path))
        end,
        newQuad = function(x, y, w, h, imageW, imageH)
            return {x = x, y = y, w = w, h = h, imageW = imageW, imageH = imageH}
        end,
    }}

    local ok, err = pcall(function()
        ForestRenderer.loadGround(renderer)
        ForestRenderer.loadProps(renderer)
        check(groundMetadata, propsMetadata)
    end)
    _G.love = previousLove
    package.loaded[groundModule], package.loaded[propsModule] = oldGround, oldProps
    if not ok then error(err, 0) end
end

local function groupedSets(rows)
    local groups, byDirection = {}, {}
    for rowIndex, pair in ipairs(rows) do
        local key = pair[1] .. "\0" .. pair[2]
        local group = byDirection[key]
        if not group then
            group = {lower = pair[1], upper = pair[2], rows = {}}
            byDirection[key] = group
            groups[#groups + 1] = group
        end
        group.rows[#group.rows + 1] = rowIndex
    end
    return groups
end

local function assertRealAtlasCoverage(kinds, width, height, metadata)
    local ecology = require("src.utils.forest_ecology")
    local groups = groupedSets(metadata.sets)
    local expected = {
        {"grass", "deep"}, {"grass", "dirt"}, {"grass", "dry"},
        {"grass", "leaf"}, {"grass", "stone"}, {"deep", "moss"},
        {"dirt", "gravel"}, {"dirt", "shallow"}, {"shallow", "water"},
        {"gravel", "stone"},
    }
    local counts, directions = {}, {}
    for _, pair in ipairs(metadata.sets) do
        directions[pair[1] .. "\0" .. pair[2]] = true
        directions[pair[2] .. "\0" .. pair[1]] = true
    end
    for y = 1, height do
        for x = 1, width do
            local transition = ecology.transitionAt(kinds, x, y, width, height, groups, 476622)
            if transition then
                local key = transition.lower .. "/" .. transition.upper
                counts[key] = (counts[key] or 0) + 1
            end

            local x1, x2 = math.max(1, x - 1), math.min(width, x)
            local y1, y2 = math.max(1, y - 1), math.min(height, y)
            local corners = {kinds[y1][x1], kinds[y1][x2], kinds[y2][x1], kinds[y2][x2]}
            local unique, uniqueCount = {}, 0
            for _, kind in ipairs(corners) do
                if not unique[kind] then
                    unique[kind] = true
                    uniqueCount = uniqueCount + 1
                end
            end
            assert(uniqueCount <= 2, "a 2x2 corner never combines three terrain types")
            local first, second
            for kind in pairs(unique) do
                if not first then first = kind else second = kind end
            end
            if second then
                assert(directions[first .. "\0" .. second],
                    "unsupported materials meet in a 2x2 corner")
                assert(ecology.transitionAt(kinds, x, y, width, height, groups, 476622),
                    "every mixed 2x2 corner resolves to an authored Wang row")
            end
        end
    end

    for _, pair in ipairs(expected) do
        local key = pair[1] .. "/" .. pair[2]
        local reverse = pair[2] .. "/" .. pair[1]
        assert((counts[key] or counts[reverse] or 0) > 0, "missing usable transition " .. key)
    end
end

local function assertAllPropKinds(renderer, mapData, ecology, metadata)
    local expected = {"oak", "sapling", "pine", "snag", "bush", "rock", "log", "stump",
        "mushroom", "flower", "fern", "tuft", "twig", "roots", "litter", "pebbles", "shade"}
    local ForestRenderer = require("src.systems.map_renderer.forest")
    renderer.forest.ecology = ecology
    ForestRenderer.buildProps(renderer, mapData, ecology)

    local counts, offsetVariants = {}, {}
    for y = 1, #mapData do
        for x = 1, #mapData[y] do
            local prop = renderer.forest.propMap[y] and renderer.forest.propMap[y][x]
            if prop then
                counts[prop.kind] = (counts[prop.kind] or 0) + 1
                if prop.kind == "flower" or prop.kind == "tuft" then
                    local offset = tostring(prop.offsetX) .. "," .. tostring(prop.offsetY)
                    offsetVariants[offset] = true
                end
                if ecology.kinds[y][x] == "water" or ecology.kinds[y][x] == "shallow" then
                    assert(prop.kind ~= "roots" and prop.kind ~= "litter",
                        "pond cells do not receive dirt litter or roots")
                    local glyph = mapData[y]:sub(x, x)
                    if glyph == "^" or glyph == "+" then
                        assertEqual(prop.kind, "rock",
                            "solid vegetation anchors in water or shallows use a rock")
                    end
                end
                if prop.kind == "bush" or prop.kind == "rock" or prop.kind == "log"
                    or prop.kind == "stump" then
                    local glyph = mapData[y]:sub(x, x)
                    assert(glyph == "^" or glyph == "+",
                        prop.kind .. " remains on an existing solid vegetation tile")
                elseif prop.kind ~= "oak" and prop.kind ~= "sapling" and prop.kind ~= "pine"
                    and prop.kind ~= "snag" then
                    for dy = -1, 1 do
                        for dx = -1, 1 do
                            assert(not ecology.pathCells[(y + dy) .. "," .. (x + dx)],
                                "cosmetic props keep the visual route clear")
                        end
                    end
                end
            end
        end
    end
    for _, kind in ipairs(expected) do
        assert((counts[kind] or 0) > 0, "no deterministic placement found for " .. kind)
    end
    local offsetCount = 0
    for _ in pairs(offsetVariants) do offsetCount = offsetCount + 1 end
    assert(offsetCount > 1, "small ground plants use stable per-cell offsets")
    assert(#metadata > 200, "the shipped props metadata is an ordered region list")
end

return function(register)
    register("forest ecology is stable, preserves gameplay RNG, and buffers its route", function()
        local ecology = require("src.utils.forest_ecology")
        local mapData, entrance = makeForestMap()
        math.randomseed(1927)
        local expectedNextRandom = math.random()
        math.randomseed(1927)
        local first = ecology.build(mapData, entrance)
        assertEqual(math.random(), expectedNextRandom, "ecology does not consume gameplay RNG")
        local second = ecology.build(mapData, entrance)

        assertEqual(#first.path, #second.path, "path length is stable across rebuilds")
        local groundCounts = {}
        for y = 1, 60 do
            for x = 1, 60 do
                local kind = first.kinds[y][x]
                groundCounts[kind] = (groundCounts[kind] or 0) + 1
                assertEqual(kind, second.kinds[y][x], "ground choices are stable")
                if first.pathCells[y .. "," .. x] then
                    assert(kind ~= "water", "the playable route never becomes water")
                    local glyph = mapData[y]:sub(x, x)
                    assert(glyph ~= "#" and glyph ~= "^" and glyph ~= "+",
                        "the visual route uses only existing passable cells")
                end
            end
        end
        assert(#first.path > 0, "forest entrance has a visual route toward the clearing")
        assert((groundCounts.grass or 0) > 60 * 60 * 0.70, "grass remains the dominant forest ground")
        local diagonal = false
        for index = 2, #first.path do
            local previous, point = first.path[index - 1], first.path[index]
            if previous.x ~= point.x and previous.y ~= point.y then
                diagonal = true
                assert(first.pathCells[previous.y .. "," .. point.x]
                    or first.pathCells[point.y .. "," .. previous.x],
                    "diagonal trail steps include a walkable bridge cell")
            end
        end
        assert(diagonal, "the generated forest fixture exercises a diagonal entrance route")

        local maximumRun = 0
        for y = 1, 24 do
            local lastIndex, run = nil, 0
            for x = 1, 60 do
                local index = ecology.stableIndex(x, y, 16, 1901 + first.seed)
                if index == lastIndex then run = run + 1 else run = 1 end
                lastIndex = index
                maximumRun = math.max(maximumRun, run)
            end
        end
        assert(maximumRun < 8, "stable variation avoids long constant horizontal streaks")

        local groundMetadata = assert(loadfile("src/assets/forest/ground.lua"))()
        assertRealAtlasCoverage(first.kinds, 60, 60, groundMetadata)
        local retryMap, retryEntrance = makeForestMap(1343)
        assertRealAtlasCoverage(ecology.build(retryMap, retryEntrance).kinds, 60, 60, groundMetadata)
    end)

    register("Wang corners share masks and reject unsupported multi-material seams", function()
        local ecology = require("src.utils.forest_ecology")
        local kinds = {
            {"grass", "grass", "grass", "grass"},
            {"grass", "grass", "deep", "deep"},
            {"grass", "grass", "deep", "deep"},
            {"grass", "grass", "deep", "deep"},
        }
        local normal = assert(ecology.transitionAt(kinds, 3, 3, 4, 4, {{"grass", "deep"}}))
        local reverse = assert(ecology.transitionAt(kinds, 3, 3, 4, 4, {{"deep", "grass"}}))
        assertEqual(normal.mask, 10, "NW/NE/SW/SE use 1/2/4/8 upper-corner bits")
        assertEqual(reverse.mask, 5, "reversed pairs mark the complementary corners")
        assertEqual(normal.mask + reverse.mask, 15, "the shared corner pattern remains complementary")

        local repeated = ecology.transitionAt(kinds, 3, 3, 4, 4,
            {{"grass", "deep"}, {"grass", "deep"}})
        assert(repeated and (repeated.setIndex == 1 or repeated.setIndex == 2),
            "repeated transition rows are selected deterministically")
        local borderKinds = {
            {"grass", "deep", "deep"},
            {"grass", "deep", "deep"},
            {"grass", "deep", "deep"},
        }
        local edge = assert(ecology.transitionAt(borderKinds, 2, 1, 3, 3, {{"grass", "deep"}}))
        assertEqual(edge.mask, 10, "clamped map borders keep the same shared-corner orientation")
    end)

    register("transition tiles draw opaque atlas cells directly and decals stay under fog", function()
        local MapRenderer = require("src.systems.map_renderer")
        local previousLove = rawget(_G, "love")
        local events = {}
        _G.love = {graphics = {
            setColor = function() end,
            draw = function(image, quad, x, y)
                events[#events + 1] = {kind = "draw", image = image, quad = quad, x = x, y = y}
            end,
            newQuad = function(x, y, w, h, imageWidth, imageHeight)
                return {x = x, y = y, w = w, h = h, imageWidth = imageWidth, imageHeight = imageHeight}
            end,
            rectangle = function()
                events[#events + 1] = {kind = "memory"}
            end,
        }}
        local groundImage, propImage = {}, {}
        local transitionQuad, pureQuad, decalQuad = {}, {}, {}
        local renderer = makeRenderer(MapRenderer)
        renderer.width, renderer.height = 1, 1
        renderer.mapType = "forest"
        renderer.isChurchMap = false
        renderer.tiles = {{0}}
        renderer.forest.artActive = true
        renderer.forest.propsImage = {}
        renderer.forest.groundImage = groundImage
        renderer.forest.groundKinds = {{"shallow"}}
        renderer.forest.groundVariants = {{1}}
        renderer.forest.groundQuads = {shallow = {pureQuad}}
        renderer.forest.transitions = {{{lower = "dirt", upper = "shallow", mask = 6, setIndex = 1}}}
        renderer.forest.transitionQuads = {{[6] = transitionQuad}}
        renderer.forest.propMap = {{{
            kind = "flower", offsetX = 0, offsetY = 0,
            variant = {image = propImage, quad = decalQuad, regionW = 16, regionH = 16,
                sourceX = 0, sourceY = 0, imageWidth = 16, imageHeight = 16},
        }}}
        renderer.floorBitmasks = {}
        local fog = {getFogAlpha = function() return 0.5 end}

        local ok, err = pcall(function()
            renderer:draw(1, 1, 0, 0, fog)
            assertEqual(#events, 3, "base, decal, then fog are the only draw stages")
            assertEqual(events[1].kind, "draw")
            assertEqual(events[1].quad, transitionQuad,
                "the opaque Wang tile does not depend on its lower terrain variant")
            assertEqual(events[2].kind, "draw")
            assertEqual(events[2].image, propImage, "cosmetic decals render in the ground pass")
            assertEqual(events[2].quad.w, 16)
            assertEqual(events[3].kind, "memory", "remembered fog covers decals before loot")

            events = {}
            renderer.width, renderer.height = 3, 1
            renderer.tiles = {{0, 0, 0}}
            renderer.forest.groundKinds = {{"grass", "grass", "grass"}}
            renderer.forest.groundVariants = {{1, 1, 1}}
            renderer.forest.groundQuads = {grass = {pureQuad}}
            renderer.forest.transitions = {}
            renderer.forest.propMap = {{nil, {kind = "pebbles", offsetX = 0, offsetY = 0,
                variant = {image = propImage, quad = decalQuad, regionW = 48, regionH = 16,
                    sourceX = 100, sourceY = 100, imageWidth = 512, imageHeight = 560}}, nil}}
            local edgeFog = {getFogAlpha = function(_, x) return x == 3 and 1 or 0 end}
            renderer:draw(2, 1, 0.5, -0.25, edgeFog)
            assertEqual(#events, 4, "known parts of a decal are kept around a fog boundary")
            assertEqual(events[3].image, propImage)
            assertEqual(events[3].quad.x, 100)
            assertEqual(events[3].quad.w, 16)
            assertEqual(events[4].quad.x, 116)
            assertEqual(events[4].quad.w, 16,
                "the unknown third tile receives no decal slice")
        end)
        _G.love = previousLove
        if not ok then error(err, 0) end
    end)

    register("all shipped prop kinds are available on their intended forest cells", function()
        local ecology = require("src.utils.forest_ecology")
        local MapRenderer = require("src.systems.map_renderer")
        local mapData, entrance = makeForestMap()
        local renderer = makeRenderer(MapRenderer)
        renderer.width, renderer.height = #mapData[1], #mapData
        loadRealForestAssets(renderer, function(_, propsMetadata)
            local field = ecology.build(mapData, entrance)
            assertAllPropKinds(renderer, mapData, field, propsMetadata)
        end)
    end)

    register("real forest metadata is forest-only and adds no gameplay RNG draws", function()
        local MapRenderer = require("src.systems.map_renderer")
        local mapData = makeForestMap()
        local renderer = makeRenderer(MapRenderer)
        loadRealForestAssets(renderer, function(groundMetadata)
            assertEqual(#groundMetadata.sets, 62, "all authored transition rows load")
            assertEqual(#renderer.forest.groundSets, 10, "duplicate rows share one pair lookup")
            assertEqual(renderer.forest.groundQuads.grass[16].x, 15 * 16)
            assertEqual(renderer.forest.groundQuads.deep[12].y, 16)
            assertEqual(renderer.forest.transitionQuads[62][15].x, 15 * 16)
            assertEqual(renderer.forest.transitionQuads[62][15].y, 71 * 16)
            assertEqual(renderer.forest.groundSets[1].lower, "deep",
                "the actual atlas lower/upper directions are preserved")
            assertEqual(#renderer.forest.groundSets[1].rows, 8,
                "repeated compatible rows remain stable weighted variants")

            local treeX, treeY
            for y = 1, #mapData do
                local x = mapData[y]:find("%^")
                if x then treeX, treeY = x, y; break end
            end
            assert(treeX, "fixture has a solid tree")
            math.randomseed(4811)
            local expectedNextRandom = math.random()
            math.randomseed(4811)
            renderer:loadMap(mapData, "forest")
            assertEqual(math.random(), expectedNextRandom, "forest visuals do not advance gameplay RNG")
            assertEqual(renderer.forest.artActive, true, "the explicit forest scene uses the new atlas")
            local firstTreeChoice = renderer.treeVariantMap[treeY][treeX]
            renderer:loadMap(mapData, "forest")
            assertEqual(renderer.treeVariantMap[treeY][treeX], firstTreeChoice,
                "tree variant is fixed across map rebuilds")
            assertRealAtlasCoverage(renderer.forest.groundKinds, renderer.width, renderer.height, groundMetadata)
            assertAllPropKinds(renderer, mapData, renderer.forest.ecology,
                assert(loadfile("src/assets/forest/props.lua"))())

            local Coordinates = require("src.core.coordinates")
            local trees = renderer:getTreePositions(30, 30, 0, 0)
            local crossCell
            for _, tree in ipairs(trees) do
                if tree.solidVegetation and tree.forestProp and tree.w >= 32 and tree.h >= 32
                    and tree.x > 1 and tree.y > 1 then
                    crossCell = tree
                    break
                end
            end
            assert(crossCell, "large vegetation is returned to the shared depth pass")
            local worldX, worldY = Coordinates.tileToWorld(crossCell.x, crossCell.y)
            assertEqual(crossCell.drawX, worldX + 8 - crossCell.w / 2,
                "cross-cell foliage uses its bottom-center horizontal anchor")
            assertEqual(crossCell.drawY, worldY + 16 - crossCell.h,
                "cross-cell foliage keeps its feet on the source tile")
            local fog = {getFogAlpha = function(_, x, y)
                if x == crossCell.x - 1 and y == crossCell.y - 1 then return 1 end
                return 0
            end}
            local visibleTrees = renderer:getTreePositions(30, 30, 0, 0, fog)
            local retainedSolid = false
            for _, tree in ipairs(visibleTrees) do
                if tree.x == crossCell.x and tree.y == crossCell.y then
                    retainedSolid = true
                end
            end
            assert(retainedSolid, "a visible solid anchor stays visible when its canopy crosses fog")

            local previousLove = rawget(_G, "love")
            local treeDraws, lastColor = {}, nil
            _G.love = {graphics = {
                setColor = function(r, g, b, a) lastColor = {r, g, b, a} end,
                draw = function(image, quad, x, y)
                    treeDraws[#treeDraws + 1] = {image = image, quad = quad, x = x, y = y,
                        alpha = lastColor and lastColor[4]}
                end,
            }}
            local treeOk, treeError = pcall(function()
                renderer:drawSingleTree(crossCell, 0.1, true, 0.45)
                assertEqual(#treeDraws, 2, "faded blockers retain their visible bottom strip")
                assertEqual(treeDraws[1].quad, crossCell.variant.canopyQuad)
                assertEqual(treeDraws[1].quad.y + treeDraws[1].quad.h,
                    crossCell.variant.anchorQuad.y, "canopy and anchor source quads do not overlap")
                assertEqual(treeDraws[1].alpha, 0.1)
                assertEqual(treeDraws[2].quad, crossCell.variant.anchorQuad)
                assertEqual(treeDraws[2].y, crossCell.drawY + crossCell.h - crossCell.anchorH)
                assertEqual(treeDraws[2].alpha, 0.45, "the bottom strip still respects fog")
                treeDraws = {}
                renderer:drawSingleTree(crossCell, 0.1, false, 0.45)
                assertEqual(#treeDraws, 1, "the opaque strip is suppressed over actors or loot")
            end)
            _G.love = previousLove
            if not treeOk then error(treeError, 0) end

            local decalX, decalY
            for y = 1, renderer.height do
                for x = 1, renderer.width do
                    local glyph = mapData[y]:sub(x, x)
                    local prop = renderer.forest.propMap[y] and renderer.forest.propMap[y][x]
                    if prop and glyph ~= "^" and glyph ~= "+" then
                        decalX, decalY = x, y
                        break
                    end
                end
                if decalX then break end
            end
            assert(decalX, "fixture contains a ground decal")
            for _, tree in ipairs(renderer:getTreePositions(30, 30, 0, 0)) do
                assert(tree.x ~= decalX or tree.y ~= decalY,
                    "ground decals are not sorted over loot or actors")
            end

            local waterX, waterY
            local blockerX, blockerY
            for y = 1, renderer.height do
                for x = 1, renderer.width do
                    if renderer.forest.groundKinds[y][x] == "water"
                        and (mapData[y]:sub(x, x) == "." or mapData[y]:sub(x, x) == ","
                            or mapData[y]:sub(x, x) == "E") then
                        waterX, waterY = x, y
                    end
                    if mapData[y]:sub(x, x) == "^" then blockerX, blockerY = x, y end
                end
            end
            assert(waterX and not renderer:isSolid(waterX, waterY),
                "painted water stays a walkable ground variant")
            assert(renderer:isSolid(blockerX, blockerY), "authored tree blockers remain unchanged")

            renderer:loadMap(mapData, "village")
            assertEqual(renderer.forest.artActive, false, "village keeps its existing map appearance")
            assertEqual(renderer.forest.ecology, nil, "non-forest maps do not receive forest ecology")
            assertEqual(next(renderer.forest.propMap), nil, "non-forest maps do not receive forest props")
            renderer:loadMap(mapData, "convoy")
            assertEqual(renderer.forest.artActive, false, "convoy keeps its existing map appearance")

            local fallback = makeRenderer(MapRenderer)
            fallback:loadMap(mapData, "forest")
            assertEqual(fallback.forest.artActive, false, "missing atlases retain the legacy forest floor")
        end)
    end)
end
