local Skin = require('src.ui.skin')
local Draw = require('src.ui.story_draw')
local AtlasView = require('src.ui.story_atlas_view')
local Layout = require('src.ui.story_layout')
local Viewport = require('src.ui.viewport')
local ObjectView = require('src.ui.story_object_view')
local Names = require('src.ui.names')
local CutsceneView = require('src.ui.story_cutscene')
local RothenforstInteriors = require('src.story.rothenforst_interiors')
local P = Skin.PAL
local View = {hitTest = Layout.hitTest, target = Layout.target}
local floor = math.floor
local lines = Skin.wrap
local art = Skin.drawArt
local fill, text, paragraph, image, centered =
    Draw.fill, Draw.text, Draw.paragraph, Draw.image, Draw.centered
local button, actionButtons = Draw.button, Draw.actionButtons

local function balance(story)
    return string.format('金币  %d G      索尔比声望  %d', story.gold, story.reputation)
end

local function hud(v)
    local story, game = v.story, v.game
    local summary = story:summary()
    local inThorsby = game.currentMapType == "thorsby"
    local interior = RothenforstInteriors.isInterior(story.area)
    if inThorsby then
        summary.location = "索尔比"
        summary.objective = "村庄暂时安宁。在篝火旁稍作休整。"
    end
    if not Layout.aiming(game) then ObjectView.drawNameplates(game, v.mx, v.my) end
    Skin.drawSoftPlate(8, 10, 586, 322, 0.76)
    text(summary.location, 64, 46, 270, 38, P.brassHi, 'left', true)
    text(summary.time, 332, 56, 195, 24, P.text, 'right', true)
    art('sprig', 42, 85, 1, 0.84)
    text(summary.deadline, 64, 119, 490, 24, P.brassHi, 'left', true)
    paragraph(summary.objective:gsub('。 ', '。\n'), 64, 161, 490, 90, 24, P.text, 9)
    local function shortcut(key, label)
        local r, hover = v.controls[key], v.hover == key
        if hover then Skin.drawSoftPlate(r.x, r.y, r.w, r.h, 0.9) end
        if key == 'map' then art('compass', r.x + 8, r.y + 2, 1)
        else image('book', r.x + 12, r.y + 3, 2) end
        text(label, r.x + 68, r.y + 16, 94, 24, hover and P.focus or P.text, 'left', true)
    end
    if not inThorsby and not interior then shortcut('map', 'M  地图') end
    shortcut('journal', 'J  札记')
    local search = v.controls.search
    if search then
        local hover = v.hover == 'search'
        Skin.drawSoftPlate(search.x, search.y, search.w, search.h, hover and 0.94 or 0.76)
        art('oak_search', search.x + 12, search.y + 12, 2, hover and 1 or 0.86)
        text('R  探查', search.x + 56, search.y + 16, search.w - 62, 23,
            hover and P.focus or P.text, 'left', true)
    end
    if v.controls.interact then
        local r = v.controls.interact
        Skin.drawSoftPlate(r.x, r.y, r.w, r.h, 0.94)
        button(r, 'F    ' .. game.storyFocus.label, nil, true, v.hover == 'interact')
    end
    if story.gold > 0 or story.reputation > 0 then
        local by = v.controls.interact and 410 or 336
        Skin.drawSoftPlate(34, by, 476, 58, 0.95)
        text(balance(story), 58, by + 15, 436, 22, P.brassHi, 'left', true)
    end
    local actor = game.storyVictoryActor
    if actor and game.storyVictoryUntil and game.storyClock < game.storyVictoryUntil then
        Skin.drawSoftPlate(902, 14, 756, 92, 1)
        if actor.bossEmblem then Skin.drawArt(actor.bossEmblem, 958, 26) end
        text('已击败' .. Names.actorLabel(actor), 1024, 38, 560, 37, P.focus, 'center', true)
    end
end

local serviceArt = {
    road_service_tavern = {image = 'rothenforst/tavern', scale = 3},
    road_service_chapel = {image = 'rothenforst/chapel', scale = 3.5},
    road_service_guild = {image = 'rothenforst/guild', scale = 4},
    road_service_guild_note = {image = 'rothenforst/guild', scale = 4},
    road_service_lord = {image = 'rothenforst/lord', scale = 10},
    road_service_lord_introduction = {image = 'rothenforst/lord', scale = 10},
}

