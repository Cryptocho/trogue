local Skin = require("src.ui.skin")
local Viewport = require("src.ui.viewport")
local GameHUD = {}

local HOTBAR_IDS = {
    "basic_attack",
    "gs_step_slash",
    "gs_heavy_cleave",
    "gs_stance",
    "gs_wolf_leap",
}

local SKILLS = {
    basic_attack = {label = "斩击", icon = "skill_basic_attack.png"},
    gs_step_slash = {label = "前踏", icon = "skill_step_slash.png"},
    gs_heavy_cleave = {label = "重斩", icon = "skill_heavy_cleave.png"},
    gs_stance = {label = "架势", icon = "skill_gs_stance.png"},
    gs_wolf_leap = {label = "狼跃", icon = "skill_wolf_leap.png"},
}

local BUFF_LABELS = {
    bleeding = "流血",
    stunned = "眩晕",
    confused = "混乱",
    shield = "护盾",
    burning = "燃烧",
    strength = "强健",
    passive_strength_buff = "力量",
    gs_stance_buff = "大剑架势",
    gs_stance_heavy_buff = "重装架势",
    gs_stance_light_buff = "轻装架势",
    gs_brutal_training_buff = "残酷训练",
}

local BUFF_COLORS = {
    bleeding = {0.72, 0.25, 0.24, 1},
    stunned = {0.82, 0.64, 0.27, 1},
    confused = {0.68, 0.39, 0.78, 1},
    shield = {0.38, 0.63, 0.78, 1},
    burning = {0.85, 0.38, 0.22, 1},
}

local ICONS = {}
local function graphicsApi()
    local loveApi = rawget(_G, "love")
    if type(loveApi) ~= "table" or type(loveApi.graphics) ~= "table" then
        return nil
    end
    return loveApi.graphics
end

local function getComponent(world, entityId, componentName, entity)
    if type(entity) == "table" and type(entity.components) == "table" then
        local component = entity.components[componentName]
        if component ~= nil then return component end
    end
    if world and type(world.getComponent) == "function" and entityId ~= nil then
        local ok, component = pcall(world.getComponent, world, entityId, componentName)
        if ok then return component end
    end
    return nil
end

local function safeQuery(world, components)
    if not world or type(world.query) ~= "function" then return {} end
    local ok, result = pcall(world.query, world, components)
    if ok and type(result) == "table" then return result end
    return {}
end

local function getPlayerId(game, world)
    if type(game) == "table" and type(game.getPlayerId) == "function" then
        local ok, playerId = pcall(game.getPlayerId, game)
        if ok and playerId ~= nil then return playerId end
    end
    local players = safeQuery(world, {"Player"})
    return players[1] and (players[1].id or players[1].entityId) or nil
end

local function finiteNumber(value, fallback)
    if type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge then
        return value
    end
    return fallback or 0
end

local function clamp(value, low, high)
    return math.max(low, math.min(high, value))
end

local function setColor(graphics, color, alpha)
    if type(color) == "table" then
        graphics.setColor(color[1] or 1, color[2] or 1, color[3] or 1, (color[4] or 1) * (alpha or 1))
    else
        graphics.setColor(1, 1, 1, alpha or 1)
    end
end

local function getIcon(graphics, filename)
    if not filename then return nil end
    local cached = ICONS[filename]
    if cached == false then return nil end
    if cached then return cached end
    if type(graphics.newImage) ~= "function" then
        ICONS[filename] = false
        return nil
    end
    local ok, image = pcall(graphics.newImage, "assets/icons/" .. filename)
    if not ok or not image then
        ICONS[filename] = false
        return nil
    end
    if type(image.setFilter) == "function" then pcall(image.setFilter, image, "nearest", "nearest") end
    ICONS[filename] = image
    return image
end

local function font(graphics, size)
    local result = Skin.getFont(size)
    if result then return result end
    if type(graphics.getFont) == "function" then return graphics.getFont() end
    return nil
end

local function printCentered(graphics, text, x, y, width)
    if type(graphics.printf) == "function" then
        graphics.printf(tostring(text or ""), x, y, width, "center")
    elseif type(graphics.print) == "function" then
        graphics.print(tostring(text or ""), x, y)
    end
end

