local Skin = require('src.ui.skin')
local Images = require('src.ui.story_images')
local Layout = require('src.ui.story_layout')
local WorldMap = require('src.ui.world_map')
local Viewport = require('src.ui.viewport')
local Names = require('src.ui.names')
local CutsceneView = require('src.ui.story_cutscene')
local Content = require('src.core.content')
local RothenforstInteriors = require('src.story.rothenforst_interiors')
local Config = require('src.config')
local Layout2K = require('src.ui.layout_2k')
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

local lines = Skin.wrap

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

local art = Skin.drawArt

-- Action words are printed on the scene, not in boxes. A bronze pointer
-- tracks keyboard focus; the lifted, brighter stroke tracks the mouse.
local function button(r, label, detail, selected, hovered, disabled, centeredLabel)
    local active = (selected or hovered) and not disabled
    local ink = disabled and P.textDim or active and P.focus or P.text
    local size = r.h < 85 and 24 or 32
    local top = floor(r.y + (r.h - size - (detail and 40 or 0)) / 2)
    local x = centeredLabel and floor(r.x + (r.w - Skin.getFont(size):getWidth(label)) / 2) or r.x + 64
    if hovered and not disabled then
        Skin.drawSoftPlate(r.x, r.y, r.w, r.h, 0.76)
        x = x + 6
    end
    if selected and r.w >= 320 then
        local left = centeredLabel and r.x + floor((r.w - 320) / 2) or x - 26
        art('vermilion', left, top, 1, disabled and 0.58 or hovered and 1 or 0.73)
    end
    if r.h >= 85 or active or selected then
        local opacity = selected and disabled and 0.58
            or active and (selected and 1 or 0.80) or 0.43
        art('dart', x - 42, top + floor((size - 32) / 2), 1, opacity)
    end
    text(label, x, top, r.w - 64, size, ink, 'left', true)
    if detail then
        paragraph(detail, centeredLabel and r.x or x, top + size + 14,
            centeredLabel and r.w or r.w - 82, 28, 23,
            active and P.text or P.textDim, 4, centeredLabel and 'center' or 'left')
    end
end

local function actionButtons(v, start)
    local p = v.panel
    local first, last = Layout.visibleChoiceRange(p)
    for i = math.max(first, start or first), last do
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
        local middle = p.kind == 'selection' or p.kind == 'journal' or p.kind == 'note'
        button(v.controls[i], option.label, detail, i == p.selected, i == v.hover, disabled, middle)
    end
    if v.controls.back then button(v.controls.back, 'Esc  返回', nil, false, v.hover == 'back', false, true) end
end

local function balance(story)
    return string.format('金币  %d G      索尔比声望  %d', story.gold, story.reputation)
end

local function plate(game, obj, includeStatic)
    if obj.hidden then return end
    if not obj.interactive
        and not (includeStatic and obj.staticLabel and obj.label) then return end
    if obj.id == 'fire' then return end
    if game.currentMapType == 'overworld' or game.story.area == 'church'
        or RothenforstInteriors.isInterior(game.story.area) then
        local fog = game:getSystem('FogOfWar')
        if fog and not fog:isVisible(obj.x, obj.y) then return end
    elseif game.story.area ~= 'village' and game.story.area ~= 'oak_hollow' then return end
    if game.story.area == 'oak_hollow' then
        local fog = game:getSystem('FogOfWar')
        if fog and not fog:isVisible(obj.x, obj.y) then return end
    end
    local x = floor(1280 + (obj.x - game.lastCameraX) * 80)
    local y = floor(720 + (obj.y - game.lastCameraY) * 80) - 103
    local w = Skin.getFont(21):getWidth(obj.label) + 36
    -- No tag over a player's head, the console, or the clock and objectives.
    if math.abs(x - 1280) <= (w + 80) / 2 and math.abs(y - 700) <= 83 then return end
    if y < 10 or y >= 1278 or x <= w / 2 or x >= 2560 - w / 2 then return end
    if x - w / 2 < 590 and y <= 470 then return end
    return {x = floor(x - w / 2), y = y - 8, w = w, h = 45}
end

