-- Locations are tile anchors at the feet of a sprite. The # mask covers only
-- fixed architecture. Runtime owns the single-cell colliders of the occupants.
local Scenes = {}
local W, H = 40, 24
local Content = require("src.core.content")

local function village(story, scene, block, place)
    scene.spawn = {x = 20, y = 13}
    -- Debug portal: step off the spawn tile and press F to enter the church.
    place('church_portal', 'rift', 21, 13, true, '三圣一教堂传送门')
    -- The ruined main street curves west through a roofless house. Its table
    -- is visible before the appointment, but only the letter can be read.
    place('house', 'home', 9, 10)
    block(7, 9, 11, 10)
    block(7, 11, 7, 13)
    block(11, 11, 11, 13)
    if story.noteAvailable then
        place('note', 'note', 9, 12, true, '桌上的字条')
    else
        place('table', 'table', 9, 12, true)
    end

    -- Same footing before and after work begins. Leave a path south of the
    -- scaffold: it leads straight from the fire to the hammer.
    place('worksite', story.building and 'frame' or 'ruin', 28, 11)
    block(25, 8, 31, 11)
    place('hearth', 'hearth', 13, 7)
    block(10, 5, 15, 7)
    place('gable', 'courtyard', 35, 17)
    block(32, 14, 38, 17)
    place('shell', 'ruin3', 9, 20)
    block(7, 17, 11, 20)
    place('gates', 'rubble', 17, 22)
    block(15, 21, 19, 22)
    place('fence', 'rubble', 31, 21)
    block(29, 20, 33, 21)
    place('wall', 'rubble', 20, 6)
    block(18, 5, 22, 6)
    place('wallEast', 'rubble', 34, 9)
    block(33, 8, 36, 9)
    place('cellar', story.phase == 'intro' and 'cellar' or 'hatch', 24, 14, true)
    place('trough', 'trough', 12, 12, true)
    place('ashes', 'cinders', 15, 8)
    place('scraps', 'cinders', 27, 18)
    place('splinters', 'cinders', 32, 12)
    for i, t in ipairs({
        {6, 8}, {16, 8}, {24, 6}, {32, 10}, {36, 13}, {6, 17},
        {12, 20}, {20, 21}, {29, 21}, {34, 21}, {4, 12}, {37, 7},
    }) do
        place('oak' .. i, 'oak', t[1], t[2], true)
    end
    for i, t in ipairs({{12, 14}, {25, 16}, {8, 7}, {27, 6}, {34, 11}, {17, 19}, {30, 19}}) do
        place('stump' .. i, i % 2 == 0 and 'stump2' or 'stump', t[1], t[2], true)
    end
    if story.phase == 'intro' then
        place('shelter', 'rubble', 19, 9)
        place('gap', 'cellar', 15, 15)
        place('ruins', 'cinders', 22, 15)
        place('shards', 'cinders', 21, 10)
        place('omi', 'omi', 20, 12, true)
        scene.enemies = {
            {x = 17, y = 11, type = 'soul'}, {x = 23, y = 13, type = 'soul'},
            {x = 19, y = 14, type = 'soul'},
        }
        return
    end

    -- Four improvised shelters around one long, open-fronted communal awning.
    -- Offset the awning behind the people in the painter's ordering.
    place('tent5', 'hall', 20, 8)
    block(16, 7, 24, 8)
    place('elder', 'elder', 18, 9, true, '村长')
    if story.omiPresent then place('omi', 'omi', 20, 9, true, '奥米乌斯') end
    place('smith', 'smith', 22, 9, true, '铁匠')
    place('linen', 'bedding', 17, 9, true)
    place('tools', 'forge', 23, 9, true)
    place('fire', 'fire', 19, 12, true, '篝火')
    if story.building then
        -- Keep the carpenter beside the completed frame, not inside the
        -- well's three-by-two collision footprint at x=25..27, y=12..13.
        place('carpenter', 'hammer', 29, 14, true, '木匠')
    else
        place('carpenter', 'seated', 17, 12, true, '木匠')
    end
    for i, t in ipairs({{14, 11}, {14, 17}, {23, 18}, {29, 16}}) do
        local id = 'tent' .. i
        place(id, id, t[1], t[2])
        block(t[1] - 1, t[2] - 1, t[1] + 1, t[2])
    end
    for i, t in ipairs({{14, 12}, {15, 18}, {22, 18}, {28, 17}, {30, 17}}) do
        local id = 'refugee' .. i
        scene.objects[#scene.objects + 1] = {
            id = id, art = id, x = t[1], y = t[2], solid = true,
            interactive = false, staticLabel = true, label = '村民',
        }
    end
    place('bundles', 'supplies', 16, 17, true)
    place('packs', 'supplies', 27, 16, true)
    place('lamp', 'torch', 21, 18, true)
    place('pots', 'pot', 18, 13)
    -- The village well stands clear of the awning and worksite; its footing
    -- blocks the stone rim while leaving the whole south side open to approach.
    place('well', 'well', 26, 13, true, '水井', {
        pick = {x = -80, y = -155, w = 160, h = 199},
    })
    block(25, 12, 27, 13)