local function getScale(width, height)
    return Viewport.uiScale(width, height)
end
local function getLayoutBounds(width, height)
    if type(width) ~= "number" or type(height) ~= "number"
        or width ~= width or height ~= height or width <= 0 or height <= 0
        or width == math.huge or height == math.huge then
        return nil
    end
    local scale = getScale(width, height)
    local barH = math.max(14, math.floor(18 * scale + 0.5))
    local barW = math.max(72, math.floor(130 * scale + 0.5))
    local gap = math.max(4, math.floor(8 * scale + 0.5))
    local barsX = (width - (barW * 2 + gap)) / 2
    local barY = height - barH - 3 * scale
    local energyX = barsX + barW + gap
    local badgeW = math.max(64, math.floor(92 * scale + 0.5))
    local badgeH = math.max(22, math.floor(26 * scale + 0.5))
    local badgeX = math.min(width - badgeW - 4 * scale, energyX + barW + gap)
    local badgeY = barY + (barH - badgeH) / 2
    local hotbarSlotSize = math.max(24, math.floor(34 * scale + 0.5))
    local hotbarGap = math.max(3, math.floor(6 * scale + 0.5))
    local hotbarWidth = #HOTBAR_IDS * hotbarSlotSize + (#HOTBAR_IDS - 1) * hotbarGap
    local hotbarY = barY - hotbarSlotSize - hotbarGap
    local buffY = hotbarY - math.max(13, math.floor(16 * scale + 0.5)) - 2 * scale
    local geometryScale = math.max(1, scale)
    local bossWidth = math.min(width - 16 * geometryScale,
        math.max(180 * geometryScale, math.floor(370 * geometryScale)))
    local bossHeight = math.max(48 * geometryScale, math.floor(56 * geometryScale))
    local runEndMargin = 8 * geometryScale
    return {
        scale = scale,
        bar = {x = barsX, y = barY, width = barW, height = barH, gap = gap},
        energyBar = {x = energyX, y = barY, width = barW, height = barH},
        badge = {x = badgeX, y = badgeY, width = badgeW, height = badgeH},
        hotbar = {x = (width - hotbarWidth) / 2, y = hotbarY,
            width = hotbarWidth, height = hotbarSlotSize, slotSize = hotbarSlotSize, gap = hotbarGap},
        buffY = buffY,
        boss = {x = (width - bossWidth) / 2, y = 7 * geometryScale,
            width = bossWidth, height = bossHeight, scale = geometryScale},
        runEnd = {
            x = 0, y = 0,
            width = math.min(width - runEndMargin * 2,
                math.max(260 * geometryScale, math.floor(430 * geometryScale))),
            height = math.min(height - runEndMargin * 2,
                math.max(150 * geometryScale, math.floor(236 * geometryScale))),
            scale = geometryScale,
        },
    }
end

local function drawBar(graphics, x, y, width, height, current, maximum, fill, scale)
    local inset = math.max(1, math.floor(3 * scale + 0.5))
    Skin.drawFrame("status_bar", x, y, width, height, scale)
    local ratio = maximum > 0 and clamp(current / maximum, 0, 1) or 0
    graphics.setColor(0.06, 0.07, 0.07, 0.88)
    graphics.rectangle("fill", x + inset, y + inset, math.max(0, width - inset * 2), math.max(0, height - inset * 2))
    graphics.setColor(fill[1], fill[2], fill[3], 0.9)
    graphics.rectangle("fill", x + inset, y + inset, math.max(0, (width - inset * 2) * ratio), math.max(0, height - inset * 2))
    graphics.setColor(1, 0.96, 0.87, 1)
    printCentered(graphics, string.format("%s %d/%d", fill[4], math.floor(current + 0.5), math.floor(maximum + 0.5)),
        x + 2 * scale, y + scale, width - 4 * scale)
end

local function buffDisplayName(buffId, buff)
    if BUFF_LABELS[buffId] then return BUFF_LABELS[buffId] end
    if type(buff) == "table" and type(buff.definition) == "table" then
        local id = buff.definition.id
        if BUFF_LABELS[id] then return BUFF_LABELS[id] end
    end
    return "状态"
end