-- Larger and taller interactive props accept clicks on their visible body,
-- not just the one-tile anchor or the nameplate above it.
local function isEntranceObject(game, obj)
    if not obj then return false end
    if obj.id == 'oak_entrance' or obj.id == 'interior_exit' or obj.entrance == true then
        return true
    end
    return game and game.story and game.story.area == 'rothenforst'
        and RothenforstInteriors.areaForBuilding(obj.id) ~= nil
end

local function doorwayRect(game, obj)
    if not game or not obj or not game.lastCameraX or not game.lastCameraY then return nil end
    local cx = floor(1280 + (obj.x - game.lastCameraX) * 80)
    local cy = floor(720 + (obj.y - game.lastCameraY) * 80)
    if obj.id == 'oak_entrance' then
        return {x = cx - 300, y = cy - 240, w = 260, h = 280}
    elseif obj.id == 'interior_exit' then
        return {x = cx - 48, y = cy - 48, w = 196, h = 104}
    elseif isEntranceObject(game, obj) then
        -- Rothenforst shopfronts are bottom-centre anchored; their painted
        -- wooden door occupies the lower middle of the facade.
        local fy = cy + 40
        return {x = cx - 65, y = fy - 150, w = 145, h = 155}
    end
    return nil
end

View.doorwayRect = doorwayRect

local function pointInObject(game, obj, x, y)
    if not x or not y or not game.lastCameraX or not game.lastCameraY then return false end
    if not obj.interactive then return false end
    local doorway = doorwayRect(game, obj)
    if doorway then
        return x >= doorway.x and x < doorway.x + doorway.w
            and y >= doorway.y and y < doorway.y + doorway.h
    end
    local cx = floor(1280 + (obj.x - game.lastCameraX) * 80)
    local cy = floor(720 + (obj.y - game.lastCameraY) * 80)
    if obj.id == 'cart' then
        return x >= cx - 120 and x < cx + 120 and y >= cy - 120 and y < cy + 40
    elseif obj.id == 'well' then
        return x >= cx - 80 and x < cx + 80 and y >= cy - 155 and y < cy + 44
    elseif obj.art == 'oak_body' then
        return x >= cx - 48 and x < cx + 48 and y >= cy - 32 and y < cy + 40
    elseif obj.art == 'oak_door' and not obj.hidden then
        return x >= cx - 80 and x < cx + 80 and y >= cy - 120 and y < cy + 40
    end
    return false
end

-- Additional click surfaces. Ordinary actors and bodies still use the
-- combat grid. The cart and the stone well use their full impassable art.
function View.pickObject(game, x, y)
    if not game.storyScene or not game.lastCameraX or not game.lastCameraY or Layout.aiming(game) then return end
    for _, obj in ipairs(game.storyScene.objects) do
        if not obj.hidden then
            if Layout.contains(plate(game, obj), x, y) then return obj.id end
            if pointInObject(game, obj, x, y) then return obj.id end
        end
    end
end

