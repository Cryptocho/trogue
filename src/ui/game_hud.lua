-- Native 2560×1440 HUD. All coordinates, including the focus marks and
-- contextual panels, are in screen pixels after the world transform is popped.
local Layout = require("src.ui.layout_2k")
local Skin = require("src.ui.skin")
local Names = require("src.ui.names")
local Content = require("src.core.content")
local Presentation = require("src.ui.content_presentation")
local Viewport = require("src.ui.viewport")
local Ability = require("src.data.definitions.ability")
local Items = require("src.data.definitions.item")
local LimbDamage = require("src.components.limb_damage")
local Hostility = require("src.core.hostility")
local P, text = Skin.PAL, Skin.text

local GameHUD = {BUFF_ICONS = Names.BUFF_ICONS}
local HOTBAR_INDICATORS = Presentation.collect(Content.get().plugins, "hotbarIndicators")

local function abilityDefinition(engine, id)
    local runtime = engine and engine.getAbilityDef and engine:getAbilityDef(id)
    return runtime or Ability.builtin[id]
end

local function fill(g, x, y, w, h, color, alpha)
    if w <= 0 or h <= 0 then return end
    g.setColor(color[1], color[2], color[3], alpha or 1)
    g.rectangle("fill", x, y, w, h)
end

local function fraction(current, maximum)
    return math.max(0, math.min(1, (current or 0) / math.max(maximum or 1, 1)))
end

local function bar(g, box, current, maximum, track, label)
    local x, y, w, h = box.x, box.y, box.w, box.h
    local amount = math.floor(w * fraction(current, maximum) + 0.5)
    if not Skin.drawMeter(track, x, y, amount) then
        fill(g, x, y, w, h, P.outline)
        fill(g, x, y, amount, h, track == "life" and P.hp or P.mp)
    end
    text(g, string.format("%s  %d / %d", label, current or 0, maximum or 0),
        x, y + 5, w, 21, P.text, "center", true)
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
    Skin.drawSoftPlate(box.x - 20, top - 14, box.w + 24, height + 24, 0.76)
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
    local area = Content.get().areas[game.currentMapType]
    local location = (area and area.name) or (church and "教堂" or (village and "索尔比" or "森林"))
    local bossId = game.visibleBoss and (game.visibleBoss.id or game.visibleBoss.entity)
    local bossActor = bossId and game.world:getComponent(bossId, "Actor") or game.storyVictoryActor
    local bossName = bossActor and Names.actorLabel(bossActor)
        or (game.visibleBoss and game.visibleBoss.name) or "首领"
    local goal = church and "走向出口，返回森林" or (village and "在篝火旁稍作休整" or
        (game.bossDefeated and bossName .. "已伏，继续探索" or
        (game.visibleBoss and "击败" .. bossName or "追踪首领")))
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
        local label = entry.name .. (entry.stacks > 1 and " ×" .. entry.stacks or "")
        text(g, label, sx + 42, sy + 5, 112, 21, P.text)
        text(g, suffix, sx + 140, sy + 6, w / 2 - 158, 20, P.brassHi, "right")
    end
end

