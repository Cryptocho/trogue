local Skin = require('src.ui.skin')
local Draw = require('src.ui.story_draw')
local Layout = require('src.ui.story_layout')
local WorldMap = require('src.ui.world_map')
local Content = require('src.core.content')
local RothenforstInteriors = require('src.story.rothenforst_interiors')
local P = Skin.PAL
local floor = math.floor
local art = Skin.drawArt
local fill, text, paragraph, image, centered =
    Draw.fill, Draw.text, Draw.paragraph, Draw.image, Draw.centered
local button, actionButtons = Draw.button, Draw.actionButtons
local Atlas = {}

local location = {
    village = '索尔比', village_woods = '村外林地', wooded_road = '林间旧路',
    convoy = '木料旧路', old_bridge = '老石桥', rothenforst = '红林前哨',
    forest = '东侧林地',
    church = '三圣一教堂',
}
for id, area in pairs(Content.get().areas) do location[id] = area.name end
for id, area in pairs(RothenforstInteriors.areas) do location[id] = area.name end

-- The authored six-region road is distinct from smaller side routes.
local roadAreas = {'village', 'village_woods', 'wooded_road', 'convoy', 'old_bridge', 'rothenforst'}
local roadArea = {}
for _, id in ipairs(roadAreas) do roadArea[id] = true end

-- Trace a discovered side route without presenting every atlas landmark as connected.
local function sideRoad(from, to, active)
    local fromNode, toNode = Layout.nodes[from], Layout.nodes[to]
    if not fromNode or not toNode or (roadArea[from] and roadArea[to]) then return end
    local x1, y1 = fromNode.x + fromNode.w / 2, fromNode.y + fromNode.h / 2
    local x2, y2 = toNode.x + toNode.w / 2, toNode.y + toNode.h / 2
    local dx, dy = x2 - x1, y2 - y1
    local steps = math.ceil(math.sqrt(dx * dx + dy * dy) / 16)
    for i = 1, steps - 1 do
        local t = i / steps
        local x, y = x1 + dx * t, y1 + dy * t
        fill(floor(x) - 3, floor(y) - 3, 6, 6, P.brassHi, active and 1 or 0.68)
    end
end

local function mainRoad(known, target)
    local furthest = 1
    for index, id in ipairs(roadAreas) do
        if known[id] then furthest = math.max(furthest, index) end
    end
    local targetIndex
    for index, id in ipairs(roadAreas) do
        if id == target then targetIndex = index; break end
    end
    for index = 1, furthest - 1 do
        local from, to = Layout.nodes[roadAreas[index]], Layout.nodes[roadAreas[index + 1]]
        local x1, x2 = from.x + from.w / 2, to.x + to.w / 2
        local active = targetIndex and index < targetIndex
        local color = active and P.focus or P.brassHi
        local dashCount = math.floor((x2 - x1) / 18)
        for dash = 1, dashCount do
            fill(floor(x1 + dash * 18 - 12), 658, 12, 4, color, active and 1 or 0.72)
        end
    end
end

local function localAtlas(v)
    local panel, story = v.panel, v.story
    local known = {village = true, [story.area] = true}
    for id, discovered in pairs(story.discovered or {}) do
        if discovered then known[id] = true end
    end
    local target = panel.destination
    for i, route in ipairs(panel.choices) do
        if route.destination then
            known[route.destination] = true
            if i == (v.hover or panel.selected) then target = route.destination end
        end
    end
    if story.timber.jobStatus and story.timber.jobStatus ~= 'not_started'
        and story.timber.jobStatus ~= 'requested' then
        known.convoy = true
    end
    if story.wolfTrailKnown or story.noteRead then known.forest = true end
    if story.noteRead or story.area == 'church' then known.church = true end
    if known.church then known.forest = true end
    for id, area in pairs(Content.get().areas) do
        if not area.isKnown or area.isKnown(story) then known[id] = true end
    end
    if not art('atlas', 196, 236) then image('atlas', 196, 236, 2) end
    mainRoad(known, target)
    if panel.destination then
        sideRoad(story.area, panel.destination, true)
    else
        for _, route in ipairs(panel.choices) do
            if not roadArea[route.destination] then
                sideRoad(story.area, route.destination, route.destination == target)
            end
        end
    end
    for id, r in pairs(Layout.nodes) do
        if known[id] then
            local here, active = id == story.area, id == target
            local name = location[id]
            local ink = here and P.focus or active and P.brassHi or P.text
            if r.style == 'landmark' then
                Skin.drawSoftPlate(r.x, r.y, r.w, r.h, 1)
                local iconScale = 2
                local iconX = r.x + 82
                local labelX = r.x + 160
                local labelWidth = r.labelWidth or r.w - 160
                centered(r.icon or ('map_' .. id), iconX, r.y + 74, iconScale)
                text(name, labelX, r.y + 38, labelWidth, 28, ink)
                if here then
                    text('当前位置', labelX, r.y + 88, labelWidth, 22, P.text)
                elseif r.subtitle then
                    text(r.subtitle, labelX, r.y + 88, labelWidth, 22, P.text)
                end
                if active then art('dart', labelX - 38, r.y + 38, 1) end
            elseif r.style == 'road' then
                local cx = r.x + r.w / 2
                centered(r.icon or 'map_forest', cx, r.y + 70, r.iconScale or 1.5)
                fill(cx - 12, r.y + 142, 24, 24, here and P.focus or P.brassHi)
                if not here then fill(cx - 7, r.y + 147, 14, 14, P.voidHi) end
                text(name, r.x, r.y + 184, r.w, 27, ink, 'center', true)
                if here then text('当前位置', r.x, r.y + 226, r.w, 22, P.focus, 'center', true) end
                if active then art('dart', cx - 48 - floor(Skin.getFont(27):getWidth(name) / 2),
                    r.y + 184, 1) end
            else
                local cx = r.x + r.w / 2
                centered(r.icon or ('map_' .. id), cx, r.y + 70, 2)
                if id == 'convoy' then centered('pin', cx + 52, r.y + 60, 2) end
                fill(cx - 12, r.y + 142, 24, 24, active and P.focus or P.brassHi)
                if not here then fill(cx - 7, r.y + 147, 14, 14, P.voidHi) end
                text(name, r.x, r.y + 184, r.w, 29, ink, 'center', true)
                if here then text('当前位置', r.x, r.y + 233, r.w, 22, P.focus, 'center', true) end
                if active then art('dart', cx - 48 - floor(Skin.getFont(29):getWidth(name) / 2),
                    r.y + 183, 1) end
            end
        end
    end
