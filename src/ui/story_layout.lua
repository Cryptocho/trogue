local Layout = {}

local function rect(x, y, w, h)
    return {x = x, y = y, w = w, h = h}
end

local hud = {
    map = rect(56, 260, 146, 56),
    journal = rect(212, 260, 146, 56),
    interact = rect(54, 332, 478, 62),
}

-- Four equal route segments. The passage is an inset, not another road cell.
Layout.nodes = {
    village = rect(282, 510, 216, 248),
    convoy = rect(1062, 510, 216, 248),
    forest = rect(1322, 510, 216, 248),
    church = rect(1160, 956, 392, 154),
}

local function choice(panel, index)
    if panel.kind == 'selection' then
        if index <= 2 then return rect(714 + (index - 1) * 590, 342, 542, 730) end
        return rect(1030, 1124, 500, 104)
    elseif panel.kind == 'map' then
        return rect(1704, 544 + (index - 1) * 136, 620, 118)
    elseif panel.kind == 'journal' then
        return rect(1656, 1120, 362, 92)
    elseif panel.kind == 'note' then
        return rect(772 + (index - 1) * 362, 1032, 330, 92)
    elseif panel.kind == 'ending' then
        return rect(1592, 728 + (index - 1) * 122, 514, 96)
    end
    local count = #panel.choices
    local w = math.floor(1040 / count) - 18
    return rect(876 + (index - 1) * (w + 18), 1246, w, 98)
end

local back = {
    selection = rect(716, 1140, 220, 70),
    map = rect(1704, 1138, 196, 72),
    journal = rect(520, 1130, 196, 72),
    note = rect(1582, 1042, 196, 72),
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
        controls.back = back[panel.kind] or rect(1928, 1258, 178, 74)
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
