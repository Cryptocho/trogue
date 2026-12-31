-- Isolate the LÖVE draw calls and image cache without replacing the live systems.
local function fixture()
    local draws, runs, events = {}, {}, {}
    local color, clipping, shader
    local g = {}
    function g.newImage(path)
        local file = assert(io.open('src/' .. path, 'rb'))
        local header = file:read(24)
        file:close()
        local w = header:byte(19) * 256 + header:byte(20)
        local h = header:byte(23) * 256 + header:byte(24)
        return {path = path, setFilter = function() end,
            getDimensions = function() return w, h end,
            getWidth = function() return w end, getHeight = function() return h end}
    end
    function g.newQuad(x, y, w, h) return {x = x, y = y, w = w, h = h} end
    function g.setColor(r, _, _, a) color = {light = r, alpha = a} end
    function g.stencil(draw) runs = {}; draw() end
    function g.setStencilTest(mode) clipping = mode end
    function g.newShader()
        return {send = function(self, key, ...) self[key] = {...} end}
    end
    function g.setShader(value) shader = value end
    function g.rectangle(mode, x, y, w, h)
        runs[#runs + 1] = {x = x, y = y, w = w}
        events[#events + 1] = {kind = 'rectangle', mode = mode, x = x, y = y, w = w, h = h}
    end
    function g.draw(image, ...)
        local args = {...}
        local quad = type(args[1]) == 'table' and table.remove(args, 1) or nil
        draws[#draws + 1] = {path = image.path, x = args[1], y = args[2],
            scale = args[4], pivotX = args[6], pivotY = args[7], color = color,
            frame = quad and quad.x / quad.w,
            mask = clipping and runs, holes = shader and shader.holes}
        events[#events + 1] = {kind = 'draw', path = image.path, x = args[1], y = args[2]}
    end
    local function plate(path)
        local data = g.newImage(path)
        function data:mapPixel(sample)
            local function alpha(x, y) return select(4, sample(x, y, 1, 1, 1, 1)) end
            assert(alpha(0, 180) == 0 and alpha(320, 192) == 1)
            assert(alpha(52, 180) > 0 and alpha(52, 180) < 1, 'ragged road verge is feathered')
        end
        return data
    end
    local image = g.newImage
    g.newImage = function(data) return type(data) == 'string' and image(data) or data end
    local modules = {}
    local load
    local env = setmetatable({love = {graphics = g, image = {newImageData = plate},
        math = {noise = function() return 0.5 end}}, require = function(name)
        if modules[name] then return modules[name] end
        if name:match('^assets%.forest%.') then return dofile('src/' .. name:gsub('%.', '/') .. '.lua') end
        if name:match('^src%.systems%.map_renderer') then return load(name) end
        return require(name)
    end}, {__index = _G})
    load = function(name)
        modules[name] = assert(loadfile(name:gsub('%.', '/') .. '.lua', 't', env))()
        return modules[name]
    end
    load('src.ui.story_images')
    local art = load('src.ui.story_art')
    return art, draws, load('src.systems.map_renderer'),
        load('src.systems.map_renderer.forest'),
        load('src.systems.map_renderer.village'),
        load('src.systems.map_renderer.church'), events
end

return function(register)
    register('overworld uses the same Wang corners and tree feet across a chunk edge', function()
        local _, draws, MapRenderer, Forest, Village, Church = fixture()
        local map = {}
        for key, value in pairs(MapRenderer) do map[key] = value end
        map.treeVariants = {}
        map.grassVariants = {}
        map.bushVariants = {}
        map.forest = Forest.createState()
        map.village = Village.createState()
        map.church = Church.createState()
        Forest.loadAssets(map)
        local rows, ground = {}, {}
        for y = 1, 8 do
            rows[y], ground[y] = ('.'):rep(70), {}
            for x = 1, 70 do
                ground[y][x] = x > 65 and 'stone' or (y >= 4 and y <= 6) and 'road' or 'grass'
            end
        end
        rows[2] = ('.'):rep(59) .. '^' .. ('.'):rep(10)
        rows[5] = ('.'):rep(67) .. '#' .. '..'
        ground[1][48], ground[1][49] = 'crop', 'crop'
        map:loadMap(rows, 'overworld', ground)
        assert(map.forest.artActive and not map.isChurchMap)
        assert(map:isSolid(68, 5) and map.forest.groundKinds[5][68] == 'stone')
        assert(map.forest.groundKinds[5][61] == 'dirt' and not map.forest.propMap[5][61])
        assert(map.forest.transitions[4][60].mask == 3 and map.forest.transitions[4][61].mask == 3)
        local tree = map:getTreePositions(61, 5, 0.25, -1.5)[1]
        assert(tree.forestProp and tree.x == 60 and tree.drawX + tree.w / 2 == 59.5 * 16 + 0.25)
        assert(tree.drawY + tree.h == 2 * 16 - 1.5)
        assert(not map:isSolid(48, 1) and map.forest.groundKinds[1][48] == 'dirt')
        assert(map.forest.propMap[1][48].kind == map.forest.propMap[1][49].kind)
        map:draw(61, 5, 0.25, -1.5)
        local floor
        for _, draw in ipairs(draws) do
            if draw.x == 67 * 16 + 0.25 and draw.y == 4 * 16 - 1.5 then floor = draw end
        end
        assert(floor and floor.path == 'assets/forest/ground.png',
            'a blocked building footprint still has paving under its faded roof')
    end)

    register('legacy ash and wagon paintings blend at their native global offsets', function()
        local art, draws = fixture()
        local game = {story = {area = 'wooded_road', phase = 'intro'}}
        art.drawOverworldGround(game, 0.5, -1, nil, 1, 33, 1, 19)
        assert(draws[1].path == 'assets/story/ash.png' and draws[1].x == 0.5)
        art.drawOverworldGround(game, -3000.25, -280, nil, 188, 220, 18, 36)
        assert(draws[2].path == 'assets/story/road.png' and draws[2].x == 39.75 and draws[2].y == 8)
        assert(draws[3].path == 'assets/story/ruts.png', 'wagon tracks move with the encounter')
    end)

    register('river, bridge and foreground rail use one world origin and respect partial exploration', function()
        local art, draws = fixture()
        local fog = {getFogAlpha = function(_, x)
            if x < 266 then return 0 end
            if x == 266 then return 0.5 end
            return 1
        end}
        local ox, oy = -260 * 16 + 0.25, -24 * 16 + 0.5
        art.drawOverworldGround({}, ox, oy, fog, 261, 291, 25, 42)
        local river, deck = draws[1], draws[2]
        assert(river.path == 'assets/old_bridge/river.png' and river.x == 48.25 and river.y == oy)
        assert(deck.path == 'assets/old_bridge/bridge.png' and deck.x == river.x and deck.y == 48.5)
        assert(deck.mask[1].w == 6 * 16, 'unseen columns are not painted')
        art.drawObject({story = {}}, {art = 'bridge_rail', x = 270, y = 32}, ox, oy, fog)
        local rail, memory = draws[3], draws[4]
        assert(rail.path == 'assets/old_bridge/rail.png' and rail.x == deck.x and rail.y == deck.y)
        assert(rail.mask[1].w == 32 and memory.mask[1].w == 16 and memory.color.light == 0.5)
    end)

    register('crossing the mirrored village gate only fades the post next to the player', function()
        local art, draws = fixture()
        local game = {story = {area = 'village'}, currentMapType = 'overworld', storyClock = 1}
        local gate = {id = 'gable', art = 'courtyard', x = 35, y = 17}
        local actor = {x = 249, y = 135, w = 14, h = 17, row = 14}
        art.drawObject(game, gate, 256 - 37.5 * 16, 144 - 13.5 * 16, nil, {actor})
        local draw = draws[#draws]
        assert(draw.color.alpha == 1 and draw.scale == -0.8, 'the whole arch stays opaque')
        local hole = draw.holes[1]
        assert(hole[1] > 0 and hole[1] < 6 and hole[3] < 10 and hole[4] < 0.2,
            'the opening belongs on the mirrored outer edge, not the middle of the arch')
    end)

    register('town roofs clear actors behind them and residents turn without shifting their feet', function()
        local art, draws = fixture()
        local pos = {x = 271, y = 29}
        local game = {currentMapType = 'overworld', story = {area = 'village'}, storyClock = 0,
            playerId = 1, world = {getComponent = function() return pos end}}
        local ox, oy = -260 * 16, -20 * 16
        local chapel = {art = 'chapel', x = 272, y = 29}
        local box = {x = 176, y = 48, w = 16, h = 16, row = 24}
        art.drawObject(game, chapel, ox, oy, nil, {box})
        local roof = draws[#draws]
        assert(roof.scale == 1 and roof.pivotX == 42 and roof.pivotY == 120 and roof.color.alpha == 1)
        assert(roof.holes[1][1] == 42 and roof.holes[1][2] == 32 and roof.holes[1][4] < 0.3)
        box.row = 30
        art.drawObject(game, chapel, ox, oy, nil, {box})
        assert(draws[#draws].color.alpha == 1 and not draws[#draws].holes)
        for _, id in ipairs({'lord', 'town_guard', 'francis'}) do
            local npc = {art = id, x = 272, y = 29}
            pos.x = 271
            art.drawObject(game, npc, ox, oy)
            local left = draws[#draws]
            pos.x = 273
            art.drawObject(game, npc, ox, oy)
            local right = draws[#draws]
            assert(left.scale == 0.6 and right.scale == -0.6 and left.x == right.x)
            assert(left.pivotX == (id == 'town_guard' and 13.5 or 16) and left.pivotX == right.pivotX)
            assert(left.y == (id == 'francis' and 137 or 144) and left.y == right.y)
            art.drawObject(game, npc, ox, oy, {getFogAlpha = function() return 0.5 end})
            assert(draws[#draws] == right, 'a village player cannot see distant residents through fog')
        end
    end)

    register('interior rooms draw their painted plate and static shopkeepers', function()
        local art, draws = fixture()
        local game = {currentMapType = 'rothenforst_blacksmith',
            story = {area = 'rothenforst_blacksmith', storyClock = 0},
            world = {getComponent = function() return {x = 8, y = 9} end}}
        art.drawGround(game, -120, -64, nil)
        assert(#draws == 1 and draws[1].path == 'assets/rothenforst/interior_blacksmith.png'
            and draws[1].x == -120 and draws[1].y == -64)
        local count = #draws
        art.drawObject(game, {id = 'interior_exit', art = 'interior_exit', x = 8, y = 16,
            visual = {baked = true}}, 0, 0)
        assert(#draws == count, 'the painted doorway needs no overlay sprite')
        art.drawObject(game, {id = 'shopkeeper', art = 'shop_blacksmith', x = 10, y = 8}, 0, 0)
        local keeper = draws[#draws]
        assert(keeper and keeper.path == 'assets/story/shop_blacksmith.png'
            and keeper.scale == 0.6 and keeper.pivotX == 16 and keeper.pivotY == 32,
            'shopkeepers keep the native 32px sprite pivot at their feet')
    end)

    register('local prop visual metadata supplies its scale and contact shadow', function()
        local art, draws = fixture()
        art.drawObject({
            currentMapType = 'test_area',
            story = {area = 'test_area', storyClock = 0, timber = {}},
        }, {
            id = 'local_cache', art = 'oak_hatchet', x = 4, y = 5,
            visual = {
                scale = 2,
                shadow = {width = 42, height = 12, offsetY = -3, alpha = 0.73},
            },
        }, 0, 0)

        local shadow, sprite = draws[#draws - 1], draws[#draws]
        assert(shadow.path == 'assets/story/bloom.png')
        assert(shadow.x == 56 - 21 and shadow.y == 80 - 3 - 6,
            'the scene-authored shadow stays aligned with the prop feet')
        assert(shadow.color.alpha == 0.73)
        assert(sprite.path == 'assets/story/oak_hatchet.png' and sprite.scale == 0.4,
            'the local scale overrides the generic fallback without an art-ID branch')
    end)

    register('authored fog opacity retains the body prop fade', function()
        local art, draws = fixture()
        art.drawObject({
            currentMapType = 'test_area',
            story = {area = 'test_area', storyClock = 0, timber = {}},
        }, {
            id = 'local_body', art = 'oak_body', x = 4, y = 5,
            visual = {scale = 3, fogOpacity = true,
                shadow = {width = 64, height = 20, offsetY = -4, alpha = 0.82}},
        }, 0, 0, {getFogAlpha = function() return 0.5 end})
        local sprite = draws[#draws]
        assert(sprite.color.alpha == 0.5 and sprite.color.light == 1,
            'fog modulates opacity, not brightness, as before the generic draw path')
        assert(draws[#draws - 1].path == 'assets/story/bloom.png'
            and draws[#draws - 1].color.alpha == 0.41,
            'the Oak body contact shadow comes from its authored visual metadata')
    end)

    register('metadata-driven stone door animation follows its matching story action', function()
        local art, draws = fixture()
        local game = {
            currentMapType = 'oak_hollow',
            story = {area = 'oak_hollow', storyClock = 0, timber = {}},
            storyAction = {action = 'oak_door_open', doorId = 'oak_hidden_door',
                elapsed = 0, duration = 0.9},
        }
        local door = {
            id = 'oak_hidden_door', art = 'oak_door', x = 8, y = 9,
            visual = {scale = 5, shadow = false,
                openAnimation = {image = 'oak_door_open', frames = 9}},
            opened = false,
        }
        art.drawObject(game, door, 0, 0)
        assert(draws[#draws].path == 'assets/story/oak_door_open.png'
            and draws[#draws].frame == 0, 'the matching action starts at its first cel')
        game.storyAction.elapsed = 0.45
        art.drawObject(game, door, 0, 0)
        assert(draws[#draws].frame == 4, 'elapsed action progress selects the middle cel')
        local playerBehindDoor = {{x = 112, y = 112, w = 16, h = 32, row = 8}}
        art.drawObject(game, door, 0, 0, nil, playerBehindDoor)
        assert(draws[#draws].frame == 4 and draws[#draws].color.alpha < 1
            and draws[#draws].color.alpha > 0,
            'the protected actor behind the door stays visible through the intact animated cel')
        game.storyAction.doorId = 'another_door'
        art.drawObject(game, door, 0, 0)
        assert(draws[#draws].path == 'assets/story/oak_door.png'
            and draws[#draws].frame == nil, 'a different door action cannot animate this object')
        door.opened = true
        art.drawObject(game, door, 0, 0)
        assert(draws[#draws].path == 'assets/story/oak_door_open.png'
            and draws[#draws].frame == 8 and draws[#draws].color.alpha == 1,
            'opened metadata pins the intact final animation cel')
        art.drawObject(game, door, 0, 0, nil, playerBehindDoor)
        assert(draws[#draws].frame == 8 and draws[#draws].color.alpha < 1
            and draws[#draws].color.alpha > 0,
            'foreground protection also reveals an actor behind the final open frame')
        door.visual.baked = true
        local bakedCount = #draws
        art.drawObject(game, door, 0, 0)
        assert(#draws == bakedCount, 'baked visuals do not add a duplicate sprite')
    end)

    register('hidden ground art reveals generically before fog and disappears on discovery', function()
        local art, draws, _, _, _, _, events = fixture()
        local door = {
            id = 'authored_hidden_wall', x = 33, y = 14, hidden = true,
            visual = {hiddenGround = 'oak_seal_wall'},
        }
        local game = {
            story = {area = 'oak_hollow'},
            storyScene = {objects = {door}},
        }
        local function reset()
            while #draws > 0 do table.remove(draws) end
            while #events > 0 do table.remove(events) end
        end
        local function hiddenWall()
            for _, draw in ipairs(draws) do
                if draw.path == 'assets/story/oak_seal_wall.png' then return draw end
            end
        end

        art.drawGround(game, 0, 0, nil)
        local wall = assert(hiddenWall(), 'hidden metadata overlays its ground plate')
        assert(wall.x == 520 and wall.y == 224 and wall.scale == 1,
            'hidden ground uses the tile-feet anchor and native world-pixel scale')

        door.hidden = false
        reset()
        art.drawGround(game, 0, 0, nil)
        assert(not hiddenWall(), 'revealed scene objects remove their hidden ground art')

        door.hidden = true
        door.opening = true
        reset()
        art.drawGround(game, 0, 0, nil)
        assert(not hiddenWall(),
            'the sealed-wall patch is removed throughout the opening animation')

        door.opening = false
        door.opened = true
        reset()
        art.drawGround(game, 0, 0, nil)
        assert(not hiddenWall(),
            'an open arch never keeps the sealed-wall patch behind its faded frame')

        door.opened = false
        reset()
        local sawDoorFog = false
        local fog = {getFogAlpha = function(_, x, y)
            if x == 33 and y == 14 then
                sawDoorFog = true
                return 0.5
            end
            return 0
        end}
        art.drawGround(game, 0, 0, fog)
        assert(hiddenWall(), 'fog does not suppress authored hidden art before its mask')
        local wallOrder, fogOrder
        for index, event in ipairs(events) do
            if event.kind == 'draw' and event.path == 'assets/story/oak_seal_wall.png' then
                wallOrder = index
            elseif event.kind == 'rectangle' and event.mode == 'fill'
                and event.x == 512 and event.y == 208 and event.w == 16 and event.h == 16 then
                fogOrder = index
            end
        end
        assert(sawDoorFog and wallOrder and fogOrder and wallOrder < fogOrder,
            'the hidden patch is drawn before fog darkens the door tile')
        door.hidden = false
        reset()
        art.drawGround(game, 0, 0, fog)
        assert(not hiddenWall(), 'fogged scenes also remove the patch after discovery')
    end)
end
