-- Locations are tile anchors at the feet of a sprite. The # mask covers only
-- fixed architecture. Runtime owns the single-cell colliders of the occupants.
local Scenes = {}
local W, H = 40, 24

local function village(story, scene, block, place)
    scene.spawn = {x = 20, y = 13}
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
        place('carpenter', 'hammer', 26, 12, true, '木匠')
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
        place(id, id, t[1], t[2], true)
    end
    place('bundles', 'supplies', 16, 17, true)
    place('packs', 'supplies', 27, 16, true)
    place('lamp', 'torch', 21, 18, true)
    place('pots', 'pot', 18, 13)
end

local function convoy(story, scene, block, place)
    scene.spawn = {x = 15, y = 13}
    -- A broken axle across the road; the western approach and both sides
    -- of the wagon stay open for melee, escape or circling the wreck.
    place('cart', 'cart', 20, 11, true, '翻倒的木料车')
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

-- A small forest bandit camp: a chief's hide tent, ragged shelters, a
-- cooking fire, loot and stolen arms behind rough palisades. Enemies follow
-- the story note: 3-4 melee (pitchfork or blade), 1-2 archers and one of two
-- bandit chiefs. The clearing and footpath leave open lanes for a fight.
local function banditCamp(story, scene, block, place)
    scene.spawn = {x = 17, y = 15}
    place('bigtent', 'btent_big', 21, 9)
    block(19, 8, 23, 9)
    place('tent_a', 'btent_a', 12, 11)
    block(11, 10, 13, 11)
    place('tent_b', 'btent_b', 29, 10)
    block(28, 9, 30, 10)
    place('shelter', 'bshelter', 28, 16)
    block(27, 15, 29, 16)
    place('spikes1', 'bspikes', 14, 8)
    block(12, 8, 15, 8)
    place('spikes2', 'bspikes', 30, 7)
    block(29, 7, 32, 7)
    place('pal1', 'bpalisade', 9, 13)
    block(8, 13, 10, 13)
    place('pal2', 'bpalisade', 31, 12)
    block(30, 12, 32, 12)
    place('spikes3', 'bspikes', 33, 16)
    block(32, 16, 35, 16)
    place('fire', 'bpot', 21, 12, true, '营火')
    block(20, 12, 22, 12)
    place('rack', 'bracket', 16, 11, true, '兵器架')
    block(15, 11, 17, 11)
    place('loot', 'bloot', 25, 12, true, '赃物堆')
    block(24, 12, 26, 12)
    place('banner', 'bbanner', 18, 10)
    block(18, 10, 18, 10)
    for i, t in ipairs({
        {6, 3, 'pine'}, {9, 2, 'birch'}, {12, 3, 'spruce'}, {15, 2, 'oak'},
        {18, 3, 'pine'}, {21, 2, 'spruce'}, {24, 3, 'birch'}, {27, 2, 'pine'},
        {30, 3, 'spruce'}, {33, 2, 'oak'}, {36, 3, 'birch'},
        {5, 4, 'spruce'}, {8, 4, 'pine'}, {11, 4, 'birch'}, {13, 5, 'spruce'},
        {15, 4, 'bush'}, {17, 5, 'pine'}, {19, 4, 'bush'}, {25, 4, 'spruce'},
        {27, 5, 'bush'}, {29, 4, 'birch'}, {31, 5, 'pine'}, {34, 4, 'spruce'},
        {36, 5, 'bush'},
        {4, 7, 'birch'}, {5, 10, 'pine'}, {5, 13, 'boulder'}, {6, 15, 'bush'},
        {6, 17, 'birch'}, {7, 19, 'stump'}, {5, 20, 'spruce'},
        {4, 12, 'pine'}, {4, 16, 'spruce'}, {4, 19, 'bush'},
        {9, 22, 'spruce'}, {12, 22, 'pine'}, {15, 22, 'birch'}, {14, 20, 'bush'},
        {19, 22, 'spruce'}, {22, 22, 'pine'}, {25, 22, 'birch'}, {28, 22, 'spruce'},
        {31, 22, 'pine'}, {34, 22, 'birch'}, {36, 22, 'spruce'},
        {20, 20, 'bush'}, {22, 20, 'bush'}, {15, 19, 'stump'},
        {33, 8, 'bush'}, {35, 9, 'birch'}, {35, 12, 'pine'}, {34, 13, 'bush'},
        {35, 15, 'spruce'}, {33, 18, 'boulder'}, {36, 19, 'spruce'},
        {38, 11, 'birch'}, {38, 15, 'pine'}, {38, 19, 'spruce'}, {38, 5, 'oak'},
        {37, 5, 'bush'}, {37, 17, 'bush'}, {2, 10, 'bush'}, {2, 14, 'spruce'},
        {2, 18, 'bush'},
    }) do
        place('wild' .. i, t[3], t[1], t[2], true)
    end

    local function shuffled(list)
        local out = {}
        for i = 1, #list do out[i] = list[i] end
        for i = #out, 2, -1 do
            local j = math.random(i)
            out[i], out[j] = out[j], out[i]
        end
        return out
    end
    local function variant(a, b)
        return math.random() < 0.5 and a or b
    end
    local enemies = {}
    local meleeOrder = shuffled({{15, 12}, {24, 13}, {24, 15}, {20, 17}, {14, 14}})
    for i = 1, math.random(3, 4) do
        local spot = meleeOrder[i]
        local typeId = i % 2 == 1
            and variant('bandit_spear_a', 'bandit_spear_b')
            or variant('bandit_blade_a', 'bandit_blade_b')
        enemies[#enemies + 1] = {x = spot[1], y = spot[2], type = typeId}
    end
    local rangedOrder = shuffled({{12, 13}, {29, 13}, {30, 14}})
    for i = 1, math.random(1, 2) do
        local spot = rangedOrder[i]
        enemies[#enemies + 1] = {
            x = spot[1], y = spot[2],
            type = variant('bandit_archer_a', 'bandit_archer_b'),
        }
    end
    local bossType = math.random() < 0.5 and 'bandit_barha' or 'bandit_babo'
    local bossSpot = bossType == 'bandit_barha' and {21, 10} or {27, 13}
    enemies[#enemies + 1] = {x = bossSpot[1], y = bossSpot[2], type = bossType}
    scene.enemies = enemies
end

function Scenes.build(story)
    local scene = {mapData = {}, objects = {}, enemies = {}}
    local function block(x1, y1, x2, y2)
        for y = y1, y2 do
            local row = scene.mapData[y]
            scene.mapData[y] = row:sub(1, x1 - 1) .. ('#'):rep(x2 - x1 + 1) .. row:sub(x2 + 1)
        end
    end
    local function place(id, art, x, y, solid, label)
        scene.objects[#scene.objects + 1] = {
            id = id, art = art, x = x, y = y, solid = solid == true,
            interactive = label ~= nil, label = label,
        }
    end
    for y = 1, H do scene.mapData[y] = ('.'):rep(W) end
    block(1, 1, W, 4)
    block(1, 22, W, H)
    block(1, 5, 3, 21)
    block(38, 5, W, 21)
    if story.area == 'village' then village(story, scene, block, place)
    elseif story.area == 'convoy' then convoy(story, scene, block, place)
    elseif story.area == 'bandit_camp' then banditCamp(story, scene, block, place)
    else return nil end
    return scene
end

return Scenes