end

local function convoy(story, scene, block, place)
    scene.spawn = {x = 15, y = 13}
    -- A broken axle across the road; the western approach and both sides
    -- of the wagon stay open for melee, escape or circling the wreck.
    place('cart', 'cart', 20, 11, true, '翻倒的木料车', {
        pick = {x = -120, y = -120, w = 240, h = 160},
    })
    block(19, 10, 21, 10)
    block(19, 11, 19, 11)
    block(21, 11, 21, 11)
    place('driver', 'driver', 18, 12, false, '车夫的遗体')
    place('soldier1', 'soldier1', 17, 9, false, '士兵的遗体')
    place('soldier2', 'soldier2', 20, 14, false, '士兵的遗体')
    place('soldier3', 'soldier3', 23, 12, false, '士兵的遗体')
    place('axle', 'wheel', 17, 14)
    place('load', 'logs', 22, 10)
    for i, t in ipairs({
        {8, 10, 'birch'}, {11, 9, 'spruce'}, {13, 7, 'pine'}, {16, 7, 'birch'},
        {19, 6, 'spruce'}, {22, 7, 'pine'}, {26, 8, 'birch'}, {30, 8, 'spruce'},
        {33, 9, 'pine'}, {9, 18, 'pine'}, {13, 17, 'spruce'}, {15, 18, 'pine'},
        {18, 19, 'birch'}, {23, 19, 'spruce'}, {25, 16, 'pine'}, {28, 17, 'birch'},
        {32, 16, 'pine'}, {34, 17, 'spruce'},
        {9, 10, 'bush'}, {14, 8, 'bush'}, {21, 7, 'boulder'}, {24, 8, 'bush'},
        {12, 17, 'boulder'}, {16, 18, 'bush'}, {20, 18, 'bush'}, {24, 17, 'boulder'},
    }) do
        place('verge' .. i, t[3], t[1], t[2], true)
    end
    scene.enemies = {
        {x = 17, y = 11, type = 'soul'}, {x = 19, y = 8, type = 'soul'},
        {x = 22, y = 14, type = 'soul'}, {x = 21, y = 16, type = 'soul'},
    }
end


function Scenes.build(story)
    local area = Content.get().areas[story.area]
    if area and area.buildScene then return area.buildScene(story) end

    local scene = {mapData = {}, objects = {}, enemies = {}}
    local function block(x1, y1, x2, y2)
        for y = y1, y2 do
            local row = scene.mapData[y]
            scene.mapData[y] = row:sub(1, x1 - 1) .. ('#'):rep(x2 - x1 + 1) .. row:sub(x2 + 1)
        end
    end
    local function place(id, art, x, y, solid, label, visual)
        scene.objects[#scene.objects + 1] = {
            id = id, art = art, x = x, y = y, solid = solid == true,
            interactive = label ~= nil, label = label,
            visual = visual,
        }
    end
    for y = 1, H do scene.mapData[y] = ('.'):rep(W) end
    block(1, 1, W, 4)
    block(1, 22, W, H)
    block(1, 5, 3, 21)
    block(38, 5, W, 21)
    if story.area == 'village' then village(story, scene, block, place)
    elseif story.area == 'convoy' then convoy(story, scene, block, place)
    else return nil end
    return scene
end

return Scenes