local function drawBoss(g, world, id, visibleBoss)
    local actor = world:getComponent(id, "Actor")
    local stats = world:getComponent(id, "Stats") or {}
    local current, maximum = stats.current or {}, stats.max or {}
    local box = Layout.BOSS
    local x, y, w = box.x, box.y, box.w
    Skin.drawSoftPlate(x, y, w, box.h, 0.92)
    if actor and actor.bossEmblem then Skin.drawArt(actor.bossEmblem, x + 10, y + 6) end
    text(g, actor and Names.actorLabel(actor) or (visibleBoss and visibleBoss.name) or "首领",
        x + 86, y + 10, 170, 28, P.text, "left", true)
    text(g, string.format("%d / %d", current.hp or 0, maximum.hp or 1), x + w - 192,
        y + 12, 168, 24, P.text, "right", true)
    local active = Names.statuses(world:getComponent(id, "Buffs"))
    for i = 1, math.min(#active, 4) do
        local entry, sx = active[i], x + 234 + (i - 1) * 92
        if entry.icon then Skin.icon("overhead/" .. entry.icon, sx, y + 8, 2) end
        text(g, entry.duration, sx + 35, y + 13, 54, 20, P.brassHi)
    end
    if #active > 4 then text(g, "+" .. (#active - 4), x + 606, y + 13, 58, 20, P.brassHi) end
    local amount = math.floor(688 * fraction(current.hp, maximum.hp) + 0.5)
    fill(g, x + 88, y + 46, 688, 18, P.hpBg)
    fill(g, x + 88, y + 46, amount, 18, P.hp)
    Skin.drawArt("fang", x + 86, y + 43, 1)
end

local function marginalia(x, y, w, h)
    Skin.drawSoftPlate(x - 8, y - 16, w + 30, h + 34, 0.91)
    Skin.drawArt("pine", x - 8, y - 32, 1, 0.74)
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
            marginalia(box.x, box.y, box.w, 112)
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
        marginalia(box.x, box.y, box.w, 160)
        Skin.icon("item_" .. item.itemId .. ".png", x, y + 14, 2)
        text(g, Names.item(item.itemId), x + 84, y, 300, 26, P.text)
        text(g, Names.RARITY[def.rarity] or "物品", x, y + 4, w, 21, P.brassHi, "right")
        text(g, Names.itemInfo(def), x + 84, y + 43, w - 84, 21, P.text)
        text(g, "走到物品所在格，按 P 拾取", x + 84, y + 86, w - 84, 20, P.textDim)
        return
    end
    local npc = world:getComponent(id, "Npc")
    if npc then
        marginalia(box.x, box.y, box.w, 112)
        text(g, npc.name or "村民", x, y, 228, 26, P.text)
        text(g, "索尔比", x + 200, y + 3, w - 200, 22, P.brassHi, "right")
        text(g, npc.title or "篝火旁的幸存者", x, y + 44, w, 21, P.text)
        return
    end
    local actor = world:getComponent(id, "Actor")
    if not actor or not world:getComponent(id, "Stats") then return end
    if world:getComponent(id, "Neutral") and not Hostility.isHostileActor(world, id) then
        local storyObject = world:getComponent(id, "StoryObject")
        local displayName = actor.displayName
        if type(displayName) ~= "string" or displayName == "" then
            displayName = storyObject and storyObject.id
                or Names.ACTOR[actor.prototypeId] or "居民"
        end
        local object
        if storyObject and game.storyScene then
            for _, candidate in ipairs(game.storyScene.objects or {}) do
                if candidate.id == storyObject.id then object = candidate; break end
            end
        end
        marginalia(box.x, box.y, box.w, 112)
        text(g, displayName, x, y, 228, 26, P.text)
        text(g, "中立", x + 200, y + 3, w - 200, 22, P.brassHi, "right")
        text(g, object and object.interactive and "可交谈" or "不会主动攻击",
            x, y + 44, w, 21, P.text)
        return
    end
    local active = Names.statuses(world:getComponent(id, "Buffs"))
    local stats = Names.combatStats(world, id, game.weaponSystem)
    local boss = actor.isBoss or (game.visibleBoss and game.visibleBoss.id == id)
    local limbs, injured = world:getComponent(id, "LimbDamage"), {}
    if limbs then
        for _, part in ipairs(LimbDamage.parts) do
            local state = limbs.parts[part]
            if state and state.crippled then injured[#injured + 1] = Names.LIMB[part] end
        end
    end
    marginalia(box.x, box.y, box.w, 136 + math.ceil(#active / 2) * 41 + (#injured > 0 and 36 or 0))
    text(g, Names.actorLabel(actor),
        x, y, 228, 26, P.text)
    text(g, boss and "首领" or "生命  " .. stats.hp, x + 220, y + 3, w - 220, 22, P.brassHi, "right")
    Skin.drawArt("sprig", x, y + 31, 1, 0.60)
    -- Enemy attacks may use a fixed effect instead of Strike. State weapon
    -- power explicitly rather than promising that every hit deals this much.
    local power = tostring(stats.weaponBase) ..
        (stats.weaponBonus ~= 0 and string.format(" %+d", stats.weaponBonus) or "")
    text(g, string.format("武器威力  %s　　防御  %d　　闪避  %d", power, stats.defense, stats.dodge),
        x, y + 64, w, 22, P.text)
    if #injured > 0 then
        text(g, "致残　" .. table.concat(injured, "、"), x, y + 98, w, 21, P.danger)
        y = y + 36
    end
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
    marginalia(x, y, hint.w, h)
    text(g, hover and hover.name or "当前状态", x + 22, y + 18, 160, 24, P.brassHi)
    if hover and hover.stacks > 1 then
        text(g, hover.stacks .. " 层", x + 20, y + 20, hint.w - 40, 20, P.brassHi, "right")
    end
    text(g, hover and Names.BUFF_DESC[hover.id] or "剩余回合与常驻效果", x + 22, y + 52, hint.w - 44, 20, P.text)
    drawStatusList(g, active, x + 22, y + 85, hint.w - 44)
end

local function drawSkillHint(g, engine, playerId, id, index, unlocked, cooldown, charges, reason)
    local b = Layout.SKILL_HINT
    local def = abilityDefinition(engine, id)
    if not def then return end
    local cost = Names.skillCost(engine, playerId, def)
    local note = "快捷键 " .. index
    if not unlocked then note = "尚未解锁 · 按 K 查看"
    elseif charges then
        note = "充能 " .. charges .. "/" .. def.maxCharges ..
            (cooldown > 0 and (" · " .. cooldown .. " 回合后恢复") or "")
    elseif cooldown > 0 then note = "还需 " .. cooldown .. " 回合"
    elseif reason == "Not enough energy" then note = "精力不足" end
    local lines = Skin.wrap(def.description or "", b.w - 52, 21)
    local height = math.max(b.h, 136 + #lines * 32)
    local y = b.y + b.h - height
    marginalia(b.x, y, b.w, height)
    text(g, Names.SKILL[id] or id, b.x + 26, y + 22, 230, 26, P.text)
    text(g, note, b.x + 236, y + 26, b.w - 262, 20, P.brassHi, "right")
    text(g, string.format("精力 %d　冷却 %d 回合", cost, def.cooldown or 0),
        b.x + 26, y + 69, b.w - 52, 21, P.info)
    for n, line in ipairs(lines) do
        text(g, line, b.x + 26, y + 111 + (n - 1) * 32, b.w - 52, 21, P.text)
    end
end

local function drawHotbar(g, game, ability, playerId, mx, my)
    local selected = game.inputSystem and game.inputSystem:getPendingAbility() or game.selectedAbility
    local buffs = game.world:getComponent(playerId, "Buffs")
    for index, id in ipairs(ability.hotbar or {}) do
        local icon = Names.SKILL_ICONS[id]
        local slot = Layout.hotbarSlot(index)
        local unlocked = ability.abilities and ability.abilities[id] == true
        local info = unlocked and game.ruleEngine and game.ruleEngine:getAbilityInfo(playerId, id) or nil
        local cd = (info and info.currentCooldown) or (ability.cooldowns and ability.cooldowns[id]) or 0
        local def = abilityDefinition(game.ruleEngine, id)
        local maxCharges = def and def.maxCharges
        local cooldownDuration = def and def.cooldown or 0
        local charges = maxCharges and maxCharges > 0 and ((ability.charges and ability.charges[id]) or maxCharges)
        local hovered = mx >= slot.x and mx < slot.x + slot.w and my >= Layout.HOTBAR_LABEL.y and my < slot.y + slot.h
        local active = selected == id
        Skin.drawCell(slot.x, slot.y, slot.w)
        if icon then
            Skin.icon(icon, slot.x + 4, slot.y + 4, 2, unlocked and 1 or 0.43)
            if not unlocked then
                fill(g, slot.x + 38, slot.y + 38, 30, 30, P.outline, 0.85)
                Skin.drawArt("lock", slot.x + 36, slot.y + 36)
            elseif cd > 0 and (not charges or charges == 0) then
                fill(g, slot.x + 4, slot.y + 4, 64, 64, P.outline, 0.56)
                if not charges then
                    fill(g, slot.x + 6, slot.y + 62,
                        math.floor(60 * fraction(cd, cooldownDuration)), 4, P.brassHi)
                end
                text(g, tostring(cd), slot.x, slot.y + 21, slot.w, 28, P.text, "center", true)
            elseif info and not info.canUse then
                fill(g, slot.x + 4, slot.y + 4, 64, 64, P.danger, 0.15)
            end
            if unlocked and charges then
                local stride = math.floor(60 / maxCharges)
                for i = 1, maxCharges do
                    local x = slot.x + 8 + (i - 1) * stride
                    fill(g, x, slot.y + 57, stride - 4, 10, P.outline)
                    fill(g, x + 2, slot.y + 59, stride - 8, 6, i <= charges and P.focus or P.mp)
                end
            end
            local indicatorBuff = HOTBAR_INDICATORS[id]
            if indicatorBuff and buffs and buffs.activeBuffs and buffs.activeBuffs[indicatorBuff] then
                fill(g, slot.x + 11, slot.y + 60, 50, 5, P.good)
            end
            if active or hovered then Skin.drawFocusRing(slot.x, slot.y, slot.w, active and "cursor" or "hover") end
            if hovered then
                drawSkillHint(g, game.ruleEngine, playerId, id, index, unlocked, cd, charges, info and info.reason)
            end
        end
        text(g, tostring(index), slot.x, Layout.HOTBAR_LABEL.y, slot.w, 20,
            (active or hovered) and P.focus or P.textDim, "center")
    end
end

local function drawConsole(g, game, id, mx, my)
    local box = Layout.CONSOLE
    Skin.drawBelt(box)
    local stats = game.world:getComponent(id, "Stats") or {}
    local player = game.world:getComponent(id, "Player") or {}
    local ability = game.world:getComponent(id, "Ability") or {}
    local current, maximum = stats.current or {}, stats.max or {}
    local turns = game.turnSystem and game.turnSystem.turnCount or game.turnCount or 1
    local points = (player.attributePoints or 0) + (player.skillPoints or 0)
    local badge = Layout.BADGE
    local hero = Layout.inside(badge, mx, my)
    text(g, "Lv." .. (player.level or 1), badge.x + 4, badge.y + 8, 82, 24, P.brassHi)
    text(g, "K  角色", badge.x, badge.y + 10, badge.w, 20, (points > 0 or hero) and P.focus or P.text, "right")
    text(g, "回合 " .. turns, badge.x + 4, badge.y + 48, badge.w, 20, P.textDim)
    if points > 0 then
        text(g, "+" .. points .. " 点", badge.x, badge.y + 48, badge.w, 20, P.focus, "right")
    end
    bar(g, Layout.HP_BAR, current.hp, maximum.hp, "life", "生命")
    bar(g, Layout.MP_BAR, current.energy, maximum.energy, "energy", "精力")
    drawHotbar(g, game, ability, id, mx, my)
    drawStatusArea(g, Names.statuses(game.world:getComponent(id, "Buffs")), mx, my)
    local bag = Layout.BAG_HINT
    local hover = Layout.inside(bag, mx, my)
    Skin.drawArt("satchel", bag.x + 34, bag.y - (hover and 10 or 6))
    text(g, "I  背包", bag.x, bag.y + 56, bag.w, 20, hover and P.focus or P.text, "center")
end

local function drawRunEnd(g, game)
    -- EntityDied can finish a run after the update that publishes runSummary.
    -- Read the frozen snapshot on the first presented frame as well.
    local b = Layout.END_CARD
    local s = (game.runLifecycle and game.runLifecycle:getTerminalSnapshot()) or game.runSummary or {}
    local won = game.gameState == "victory"
    local winner = game.storyVictoryActor
    local endText = winner and (Names.actorLabel(winner) .. "已倒下") or "首领已倒下"
    if not won then
        endText = "你倒下了"
        local summary = game.story and type(game.story.summary) == "function"
            and game.story:summary()
        if type(summary) == "table" and type(summary.location) == "string"
            and summary.location ~= "" then
            endText = "你倒在了" .. summary.location
        end
    end
    fill(g, 0, 0, Layout.W, Layout.H, P.void, 0.91)
    Skin.drawArt("ruins", 0, 256, 2, 0.76)
    Skin.drawArt(game.gameState, b.x + 8, b.y + 8)
    Skin.drawArt("sprig", b.x + 174, b.y + 228, 1)
    text(g, endText, b.x, b.y + 268, b.w, 40,
        won and P.brassHi or P.text, "center")
    local rows = {{"存活回合", s.turnsSurvived or game.turnCount or 0},
        {"达到等级", s.levelReached or game.levelReached or 1},
        {"击败敌人", s.enemiesSlain or game.enemiesKilled or 0}}
    for i, row in ipairs(rows) do
        local x = b.x + 76 + (i - 1) * 232
        text(g, row[1], x, b.y + 346, 232, 21, P.textDim, "center")
        text(g, row[2], x, b.y + 380, 232, 28, P.text, "center")
    end
    Skin.drawArt("camp", b.x + 34, b.y + 500, 1)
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
    -- StoryView owns the location, objective, and clock in M5. Preserve the
    -- rest of the combat HUD without showing the old forest-only wolf quest.
    if not game.story then drawObjective(g, game) end
    drawLog(g, game.combatFeedback)
    if game.visibleBoss then drawBoss(g, game.world, game.visibleBoss.id, game.visibleBoss) end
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