local function inspectArt(v, x, y)
    local p = v.panel
    if p.inspectArt then
        centered(p.inspectArt.image, x + 192, y + 192, p.inspectArt.scale)
        return
    end
    local id = (p.context or ''):match('^body_(.+)')
    local service = serviceArt[p.context]
    if id then
        centered(id, x + 192, y + 192, 6)
    elseif service then
        centered(service.image, x + 192, y + 192, service.scale)
    elseif p.context == 'road_service_francis' or p.context == 'francis_directions' then
        centered('old_bridge/francis', x + 192, y + 192, 6, 0)
    elseif p.context == 'well' then
        centered('well', x + 192, y + 192, 4)
    elseif p.kind == 'inspect' then
        centered('cart', x + 192, y + 194, 3)
    else
        centered('fire', x + 192, y + 192, 8, floor(v.game.storyClock * 12) % 9)
    end
end

local function smoothstep01(t)
    if t <= 0 then return 0 end
    if t >= 1 then return 1 end
    return t * t * (3 - 2 * t)
end

local function charCount(s)
    local n = 0
    for _ in s:gmatch('[%z\1-\127\194-\244][\128-\191]*') do n = n + 1 end
    return n
end

local function prefixChars(s, budget)
    if budget >= charCount(s) then return s end
    local result, count = {}, 0
    for char in s:gmatch('[%z\1-\127\194-\244][\128-\191]*') do
        if count >= budget then break end
        result[#result + 1] = char
        count = count + 1
    end
    return table.concat(result)
end

-- Cinematic wrap-up of the opening cutscene: the line is typed out over the
-- silhouette and any click (or Enter/Space) continues to the name question.
local function introDialogue(v)
    local p, game = v.panel, v.game
    local timer = game.storyIntro and game.storyIntro.dialogueT
    local appear = timer and smoothstep01(timer / 0.42) or 1
    local typed = 1
    if timer then typed = smoothstep01((timer - 0.22) / 0.95) end
    local function C(color, mul)
        return {color[1], color[2], color[3], (mul or 1) * appear}
    end
    local bar = floor(140 * (1 - appear) + 0.5)
    if bar > 0 then
        fill(0, 0, 2560, bar, P.void, 1)
        fill(0, 1440 - bar, 2560, bar, P.void, 1)
        love.graphics.setColor(P.brassHi[1], P.brassHi[2], P.brassHi[3], 0.30 * appear)
        love.graphics.rectangle('fill', 0, bar - 2, 2560, 2)
        love.graphics.rectangle('fill', 0, 1440 - bar, 2560, 2)
    end
    local dy = floor((1 - appear) * 64)
    -- The ragged edge of the 2x ruins sits 674 px below the asset's origin.
    local top = 1094 + dy
    if not art('ruins', 0, top - 674, nil, appear) then
        fill(0, top, 2560, 346, P.void, 0.98 * appear)
    end
    local chapter = 1 - smoothstep01((timer or 0) - 3)
    if chapter > 0 then
        Skin.drawSoftPlate(1058, 24, 444, 90, 0.70 * appear * chapter)
        text('序章    索尔比', 1058, 46, 444, 35, C(P.brassHi, chapter), 'center')
        art('sprig', 1093, 87, 0.75, 0.8 * appear * chapter)
    end
    art('omi_face', 422, top - 52, 2, appear)
    text(p.speaker, 850, top + 106, 550, 40, C(P.brassHi), 'left', true)
    art('sprig', 840, top + 156, 0.8, 0.72 * appear)
    local width, size = 900, 37
    local rows = lines(p.text, width, size)
    local total = 0
    for _, row in ipairs(rows) do total = total + charCount(row) end
    local budget = floor(total * typed + 0.5)
    for i, row in ipairs(rows) do
        if budget <= 0 then break end
        local shown = prefixChars(row, budget)
        budget = budget - charCount(row)
        text(shown, 850, top + 198 + (i - 1) * 52, width, size, C(P.text))
    end
    if typed >= 1 then
        local pulse = 0.72 + 0.22 * math.sin((game.storyClock or 0) * 3.4)
        local px, py = 1800, top + 202
        art('vermilion', px + 56, py + 30, 1, 0.62 * pulse)
        art('dart', px, py - 2, 1, pulse)
        text('点击任意处或按 Enter 继续', px + 44, py, 380, 28, C(P.focus, 0.76 + 0.24 * pulse), 'left', true)
    end
end

local function conversation(v)
    local p = v.panel
    if p.kind == 'intro' then
        introDialogue(v)
        return
    end
    -- The charred skyline rises only at the perimeter. The middle stays
    -- clear down to y=930, including the player and the subject at hand.
    if not art('ruins', 0, 256) then fill(0, 938, 2560, 502, P.void, 0.98) end
    if p.portrait then
        local face = p.portrait .. '_face'
        if not art(face, 242, 832, 3) then image(face, 338, 982, 2) end
    else
        inspectArt(v, 334, 968)
    end
    local heading = p.speaker or p.title
    text(heading, 850, 994, 550, 46, P.brassHi, 'left', true)
    if p.speaker and p.speaker ~= p.title then
        text(p.title, 1360, 1008, 366, 26, P.textDim, 'right')
    end
    art('sprig', 838, 1054, 1, 0.72)
    paragraph(p.text, 850, 1104, 900, 198, 34, P.text, 17)
    if p.reward then
        local earned = string.format('金币  +%d G      索尔比声望  +%d', p.reward.gold, p.reward.reputation)
        text(earned, 850, 1294, 880, 28, P.focus)
    end
    text('W / S  选择     Enter  确认', 850, 1350, 760, 22, P.textDim)
    actionButtons(v)
end

local function selection(v)
    local p = v.panel
    art('embers', 0, 0)
    text(p.title, 840, 126, 880, 46, P.brassHi, 'center', true)
    art('sprig', 1080, 184, 0.8)
    text(p.text, 500, 230, 1560, 28, P.text, 'center', true)
    for i = 1, 2 do
        local r, option = v.controls[i], p.choices[i]
        local cx, y = r.x + r.w / 2, r.y
        local chosen = v.story.selectedSurvivor == option.id
        local hover = v.hover == i
        local active = hover or p.selected == i
        local face = option.portrait .. '_face'
        if not art(face, cx - 192, y + (hover and 0 or 8), 2, (active or chosen) and 1 or 0.74) then
            image(face, cx - 192, y + 8, 2)
        end
        if hover then Skin.drawSoftPlate(cx - 160, y + 360, 380, 88, 0.75) end
        if chosen then art('vermilion', cx - 128, y + 390, 0.8) end
        if p.selected == i then art('dart', cx - 130, y + 386, 1) end
        image(option.id .. '_still', cx - 226, y + 356, 3)
        text(option.label, r.x, y + 384, r.w, 36, active and P.focus or P.text, 'center', true)
        if chosen then text('已选择', cx + 140, y + 394, 100, 23, P.focus, 'left', true) end
        Skin.drawSoftPlate(r.x, y + 448, r.w, 134, 0.54)
        art('blade', cx - 158, y + 426, 0.8, (active or chosen) and 1 or 0.48)
        text(option.detail, r.x, y + 480, r.w, 25, P.brassHi, 'center', true)
        text(option.description, r.x, y + 530, r.w, 26, P.text, 'center', true)
    end
    local abilities = Names.ITEM.weapon_greatsword .. ' · ' .. Names.SKILL.gs_step_slash
        .. '　备用' .. Names.ITEM.weapon_dagger .. ' · ' .. Names.SKILL.dg_ambush
    Skin.drawSoftPlate(930, 964, 700, 76, 0.8)
    text('初始装备　' .. abilities, 930, 990, 700, 24, P.text, 'center', true)
    local confirm = v.controls[3]
    Skin.drawSoftPlate(confirm.x, confirm.y - 12, confirm.w, confirm.h + 24, 0.86)
    actionButtons(v, 3)
    Skin.drawSoftPlate(994, 1168, 572, 52, 0.62)
    text('A / D  选择人物      W / S  切换选项      Enter  确认', 994, 1183, 572, 22, P.textDim, 'center', true)
end


-- Keep the last thing the player learned at the top. Reserve the bullet
-- gutter on continuation lines, and fit the whole finite prologue log above
-- the footer even after both the church and timber paths have been visited.
local ink, seal = {0.16, 0.11, 0.09}, {0.43, 0.14, 0.09}
local function journalLog(entries)
    local x, y, w, bottom = 1412, 316, 690, 1060
    local size, rows = 26
    for trial = size, 20, -1 do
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
        text('·', x - 32, y, 24, size, seal, 'center')
        for _, line in ipairs(entry) do
            text(line, x, y, w, size, ink)
            y = y + size + 6
        end
        y = y + 8
    end
end

local function journal(v)
    local p, story = v.panel, v.story
    if not art('journal', 320, 54) then fill(352, 96, 1856, 1090, {0.88, 0.77, 0.59}) end
    text(p.title, 462, 200, 420, 52, ink)
    text(p.time, 848, 222, 304, 26, seal, 'right')
    art('pine', 470, 276, 1, 0.92, ink)
    local function thread(y, portrait, title, summary)
        art(portrait .. '_face', 440, y, 1)
        text(title, 670, y + 10, 462, 35, seal)
        paragraph(summary, 670, y + 78, 476, 142, 27, ink, 12)
    end
    thread(370, 'omi', '三日之约', p.invitation)
    thread(654, 'carpenter', '寻找木料', p.job)
    text(balance(story), 570, 936, 574, 26, seal, 'right')
    text('沿途所记', 1380, 212, 690, 38, seal)
    art('sprig', 1370, 264, 1, 0.86, ink)
    journalLog(story.journalEntries)
    actionButtons(v)
end

local function note(v)
    image('paper', 704, 292, 2)
    text(v.panel.title, 864, 462, 832, 42, seal)
    art('pine', 852, 512, 1, 0.86, ink)
    paragraph(v.panel.text, 864, 622, 814, 290, 39, ink, 26)
    actionButtons(v)
end

local function ending(v)
    if not art('departure', 60, 144, 3) then image('departure', 60, 144, 3) end
    text(v.panel.title, 1820, 456, 528, 54, P.brassHi)
    art('sprig', 1806, 540, 1)
    paragraph(v.panel.text, 1820, 604, 536, 138, 30, P.text, 14)
    actionButtons(v)
end

local function exitConfirmation(v)
    fill(0, 0, 2560, 1440, P.void, 0.78)
    Skin.drawSoftPlate(916, 512, 728, 416, 0.98)
    art('sprig', 1080, 558, 0.8, 0.9)
    text('确定要退出游戏吗？', 916, 610, 728, 44, P.brassHi, 'center', true)
    text('退出后将结束当前游戏。', 916, 682, 728, 25, P.textDim, 'center')
    button(v.controls.exitCancel, '继续选择', nil, v.exitSelection == 1, v.hover == 'exitCancel', false, true)
    button(v.controls.exitConfirm, '退出游戏', nil, v.exitSelection == 2, v.hover == 'exitConfirm', false, true)
    text('Esc 取消    W / S 选择    Enter 确认', 916, 856, 728, 22, P.textDim, 'center')
end

local views = {selection = selection, map = AtlasView.draw, journal = journal, note = note, ending = ending}

function View.draw(game)
    if game.storyIntro and game.storyIntro.phase == 'dispatch' then
        CutsceneView.drawScreen(game)
        return
    end
    local controls = Layout.controls(game)
    if not next(controls) then return end
    local g = love.graphics
    local x, y = love.mouse.getPosition()
    local mx, my = Viewport.mouseToLogical(x, y, g)
    local hit, index = Layout.hitTest(game, mx, my)
    local panel = game.story.panel
    local v = {game = game, story = game.story, panel = panel, controls = controls,
        hover = index or hit, mx = mx, my = my,
        exitSelection = game.exitConfirmation and game.exitConfirmation.selected}
    g.push('all')
    if panel then
        local draw = views[panel.kind]
        fill(0, 0, 2560, 1440, P.void, panel.worldSite and 1 or draw and 0.90 or 0.09)
        if draw then draw(v) else conversation(v) end
    else
        hud(v)
    end
    if game.exitConfirmation then exitConfirmation(v) end
    g.pop()
end

return View