local function nameplates(v)
    local game = v.game
    local inOverworld = game.currentMapType == 'overworld'
    if not inOverworld and v.story.area ~= 'village' and v.story.area ~= 'church'
        and not RothenforstInteriors.isInterior(v.story.area)
        and v.story.area ~= 'oak_hollow' then return end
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
        local r = plate(game, obj, true)
        if r then
            local interactive = obj.interactive == true
            local close = interactive and game.storyFocus and game.storyFocus.id == obj.id
            local hover = interactive
                and (Layout.contains(r, v.mx, v.my) or pointInObject(game, obj, v.mx, v.my))
            Skin.drawSoftPlate(r.x, r.y, r.w, r.h,
                hover and 1 or (interactive and 0.81 or 0.62))
            if hover or close then art('dart', r.x - 17, r.y + 6, 1) end
            text(obj.label, r.x, r.y + 10, r.w, 21,
                (hover or close) and P.focus or (interactive and P.text or P.brassHi),
                'center', true)
        end
    end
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
    if not Layout.aiming(game) then nameplates(v) end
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
    if game.storyVictoryUntil and game.storyClock < game.storyVictoryUntil then
        Skin.drawSoftPlate(902, 14, 756, 92, 1)
        Skin.drawArt('boss', 958, 26)
        text('已击败狂怒蓝狼', 1024, 38, 560, 37, P.focus, 'center', true)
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
    local id = (p.context or ''):match('^body_(.+)')
    local service = serviceArt[p.context]
    if id then
        centered(id, x + 192, y + 192, 6)
    elseif service then
        centered(service.image, x + 192, y + 192, service.scale)
    elseif p.context == 'road_service_francis' or p.context == 'francis_directions' then
        centered('old_bridge/francis', x + 192, y + 192, 6, 0)
    elseif p.context == 'oak_hatchet' or p.context == 'oak_bundle' then
        centered(p.context, x + 192, y + 192, 10)
    elseif p.context == 'oak_body' or p.context == 'oak_body_loot_result' then
        centered('oak_body', x + 192, y + 192, 5)
    elseif p.context == 'oak_sealed_door' then
        centered('oak_door', x + 192, y + 192, 5)
    elseif p.context and p.context:match('^amanda') then
        centered('church/amanda', x + 192, y + 192, 5)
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
    if not art('ruins', 0, 256 + dy, nil, appear) then
        fill(0, 938 + dy, 2560, 502, P.void, 0.98 * appear)
    end
    Skin.drawSoftPlate(984, 24, 592, 120, 0.70 * appear)
    text('序章    索尔比', 900, 54, 760, 46, C(P.brassHi), 'center', true)
    art('sprig', 1030, 108, 1, 0.8 * appear)
    art('omi_face', 242, 832 + dy, 3, appear)
    text('奥米乌斯', 850, 994 + dy, 550, 46, C(P.brassHi), 'left', true)
    if p.title and p.title ~= '奥米乌斯' then
        text(p.title, 1360, 1008 + dy, 366, 26, C(P.textDim), 'right')
    end
    art('sprig', 838, 1054 + dy, 1, 0.72 * appear)
    local rows = lines(p.text, 1100, 42)
    local total = 0
    for _, row in ipairs(rows) do total = total + charCount(row) end
    local budget = floor(total * typed + 0.5)
    for i, row in ipairs(rows) do
        if budget <= 0 then break end
        local shown = prefixChars(row, budget)
        budget = budget - charCount(row)
        text(shown, 850, 1104 + dy + (i - 1) * 59, 1100, 42, C(P.text))
    end
    if typed >= 1 then
        local pulse = 0.72 + 0.22 * math.sin((game.storyClock or 0) * 3.4)
        local px, py = 1840, 1078 + dy
        art('vermilion', px, py + 36, 1, 0.62 * pulse * appear)
        art('dart', px + 26, py + 6, 1, pulse * appear)
        text('点击继续', px + 76, py + 4, 320, 38, C(P.focus, 0.76 + 0.24 * pulse), 'left', true)
    end
    text('点击任意处 / Enter', 850, 1346 + dy, 760, 22, C(P.textDim, 0.88))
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
    paragraph(p.text, 850, 1104, 900, 198, p.kind == 'intro' and 42 or 34, P.text, 17)
    if p.reward then
        local earned = string.format('金币  +%d G      索尔比声望  +%d', p.reward.gold, p.reward.reputation)
        text(earned, 850, 1294, 880, 28, P.focus)
    end
    text(p.kind == 'intro' and 'Enter  回应' or 'W / S  选择     Enter  确认',
        850, 1350, 760, 22, P.textDim)
    actionButtons(v)
end

local function selection(v)
    local p = v.panel
    art('embers', 0, 0)
    text(p.title, 840, 68, 880, 58, P.brassHi, 'center', true)
    art('sprig', 1030, 140, 1)
    text(p.text, 500, 194, 1560, 29, P.text, 'center', true)
    for i = 1, 2 do
        local r, option = v.controls[i], p.choices[i]
        local x, y = r.x, r.y
        local chosen = v.story.selectedSurvivor == option.id
        local hover = v.hover == i
        local active = hover or p.selected == i
        local face = option.portrait .. '_face'
        if not art(face, x + 12, y + (hover and -6 or 6), 3, (active or chosen) and 1 or 0.74) then
            image(face, x + 108, y + 90, 2)
        end
        if hover then Skin.drawSoftPlate(x + 92, y + 550, 470, 102, 0.75) end
        if chosen then art('vermilion', x + 122, y + 590, 1) end
        if p.selected == i then art('dart', x + 112, y + 588, 1) end
        image(option.id .. '_still', x + 12, y + 550, 4)
        text(option.label, x + 162, y + 582, 316, 42, active and P.focus or P.text, 'left', true)
        if chosen then text('已选择', x + 462, y + 594, 124, 24, P.focus, 'left', true) end
        art('blade', x + 114, y + 646, 1, (active or chosen) and 1 or 0.48)
        local abilities = Names.ITEM.weapon_greatsword .. ' · ' .. Names.SKILL.gs_step_slash
            .. '　备用' .. Names.ITEM.weapon_dagger .. ' · ' .. Names.SKILL.dg_ambush
        text(abilities, x, y + 718, r.w, 28, P.text, 'center', true)
        text(option.detail, x, y + 774, r.w, 26, P.brassHi, 'center', true)
    end
    local confirm = v.controls[3]
    Skin.drawSoftPlate(confirm.x, confirm.y - 12, confirm.w, confirm.h + 24, 0.86)
    actionButtons(v, 3)
    text('A / D  选择人物      W / S  切换选项      Enter  确认', 680, 1334, 1200, 23, P.textDim, 'center', true)
