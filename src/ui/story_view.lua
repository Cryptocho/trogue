local Skin = require('src.ui.skin')
local Images = require('src.ui.story_images')
local Layout = require('src.ui.story_layout')
local Viewport = require('src.ui.viewport')
local Names = require('src.ui.names')
local P = Skin.PAL
local View = {hitTest = Layout.hitTest, target = Layout.target}
local floor = math.floor

local function fill(x, y, w, h, c, alpha)
    local g = love.graphics
    g.setColor(c[1], c[2], c[3], alpha or 1)
    g.rectangle('fill', x, y, w, h)
end

local function text(s, x, y, w, size, c, align, shadow)
    Skin.text(love.graphics, s, x, y, w, size, c or P.text, align, shadow)
end

-- Noto's CJK text does not have word spaces. Wrap on actual glyph widths,
-- keeping a closing punctuation mark and its preceding character together.
-- Prefer a clause boundary in the latter half of the line. In particular,
-- don't leave one or two characters of a time unit on an isolated line.
local function lines(s, w, size)
    local font, result = Skin.getFont(size), {}
    local closing = '，。！？、；：”’）】》'
    for chunk in (s .. '\n'):gmatch('(.-)\n') do
        local line, last, boundary = '', '', nil
        for char in chunk:gmatch('[%z\1-\127\194-\244][\128-\191]*') do
            if line ~= '' and font:getWidth(line .. char) > w then
                local cut = boundary or #line
                if closing:find(char, 1, true) then cut = math.min(cut, #line - #last) end
                result[#result + 1] = line:sub(1, cut)
                line, boundary = line:sub(cut + 1), nil
            end
            if char ~= ' ' or line ~= '' then line, last = line .. char, char end
            if closing:find(char, 1, true) and font:getWidth(line) >= w * 0.5 then
                boundary = #line
            end
        end
        result[#result + 1] = line
    end
    return result
end

local function paragraph(s, x, y, w, height, size, c, gap, align)
    local rows = lines(s, w, size)
    while #rows * (size + gap) - gap > height and size > 18 do
        size = size - 1
        rows = lines(s, w, size)
    end
    for i, line in ipairs(rows) do
        text(line, x, y + (i - 1) * (size + gap), w, size, c, align)
    end
end

local function image(name, x, y, scale, frame, opacity)
    love.graphics.setColor(1, 1, 1, opacity or 1)
    Images.draw(name, x, y, scale, scale, frame)
end

local function centered(name, x, y, scale, frame)
    local w, h = Images.get(name):getDimensions()
    if frame then w = h end
    image(name, floor(x - w * scale / 2), floor(y - h * scale / 2), scale, frame)
end

local function focus(r, selected, hovered)
    if selected then
        Skin.drawRarityTint(r.x, r.y, r.w, r.h, P.brassHi, 0.09, 0.8, 2)
        Skin.drawFocusRing(r.x, r.y, r.w, 'cursor', r.h)
    elseif hovered then
        Skin.drawFocusRing(r.x, r.y, r.w, 'hover', r.h)
    end
end

local function button(r, label, detail, selected, hovered, disabled)
    Skin.drawCell(r.x, r.y, r.w, r.h)
    focus(r, selected, hovered)
    local ink = disabled and P.textDim or selected and P.focus or P.text
    local size = r.h < 85 and 24 or 29
    local top = r.y + (r.h - size - (detail and 37 or 0)) / 2
    text(label, r.x, top, r.w, size, ink, 'center')
    if detail then
        paragraph(detail, r.x + 12, top + size + 11, r.w - 24, 28, 22,
            disabled and P.textDim or P.text, 4, 'center')
    end
end

local function actionButtons(v, start)
    local p = v.panel
    for i = start or 1, #p.choices do
        local option = p.choices[i]
        local detail, disabled = option.detail, option.enabled == false
        if option.id == 'travel_confirm' then detail = nil end
        if option.id == 'confirm_survivor' then
            disabled = not v.story.selectedSurvivor
            if not disabled then
                for _, candidate in ipairs(p.choices) do
                    if candidate.id == v.story.selectedSurvivor then detail = candidate.label end
                end
            end
        end
        button(v.controls[i], option.label, detail, i == p.selected, i == v.hover, disabled)
    end
    if v.controls.back then button(v.controls.back, 'Esc  返回', nil, false, v.hover == 'back') end
end

local function balance(story)
    return string.format('金币  %d G      索尔比声望  %d', story.gold, story.reputation)
end

local function plate(game, obj)
    if not obj.interactive or obj.id == 'fire' then return end
    if game.story.area == 'church' then
        local fog = game:getSystem('FogOfWar')
        if fog and not fog:isVisible(obj.x, obj.y) then return end
    elseif game.story.area ~= 'village' then return end
    local x = floor(1280 + (obj.x - game.lastCameraX) * 80)
    local y = floor(720 + (obj.y - game.lastCameraY) * 80) - 103
    local w = Skin.getFont(21):getWidth(obj.label) + 36
    -- No tag over a player's head, the console, or the clock and objectives.
    if math.abs(x - 1280) <= (w + 80) / 2 and math.abs(y - 700) <= 83 then return end
    if y < 10 or y >= 1278 or x <= w / 2 or x >= 2560 - w / 2 then return end
    if x - w / 2 < 590 and y <= 470 then return end
    return {x = floor(x - w / 2), y = y - 8, w = w, h = 45}
end

-- Additional click surfaces. Ordinary actors and bodies still use the
-- combat grid. Only the cart has a larger, already impassable footprint.
function View.pickObject(game, x, y)
    if not game.storyScene or not game.lastCameraX or not game.lastCameraY or Layout.aiming(game) then return end
    for _, obj in ipairs(game.storyScene.objects) do
        if Layout.contains(plate(game, obj), x, y) then return obj.id end
        if obj.id == 'cart' then
            local cx = 1280 + (obj.x - game.lastCameraX) * 80
            local cy = 720 + (obj.y - game.lastCameraY) * 80
            if x >= cx - 120 and x < cx + 120 and y >= cy - 120 and y < cy + 40 then
                return obj.id
            end
        end
    end
end

local function nameplates(v)
    if v.story.area ~= 'village' and v.story.area ~= 'church' then return end
    local game = v.game
    if not game.lastCameraX or not game.storyScene then return end
    if v.story.area == 'church' then
        local map, fog = game:getSystem('MapRenderer'), game:getSystem('FogOfWar')
        local exit = map and map.exitPos
        if exit and (not fog or fog:isVisible(exit.x, exit.y)) then
            local x = floor(1280 + (exit.x - game.lastCameraX) * 80)
            local y = floor(720 + (exit.y - game.lastCameraY) * 80) + 114
            if y < 1260 then
                Skin.drawSoftPlate(x - 84, y - 13, 168, 54, 0.95)
                text('林地出口', x - 84, y, 168, 22, P.brassHi, 'center', true)
            end
        end
    end
    for _, obj in ipairs(game.storyScene.objects) do
        local r = plate(game, obj)
        if r then
            local close = game.storyFocus and game.storyFocus.id == obj.id
            local hover = Layout.contains(r, v.mx, v.my)
            Skin.drawSoftPlate(r.x, r.y, r.w, r.h, hover and 1 or 0.9)
            text(obj.label, r.x, r.y + 10, r.w, 21, (hover or close) and P.focus or P.text, 'center', true)
        end
    end
end

local function hud(v)
    local story, game = v.story, v.game
    local summary = story:summary()
    if not Layout.aiming(game) then nameplates(v) end
    Skin.drawSoftPlate(30, 24, 560, v.controls.interact and 388 or 314, 0.98)
    text(summary.location, 58, 49, 276, 32, P.brassHi, 'left', true)
    text(summary.time, 338, 56, 218, 24, P.text, 'right', true)
    fill(58, 96, 498, 2, P.brass, 0.8)
    text(summary.deadline, 58, 111, 498, 24, P.brassHi, 'left', true)
    paragraph(summary.objective:gsub('。 ', '。\n'), 58, 151, 500, 94, 24, P.text, 8)
    button(v.controls.map, 'M  地图', nil, false, v.hover == 'map')
    button(v.controls.journal, 'J  札记', nil, false, v.hover == 'journal')
    if v.controls.interact then
        button(v.controls.interact, 'F    ' .. game.storyFocus.label, nil, true, v.hover == 'interact')
    end
    if story.gold > 0 or story.reputation > 0 then
        local by = v.controls.interact and 410 or 336
        Skin.drawSoftPlate(34, by, 476, 58, 0.95)
        text(balance(story), 58, by + 15, 436, 22, P.brassHi, 'left', true)
    end
    if game.storyVictoryUntil and game.storyClock < game.storyVictoryUntil then
        Skin.drawSoftPlate(902, 14, 756, 92, 1)
        Skin.drawArt('boss', 958, 26)
        text('已击败狂怒蓝狼', 1024, 38, 560, 37, P.focus, 'center', true)
    end
end

local function inspectArt(v, x, y)
    local p = v.panel
    local id = (p.context or ''):match('^body_(.+)')
    Skin.drawCell(x, y, 384, 384)
    if id then
        centered(id, x + 192, y + 192, 6)
    elseif p.kind == 'inspect' then
        centered('cart', x + 192, y + 194, 3)
    else
        centered('fire', x + 192, y + 192, 8, floor(v.game.storyClock * 12) % 9)
    end
end

local function conversation(v)
    local p = v.panel
    -- The walkable nine tiles and the person immediately in front remain
    -- uncovered. The image and first line share a baseline across subjects.
    if p.kind == 'intro' then
        Skin.drawSoftPlate(904, 50, 752, 126, 0.98)
        text('序章    索尔比', 904, 88, 752, 42, P.brassHi, 'center', true)
    end
    Skin.drawPanel(412, 938, 1736, 454)
    if p.portrait then
        image(p.portrait .. '_face', 448, 972, 2)
    else
        inspectArt(v, 448, 972)
    end
    local heading = p.speaker or p.title
    text(heading, 876, 978, 768, 42, P.brassHi)
    if p.reward then
        local earned = string.format('金币  +%d G      索尔比声望  +%d',
            p.reward.gold, p.reward.reputation)
        text(earned, 1342, 986, 760, 28, P.focus, 'right')
    elseif p.speaker and p.speaker ~= p.title then
        text(p.title, 1598, 990, 504, 25, P.textDim, 'right')
    end
    fill(876, 1042, 1228, 2, P.brass)
    if p.kind == 'intro' then
        text(p.text, 876, 1108, 1220, 39, P.text)
    else
        paragraph(p.text, 876, 1070, 1220, 144, 33, P.text, 16)
    end
    if p.kind ~= 'intro' then
        text('W / S  选择     Enter  确认', 876, 1356, 1124, 19, P.textDim)
    else
        text('Enter', 1940, 1282, 160, 24, P.textDim, 'center')
    end
    actionButtons(v)
end

local function selection(v)
    local p = v.panel
    Skin.drawPanel(642, 104, 1276, 1228)
    text(p.title, 684, 152, 1192, 48, P.brassHi, 'center')
    paragraph(p.text, 718, 242, 1124, 78, 28, P.text, 8, 'center')
    for i = 1, 2 do
        local r, option = v.controls[i], p.choices[i]
        local x, y = r.x, r.y
        local chosen = v.story.selectedSurvivor == option.id
        Skin.drawCell(x, y, r.w, r.h)
        focus(r, p.selected == i, v.hover == i)
        image(option.portrait .. '_face', x + 79, y + 32, 2)
        image(option.id .. '_still', x + 57, y + 440, 3)
        text(option.label, x + 176, y + 462, 342, 35, chosen and P.focus or P.text)
        if chosen then text('已选择', x + 178, y + 508, 290, 22, P.focus) end
        fill(x + 46, y + 557, r.w - 92, 2, P.brass, 0.84)
        local abilities = Names.ITEM.weapon_greatsword .. '    ' .. Names.SKILL.basic_attack
            .. '  /  ' .. Names.SKILL.gs_step_slash
        text(abilities, x, y + 586, r.w, 25, P.text, 'center')
        paragraph(option.detail, x + 32, y + 641, r.w - 64, 65, 25, P.brassHi, 6, 'center')
    end
    actionButtons(v, 3)
    text('A / D  选择人物      W / S  切换选项      Enter  确认', 714, 1260, 1132, 23, P.textDim, 'center')
end

local location = {village = '索尔比', convoy = '旧路', forest = '东侧林地', church = '三圣一教堂'}

local function atlas(v)
    local panel, story = v.panel, v.story
    local known = {village = true, [story.area] = true}
    local target = panel.destination
    for i, route in ipairs(panel.choices) do
        if route.destination then
            known[route.destination] = true
            if i == (v.hover or panel.selected) then target = route.destination end
        end
    end
    if story.jobStatus and story.jobStatus ~= 'not_started' and story.jobStatus ~= 'requested' then
        known.convoy = true
    end
    if story.wolfTrailKnown or story.noteRead then known.forest = true end
    if story.noteRead or story.area == 'church' then known.church = true end
    if known.church then known.forest = true end
    image('atlas', 196, 236, 2)
    local routeLength = known.forest and 4 or known.convoy and 3 or 0
    if routeLength > 0 then
        text('罗森福斯方向', 524, 582, 482, 25, P.brassHi, 'center', true)
        for i = 1, routeLength do
            local x = 390 + (i - 1) * 260
            for dash = 1, 12 do fill(x + 20 * dash, 662, 12, 4, P.brassHi) end
            if i < 3 or (i == 3 and not known.convoy) then
                fill(x + 252, 656, 16, 16, P.brassHi)
                fill(x + 256, 660, 8, 8, P.voidHi)
            end
        end
    end
    for id, r in pairs(Layout.nodes) do
        if known[id] then
            local here, active = id == story.area, id == target
            local name = location[id]
            local ink = here and P.focus or active and P.brassHi or P.text
            if id == 'church' then
                Skin.drawSoftPlate(r.x, r.y, r.w, r.h, 1)
                centered('map_church', r.x + 82, r.y + 74, 2)
                text(name, r.x + 160, r.y + 38, 218, 28, ink)
                text(here and '当前位置' or '林地通道', r.x + 160, r.y + 88, 218, 22, P.text)
                if active then Skin.drawFocusRing(r.x, r.y, r.w, 'hover', r.h) end
            else
                local cx = r.x + r.w / 2
                centered('map_' .. id, cx, 580, 2)
                if id == 'convoy' then centered('pin', cx + 52, 570, 2) end
                fill(cx - 12, 652, 24, 24, active and P.focus or P.brassHi)
                if not here then fill(cx - 7, 657, 14, 14, P.voidHi) end
                text(name, r.x, 694, r.w, 29, ink, 'center', true)
                if here then text('当前位置', r.x, 743, r.w, 22, P.focus, 'center', true) end
                if active then fill(cx - 58, 734, 116, 2, P.focus) end
            end
        end
    end
end

local function map(v)
    local summary, p = v.story:summary(), v.panel
    Skin.drawPanel(156, 152, 2248, 1136)
    atlas(v)
    text(p.title, 1704, 246, 620, 43, P.brassHi)
    text(summary.time, 1704, 320, 620, 26, P.text)
    text(summary.deadline, 1704, 365, 620, 24, P.brassHi)
    fill(1704, 415, 620, 2, P.brass)
    paragraph(p.text, 1704, 435, 620, 96, 23, p.warning and P.focus or P.text, 8)
    actionButtons(v)
    text('W / S  选择     Enter  确认', 1912, 1160, 412, 23, P.textDim, 'right')
end

-- Keep the last thing the player learned at the top. Reserve the bullet
-- gutter on continuation lines, and fit the whole finite prologue log above
-- the footer even after both the church and timber paths have been visited.
local function journalLog(entries)
    local x, y, w, bottom = 1190, 464, 828, 1072
    local size, rows = 25
    for trial = size, 18, -1 do
        local height = 0
        rows, size = {}, trial
        for i = #entries, 1, -1 do
            local entry = lines(entries[i].text, w, size)
            rows[#rows + 1] = entry
            height = height + #entry * (size + 6) + 8
        end
        if height <= bottom - y then break end
    end
    for _, entry in ipairs(rows) do
        if y + #entry * (size + 6) > bottom then break end
        text('·', x - 32, y, 24, size, P.brassHi, 'center')
        for _, line in ipairs(entry) do
            text(line, x, y, w, size, P.text)
            y = y + size + 6
        end
        y = y + 8
    end
end

local function journal(v)
    local p, story = v.panel, v.story
    Skin.drawPanel(454, 158, 1652, 1122)
    image('book', 528, 220, 3)
    text(p.title, 630, 235, 670, 44, P.brassHi)
    text(p.time, 910, 248, 304, 26, P.text)
    text(balance(story), 1332, 248, 684, 25, P.brassHi, 'right')
    fill(526, 328, 1490, 2, P.brass)
    local function thread(y, portrait, title, summary)
        Skin.drawCell(520, y, 576, 322)
        image(portrait .. '_face', 550, y + 62, 1)
        text(title, 778, y + 62, 290, 31, P.brassHi)
        paragraph(summary, 778, y + 124, 292, 154, 24, P.text, 10)
    end
    thread(375, 'omi', '三日之约', p.invitation)
    thread(733, 'carpenter', '寻找木料', p.job)
    text('沿途所记', 1158, 388, 844, 30, P.brassHi)
    journalLog(story.journalEntries)
    fill(526, 1090, 1490, 2, P.brass, 0.72)
    actionButtons(v)
end

local function note(v)
    Skin.drawPanel(656, 204, 1248, 1004)
    image('paper', 704, 244, 2)
    local ink = {0.17, 0.12, 0.09}
    text(v.panel.title, 834, 414, 890, 40, ink)
    paragraph(v.panel.text, 834, 558, 810, 290, 36, ink, 26)
    actionButtons(v)
end

local function ending(v)
    Skin.drawPanel(334, 286, 1892, 868)
    image('departure', 384, 336, 2)
    text(v.panel.title, 1592, 484, 514, 46, P.brassHi)
    paragraph(v.panel.text, 1592, 564, 514, 138, 28, P.text, 14)
    actionButtons(v)
end

local views = {selection = selection, map = map, journal = journal, note = note, ending = ending}

function View.draw(game)
    local controls = Layout.controls(game)
    if not next(controls) then return end
    local g = love.graphics
    local x, y = love.mouse.getPosition()
    local mx, my = Viewport.mouseToLogical(x, y, g)
    local hit, index = Layout.hitTest(game, mx, my)
    local panel = game.story.panel
    local v = {game = game, story = game.story, panel = panel, controls = controls,
        hover = index or hit, mx = mx, my = my}
    g.push('all')
    if panel then
        local draw = views[panel.kind]
        fill(0, 0, 2560, 1440, P.void, draw and 0.66 or 0.12)
        if draw then draw(v) else conversation(v) end
    else
        hud(v)
    end
    g.pop()
end

return View
