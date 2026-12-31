local MapGenerator = require("src.utils.map_generator")
local Terrain = require("src.core.terrain")

local function fixture()
    local created, draws = {}, {}
    local g = {}
    function g.newImage(path)
        local file = assert(io.open("src/" .. path, "rb"))
        local header = file:read(24)
        file:close()
        local w = header:byte(19) * 256 + header:byte(20)
        local h = header:byte(23) * 256 + header:byte(24)
        created[path] = {w = w, h = h}
        return {
            path = path,
            setFilter = function() end,
            getDimensions = function() return w, h end,
            getWidth = function() return w end,
            getHeight = function() return h end,
        }
    end
    function g.newQuad(x, y, w, h)
        return {x = x, y = y, w = w, h = h}
    end
    function g.setColor() end
    function g.setBlendMode() end
    function g.draw(image, ...)
        local args = {...}
        if type(args[1]) == "table" then table.remove(args, 1) end
        draws[#draws + 1] = {path = image.path, x = args[1], y = args[2]}
    end
    local modules = {}
    local env = setmetatable({
        love = {graphics = g, timer = {getTime = function() return 0 end}},
        require = function(name)
            if modules[name] then return modules[name] end
            return require(name)
        end,
    }, {__index = _G})
    local function load(name)
        modules[name] = assert(loadfile(name:gsub("%.", "/") .. ".lua", "t", env))()
        return modules[name]
    end
    local Images = load("src.ui.story_images")
    local Church = load("src.ui.story_church")
    return Church, Images, created, draws
end

return function(register)
    register("church camera eases north for the mural wall and stays inside the nave", function()
        local Church = fixture()
        assert(Church.adjustCameraY(20) == 20, "south and central camera positions stay unchanged")
        assert(Church.adjustCameraY(25) == 25, "the camera stays unchanged beyond the easing range")
        local camera = {x = 25, y = 9}
        camera.y = Church.adjustCameraY(camera.y)
        assert(camera.x == 25 and math.abs(camera.y - 3.654) < 0.000001,
            "the mural lift uses the upstream eased camera at (25,9)")
        assert(Church.adjustCameraY(2) == 3.25, "the camera never passes beyond the mural framing")
    end)

    register("Three Saints church map is a symmetric 49x35 interior with clear tested approaches", function()
        local rows = MapGenerator.generateMap("church", 30, 32)
        assert(#rows == 35 and #rows[1] == 49)
        local terrain = assert(Terrain.create(rows, "church"))
        assert(terrain.exitPos.x == 25 and terrain.exitPos.y == 34)
        for _, cell in ipairs({
            {20, 7}, {19, 2}, {20, 3}, {29, 2}, {10, 12}, {10, 4},
            {25, 33}, {20, 7}, {30, 7},
        }) do
            assert(not terrain:isSolid(cell[1], cell[2]),
                ("church cell %d,%d must stay walkable"):format(cell[1], cell[2]))
        end
        -- Altar footprint and pews are real collision, while the old stray
        -- stained-glass blockers and pulpit in the centre aisle are gone.
        for y = 5, 6 do
            for x = 22, 28 do
                assert(terrain:isSolid(x, y), "the high altar footprint is solid")
            end
        end
        for y = 10, 34 do
            local center = rows[y]:sub(25, 25)
            assert(center == "." or (y == 34 and center == "E"),
                "the central aisle stays open to the exit")
        end
        for _, row in ipairs(rows) do
            assert(not row:find("[%[%]S]"), "legacy bench/window blocker glyphs are retired")
        end
        for _, y in ipairs({11, 19, 27}) do
            assert(rows[y]:sub(10, 10) == "O" and rows[y]:sub(40, 40) == "O",
                "colonnade pillars are spaced eight rows apart")
        end
        for _, y in ipairs({15, 23, 31}) do
            assert(rows[y]:sub(10, 10) == "." and rows[y]:sub(40, 40) == ".",
                "no pillar stacks onto the one above")
        end
        for _, y in ipairs({17, 18, 20, 21, 23, 24, 26, 27}) do
            assert(rows[y]:sub(12, 19) == "PPPPPPPP" and rows[y]:sub(31, 38) == "PPPPPPPP",
                "two solid pew blocks frame the central aisle")
        end
    end)

    register("church scene fixtures place the altar, pulpit, candles and separated pillars", function()
        local Church, Images, created, draws = fixture()
        local rows = MapGenerator.generateMap("church", 30, 32)
        local terrain = assert(Terrain.create(rows, "church"))
        local map = {
            isChurchMap = true, width = 49, height = 35,
            exitPos = terrain.exitPos, church = {objectMap = {}},
        }
        for y, row in ipairs(rows) do
            map.church.objectMap[y] = {}
            for x = 1, #row do
                local char = row:sub(x, x)
                if char:match("[OATLP]") then map.church.objectMap[y][x] = char end
            end
        end
        assert(Church.matches(map))
        assert(not Church.matches({isChurchMap = true, width = 49, height = 35,
            exitPos = {x = 23, y = 34}}), "old exit coordinate no longer matches")

        local list = Church.foreground(map, 1, 49, 1, 35, 0, 0)
        local byName = {}
        for _, item in ipairs(list) do
            byName[item.churchFixture] = byName[item.churchFixture] or {}
            table.insert(byName[item.churchFixture], item)
        end
        assert(#list == 14, "altar + six pillars + six candelabras + pulpit")
        assert(#byName.altar == 1 and byName.altar[1].x == 25 and byName.altar[1].y == 6)
        assert(#byName.pillar == 6)
        local pillars = {}
        for _, item in ipairs(byName.pillar) do pillars[item.x .. "," .. item.y] = true end
        for _, key in ipairs({"10,11", "40,11", "10,19", "40,19", "10,27", "40,27"}) do
            assert(pillars[key], "missing pillar at " .. key)
        end
        assert(#byName.candelabra == 6)
        local candles = {}
        for _, item in ipairs(byName.candelabra) do candles[item.x .. "," .. item.y] = true end
        for _, key in ipairs({"18,6", "32,6", "13,13", "37,13", "13,29", "37,29"}) do
            assert(candles[key], "missing candelabra at " .. key)
        end
        assert(#byName.pulpit == 1 and byName.pulpit[1].x == 20 and byName.pulpit[1].y == 13)
        assert(byName.chandelier == nil, "hanging chandeliers do not clutter the pews")

        local expected = {
            ["church/nave"] = {784, 752},
            ["church/altar"] = {144, 84},
            ["church/mural_father"] = {96, 104},
            ["church/mural_son"] = {96, 104},
            ["church/mural_spirit"] = {96, 104},
            ["church/stained_glass"] = {96, 104},
            ["church/side_window"] = {48, 80},
            ["church/pew"] = {128, 32},
            ["church/pillar"] = {32, 64},
            ["church/pulpit"] = {44, 64},
            ["church/candelabra"] = {32, 64},
            ["church/amanda"] = {32, 48},
            ["church/isobel"] = {32, 48},
        }
        for name, size in pairs(expected) do
            local image = Images.get(name)
            assert(image:getWidth() == size[1] and image:getHeight() == size[2],
                name .. " dimensions changed")
        end
        assert(created["assets/church/nave.png"], "church art resolves from the active church folder")
        assert(not created["assets/story/church/nave.png"], "old story/church copy is retired")
    end)

    register("church draw pass stamps full-height wall tiles and side lancet windows", function()
        local Church, _, _, draws = fixture()
        local map = {isChurchMap = true, width = 49, height = 35, exitPos = {x = 25, y = 34}}
        Church.drawTile(1, 1, 0, 0, 0)
        Church.drawTile(1, 35, 0, 0, 0)
        assert(draws[1].path == "assets/church/nave.png")
        assert(draws[2].path == "assets/church/nave.png")

        while #draws > 0 do table.remove(draws) end
        Church.drawOverlay(map, 1, 49, 1, 35, 0, 0,
            {getFogAlpha = function() return 0 end})
        assert(#draws == 4, "four tall side lancets")
        for _, draw in ipairs(draws) do assert(draw.path == "assets/church/side_window.png") end
        assert(draws[1].x == 80 and draws[1].y == 176)
        assert(draws[3].x == 656 and draws[3].y == 176)

        while #draws > 0 do table.remove(draws) end
        Church.drawOverlay(map, 1, 49, 1, 35, 0, 0,
            {getFogAlpha = function() return 1 end})
        assert(#draws == 0, "unexplored walls stay dark")
    end)
end