end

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

local function atlas(v)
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
    if story.jobStatus and story.jobStatus ~= 'not_started' and story.jobStatus ~= 'requested' then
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

local function map(v)
    local summary, p = v.story:summary(), v.panel
    if p.worldSite then return worldAtlas(v, summary) end
    atlas(v)
    if v.controls.switchMap then
        button(v.controls.switchMap, 'Tab   世界地图', nil, false, v.hover == 'switchMap')
    end
    text(p.title, 1704, 246, 620, 43, P.brassHi)
    text(summary.time, 1704, 320, 620, 26, P.text)
    text(summary.deadline, 1704, 365, 620, 24, P.brassHi)
    art('pine', 1698, 381, 1, 0.68)
    paragraph(p.text, 1704, 435, 620, 96, 23, p.warning and P.focus or P.text, 8)
    actionButtons(v)
    text('W / S  选择     Enter  确认', 1912, 1160, 412, 23, P.textDim, 'right')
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

local views = {selection = selection, map = map, journal = journal, note = note, ending = ending}

local function tileScreenCenter(game, tx, ty)
    local scale = game.lastWorldScale or Viewport.worldScale()
    local step = Config.TILE_SIZE * scale
    return floor(Viewport.WIDTH / 2 + (tx - game.lastCameraX) * step),
        floor(Viewport.HEIGHT / 2 + (ty - game.lastCameraY) * step)
end

local function brackets(cx, cy, half, inset, arm, thick, color, alpha)
    local g = love.graphics
    g.setColor(color[1], color[2], color[3], alpha)
    local l, r = cx - half + inset, cx + half - inset
    local t, b = cy - half + inset, cy + half - inset
    g.rectangle('fill', l, t, arm, thick)
    g.rectangle('fill', l, t, thick, arm)
    g.rectangle('fill', r - arm, t, arm, thick)
    g.rectangle('fill', r - thick, t, thick, arm)
    g.rectangle('fill', l, b - thick, arm, thick)
    g.rectangle('fill', l, b - arm, thick, arm)
    g.rectangle('fill', r - arm, b - thick, arm, thick)
    g.rectangle('fill', r - thick, b - arm, thick, arm)
end

