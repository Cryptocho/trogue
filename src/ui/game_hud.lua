-- Native 2560×1440 HUD. All coordinates, including the focus marks and
-- contextual panels, are in screen pixels after the world transform is popped.
local Layout = require("src.ui.layout_2k")
local Skin = require("src.ui.skin")
local Names = require("src.ui.names")
local Viewport = require("src.ui.viewport")
local Ability = require("src.data.definitions.ability")
local Items = require("src.data.definitions.item")
local P, text = Skin.PAL, Skin.text

local GameHUD = {
    BUFF_ICONS = Names.BUFF_ICONS,
    HOTBAR_IDS = {"basic_attack", "gs_step_slash", "gs_heavy_cleave", "gs_stance", "gs_wolf_leap"},
    SKILLS = {},
}
for id, icon in pairs(Names.SKILL_ICONS) do
    GameHUD.SKILLS[id] = {label = Names.SKILL[id], icon = icon}
end

local function fill(g, x, y, w, h, color, alpha)
    if w <= 0 or h <= 0 then return end
    g.setColor(color[1], color[2], color[3], alpha or 1)
    g.rectangle("fill", x, y, w, h)
end

local function fraction(current, maximum)
    return math.max(0, math.min(1, (current or 0) / math.max(maximum or 1, 1)))
end

local function bar(g, box, current, maximum, color, background, label)
    local x, y, w, h = box.x, box.y, box.w, box.h
    local amount = math.floor((w - 4) * fraction(current, maximum) + 0.5)
    fill(g, x, y, w, h, P.outline)
    fill(g, x + 2, y + 2, w - 4, h - 4, background)
    fill(g, x + 2, y + 2, amount, h - 4, color)
    fill(g, x + 2, y + 2, amount, 2, P.text, 0.36)
    fill(g, x + 2, y + h - 5, amount, 3, P.outline, 0.32)
    if label then
        text(g, string.format("%s  %d / %d", label, current or 0, maximum or 0),
            x, y + 5, w, 21, P.text, "center", true)
    end
end

