local Skin = require('src.ui.skin')
local Layout = require('src.ui.story_layout')
local Viewport = require('src.ui.viewport')
local Layout2K = require('src.ui.layout_2k')
local Config = require('src.config')
local RothenforstInteriors = require('src.story.rothenforst_interiors')
local P = Skin.PAL
local ObjectView = {}
local floor = math.floor
local art = Skin.drawArt

local function labelsEnabled(game)
    local area = game.story.area
    return game.currentMapType == 'overworld' or area == 'village' or area == 'church'
        or RothenforstInteriors.isInterior(area)
        or (game.storyScene and game.storyScene.objectLabels == true)
end

local function objectPlate(game, obj, includeStatic, isVisible)
    if obj.hidden or not labelsEnabled(game) then return end
    if not obj.interactive
        and not (includeStatic and obj.staticLabel and obj.label) then return end
    if obj.art == 'fire' then return end
    if isVisible == false or not obj.label then return end

    local x = floor(1280 + (obj.x - game.lastCameraX) * 80)
    local y = floor(720 + (obj.y - game.lastCameraY) * 80) - 103
    local w = Skin.getFont(21):getWidth(obj.label) + 36
    -- No tag over a player's head, the console, or the clock and objectives.
    if math.abs(x - 1280) <= (w + 80) / 2 and math.abs(y - 700) <= 83 then return end
    if y < 10 or y >= 1278 or x <= w / 2 or x >= 2560 - w / 2 then return end
    if x - w / 2 < 590 and y <= 470 then return end
    return {x = floor(x - w / 2), y = y - 8, w = w, h = 45}
end

local function visible(game, obj)
    if game.currentMapType ~= 'overworld' and game.story.area == 'village'
        and not (game.storyScene and game.storyScene.objectLabels) then return true end
    local fog = game.getSystem and game:getSystem('FogOfWar')
    if not fog then return true end
    if fog.isVisible then return fog:isVisible(obj.x, obj.y) end
    return not fog.getFogAlpha or fog:getFogAlpha(obj.x, obj.y) < 1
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

ObjectView.doorwayRect = doorwayRect

local function pointInObject(game, obj, x, y)
    if not x or not y or not game.lastCameraX or not game.lastCameraY then return false end
    if not obj.interactive then return false end
    local doorway = doorwayRect(game, obj)
    if doorway then return Layout.contains(doorway, x, y) end
    local cx = floor(1280 + (obj.x - game.lastCameraX) * 80)
    local cy = floor(720 + (obj.y - game.lastCameraY) * 80)
    local pick = obj.visual and obj.visual.pick
    if pick then
        return x >= cx + pick.x and x < cx + pick.x + pick.w
            and y >= cy + pick.y and y < cy + pick.y + pick.h
    end
    return false
end

function ObjectView.pickObject(game, x, y)
    if not game.storyScene or not game.lastCameraX or not game.lastCameraY or Layout.aiming(game) then return end
    for _, obj in ipairs(game.storyScene.objects) do
        if obj.interactive and not obj.hidden and visible(game, obj) then
            if Layout.contains(objectPlate(game, obj, false, true), x, y) then return obj.id end
            if pointInObject(game, obj, x, y) then return obj.id end
        end
    end
end

function ObjectView.drawNameplates(game, mx, my)
    if not labelsEnabled(game) or not game.lastCameraX or not game.storyScene then return end
    if game.story.area == 'church' then
        local map, fog = game:getSystem('MapRenderer'), game:getSystem('FogOfWar')
        local exit = map and map.exitPos
        if exit and (not fog or fog:isVisible(exit.x, exit.y)) then
            local x = floor(1280 + (exit.x - game.lastCameraX) * 80)
            local y = floor(720 + (exit.y - game.lastCameraY) * 80) + 114
            if y < 1260 then
                Skin.drawSoftPlate(x - 84, y - 13, 168, 54, 0.95)
                Skin.text(love.graphics, '林地出口', x - 84, y, 168, 22, P.brassHi, 'center', true)
            end
        end
    end
    for _, obj in ipairs(game.storyScene.objects) do
        local isVisible = not obj.hidden and (obj.interactive or (obj.staticLabel and obj.label))
            and visible(game, obj)
        local r = objectPlate(game, obj, true, isVisible)
        if r then
            local interactive = obj.interactive == true
            local close = interactive and game.storyFocus and game.storyFocus.id == obj.id
            local hover = interactive
                and (Layout.contains(r, mx, my) or pointInObject(game, obj, mx, my))
            Skin.drawSoftPlate(r.x, r.y, r.w, r.h, hover and 1 or (interactive and 0.81 or 0.62))
            if hover or close then art('dart', r.x - 17, r.y + 6, 1) end
            Skin.text(love.graphics, obj.label, r.x, r.y + 10, r.w, 21,
                (hover or close) and P.focus or (interactive and P.text or P.brassHi),
                'center', true)
        end
    end
end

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

-- Hover brackets mark walkable ground; clicks leave a fading target and
-- blocked destinations are red. The overlay never labels a move.
function ObjectView.drawMoveHints(game, mouseX, mouseY, pointerBlocked)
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
            or ObjectView.pickObject(game, mouseX, mouseY) ~= nil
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
function ObjectView.drawDoorwayHighlight(game, mouseX, mouseY, pointerBlocked)
    if pointerBlocked or not mouseX or not mouseY then return false end
    if not game or not game.story or not game.storyScene then return false end
    if game.story.panel or game.inventoryVisible then return false end
    if game.characterModal and game.characterModal:isOpen() then return false end
    if game.gameState and game.gameState ~= 'playing' then return false end
    if game.storyIntro and game.storyIntro.phase ~= 'ready' then return false end
    if Layout.aiming(game) then return false end
    if not game.lastCameraX or not game.lastCameraY then return false end
    local fog = game.getSystem and game:getSystem('FogOfWar')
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

return ObjectView
