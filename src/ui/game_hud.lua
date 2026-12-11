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
    confused = "困惑",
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

-- Status art exists only for these buff ids; every other buff keeps the
-- text-only chip it always had.
local BUFF_ICONS = {
    bleeding = "status_bleed.png",
    stunned = "status_stun.png",
    confused = "status_confused.png",
    gs_stance_buff = "status_stance.png",
    gs_stance_heavy_buff = "status_stance.png",
    gs_stance_light_buff = "status_stance.png",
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

-- A hotbar slot has to hold the frame's real rails plus the icon. Sizing it
-- from the frame insets keeps the nine-slice from collapsing to a border with
-- no interior, and lets the 64 px skill art land on a whole pixel scale.
local ICON_ART = 64
local function computeHotbarSlotSize(width, scale, gap)
    local insets = Skin.getFrameInsets("gear_frame")
    if not insets then return math.max(24, math.floor(34 * scale + 0.5)) end
    local artScale = Skin.frameArtScale(scale)
    local rails = (insets.left + insets.right + 2) * artScale
    local budget = (width * 0.72 - (#HOTBAR_IDS - 1) * gap) / #HOTBAR_IDS
    local iconScale = 1
    while rails + ICON_ART * iconScale > budget and iconScale > 0.125 do
        iconScale = iconScale / 2
    end
    return math.max(24, math.floor(rails + ICON_ART * iconScale))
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
    local hotbarGap = math.max(3, math.floor(6 * scale + 0.5))
    local hotbarSlotSize = computeHotbarSlotSize(width, scale, hotbarGap)
    local hotbarWidth = #HOTBAR_IDS * hotbarSlotSize + (#HOTBAR_IDS - 1) * hotbarGap
    local hotbarY = barY - hotbarSlotSize - hotbarGap
    local buffY = hotbarY - math.max(13, math.floor(16 * scale + 0.5)) - 2 * scale
    local geometryScale = math.max(1, scale)
    local bossWidth = math.min(width - 16 * geometryScale,
        math.max(180 * geometryScale, math.floor(370 * geometryScale)))
    local bossHeight = math.max(52 * geometryScale, math.floor(64 * geometryScale))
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

-- The status_bar art is a thin bar whose own interior channel is only a few
-- art pixels tall, so the fill and its label are drawn over the frame rect
-- with a small inset, exactly as before; only the nine-slice insets changed.
local function drawBar(graphics, x, y, width, height, current, maximum, fill, scale)
    local inset = math.max(1, math.floor(3 * scale + 0.5))
    Skin.drawFrame("status_bar", x, y, width, height, scale)
    local ratio = maximum > 0 and clamp(current / maximum, 0, 1) or 0
    graphics.setColor(0.06, 0.07, 0.07, 0.88)
    graphics.rectangle("fill", x + inset, y + inset, math.max(0, width - inset * 2), math.max(0, height - inset * 2))
    graphics.setColor(fill[1], fill[2], fill[3], 0.9)
    graphics.rectangle("fill", x + inset, y + inset, math.max(0, (width - inset * 2) * ratio), math.max(0, height - inset * 2))
    graphics.setColor(1, 0.96, 0.87, 1)
    local fontSize = math.max(8, math.floor(math.min(height * 0.45, 12 * scale + 0.5)))
    graphics.setFont(font(graphics, fontSize))
    printCentered(graphics, string.format("%s %d/%d", fill[4], math.floor(current + 0.5), math.floor(maximum + 0.5)),
        x + 2 * scale, y + math.max(0, (height - fontSize) / 2), width - 4 * scale)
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

-- Largest power-of-two fraction of the art size that still fits, so a 32 px or
-- 64 px icon is drawn at an exact decimation instead of a blurry resample.
local function iconScaleFor(artSize, available)
    local scale = 1
    while artSize * scale > available and scale > 0.125 do
        scale = scale / 2
    end
    return scale
end

local function drawBuffRow(graphics, buffs, centerX, y, scale, width)
    local active = sortedBuffs(buffs)
    if #active == 0 then return end
    local fontSize = math.max(7, math.floor(9 * scale + 0.5))
    graphics.setFont(font(graphics, fontSize))
    local chipH = math.max(14, math.floor(17 * scale + 0.5))
    local gap = math.max(3, math.floor(4 * scale + 0.5))
    local artScale = Skin.frameArtScale(scale)
    local barInsets = Skin.getFrameInsets("status_bar") or {left = 8, right = 8, top = 10, bottom = 7}
    local rails = (barInsets.left + barInsets.right) * artScale
    local innerH = math.max(4, chipH - (barInsets.top + barInsets.bottom) * artScale)
    local chipWidths = {}
    local shown = math.min(#active, 5)
    local totalWidth = 0
    for i = 1, shown do
        local entry = active[i]
        local turns = entry.data.duration
        local label = buffDisplayName(entry.id, entry.data)
        local text = label .. (turns ~= nil and (" " .. tostring(math.max(0, math.floor(finiteNumber(turns, 0))))) or "")
        local icon = getIcon(graphics, BUFF_ICONS[entry.id])
        local iconBox = 0
        if icon then
            local ok, iw = pcall(icon.getDimensions, icon)
            local artSize = ok and type(iw) == "number" and iw or 32
            iconBox = math.floor(artSize * iconScaleFor(artSize, innerH)) + math.max(2, math.floor(2 * scale))
        end
        local textWidth = (graphics.getFont and graphics.getFont():getWidth(text) or 44 * scale)
        local itemWidth = math.max(38 * scale, math.min(120 * scale,
            rails + textWidth + iconBox + 10 * scale))
        chipWidths[i] = {width = itemWidth, text = text, entry = entry, icon = icon, iconBox = iconBox}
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
        local ix, iy, iw, ih = Skin.getFrameInterior("status_bar", x, y, chipWidth, chipH, scale)
        graphics.setColor(color[1], color[2], color[3], 0.58)
        graphics.rectangle("fill", ix, iy, math.max(0, iw), math.max(0, ih))
        local textX = ix
        if chip.icon then
            local box = chip.iconBox - math.max(2, math.floor(2 * scale))
            local ok, artW, artH = pcall(chip.icon.getDimensions, chip.icon)
            if ok and type(artW) == "number" and type(artH) == "number" and artW > 0 then
                local iconScale = iconScaleFor(artW, ih)
                graphics.setColor(1, 1, 1, 1)
                graphics.draw(chip.icon, ix + math.max(1, math.floor(scale)),
                    iy + (ih - artH * iconScale) / 2, 0, iconScale, iconScale)
                textX = ix + chip.iconBox
            end
        end
        graphics.setColor(1, 0.96, 0.86, 1)
        printCentered(graphics, chip.text, textX,
            iy + math.max(0, (ih - fontSize) / 2), math.max(1, ix + iw - textX))
        x = x + chipWidth + gap
    end
end

local function drawCombatLog(graphics, feedback, width, bottom, scale)
    local entries = {}
    if type(feedback) == "table" and type(feedback.getLog) == "function" then
        local ok, result = pcall(feedback.getLog, feedback)
        if ok and type(result) == "table" then entries = result end
    end
    local lineH = math.max(11, math.floor(14 * scale + 0.5))
    local padding = math.max(6, math.floor(8 * scale + 0.5))
    local artScale = Skin.frameArtScale(scale)
    local insets = Skin.getFrameInsets("main_frame") or {left = 21, right = 20, top = 21, bottom = 22}
    local rails = (insets.top + insets.bottom) * artScale
    local geometryScale = math.max(1, scale)
    local bossBottom = 7 * geometryScale
        + math.max(52 * geometryScale, math.floor(64 * geometryScale))
    local available = math.max(lineH + rails + padding * 2, bottom - bossBottom - 2 * scale)
    local maxLines = math.max(1, math.floor((available - rails - padding * 2) / lineH))
    local count = math.min(7, #entries, maxLines)
    local panelH = count > 0 and (count * lineH + padding * 2 + rails)
        or math.floor(40 * scale + 0.5) + rails
    local panelW = math.max(150 * scale, math.min(math.floor(270 * scale), math.floor(width * 0.46)))
    local margin = 4 * scale
    panelW = math.min(panelW, width - margin * 2)
    local x = margin
    local y = math.max(margin, bottom - panelH)
    graphics.setColor(0.025, 0.03, 0.032, 0.74)
    graphics.rectangle("fill", x + 3 * scale, y + 3 * scale, math.max(0, panelW - 6 * scale), math.max(0, panelH - 6 * scale))
    Skin.drawFrame("main_frame", x, y, panelW, panelH, scale)
    local ix, iy, iw, ih = Skin.getFrameInterior("main_frame", x, y, panelW, panelH, scale)
    local first = math.max(1, #entries - count + 1)
    if count == 0 then
        graphics.setFont(font(graphics, math.max(10, math.floor(12 * scale + 0.5))))
        graphics.setColor(0.93, 0.91, 0.84, 0.96)
        graphics.print("暂无战报", ix, iy)
        return
    end
    local fontSize = math.max(10, math.floor(12 * scale + 0.5))
    graphics.setFont(font(graphics, fontSize))
    if type(graphics.setScissor) == "function" then
        graphics.setScissor(ix, iy, iw, ih)
    end
    for index = first, #entries do
        local entry = entries[index]
        local message = type(entry) == "table" and (entry.text or entry.message) or entry
        if message ~= nil then
            local row = index - first
            local color = type(entry) == "table" and entry.color or nil
            local textY = iy + row * lineH
            graphics.setColor(0.015, 0.015, 0.012, 0.92)
            graphics.print(tostring(message), ix + scale, textY + scale)
            if type(color) == "table" then
                graphics.setColor(color[1] or 1, color[2] or 1, color[3] or 1, math.max(0.9, color[4] or 1))
            else
                graphics.setColor(0.94, 0.92, 0.85, 1)
            end
            graphics.print(tostring(message), ix, textY)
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
        local frameName = isSelected and "button_a" or "gear_frame"
        Skin.drawFrame(frameName, sx, y, slotSize, slotSize, scale)
        local ix, iy, iw, ih = Skin.getFrameInterior(frameName, sx, y, slotSize, slotSize, scale)
        if not unlocked then
            graphics.setColor(0.18, 0.18, 0.17, 0.72)
            graphics.rectangle("fill", ix, iy, math.max(0, iw), math.max(0, ih))
        end
        local skill = SKILLS[abilityId] or {label = "技能"}
        local icon = getIcon(graphics, skill.icon)
        if icon and type(graphics.draw) == "function" then
            local okDim, artW, artH = pcall(icon.getDimensions, icon)
            if okDim and type(artW) == "number" and type(artH) == "number" and artW > 0 and artH > 0 then
                local available = math.max(8, math.min(iw, ih))
                local iconScale = iconScaleFor(math.max(artW, artH), available)
                graphics.setColor(1, 1, 1, unlocked and 0.94 or 0.28)
                graphics.draw(icon, ix + (iw - artW * iconScale) / 2,
                    iy + (ih - artH * iconScale) / 2, 0, iconScale, iconScale)
            end
        else
            graphics.setFont(font(graphics, slotFont))
            graphics.setColor(unlocked and 0.9 or 0.45, unlocked and 0.85 or 0.45, unlocked and 0.7 or 0.45, 1)
            printCentered(graphics, unlocked and skill.label or "锁", sx, y + (slotSize - slotFont) / 2, slotSize)
        end
        if cd > 0 then
            graphics.setColor(0.02, 0.02, 0.02, 0.62)
            graphics.rectangle("fill", ix, iy, math.max(0, iw), math.max(0, ih))
            graphics.setFont(font(graphics, math.max(8, math.floor(11 * scale + 0.5))))
            graphics.setColor(1, 0.94, 0.77, 1)
            printCentered(graphics, tostring(math.floor(cd)), ix, iy + ih / 2 - 5 * scale, iw)
        elseif not unlocked then
            graphics.setFont(font(graphics, slotFont))
            graphics.setColor(0.78, 0.76, 0.70, 0.88)
            printCentered(graphics, "锁", ix, iy + ih - slotFont, iw)
        elseif info and info.canUse == false then
            graphics.setColor(0.18, 0.08, 0.07, 0.28)
            graphics.rectangle("fill", ix, iy, math.max(0, iw), math.max(0, ih))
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
    local bix, biy, biw, bih = Skin.getFrameInterior("button_a", badge.x, badge.y,
        badge.width, badge.height, scale)
    local badgeFont = math.max(7, math.floor(9 * scale + 0.5))
    graphics.setFont(font(graphics, badgeFont))
    graphics.setColor(0.94, 0.77, 0.39, 1)
    local label = "[K] Lv." .. tostring(level)
    if points > 0 then label = label .. " +" .. tostring(points) .. "点" end
    printCentered(graphics, label, bix, biy + math.max(0, (bih - badgeFont) / 2), biw)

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
    local ix, iy, iw, ih = Skin.getFrameInterior("main_frame", x, y, panelW, panelH, geometryScale)
    local bannerH = math.max(44 * geometryScale, math.floor(60 * geometryScale))
    local bannerX, bannerY = ix, iy
    local bannerW = iw
    Skin.drawFrame("end_banner", bannerX, bannerY, bannerW, bannerH, geometryScale)
    local bix, biy, biw, bih = Skin.getFrameInterior("end_banner", bannerX, bannerY, bannerW, bannerH, geometryScale)
    local titleFontSize = math.max(12, math.floor(18 * fontScale + 0.5))
    graphics.setFont(font(graphics, titleFontSize))
    graphics.setColor(state == "victory" and 0.94 or 0.84, state == "victory" and 0.78 or 0.76, state == "victory" and 0.42 or 0.72, 1)
    printCentered(graphics, state == "victory" and "狂狼已败！" or "本次冒险结束",
        bix, biy + math.max(0, (bih - titleFontSize) / 2), biw)

    local player = getComponent(world, playerId, "Player") or {}
    local level = math.max(1, math.floor(finiteNumber(player.level, finiteNumber(type(game) == "table" and game.levelReached, 1))))
    local kills = math.max(0, math.floor(finiteNumber(type(game) == "table" and game.enemiesKilled, 0)))
    local survived = math.max(0, math.floor(getTurnCount(game)))
    local lineFontSize = math.max(9, math.floor(11 * fontScale + 0.5))
    graphics.setFont(font(graphics, lineFontSize))
    graphics.setColor(0.86, 0.84, 0.78, 1)
    local summaryY = bannerY + bannerH + 20 * geometryScale
    local rowGap = math.max(18 * geometryScale, math.floor(26 * geometryScale + 0.5))
    printCentered(graphics, "存活回合　" .. tostring(survived), ix, summaryY, iw)
    printCentered(graphics, "达到等级　Lv." .. tostring(level), ix, summaryY + rowGap, iw)
    printCentered(graphics, "击败敌人　" .. tostring(kills), ix, summaryY + rowGap * 2, iw)
    local actionY = iy + ih - math.max(20 * geometryScale, math.floor(30 * geometryScale))
    graphics.setFont(font(graphics, math.max(8, math.floor(10 * fontScale + 0.5))))
    if state == "victory" then
        graphics.setColor(0.84, 0.82, 0.73, 1)
        printCentered(graphics, "[Enter] 继续探索　 ·　 [R] 开始新旅程", ix, actionY, iw)
    else
        graphics.setColor(0.84, 0.82, 0.73, 1)
        printCentered(graphics, "按 [R] 重新开始", ix, actionY, iw)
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
        local ix, iy, iw, ih = Skin.getFrameInterior("end_banner", x, y, panelW, panelH, geometryScale)
        local name = bossName or (boss and (boss.name or boss.Name)) or "狂暴蓝狼"
        if type(name) ~= "string" then name = "狂暴蓝狼" end
        if name == "mad_blue_wolf" or name == "Mad Blue Wolf" or name == "The Mad Blue Wolf" then
            name = "狂暴蓝狼"
        end
        local nameFont = math.max(8, math.floor(12 * math.min(2, scale) + 0.5))
        graphics.setFont(font(graphics, nameFont))
        graphics.setColor(0.88, 0.82, 0.73, 1)
        graphics.print(name .. "　" .. math.floor(currentHp + 0.5) .. "/" .. math.floor(maxHp + 0.5), ix, iy)

        -- Boss statuses share the name row, right aligned, with their art.
        local active = sortedBuffs(buffs and buffs.activeBuffs)
        local statusFont = math.max(7, math.floor(8 * math.min(2, scale) + 0.5))
        local rowH = math.max(nameFont, statusFont)
        local cursorX = ix + iw
        for index = math.min(4, #active), 1, -1 do
            local entry = active[index]
            if entry.id == "bleeding" or entry.id == "stunned" or entry.id == "confused" then
                local label = buffDisplayName(entry.id, entry.data)
                graphics.setFont(font(graphics, statusFont))
                local textWidth = (graphics.getFont and graphics.getFont():getWidth(label) or 24 * scale)
                local icon = getIcon(graphics, BUFF_ICONS[entry.id])
                local iconBox = 0
                if icon then
                    local okDim, artW = pcall(icon.getDimensions, icon)
                    local artSize = okDim and type(artW) == "number" and artW or 32
                    iconBox = math.floor(artSize * iconScaleFor(artSize, rowH)) + 2
                end
                cursorX = cursorX - (textWidth + iconBox)
                graphics.setColor(0.83, 0.54, 0.49, 1)
                graphics.print(label, cursorX + iconBox,
                    iy + math.max(0, (rowH - statusFont) / 2))
                if icon then
                    local okDim, artW, artH = pcall(icon.getDimensions, icon)
                    if okDim and type(artW) == "number" and type(artH) == "number" and artW > 0 then
                        local iconScale = iconScaleFor(artW, rowH)
                        graphics.setColor(1, 1, 1, 1)
                        graphics.draw(icon, cursorX, iy + (rowH - artH * iconScale) / 2,
                            0, iconScale, iconScale)
                    end
                end
                cursorX = cursorX - math.max(4, math.floor(6 * geometryScale))
            end
        end

        local barY = iy + rowH + math.max(2, math.floor(3 * geometryScale))
        local barH = math.max(5, math.min(math.floor(12 * geometryScale), iy + ih - barY))
        graphics.setColor(0.09, 0.07, 0.07, 0.9)
        graphics.rectangle("fill", ix, barY, iw, barH)
        graphics.setColor(0.52, 0.14, 0.17, 0.96)
        graphics.rectangle("fill", ix, barY, iw * (maxHp > 0 and clamp(currentHp / maxHp, 0, 1) or 0), barH)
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
