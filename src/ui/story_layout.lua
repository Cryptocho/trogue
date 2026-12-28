local Layout = {}
local Content = require("src.core.content")
local WorldMap = require("src.ui.world_map")

local function rect(x, y, w, h)
    return {x = x, y = y, w = w, h = h}
end

local hud = {
    map = rect(46, 254, 164, 58),
    journal = rect(218, 254, 164, 58),
    search = rect(390, 254, 172, 58),
    interact = rect(42, 334, 490, 72),
}

-- Four equal route segments. The passage is an inset, not another road cell.
-- The road follows the six resident story regions from Thorsby to Rothenforst.
local builtInNodes = {
    village = rect(300, 510, 180, 248),
    village_woods = rect(540, 510, 180, 248),
    wooded_road = rect(780, 510, 180, 248),
    convoy = rect(1020, 510, 180, 248),
    old_bridge = rect(1260, 510, 180, 248),
    rothenforst = rect(1500, 510, 180, 248),
    forest = rect(1270, 810, 230, 110),
    church = rect(1160, 956, 392, 154),
}
builtInNodes.church.style = "landmark"
builtInNodes.church.icon = "map_church"
builtInNodes.church.subtitle = "林地通道"
builtInNodes.church.labelWidth = 218
builtInNodes.forest.style = "landmark"
builtInNodes.forest.icon = "map_forest"
builtInNodes.forest.labelWidth = 132
builtInNodes.village_woods.style = "road"
builtInNodes.village_woods.icon = "map_forest"
builtInNodes.wooded_road.style = "road"
builtInNodes.wooded_road.icon = "map_forest"
builtInNodes.convoy.style = "road"
builtInNodes.convoy.icon = "map_convoy"
builtInNodes.old_bridge.style = "road"
builtInNodes.old_bridge.icon = "old_bridge/bridge"
builtInNodes.old_bridge.iconScale = 0.65
builtInNodes.rothenforst.style = "road"
builtInNodes.rothenforst.icon = "rothenforst/gate_tower"
builtInNodes.rothenforst.iconScale = 1.5

local areaIds = {}
local catalog = Content.get()
for id in pairs(catalog.areas) do areaIds[#areaIds + 1] = id end
table.sort(areaIds)
local nodes = {}
for id, node in pairs(builtInNodes) do nodes[id] = node end
for _, id in ipairs(areaIds) do
    if builtInNodes[id] then
        local origin = catalog.origins and catalog.origins.areas and catalog.origins.areas[id]
        error("content area ID conflicts with built-in story area: " .. id
            .. (origin and " (from " .. origin .. ")" or ""))
    end
    local area = catalog.areas[id]
    local node = area.mapNode
    if node then
        if type(node.x) ~= "number" or type(node.y) ~= "number"
            or type(node.w) ~= "number" or type(node.h) ~= "number"
            or node.w <= 0 or node.h <= 0 then
            error("invalid map node for content area: " .. id)
        end
        nodes[id] = {
            x = node.x, y = node.y, w = node.w, h = node.h,
            style = node.style, icon = node.icon, subtitle = node.subtitle,
            labelWidth = node.labelWidth,
        }
    end
end

local nodeIds = {}
for id in pairs(nodes) do nodeIds[#nodeIds + 1] = id end
table.sort(nodeIds)
local function nodeOrigin(id)
    return (catalog.origins and catalog.origins.areas and catalog.origins.areas[id])
        or ("built-in story area " .. id)
end
for i = 1, #nodeIds do
    local a = nodes[nodeIds[i]]
    for j = i + 1, #nodeIds do
        local b = nodes[nodeIds[j]]
        if a.x < b.x + b.w and b.x < a.x + a.w
            and a.y < b.y + b.h and b.y < a.y + a.h then
            error("story map nodes overlap: " .. nodeIds[i] .. " (" .. nodeOrigin(nodeIds[i])
                .. ") and " .. nodeIds[j] .. " (" .. nodeOrigin(nodeIds[j]) .. ")")
        end
    end
end
Layout.nodes = nodes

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
    elseif panel.kind == 'shop' then
        -- Five rows sit fully inside the dark conversation band (y >= 938).
        return rect(1824, 952 + (index - 1) * 76, 526, 74)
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
    shop = rect(2080, 1340, 220, 64),
    journal = rect(1938, 1294, 212, 72),
    note = rect(1582, 1162, 196, 72),
}

local exitConfirmation = {
    exitCancel = rect(930, 790, 310, 88),
    exitConfirm = rect(1320, 790, 310, 88),
}

local function blocked(game)
    return not game.story or (game.storyIntro and game.storyIntro.phase == 'dispatch')
        or game.inventoryVisible or (game.characterModal and game.characterModal:isOpen())
        or game.gameState == 'gameover' or game.gameState == 'victory'
end

function Layout.visibleChoiceRange(panel)
    local count = #(panel and panel.choices or {})
    if panel and panel.kind == 'map' and count > 6 then
        local selected = math.floor(tonumber(panel.selected) or 1)
        selected = math.max(1, math.min(count, selected))
        local first = math.max(1, math.min(selected - 2, count - 5))
        return first, first + 5
    end
    return 1, count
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
        controls.search = hud.search
        if game.storyFocus and not Layout.aiming(game) then controls.interact = hud.interact end
        return controls
    end
    if panel.worldSite then
        return {switchMap = rect(2100, 1346, 238, 72), back = rect(2358, 1346, 168, 72)}
    end
    if panel.kind == 'map' and not panel.destination then
        controls.switchMap = rect(1704, 124, 396, 84)
    end
    local first, last = Layout.visibleChoiceRange(panel)
    for i = first, last do
        if panel.choices[i] then controls[i] = choice(panel, panel.kind == 'map' and i - first + 1 or i) end
    end
    if panel.kind ~= 'intro' and panel.kind ~= 'ending' then
        controls.back = back[panel.kind] or rect(2080, 1320, 220, 72)
    end
    if game.exitConfirmation then
        controls.exitCancel = exitConfirmation.exitCancel
        controls.exitConfirm = exitConfirmation.exitConfirm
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
    if game.exitConfirmation then
        for _, kind in ipairs({"exitCancel", "exitConfirm"}) do
            if Layout.contains(controls[kind], x, y) then return kind end
        end
        return
    end
    for key, r in pairs(controls) do
        if Layout.contains(r, x, y) then
            if type(key) == 'number' then return 'choice', key end
            return key
        end
    end
    local panel = game.story and game.story.panel
    if not next(controls) then return end
    if panel and panel.worldSite then
        for i, site in ipairs(WorldMap.sites) do
            if Layout.contains(site, x, y) then return 'site', i end
        end
    elseif panel and panel.kind == 'map' and not panel.destination then
        for i, route in ipairs(panel.choices) do
            if Layout.contains(Layout.nodes[route.destination], x, y) then return 'choice', i end
        end
    end
end

return Layout