local function drawLog(g, feedback)
    if not feedback or not feedback.getLog then return end
    local records = {}
    for _, entry in ipairs(feedback:getLog()) do
        local last = records[#records]
        if last and entry.text and last.text == entry.text and entry.time == last.time then
            last.count = (last.count or 1) + 1
        else
            records[#records + 1] = {text = entry.text or entry.message, color = entry.color, time = entry.time}
        end
    end
    local box = Layout.LOG
    local count = math.min(Layout.LOG_LINES, #records)
    if count == 0 then return end
    local height = count * Layout.LOG_LINE_H + 16
    local top = box.y + box.h - height
    Skin.drawSoftPlate(box.x, top, box.w, height, 0.78)
    local font = Skin.getFont(21)
    for i = 1, count do
        local record = records[#records - count + i]
        local c = record.color or P.text
        local suffix = record.count and (" ×" .. record.count) or ""
        local value = Skin.fit(font, (record.text or "") .. suffix, box.w - 40)
        -- Older lines recede into the margin rather than competing with the hit.
        local ink = {c[1] * 0.84 + 0.08, c[2] * 0.84 + 0.08, c[3] * 0.84 + 0.08,
            0.99 - (count - i) * 0.06}
        text(g, value, box.x + 20, top + 14 + (i - 1) * Layout.LOG_LINE_H,
            box.w - 40, 21, ink, "left", true)
    end
end

local function drawObjective(g, game)
    local box = Layout.OBJECTIVE
    local church = game.currentMapType == "church"
    local village = game.currentMapType == "village"
    local location = church and "教堂" or (village and "索尔比" or "森林")
    local goal = church and "走向出口，返回森林" or (village and "在篝火旁稍作休整" or
        (game.bossDefeated and "蓝狼已伏，继续探索" or
        (game.visibleBoss and "击败狂怒蓝狼" or "追踪林中的狂怒蓝狼")))
    Skin.drawSoftPlate(box.x, box.y, 336, box.h, 0.64)
    text(g, location, box.x + 18, box.y + 12, 100, 20, P.brassHi, "left", true)
    text(g, goal, box.x + 18, box.y + 44, box.w - 36, 24, P.text, "left", true)
end

local function drawStatusList(g, active, x, y, w)
    for i, entry in ipairs(active) do
        local col, row = (i - 1) % 2, math.floor((i - 1) / 2)
        local sx, sy = x + col * (w / 2), y + row * 41
        if entry.icon then Skin.icon("overhead/" .. entry.icon, sx, sy, 2) end
        local suffix = entry.permanent and "常驻" or entry.duration .. " 回合"
        text(g, entry.name, sx + 42, sy + 5, 112, 21, P.text)
        text(g, suffix, sx + 140, sy + 6, w / 2 - 158, 20, P.brassHi, "right")
    end
end

local function drawBoss(g, world, id)
    local stats = world:getComponent(id, "Stats") or {}
    local current, maximum = stats.current or {}, stats.max or {}
    local box = Layout.BOSS
    local x, y, w = box.x, box.y, box.w
    Skin.drawSoftPlate(x, y, w, box.h, 1)
    Skin.drawArt("boss", x + 10, y + 6)
    text(g, Names.actor("mad_blue_wolf"), x + 86, y + 10, 170, 28, P.text, "left", true)
    text(g, string.format("%d / %d", current.hp or 0, maximum.hp or 1), x + w - 192,
        y + 12, 168, 24, P.text, "right", true)
    local active = Names.statuses(world:getComponent(id, "Buffs"))
    for i = 1, math.min(#active, 4) do
        local entry, sx = active[i], x + 234 + (i - 1) * 92
        if entry.icon then Skin.icon("overhead/" .. entry.icon, sx, y + 8, 2) end
        text(g, entry.duration, sx + 35, y + 13, 54, 20, P.brassHi)
    end
    if #active > 4 then text(g, "+" .. (#active - 4), x + 606, y + 13, 58, 20, P.brassHi) end
    bar(g, {x = x + 86, y = y + 48, w = w - 108, h = 16}, current.hp, maximum.hp,
        P.hp, P.hpBg)
end

local function drawInspect(g, game, playerId)
    local entity = game.hoveredEntity
    local id = entity and entity.id
    if id == playerId then return end
    local world, box = game.world, Layout.INSPECT
    if not id then
        local tile = game.hoveredTile
        local map = tile and world.getSystem and world:getSystem("MapRenderer")
        local gate, label, hint
        local function onGate(pos)
            return pos and tile.x == pos.x and tile.y == pos.y
        end
        if map and tile then
            if map.isVillageMap then
                if onGate(map.exitPos) then
                    gate, label, hint = map.exitPos, "通往森林的小路", "走到灯下，返回森林。"
                end
            elseif map.isChurchMap then
                if onGate(map.exitPos) then
                    gate, label, hint = map.exitPos, "教堂出口", "走到灯下，返回森林。"
                end
            elseif onGate(map.villageEntrancePos) then
                gate, label, hint = map.villageEntrancePos, "通往索尔比的小路", "走到灯下，前往索尔比。"
            elseif onGate(map.entrancePos) then
                gate, label, hint = map.entrancePos, "教堂入口", "走到灯下，进入教堂。"
            end
        end
        if gate then
            Skin.drawPanel(box.x, box.y, box.w, 112)
            text(g, label, box.x + 24, box.y + 19, box.w - 48, 26, P.brassHi)
            text(g, hint, box.x + 24, box.y + 62, box.w - 48, 21, P.text)
        end
        return
    end
    local item = world:getComponent(id, "InventoryItem")
    local x, y, w = box.x + 24, box.y + 22, box.w - 48
    if item then
        local def = Items.builtin[item.itemId]
        if not def then return end
        Skin.drawPanel(box.x, box.y, box.w, 160)
        Skin.icon("item_" .. item.itemId .. ".png", x, y + 14, 2)
        text(g, Names.item(item.itemId), x + 84, y, 300, 26, P.text)
        text(g, Names.RARITY[def.rarity] or "物品", x, y + 4, w, 21, P.brassHi, "right")
        text(g, Names.itemInfo(def), x + 84, y + 43, w - 84, 21, P.text)
        text(g, "走到物品所在格，按 P 拾取", x + 84, y + 86, w - 84, 20, P.textDim)
        return
    end
    local npc = world:getComponent(id, "Npc")
    if npc then
        Skin.drawPanel(box.x, box.y, box.w, 112)
        text(g, npc.name or "村民", x, y, 228, 26, P.text)
        text(g, "索尔比", x + 200, y + 3, w - 200, 22, P.brassHi, "right")
        text(g, npc.title or "篝火旁的幸存者", x, y + 44, w, 21, P.text)
        return
    end
    local actor = world:getComponent(id, "Actor")
    if not actor or not world:getComponent(id, "Stats") then return end
    local active = Names.statuses(world:getComponent(id, "Buffs"))
    local stats = Names.combatStats(world, id, game.weaponSystem)
    local boss = actor.isBoss or (game.visibleBoss and game.visibleBoss.id == id)
    Skin.drawPanel(box.x, box.y, box.w, 136 + math.ceil(#active / 2) * 41)
    text(g, Names.actor(actor.prototypeId), x, y, 228, 26, P.text)
    text(g, boss and "首领" or "生命  " .. stats.hp, x + 220, y + 3, w - 220, 22, P.brassHi, "right")
    fill(g, x, y + 44, w, 2, P.brass, 0.72)
    -- Enemy attacks may use a fixed effect instead of Strike. State weapon
    -- power explicitly rather than promising that every hit deals this much.
    local power = tostring(stats.weaponBase) ..
        (stats.weaponBonus ~= 0 and string.format(" %+d", stats.weaponBonus) or "")
    text(g, string.format("武器威力  %s　　防御  %d　　闪避  %d", power, stats.defense, stats.dodge),
        x, y + 64, w, 22, P.text)
    drawStatusList(g, active, x, y + 98, w)
end

local function drawStatusArea(g, active, mx, my)
    local box = Layout.STATUS
    if #active == 0 then
        text(g, "空格　等待一回合", box.x + 20, box.y + 17, box.w - 40, 21, P.text)
        text(g, "P　　  拾取脚下物品", box.x + 20, box.y + 53, box.w - 40, 20, P.textDim)
        return
    end
    local total = math.min(#active, Layout.STATUS_MAX)
    local hover
    for i = 1, total do
        local rect, entry = Layout.statusSlot(i), active[i]
        local x, y = rect.x - 4, rect.y - 4
        Skin.drawCell(x, y, Layout.CELL)
        if not Skin.icon(entry.icon, rect.x, rect.y) then
            text(g, entry.name, x, y + 24, Layout.CELL, 20, P.text, "center")
        end
        text(g, entry.duration, x, Layout.HOTBAR_LABEL.y, Layout.CELL, 20, P.brassHi, "center")
        if mx >= x and mx < x + Layout.CELL and my >= box.y and my < box.y + box.h then
            Skin.drawFocusRing(x, y, Layout.CELL, "hover")
            hover = entry
        end
    end
    local extra = #active - total
    if extra > 0 then
        local rect = Layout.statusSlot(total + 1)
        text(g, "+" .. extra, rect.x, rect.y + 18, rect.w, 24, P.brassHi, "center")
    end
    if not Layout.inside(box, mx, my) then return end
    local hint = Layout.SKILL_HINT
    local h = 102 + math.ceil(#active / 2) * 41
    local x, y = hint.x, hint.y + hint.h - h
    Skin.drawPanel(x, y, hint.w, h)
    text(g, hover and hover.name or "当前状态", x + 22, y + 18, 160, 24, P.brassHi)
    if hover and hover.stacks > 1 then
        text(g, hover.stacks .. " 层", x + 20, y + 20, hint.w - 40, 20, P.brassHi, "right")
    end
    text(g, hover and Names.BUFF_DESC[hover.id] or "剩余回合与常驻效果", x + 22, y + 52, hint.w - 44, 20, P.text)
    drawStatusList(g, active, x + 22, y + 85, hint.w - 44)
end

local function drawSkillHint(g, id, index, unlocked, cooldown)
    local b = Layout.SKILL_HINT
    local def = Ability.builtin[id]
    if not def then return end
    local cost = def.cost and def.cost.energy or 0
    local note = not unlocked and "尚未解锁 · 按 K 查看" or
        (cooldown > 0 and ("还需 " .. cooldown .. " 回合") or ("快捷键 " .. index))
    Skin.drawPanel(b.x, b.y, b.w, b.h)
    text(g, Names.SKILL[id], b.x + 26, b.y + 22, 230, 26, P.text)
    text(g, note, b.x + 236, b.y + 26, b.w - 262, 20, P.brassHi, "right")
    text(g, string.format("精力 %d　冷却 %d 回合", cost, def.cooldown or 0),
        b.x + 26, b.y + 69, b.w - 52, 21, P.info)
    for n, line in ipairs(Names.SKILL_DESC[id]) do
        text(g, line, b.x + 26, b.y + 111 + (n - 1) * 32, b.w - 52, 21, P.text)
    end
end

local function drawHotbar(g, game, ability, playerId, mx, my)
    local selected = game.inputSystem and game.inputSystem:getPendingAbility() or game.selectedAbility
    for index = 1, 5 do
        local id = (ability.hotbar or GameHUD.HOTBAR_IDS)[index]
        local skill = GameHUD.SKILLS[id]
        local slot = Layout.hotbarSlot(index)
        local unlocked = ability.abilities and ability.abilities[id] == true
        local info = unlocked and game.ruleEngine and game.ruleEngine:getAbilityInfo(playerId, id) or nil
        local cd = (info and info.currentCooldown) or (ability.cooldowns and ability.cooldowns[id]) or 0
        local hovered = Layout.inside(slot, mx, my)
        local active = id and selected == id
        Skin.drawCell(slot.x, slot.y, slot.w)
        if skill then
            Skin.icon(skill.icon, slot.x + 4, slot.y + 4, 2, unlocked and 1 or 0.43)
            if not unlocked then
                fill(g, slot.x + 38, slot.y + 38, 30, 30, P.outline, 0.85)
                Skin.drawArt("lock", slot.x + 36, slot.y + 36)
            elseif cd > 0 then
                local duration = math.max(1, (Ability.builtin[id] or {}).cooldown or 1)
                fill(g, slot.x + 4, slot.y + 4, 64, 64, P.outline, 0.56)
                fill(g, slot.x + 6, slot.y + 62, math.floor(60 * fraction(cd, duration)), 4, P.brassHi)
                text(g, tostring(cd), slot.x, slot.y + 21, slot.w, 28, P.text, "center", true)
            elseif info and not info.canUse then
                fill(g, slot.x + 4, slot.y + 4, 64, 64, P.danger, 0.15)
            end
            if active or hovered then Skin.drawFocusRing(slot.x, slot.y, slot.w, active and "cursor" or "hover") end
            if hovered then drawSkillHint(g, id, index, unlocked, cd) end
        end
        text(g, tostring(index), slot.x, Layout.HOTBAR_LABEL.y, slot.w, 20,
            (active or hovered) and P.focus or P.textDim, "center")
    end
end

local function drawConsole(g, game, id, mx, my)
    local box = Layout.CONSOLE
    Skin.drawPanel(box.x, box.y, box.w, box.h)
    local stats = game.world:getComponent(id, "Stats") or {}
    local player = game.world:getComponent(id, "Player") or {}
    local ability = game.world:getComponent(id, "Ability") or {}
    local current, maximum = stats.current or {}, stats.max or {}
    local turns = game.turnSystem and game.turnSystem.turnCount or game.turnCount or 1
    local points = (player.attributePoints or 0) + (player.skillPoints or 0)
    local badge = Layout.BADGE
    text(g, "Lv." .. (player.level or 1), badge.x + 4, badge.y + 8, 82, 24, P.text)
    text(g, "[K] 角色", badge.x, badge.y + 10, badge.w, 20, points > 0 and P.focus or P.textDim, "right")
    text(g, "回合 " .. turns, badge.x + 4, badge.y + 48, badge.w, 20, P.textDim)
    if points > 0 then
        text(g, "+" .. points .. " 点", badge.x, badge.y + 48, badge.w, 20, P.focus, "right")
    end
    bar(g, Layout.HP_BAR, current.hp, maximum.hp, P.hp, P.hpBg, "生命")
    bar(g, Layout.MP_BAR, current.energy, maximum.energy, P.mp, P.mpBg, "精力")
    drawHotbar(g, game, ability, id, mx, my)
    drawStatusArea(g, Names.statuses(game.world:getComponent(id, "Buffs")), mx, my)
    local bag = Layout.BAG_HINT
    Skin.drawArt("satchel", bag.x + 34, bag.y - 6)
    text(g, "[I] 背包", bag.x, bag.y + 56, bag.w, 20, P.textDim, "center")
    for _, x in ipairs({758, 1070, 1488, 1824}) do
        fill(g, x, box.y + 20, 2, box.h - 40, P.brass, 0.6)
    end
end

local function drawRunEnd(g, game)
    -- EntityDied can finish a run after the update that publishes runSummary.
    -- Read the frozen snapshot on the first presented frame as well.
    local b = Layout.END_CARD
    local s = (game.runLifecycle and game.runLifecycle:getTerminalSnapshot()) or game.runSummary or {}
    local won = game.gameState == "victory"
    fill(g, 0, 0, Layout.W, Layout.H, P.void, 0.72)
    Skin.drawPanel(b.x, b.y, b.w, b.h)
    Skin.drawArt(game.gameState, b.x + 8, b.y + 8)
    fill(g, b.x + 8, b.y + 240, b.w - 16, 2, P.brass)
    text(g, won and "狂怒蓝狼已倒下" or "你倒在了林间", b.x, b.y + 268, b.w, 40,
        won and P.brassHi or P.text, "center")
    local rows = {{"存活回合", s.turnsSurvived or game.turnCount or 0},
        {"达到等级", s.levelReached or game.levelReached or 1},
        {"击败敌人", s.enemiesSlain or game.enemiesKilled or 0}}
    for i, row in ipairs(rows) do
        local x = b.x + 76 + (i - 1) * 232
        text(g, row[1], x, b.y + 346, 232, 21, P.textDim, "center")
        text(g, row[2], x, b.y + 380, 232, 28, P.text, "center")
    end
    fill(g, b.x + 60, b.y + 435, b.w - 120, 2, P.bevel)
    text(g, won and "[Enter] 继续探索　　　 [R] 重新开始" or "按 [R] 重新开始",
        b.x, b.y + 460, b.w, 23, P.brassHi, "center")
end

local function draw(game)
    local g = love and love.graphics
    if not g or not game or not game.world then return false end
    -- The player can already be despawned when the death frame is presented.
    if game.gameState == "victory" or game.gameState == "gameover" then
        drawRunEnd(g, game)
        return true
    end
    local players = game.world:query({"Player", "Position"})
    local id = players[1] and (players[1].id or players[1].entityId)
    if not id then return false end
    local mx, my = -1, -1
    local modal = game.inventoryVisible or (game.characterModal and game.characterModal:isOpen())
    if not modal and love.mouse and love.mouse.getPosition then
        local mouseX, mouseY = love.mouse.getPosition()
        mx, my = Viewport.mouseToLogical(mouseX, mouseY, love.graphics)
        if not mx then mx, my = -1, -1 end
    end
    drawObjective(g, game)
    drawLog(g, game.combatFeedback)
    if game.visibleBoss then drawBoss(g, game.world, game.visibleBoss.id) end
    if not modal then drawInspect(g, game, id) end
    drawConsole(g, game, id, mx, my)
    return true
end

GameHUD.draw = draw
function GameHUD.create()
    return {draw = function(_, game) return draw(game) end}
end

function GameHUD.getLayoutBounds()
    return {scale = Layout.UI_ART, console = Layout.CONSOLE, status = Layout.STATUS,
        vitals = Layout.VITALS, hotbar = Layout.HOTBAR, badge = Layout.BADGE, boss = Layout.BOSS,
        objective = Layout.OBJECTIVE, log = Layout.LOG, inspect = Layout.INSPECT,
        dock = Layout.DOCK, runEnd = Layout.END_CARD}
end

return GameHUD