local function sortedBuffs(buffs)
    local result = {}
    if type(buffs) ~= "table" then return result end
    for buffId, buff in pairs(buffs) do
        if type(buff) == "table" and (buff.duration == nil or finiteNumber(buff.duration, 0) > 0) then
            result[#result + 1] = {id = tostring(buffId), data = buff}
        end
    end
    table.sort(result, function(a, b) return a.id < b.id end)
    return result
end

local function drawBuffRow(graphics, buffs, centerX, y, scale, width)
    local active = sortedBuffs(buffs)
    if #active == 0 then return end
    local fontSize = math.max(7, math.floor(9 * scale + 0.5))
    graphics.setFont(font(graphics, fontSize))
    local chipH = math.max(13, math.floor(16 * scale + 0.5))
    local gap = math.max(3, math.floor(4 * scale + 0.5))
    local chipWidths = {}
    local shown = math.min(#active, 5)
    local totalWidth = 0
    for i = 1, shown do
        local entry = active[i]
        local turns = entry.data.duration
        local label = buffDisplayName(entry.id, entry.data)
        local text = label .. (turns ~= nil and (" " .. tostring(math.max(0, math.floor(finiteNumber(turns, 0))))) or "")
        local itemWidth = math.max(38 * scale, math.min(72 * scale,
            (graphics.getFont and graphics.getFont():getWidth(text) or 44 * scale) + 12 * scale))
        chipWidths[i] = {width = itemWidth, text = text, entry = entry}
        totalWidth = totalWidth + itemWidth
    end
    if #active > shown then
        local text = "+" .. tostring(#active - shown)
        local moreWidth = math.max(28 * scale, (graphics.getFont and graphics.getFont():getWidth(text) or 22 * scale) + 12 * scale)
        chipWidths[#chipWidths + 1] = {width = moreWidth, text = text, more = true}
        totalWidth = totalWidth + moreWidth
    end
    totalWidth = math.min(totalWidth + math.max(0, #chipWidths - 1) * gap, width - 8 * scale)
    local x = clamp(centerX - totalWidth / 2, 4 * scale, math.max(4 * scale, width - totalWidth - 4 * scale))
    for _, chip in ipairs(chipWidths) do
        local chipWidth = math.min(chip.width, width - 8 * scale)
        local color = chip.more and {0.4, 0.4, 0.38, 1} or (BUFF_COLORS[chip.entry.id] or {0.48, 0.48, 0.40, 1})
        Skin.drawFrame("status_bar", x, y, chipWidth, chipH, scale)
        graphics.setColor(color[1], color[2], color[3], 0.58)
        graphics.rectangle("fill", x + 2 * scale, y + 2 * scale, math.max(0, chipWidth - 4 * scale), math.max(0, chipH - 4 * scale))
        graphics.setColor(1, 0.96, 0.86, 1)
        printCentered(graphics, chip.text, x + 2 * scale,
            y + math.max(0, (chipH - fontSize) / 2 - scale), chipWidth - 4 * scale)
        x = x + chipWidth + gap
    end
end

local function drawCombatLog(graphics, feedback, width, bottom, scale)
    local entries = {}
    if type(feedback) == "table" and type(feedback.getLog) == "function" then
        local ok, result = pcall(feedback.getLog, feedback)
        if ok and type(result) == "table" then entries = result end
    end
    local count = math.min(7, #entries)
    local lineH = math.max(11, math.floor(14 * scale + 0.5))
    local padding = math.max(6, math.floor(8 * scale + 0.5))
    local panelH = count > 0 and (count * lineH + padding * 2) or math.floor(32 * scale + 0.5)
    local panelW = math.max(130 * scale, math.min(math.floor(250 * scale), math.floor(width * 0.42)))
    local margin = 4 * scale
    panelW = math.min(panelW, width - margin * 2)
    local x = margin
    local y = math.max(margin, bottom - panelH)
    graphics.setColor(0.025, 0.03, 0.032, 0.74)
    graphics.rectangle("fill", x + 3 * scale, y + 3 * scale, math.max(0, panelW - 6 * scale), math.max(0, panelH - 6 * scale))
    Skin.drawFrame("main_frame", x, y, panelW, panelH, scale)
    local first = math.max(1, #entries - 6)
    if count == 0 then
        graphics.setFont(font(graphics, math.max(10, math.floor(12 * scale + 0.5))))
        graphics.setColor(0.93, 0.91, 0.84, 0.96)
        graphics.print("暂无战报", x + padding, y + padding)
        return
    end
    local fontSize = math.max(10, math.floor(12 * scale + 0.5))
    graphics.setFont(font(graphics, fontSize))
    if type(graphics.setScissor) == "function" then
        graphics.setScissor(x + padding, y + padding, panelW - padding * 2, panelH - padding * 2)
    end
    for index = first, #entries do
        local entry = entries[index]
        local message = type(entry) == "table" and (entry.text or entry.message) or entry
        if message ~= nil then
            local row = index - first
            local color = type(entry) == "table" and entry.color or nil
            local textY = y + padding + row * lineH
            graphics.setColor(0.015, 0.015, 0.012, 0.92)
            graphics.print(tostring(message), x + padding + scale, textY + scale)
            if type(color) == "table" then
                graphics.setColor(color[1] or 1, color[2] or 1, color[3] or 1, math.max(0.9, color[4] or 1))
            else
                graphics.setColor(0.94, 0.92, 0.85, 1)
            end
            graphics.print(tostring(message), x + padding, textY)
        end
    end
    if type(graphics.setScissor) == "function" then graphics.setScissor() end
end

local function drawAbilitySlots(graphics, ability, game, playerId, world, width, y, scale, slotSize)
    slotSize = slotSize or math.max(24, math.floor(34 * scale + 0.5))
    local gap = math.max(3, math.floor(6 * scale + 0.5))
    local total = #HOTBAR_IDS * slotSize + (#HOTBAR_IDS - 1) * gap
    local x = (width - total) / 2
    local selected = type(game) == "table" and (game.selectedAbility or game.selectedHotbarSlot) or nil
    local slotFont = math.max(7, math.floor(9 * scale + 0.5))
    for index = 1, #HOTBAR_IDS do
        local abilityId = type(ability) == "table" and type(ability.hotbar) == "table" and ability.hotbar[index] or nil
        abilityId = abilityId or HOTBAR_IDS[index]
        local unlocked = type(ability) == "table" and type(ability.abilities) == "table" and ability.abilities[abilityId] == true
        local info
        if unlocked and type(game) == "table" and game.ruleEngine and type(game.ruleEngine.getAbilityInfo) == "function" then
            local ok, result = pcall(game.ruleEngine.getAbilityInfo, game.ruleEngine, playerId, abilityId)
            if ok and type(result) == "table" then info = result end
        end
        local cd = finiteNumber((info and info.currentCooldown) or (ability and ability.cooldowns and ability.cooldowns[abilityId]), 0)
        local sx = x + (index - 1) * (slotSize + gap)
        local isSelected = selected == index or selected == abilityId
        Skin.drawFrame(isSelected and "button_a" or "gear_frame", sx, y, slotSize, slotSize, scale)
        if not unlocked then
            graphics.setColor(0.18, 0.18, 0.17, 0.72)
            graphics.rectangle("fill", sx + 2 * scale, y + 2 * scale, slotSize - 4 * scale, slotSize - 4 * scale)
        end
        local skill = SKILLS[abilityId] or {label = "技能"}
        local icon = getIcon(graphics, skill.icon)
        if icon and type(graphics.draw) == "function" then
            local iconSize = math.max(12 * scale, slotSize - 8 * scale)
            local iconX = sx + (slotSize - iconSize) / 2
            local iconY = y + (slotSize - iconSize) / 2 - scale
            graphics.setColor(1, 1, 1, unlocked and 0.94 or 0.28)
            graphics.draw(icon, iconX, iconY, 0, iconSize / icon:getWidth(), iconSize / icon:getHeight())
        else
            graphics.setFont(font(graphics, slotFont))
            graphics.setColor(unlocked and 0.9 or 0.45, unlocked and 0.85 or 0.45, unlocked and 0.7 or 0.45, 1)
            printCentered(graphics, unlocked and skill.label or "锁", sx, y + (slotSize - slotFont) / 2, slotSize)
        end
        if cd > 0 then
            graphics.setColor(0.02, 0.02, 0.02, 0.62)
            graphics.rectangle("fill", sx + 2 * scale, y + 2 * scale, slotSize - 4 * scale, slotSize - 4 * scale)
            graphics.setFont(font(graphics, math.max(8, math.floor(11 * scale + 0.5))))
            graphics.setColor(1, 0.94, 0.77, 1)
            printCentered(graphics, tostring(math.floor(cd)), sx, y + slotSize / 2 - 5 * scale, slotSize)
        elseif not unlocked then
            graphics.setFont(font(graphics, slotFont))
            graphics.setColor(0.78, 0.76, 0.70, 0.88)
            printCentered(graphics, "锁", sx, y + slotSize - slotFont - 2 * scale, slotSize)
        elseif info and info.canUse == false then
            graphics.setColor(0.18, 0.08, 0.07, 0.28)
            graphics.rectangle("fill", sx + 2 * scale, y + 2 * scale, slotSize - 4 * scale, slotSize - 4 * scale)
        end
        local numberBox = math.max(10 * scale, 10)
        graphics.setFont(font(graphics, math.max(7, math.floor(8 * scale + 0.5))))
        graphics.setColor(0.07, 0.07, 0.06, 0.88)
        graphics.rectangle("fill", sx + scale, y + scale, numberBox, numberBox)
        graphics.setColor(0.94, 0.89, 0.75, 1)
        printCentered(graphics, tostring(index), sx + scale, y + scale, numberBox)
    end
end

local function drawPlayerBars(graphics, world, playerId, game, width, height, layout)
    local scale = layout.scale
    local stats = getComponent(world, playerId, "Stats") or {}
    local player = getComponent(world, playerId, "Player") or {}
    local ability = getComponent(world, playerId, "Ability") or {}
    local current = stats.current or {}
    local maximum = stats.max or {}
    local bar = layout.bar
    local energyBar = layout.energyBar
    local badge = layout.badge
    local hotbar = layout.hotbar
    local hp = finiteNumber(current.hp, 0)
    local maxHp = finiteNumber(maximum.hp, 1)
    local energy = finiteNumber(current.energy, 0)
    local maxEnergy = finiteNumber(maximum.energy, 1)
    graphics.setFont(font(graphics, math.max(7, math.floor(9 * scale + 0.5))))
    drawBar(graphics, bar.x, bar.y, bar.width, bar.height, hp, maxHp, {0.57, 0.18, 0.17, "生命"}, scale)
    drawBar(graphics, energyBar.x, energyBar.y, energyBar.width, energyBar.height,
        energy, maxEnergy, {0.21, 0.39, 0.54, "精力"}, scale)

    local level = math.max(1, math.floor(finiteNumber(player.level, 1)))
    local attributePoints = math.max(0, math.floor(finiteNumber(player.attributePoints, 0)))
    local skillPoints = math.max(0, math.floor(finiteNumber(player.skillPoints, finiteNumber(ability.skillPoints, 0))))
    local points = attributePoints + skillPoints
    Skin.drawFrame("button_a", badge.x, badge.y, badge.width, badge.height, scale)
    local badgeFont = math.max(7, math.floor(9 * scale + 0.5))
    graphics.setFont(font(graphics, badgeFont))
    graphics.setColor(0.94, 0.77, 0.39, 1)
    local label = "[K] Lv." .. tostring(level)
    if points > 0 then label = label .. " +" .. tostring(points) .. "点" end
    printCentered(graphics, label, badge.x + 2 * scale,
        badge.y + math.max(scale, (badge.height - badgeFont) / 2), badge.width - 4 * scale)

    drawAbilitySlots(graphics, ability, game, playerId, world, width, hotbar.y, scale, hotbar.slotSize)
    local buffs = getComponent(world, playerId, "Buffs")
    drawBuffRow(graphics, buffs and buffs.activeBuffs, width / 2, layout.buffY, scale, width)
    return layout.buffY
end

local function getTurnCount(game)
    if type(game) == "table" and game.turnSystem and type(game.turnSystem.getTurnCount) == "function" then
        local ok, result = pcall(game.turnSystem.getTurnCount, game.turnSystem)
        if ok then return finiteNumber(result, 0) end
    end
    return finiteNumber(type(game) == "table" and game.turnCount, 0)
end

local function drawRunEnd(graphics, game, world, playerId, width, height, scale, layout)
    local state = type(game) == "table" and game.gameState or nil
    if state ~= "gameover" and state ~= "victory" then return false end
    local panelBounds = layout.runEnd
    local geometryScale = panelBounds.scale
    local fontScale = math.min(2, math.max(1, scale))
    graphics.setColor(0.015, 0.02, 0.025, 0.78)
    graphics.rectangle("fill", 0, 0, width, height)
    local panelW, panelH = panelBounds.width, panelBounds.height
    local x = (width - panelW) / 2
    local y = (height - panelH) / 2
    Skin.drawFrame("main_frame", x, y, panelW, panelH, geometryScale)
    local bannerH = math.max(36 * geometryScale, math.floor(52 * geometryScale))
    Skin.drawFrame("end_banner", x + 8 * geometryScale, y + 8 * geometryScale,
        panelW - 16 * geometryScale, bannerH, geometryScale)
    local titleFontSize = math.max(12, math.floor(18 * fontScale + 0.5))
    graphics.setFont(font(graphics, titleFontSize))
    graphics.setColor(state == "victory" and 0.94 or 0.84, state == "victory" and 0.78 or 0.76, state == "victory" and 0.42 or 0.72, 1)
    printCentered(graphics, state == "victory" and "狂狼已败！" or "本次冒险结束",
        x + 18 * geometryScale, y + 12 * geometryScale, panelW - 36 * geometryScale)

    local player = getComponent(world, playerId, "Player") or {}
    local level = math.max(1, math.floor(finiteNumber(player.level, finiteNumber(type(game) == "table" and game.levelReached, 1))))
    local kills = math.max(0, math.floor(finiteNumber(type(game) == "table" and game.enemiesKilled, 0)))
    local survived = math.max(0, math.floor(getTurnCount(game)))
    local lineFontSize = math.max(9, math.floor(11 * fontScale + 0.5))
    graphics.setFont(font(graphics, lineFontSize))
    graphics.setColor(0.86, 0.84, 0.78, 1)
    local summaryY = y + bannerH + 20 * geometryScale
    local rowGap = math.max(18 * geometryScale, math.floor(26 * geometryScale + 0.5))
    printCentered(graphics, "存活回合　" .. tostring(survived), x + 14 * geometryScale, summaryY, panelW - 28 * geometryScale)
    printCentered(graphics, "达到等级　Lv." .. tostring(level), x + 14 * geometryScale, summaryY + rowGap, panelW - 28 * geometryScale)
    printCentered(graphics, "击败敌人　" .. tostring(kills), x + 14 * geometryScale, summaryY + rowGap * 2, panelW - 28 * geometryScale)
    local actionY = y + panelH - math.max(26 * geometryScale, math.floor(38 * geometryScale))
    graphics.setFont(font(graphics, math.max(8, math.floor(10 * fontScale + 0.5))))
    if state == "victory" then
        graphics.setColor(0.84, 0.82, 0.73, 1)
        printCentered(graphics, "[Enter] 继续探索　 ·　 [R] 开始新旅程",
            x + 12 * geometryScale, actionY, panelW - 24 * geometryScale)
    else
        graphics.setColor(0.84, 0.82, 0.73, 1)
        printCentered(graphics, "按 [R] 重新开始", x + 12 * geometryScale, actionY, panelW - 24 * geometryScale)
    end
    return true
end

local drawBossBar
local function draw(game)
    local graphics = graphicsApi()
    if not graphics or type(graphics.setColor) ~= "function" then return false end
    local width = graphics.getWidth and graphics.getWidth() or 640
    local height = graphics.getHeight and graphics.getHeight() or 480
    local layout = getLayoutBounds(width, height)
    if not layout then return false end
    local scale = layout.scale
    local world = type(game) == "table" and game.world or nil
    local playerId = getPlayerId(game, world)
    if type(graphics.push) == "function" then pcall(graphics.push, "all") end
    local ok = pcall(function()
        if playerId ~= nil then
            local buffY = drawPlayerBars(graphics, world, playerId, game, width, height, layout)
            local feedback = type(game) == "table" and (game.combatFeedback or game.feedback) or nil
            local bottom = buffY - math.max(4, math.floor(6 * scale))
            drawCombatLog(graphics, feedback, width, bottom, scale)
        end
        if game and game.visibleBoss then
            local boss = game.visibleBoss
            drawBossBar(world, boss, type(boss) == "table" and boss.name or nil)
        end
        drawRunEnd(graphics, game, world, playerId, width, height, scale, layout)
    end)
    if type(graphics.pop) == "function" then pcall(graphics.pop) end
    return ok
end


drawBossBar = function(world, bossEntity, bossName)
    local graphics = graphicsApi()
    if not graphics or type(graphics.setColor) ~= "function" then return false end
    local boss = type(bossEntity) == "table" and bossEntity or nil
    local bossId = boss and (boss.id or boss.entityId) or bossEntity
    local actor = getComponent(world, bossId, "Actor", boss)
    local isBoss = (boss and boss.isBoss) or (actor and actor.isBoss)
    if not isBoss then return false end
    local stats = getComponent(world, bossId, "Stats", boss) or {}
    local buffs = getComponent(world, bossId, "Buffs", boss)
    local currentHp = finiteNumber(stats.current and stats.current.hp, 0)
    local maxHp = finiteNumber(stats.max and stats.max.hp, 1)
    local width = graphics.getWidth and graphics.getWidth() or 640
    local height = graphics.getHeight and graphics.getHeight() or 480
    local layout = getLayoutBounds(width, height)
    if not layout then return false end
    local scale = layout.scale
    local bounds = layout.boss
    local geometryScale = bounds.scale
    local panelW, panelH = bounds.width, bounds.height
    local x, y = bounds.x, bounds.y
    if type(graphics.push) == "function" then pcall(graphics.push, "all") end
    local ok = pcall(function()
        Skin.drawFrame("end_banner", x, y, panelW, panelH, geometryScale)
        local name = bossName or (boss and (boss.name or boss.Name)) or "狂暴蓝狼"
        if type(name) ~= "string" then name = "狂暴蓝狼" end
        if name == "mad_blue_wolf" or name == "Mad Blue Wolf" or name == "The Mad Blue Wolf" then
            name = "狂暴蓝狼"
        end
        graphics.setFont(font(graphics, math.max(8, math.floor(12 * math.min(2, scale) + 0.5))))
        graphics.setColor(0.88, 0.82, 0.73, 1)
        graphics.print(name .. "　" .. math.floor(currentHp + 0.5) .. "/" .. math.floor(maxHp + 0.5),
            x + 12 * geometryScale, y + 5 * geometryScale)
        local barX, barY = x + 12 * geometryScale, y + math.max(20 * geometryScale, math.floor(27 * geometryScale))
        local barW, barH = panelW - 24 * geometryScale, math.max(9 * geometryScale, math.floor(12 * geometryScale))
        graphics.setColor(0.09, 0.07, 0.07, 0.9)
        graphics.rectangle("fill", barX, barY, barW, barH)
        graphics.setColor(0.52, 0.14, 0.17, 0.96)
        graphics.rectangle("fill", barX, barY, barW * (maxHp > 0 and clamp(currentHp / maxHp, 0, 1) or 0), barH)
        local active = sortedBuffs(buffs and buffs.activeBuffs)
        if #active > 0 then
            graphics.setFont(font(graphics, math.max(7, math.floor(8 * math.min(2, scale) + 0.5))))
            local labels = {}
            for index = 1, math.min(4, #active) do
                local entry = active[index]
                if entry.id == "bleeding" or entry.id == "stunned" or entry.id == "confused" then
                    labels[#labels + 1] = buffDisplayName(entry.id, entry.data)
                end
            end
            if #labels > 0 then
                graphics.setColor(0.83, 0.54, 0.49, 1)
                printCentered(graphics, table.concat(labels, " · "), x + 8 * geometryScale,
                    y + panelH - 14 * geometryScale, panelW - 16 * geometryScale)
            end
        end
    end)
    if type(graphics.pop) == "function" then pcall(graphics.pop) end
    return ok
end

local function createGameHUD()
    return {
        draw = function(_, game) return draw(game) end,
        drawBossBar = function(_, world, boss, name) return drawBossBar(world, boss, name) end,
    }
end

GameHUD.create = createGameHUD
GameHUD.draw = draw
GameHUD.drawBossBar = drawBossBar
GameHUD.getLayoutBounds = getLayoutBounds
return GameHUD