end

local function worldLabel(site, selected)
    local w = Skin.getFont(25):getWidth(site.name)
    local x, y = site.cx - floor(w / 2), site.cy + (site.cy < 720 and -72 or 42)
    Skin.drawSoftPlate(x - 23, y - 12, w + 46, 49, 0.84)
    text(site.name, x, y, w, 25, selected and P.focus or P.text, 'center', true)
    if selected then art('dart', site.cx - 68, site.cy - 16, 1) end
end

local function worldAtlas(v, summary)
    art('world_atlas', 0, 0)
    local panel, here = v.panel, WorldMap.home(v.story.area)
    local site, home = WorldMap.sites[panel.worldSite], WorldMap.sites[here]
    local hovered = WorldMap.sites[v.hover]
    art('world_ink', 0, 0)
    art('world_banner', home.cx + 22, home.cy - 36)
    worldLabel(site, true)
    if hovered and hovered ~= site then worldLabel(hovered, false) end

    art('compass', 40, 26, 1)
    text('世界地图', 110, 32, 180, 38, P.brassHi, 'left', true)
    text(Skin.fit(Skin.getFont(24), '所在位置  ·  ' .. summary.location, 262),
        292, 46, 262, 24, P.text, 'left', true)
    text(summary.time .. '    ' .. summary.deadline, 44, 94, 520, 23, P.text, 'left', true)

    text(site.name, 42, 1220, 240, 36, P.focus, 'left', true)
    text(site.caption, 70 + Skin.getFont(36):getWidth(site.name), 1231, 312, 23, P.brassHi, 'left', true)
    paragraph(site.note, 44, 1280, 540, 74, 24, P.text, 10)
    local route = WorldMap.route(panel)
    text(route and 'Enter  查看当地路线' or '尚无前往此地的路线',
        44, 1370, 550, 23, route and P.focus or P.textDim, 'left', true)

    text('W A S D  或点击地标查阅', 1810, 1370, 290, 23, P.text, 'left', true)
    button(v.controls.switchMap, 'Tab   索尔比周边', nil, false, v.hover == 'switchMap', false, true)
    button(v.controls.back, 'Esc  合上', nil, false, v.hover == 'back', false, true)
end

function Atlas.draw(v)
    local summary, panel = v.story:summary(), v.panel
    if panel.worldSite then return worldAtlas(v, summary) end
    localAtlas(v)
    if v.controls.switchMap then
        button(v.controls.switchMap, 'Tab   世界地图', nil, false, v.hover == 'switchMap')
    end
    text(panel.title, 1704, 246, 620, 43, P.brassHi)
    text(summary.time, 1704, 320, 620, 26, P.text)
    text(summary.deadline, 1704, 365, 620, 24, P.brassHi)
    art('pine', 1698, 381, 1, 0.68)
    paragraph(panel.text, 1704, 435, 620, 96, 23, panel.warning and P.focus or P.text, 8)
    actionButtons(v)
    text('W / S  选择     Enter  确认', 1912, 1160, 412, 23, P.textDim, 'right')
end

return Atlas
