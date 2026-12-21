local Layout = {}

local function rect(x, y, w, h)
    return {x = x, y = y, w = w, h = h}
end

local hud = {
    map = rect(46, 254, 164, 58),
    journal = rect(218, 254, 164, 58),
    interact = rect(42, 334, 490, 72),
}

-- Four equal route segments. The passage is an inset, not another road cell.
Layout.nodes = {
    village = rect(282, 510, 216, 248),
    convoy = rect(1062, 510, 216, 248),
    forest = rect(1322, 510, 216, 248),
    church = rect(1160, 956, 392, 154),
    bandit_camp = rect(404, 930, 392, 154),
    oak_hollow = rect(812, 930, 336, 154),
}

local function choice(panel, index)
    if panel.kind == 'intro' then
        -- Any click advances the opening call after the cutscene.
        return rect(0, 0, 2560, 1440)
    end
    if panel.kind == 'selection' then
        if index <= 2 then return rect(340 + (index - 1) * 1280, 286, 600, 832) end
        return rect(1040, 1174, 480, 112)
    elseif panel.kind == 'map' then
        return rect(1704, 536 + (index - 1) * 96, 620, 82)
    elseif panel.kind == 'journal' then
        return rect(1096, 1284, 368, 92)
    elseif panel.kind == 'note' then
        return rect(762 + (index - 1) * 362, 1152, 330, 92)
    elseif panel.kind == 'ending' then
        return rect(1820, 754 + (index - 1) * 114, 520, 96)
    end
    -- A vertical list follows W/S. A single line is level with the speech.
    return rect(1824, 1080 - (#panel.choices - 1) * 54 + (index - 1) * 108, 526, 102)
end

local back = {
    selection = rect(146, 1308, 220, 70),
    map = rect(1704, 1138, 196, 72),
    journal = rect(1938, 1294, 212, 72),
    note = rect(1582, 1162, 196, 72),
}

local function blocked(game)
    return not game.story or (game.storyIntro and game.storyIntro.phase == 'dispatch')
        or game.inventoryVisible or (game.characterModal and game.characterModal:isOpen())
        or game.gameState == 'gameover' or game.gameState == 'victory'
end

function Layout.aiming(game)
    return game.inputSystem and game.inputSystem.isInAimMode and game.inputSystem:isInAimMode()
end

function Layout.controls(game)
    local controls = {}
    if blocked(game) then return controls end
    local panel = game.story.panel
    if not panel then
        controls.map, controls.journal = hud.map, hud.journal
        if game.storyFocus and not Layout.aiming(game) then controls.interact = hud.interact end
        return controls
    end
    for i in ipairs(panel.choices) do controls[i] = choice(panel, i) end
    if panel.kind ~= 'intro' and panel.kind ~= 'ending' then
        controls.back = back[panel.kind] or rect(2080, 1320, 220, 72)
    end
    return controls
end

function Layout.target(game, kind, index)
    local r = Layout.controls(game)[kind == 'choice' and index or kind]
    if r then return r.x + r.w / 2, r.y + r.h / 2 end
end

function Layout.contains(r, x, y)
    return r and x and y and x >= r.x and x < r.x + r.w and y >= r.y and y < r.y + r.h
end

function Layout.hitTest(game, x, y)
    local controls = Layout.controls(game)
    for key, r in pairs(controls) do
        if Layout.contains(r, x, y) then
            if type(key) == 'number' then return 'choice', key end
            return key
        end
    end
    local panel = game.story and game.story.panel
    if panel and panel.kind == 'map' and controls[1] and not panel.destination then
        for i, route in ipairs(panel.choices) do
            if Layout.contains(Layout.nodes[route.destination], x, y) then return 'choice', i end
        end
    end
end

return Layout