-- Pure graphic feedback: hover brackets make clickable ground obvious, a
-- click leaves a pulsing target at its tile, and red brackets mark a blocked
-- destination. No textual move labels or tooltips are drawn.
function View.drawMoveHints(game, mouseX, mouseY, pointerBlocked)
    if not game or not game.story or game.story.panel then return end
    if game.inventoryVisible or (game.characterModal and game.characterModal:isOpen()) then return end
    if game.gameState and game.gameState ~= 'playing' then return end
    if game.storyIntro and game.storyIntro.phase ~= 'ready' then return end
    if Layout.aiming(game) then return end
    if not game.lastCameraX or not game.lastCameraY then return end
    local input = game.inputSystem
    if not input then return end
    local playerId = game.getPlayerId and game:getPlayerId()
    if not playerId then return end

    local g = love.graphics
    g.push('all')
    local marker = input.moveMarker
    if marker then
        local cx, cy = tileScreenCenter(game, marker.x, marker.y)
        local life = marker.life or 1
        local fade = math.max(0, math.min(1, (marker.ttl or 0) / life))
        local age = marker.age or 0
        if marker.kind == 'blocked' then
            brackets(cx, cy, 34, 6, 15, 4, P.danger, 0.88 * fade)
            g.setColor(P.danger[1], P.danger[2], P.danger[3], 0.72 * fade)
            g.setLineWidth(3)
            g.circle('line', cx, cy, 9)
            g.setLineWidth(1)
        else
            local pulse = 0.5 + 0.5 * math.sin(age * 10)
            brackets(cx, cy, 34 + 3 * pulse, 5, 16, 4, P.focus, math.min(1, fade * 1.8))
            g.setColor(P.focus[1], P.focus[2], P.focus[3], 0.92 * fade)
            g.circle('fill', cx, cy, 5)
            local ripple = (age * 1.5) % 1
            g.setLineWidth(3)
            g.setColor(P.brassHi[1], P.brassHi[2], P.brassHi[3], (1 - ripple) * 0.55 * fade)
            g.circle('line', cx, cy, 10 + ripple * 27)
            g.setLineWidth(1)
        end
    end

    local hovered = game.hoveredTile
    if hovered and not pointerBlocked and mouseX and mouseY
        and not (marker and marker.x == hovered.x and marker.y == hovered.y) then
        local overUi = Layout.hitTest(game, mouseX, mouseY) ~= nil
            or Layout2K.hitTest(mouseX, mouseY, 'hud') ~= nil
            or View.pickObject(game, mouseX, mouseY) ~= nil
            or (mouseX >= 8 and mouseX <= 594 and mouseY >= 10 and mouseY <= 332)
        if not overUi and input.canMoveTo
            and input:canMoveTo(hovered.x, hovered.y, playerId) then
            local cx, cy = tileScreenCenter(game, hovered.x, hovered.y)
            local pulse = 0.5 + 0.5 * math.sin((game.storyClock or 0) * 6)
            g.setColor(P.brassHi[1], P.brassHi[2], P.brassHi[3], 0.07 + 0.05 * pulse)
            g.rectangle('fill', cx - 35, cy - 35, 70, 70)
            brackets(cx, cy, 35, 4, 15, 4, P.focus, 0.58 + 0.32 * pulse)
        end
    end
    g.pop()
end

-- Colored outline around the actual doorway texture when the pointer is over
-- any enter/exit entrance. Drawn in logical screen space above the world.
function View.drawDoorwayHighlight(game, mouseX, mouseY, pointerBlocked)
    if pointerBlocked or not mouseX or not mouseY then return false end
    if not game or not game.story or not game.storyScene then return false end
    if game.story.panel or game.inventoryVisible then return false end
    if game.characterModal and game.characterModal:isOpen() then return false end
    if game.gameState and game.gameState ~= 'playing' then return false end
    if game.storyIntro and game.storyIntro.phase ~= 'ready' then return false end
    if Layout.aiming(game) then return false end
    if not game.lastCameraX or not game.lastCameraY then return false end
    local fog = game:getSystem('FogOfWar')
    for _, obj in ipairs(game.storyScene.objects or {}) do
        if not obj.hidden and isEntranceObject(game, obj) then
            local r = doorwayRect(game, obj)
            if r and mouseX >= r.x and mouseX < r.x + r.w
                and mouseY >= r.y and mouseY < r.y + r.h then
                if fog and fog.isVisible and not fog:isVisible(obj.x, obj.y) then
                    return false
                end
                local g = love.graphics
                local pulse = 0.5 + 0.5 * math.sin((game.storyClock or 0) * 5)
                g.push('all')
                g.setLineWidth(8)
                g.setColor(0.01, 0.02, 0.04, 0.9)
                g.rectangle('line', r.x, r.y, r.w, r.h, 8, 8)
                g.setLineWidth(3)
                g.setColor(P.focus[1], P.focus[2], P.focus[3], 0.82 + 0.18 * pulse)
                g.rectangle('line', r.x, r.y, r.w, r.h, 8, 8)
                g.pop()
                return true
            end
        end
    end
    return false
end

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
        hover = index or hit, mx = mx, my = my}
    g.push('all')
    if panel then
        local draw = views[panel.kind]
        fill(0, 0, 2560, 1440, P.void, panel.worldSite and 1 or draw and 0.90 or 0.09)
        if draw then draw(v) else conversation(v) end
    else
        hud(v)
    end
    g.pop()
end

return View
