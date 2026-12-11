local Skin = require("src.ui.skin")
local Viewport = require("src.ui.viewport")
local WeaponDef = require("src.data.definitions.weapon")

local CharacterModal = {}

local ATTRIBUTES = {
    {id = "strength", label = "力量"},
    {id = "agility", label = "敏捷"},
    {id = "sensing", label = "感知"},
    {id = "spirit", label = "体魄"},
    {id = "magic", label = "魔力"},
}

local ATTRIBUTE_LOOKUP = {}
for _, attribute in ipairs(ATTRIBUTES) do ATTRIBUTE_LOOKUP[attribute.id] = attribute.label end

local DERIVED = {
    {id = "hp", label = "生命"},
    {id = "energy", label = "精力"},
    {id = "damage", label = "伤害"},
    {id = "defense", label = "防御"},
    {id = "hitRate", label = "命中"},
    {id = "dodge", label = "闪避"},
    {id = "critChance", label = "暴击"},
    {id = "blockChance", label = "格挡"},
}

local SKILL_TEXT = {
    basic_attack = {
        name = "斩击",
        description = "对一名相邻敌人造成武器伤害。",
    },
    gs_step_slash = {
        name = "前踏斩",
        description = "踏入空邻格，挥斩前方三格。冷却 4 回合，消耗 10 精力。",
    },
    gs_heavy_cleave = {
        name = "重劈",
        description = "重击并穿透护甲，有机会造成流血。冷却 5 回合，消耗 12 精力。",
    },
    gs_stance = {
        name = "大剑架势",
        description = "持续 10 回合强化防御；每第三次大剑攻击追加顺劈。",
    },
    gs_wolf_leap = {
        name = "狼跃",
        description = "跃至视线内的空地；敏捷达到 20 时距离更远。",
    },
    gs_brutal_training = {
        name = "残酷训练",
        description = "装备双手剑时提高暴击、精力上限与韧性。",
    },
}

local FALLBACK_SKILLS = {
    {id = "gs_heavy_cleave", name = "重劈", description = SKILL_TEXT.gs_heavy_cleave.description, cost = 1, slot = 3, mode = "activated"},
    {id = "gs_stance", name = "大剑架势", description = SKILL_TEXT.gs_stance.description, cost = 1, slot = 4, mode = "activated"},
    {id = "gs_wolf_leap", name = "狼跃", description = SKILL_TEXT.gs_wolf_leap.description, cost = 1, slot = 5, mode = "activated"},
    {id = "gs_brutal_training", name = "残酷训练", description = SKILL_TEXT.gs_brutal_training.description, cost = 1, mode = "passive"},
}

local function graphicsApi()
    local loveApi = rawget(_G, "love")
    if type(loveApi) ~= "table" or type(loveApi.graphics) ~= "table" then return nil end
    return loveApi.graphics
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
local function getModalLayout(width, height)
    if type(width) ~= "number" or type(height) ~= "number"
        or width ~= width or height ~= height or width <= 0 or height <= 0
        or width == math.huge or height == math.huge then
        return nil
    end
    local compact = width < 500 or height < 360
    local scale = Viewport.uiScale(width, height)
    local geometryScale = compact and 1 or scale
    local panelW = compact and width - 12 or math.min(width - 24 * geometryScale, 600 * scale)
    local panelH = compact and height - 12 or math.min(height - 24 * geometryScale, 440 * scale)
    local panelX = (width - panelW) / 2
    local panelY = (height - panelH) / 2
    local headerH = compact and math.max(31, math.floor(38 * scale + 0.5)) or 42 * geometryScale
    local footerH = compact and 24 or math.max(24, math.floor(28 * geometryScale + 0.5))
    local frameX, frameY, frameW, frameH = Skin.getFrameInterior("main_frame",
        panelX, panelY, panelW, panelH, scale)
    local bodyTop = frameY + headerH + 5 * geometryScale
    local footerY = frameY + frameH - footerH - 4 * geometryScale
    local bodyBottom = footerY - 8 * geometryScale
    return {
        width = width,
        height = height,
        compact = compact,
        scale = scale,
        geometryScale = geometryScale,
        panel = {x = panelX, y = panelY, width = panelW, height = panelH},
        frame = {x = frameX, y = frameY, width = frameW, height = frameH},
        headerHeight = headerH,
        footerHeight = footerH,
        bodyTop = bodyTop,
        bodyBottom = bodyBottom,
        bodyHeight = math.max(20, bodyBottom - bodyTop),
    }
end

local function getComponent(world, entityId, name)
    if world and type(world.getComponent) == "function" and entityId ~= nil then
        local ok, component = pcall(world.getComponent, world, entityId, name)
        if ok then return component end
    end
    return nil
end

local function getPlayerId(game, world)
    if type(game) == "table" and type(game.getPlayerId) == "function" then
        local ok, playerId = pcall(game.getPlayerId, game)
        if ok and playerId ~= nil then return playerId end
    end
    if world and type(world.query) == "function" then
        local ok, players = pcall(world.query, world, {"Player"})
        if ok and type(players) == "table" and players[1] then
            return players[1].id or players[1].entityId
        end
    end
    return nil
end

local function contextValues(context, progression)
    local game = type(context) == "table" and context.world and context or nil
    local world = game and game.world or context
    local playerId = getPlayerId(game, world)
    if not playerId and type(context) == "table" and context.id ~= nil then playerId = context.id end
    local activeProgression = progression or (game and game.progression)
    return game, world, playerId, activeProgression
end

local function font(graphics, size)
    local result = Skin.getFont(size)
    if result then return result end
    if type(graphics.getFont) == "function" then return graphics.getFont() end
    return nil
end

local function setTextColor(graphics, color)
    graphics.setColor(color[1], color[2], color[3], color[4] or 1)
end

local function text(graphics, value, x, y)
    if type(graphics.print) == "function" then graphics.print(tostring(value or ""), x, y) end
end

local function centered(graphics, value, x, y, width)
    if type(graphics.printf) == "function" then
        graphics.printf(tostring(value or ""), x, y, width, "center")
    else
        text(graphics, value, x, y)
    end
end

local function getState(world, playerId, progression)
    if progression and type(progression.getState) == "function" then
        local ok, state = pcall(progression.getState, progression, playerId)
        if ok and type(state) == "table" then return state end
    end
    local player = getComponent(world, playerId, "Player") or {}
    local stats = getComponent(world, playerId, "Stats") or {}
    local ability = getComponent(world, playerId, "Ability") or {}
    return {
        level = player.level or 1,
        currentXP = player.currentXP or 0,
        nextLevelXP = player.nextLevelXP or 50,
        attributePoints = player.attributePoints or 0,
        skillPoints = player.skillPoints or ability.skillPoints or 0,
        base = stats.base or {},
        computed = stats.computed or {},
        current = stats.current or {},
        max = stats.max or {},
    }
end

local function getSkillOptions(progression, playerId, ability)
    if progression and type(progression.getSkillOptions) == "function" then
        local ok, options = pcall(progression.getSkillOptions, progression, playerId)
        if ok and type(options) == "table" then return options end
    end
    local options = {}
    for _, source in ipairs(FALLBACK_SKILLS) do
        local copy = {}
        for key, value in pairs(source) do copy[key] = value end
        copy.unlocked = type(ability) == "table" and type(ability.abilities) == "table" and ability.abilities[copy.id] == true or false
        options[#options + 1] = copy
    end
    return options
end

local function getWeaponDamage(game, world, playerId, state)
    local weaponSystem = type(game) == "table" and game.weaponSystem or nil
    if not weaponSystem and type(game) == "table" and type(game.getSystem) == "function" then
        local ok, result = pcall(game.getSystem, game, "WeaponSystem")
        if ok then weaponSystem = result end
    end
    local resolved
    if weaponSystem and type(weaponSystem.getResolvedStats) == "function" then
        local ok, result = pcall(weaponSystem.getResolvedStats, weaponSystem, playerId)
        if ok and type(result) == "table" then resolved = result end
    end
    if not resolved then
        local weapon = getComponent(world, playerId, "Weapon") or {}
        local def = WeaponDef.builtin and WeaponDef.builtin[weapon.weaponId] or nil
        resolved = {
            baseDamage = (weapon.baseDamage or (def and def.baseDamage)) or 0,
            physicalDamageBonus = (weapon.physicalDamageBonus or (def and def.physicalDamageBonus)) or 0,
        }
    end
    local computed = state.computed or {}
    local base = state.base or {}
    local strengthScale = math.max(0.5, 1 + (finiteNumber(base.strength, 10) - 10) * 0.01)
    local rawDamage = finiteNumber(resolved.baseDamage, 0)
        + finiteNumber(resolved.physicalDamageBonus, 0)
        + finiteNumber(computed.physicalDamageBonus, 0)
    rawDamage = rawDamage * (1 + finiteNumber(computed.weaponDamagePercent, 0) / 100)
    return math.max(0, math.floor(rawDamage * strengthScale + 0.5))
end

local function formatPercent(value, fractionWhenSmall)
    value = finiteNumber(value, 0)
    if fractionWhenSmall and math.abs(value) <= 1 then value = value * 100 end
    return tostring(math.floor(value + (value >= 0 and 0.5 or -0.5))) .. "%"
end

local function getDerivedValue(id, state, game, world, playerId)
    local computed = state.computed or {}
    local current = state.current or {}
    local maximum = state.max or {}
    if id == "hp" then return tostring(math.floor(finiteNumber(current.hp, 0))) .. "/" .. tostring(math.floor(finiteNumber(maximum.hp, 0))) end
    if id == "energy" then return tostring(math.floor(finiteNumber(current.energy, 0))) .. "/" .. tostring(math.floor(finiteNumber(maximum.energy, 0))) end
    if id == "damage" then return tostring(getWeaponDamage(game, world, playerId, state)) end
    if id == "critChance" then return formatPercent(computed.critChance, true) end
    if id == "blockChance" then return formatPercent(computed.blockChance, true) end
    return tostring(math.floor(finiteNumber(computed[id], 0) + 0.5))
end

local function callCanAllocate(progression, playerId, stat, state)
    if progression and type(progression.canAllocateAttribute) == "function" then
        local ok, allowed = pcall(progression.canAllocateAttribute, progression, playerId, stat)
        if ok then return allowed == true end
    end
    return finiteNumber(state.attributePoints, 0) > 0
end

local function callCanUnlock(progression, playerId, skill, state)
    if progression and type(progression.canUnlockSkill) == "function" then
        local ok, allowed = pcall(progression.canUnlockSkill, progression, playerId, skill.id)
        if ok then return allowed == true end
    end
    return finiteNumber(state.skillPoints, 0) >= finiteNumber(skill.cost, 1)
end

local function callCallback(callbacks, name, ...)
    if type(callbacks) == "table" and type(callbacks[name]) == "function" then
        pcall(callbacks[name], ...)
    end
end

local function addButton(self, button)
    self._buttons[#self._buttons + 1] = button
end

local function drawButton(graphics, self, button, label, enabled, fontSize, kind, value, scale)
    local x, y, width, height = button.x, button.y, button.width, button.height
    local frameName = enabled and "button_a" or "button_d"
    Skin.drawFrame(frameName, x, y, width, height, scale)
    local ix, iy, iw, ih = Skin.getFrameInterior(frameName, x, y, width, height, scale)
    if not enabled then
        graphics.setColor(0.10, 0.10, 0.09, 0.48)
        graphics.rectangle("fill", ix, iy, math.max(0, iw), math.max(0, ih))
    end
    graphics.setFont(font(graphics, fontSize))
    setTextColor(graphics, enabled and {0.93, 0.87, 0.72, 1} or {0.54, 0.53, 0.49, 1})
    centered(graphics, label, ix, iy + math.max(0, (ih - fontSize) / 2), iw)
    button.kind = kind or button.kind
    button.value = value or button.value
    button.enabled = enabled
    if button.kind then addButton(self, button) end
end

local function drawAttributeRows(graphics, self, x, y, width, state, progression, playerId, scale, compact)
    local geometryScale = compact and 1 or scale
    local fontScale = math.min(2, scale)
    local rowH = math.max(24, math.floor((compact and 27 or 31) * scale + 0.5))
    local fontSize = math.max(8, math.floor(11 * fontScale + 0.5))
    for index, attribute in ipairs(ATTRIBUTES) do
        local rowY = y + (index - 1) * rowH - self.scrollOffset
        if rowY + rowH >= y and rowY <= self._bodyBottom then
            setTextColor(graphics, {0.88, 0.85, 0.78, 1})
            graphics.setFont(font(graphics, fontSize))
            text(graphics, attribute.label, x + 6 * geometryScale,
                rowY + math.max(2 * geometryScale, (rowH - fontSize) / 2 - geometryScale))
            local value = finiteNumber(state.base and state.base[attribute.id], 0)
            setTextColor(graphics, {0.76, 0.73, 0.65, 1})
            text(graphics, tostring(math.floor(value + 0.5)), x + width - 58 * geometryScale,
                rowY + math.max(2 * geometryScale, (rowH - fontSize) / 2 - geometryScale))
            local buttonY = rowY + 2 * geometryScale
            local button = {
                x = x + width - 34 * geometryScale, y = buttonY,
                width = 28 * geometryScale, height = rowH - 4 * geometryScale,
            }
            local buttonVisible = buttonY >= y and buttonY + button.height <= self._bodyBottom
            drawButton(graphics, self, button, "+", callCanAllocate(progression, playerId, attribute.id, state),
                fontSize, buttonVisible and "attribute" or nil, attribute.id, scale)
            if index < #ATTRIBUTES then
                graphics.setColor(0.48, 0.44, 0.36, 0.36)
                graphics.line(x + 5 * geometryScale, rowY + rowH - geometryScale,
                    x + width - 5 * geometryScale, rowY + rowH - geometryScale)
            end
        end
    end
    return rowH * #ATTRIBUTES
end

local function drawDerivedRows(graphics, self, x, y, width, state, game, world, playerId, scale, compact)
    local geometryScale = compact and 1 or scale
    local fontScale = math.min(2, scale)
    local fontSize = math.max(7, math.floor(9 * fontScale + 0.5))
    local titleSize = math.max(8, math.floor(10 * fontScale + 0.5))
    local titleH = math.max(16, math.floor(20 * scale + 0.5))
    local rowH = math.max(15, math.floor(18 * scale + 0.5))
    local rows = math.ceil(#DERIVED / 2)
    local bodyY = y + titleH - self.scrollOffset
    if bodyY + rows * rowH >= y and bodyY <= self._bodyBottom then
        graphics.setFont(font(graphics, titleSize))
        setTextColor(graphics, {0.80, 0.73, 0.55, 1})
        text(graphics, "衍生战斗属性", x + 6 * geometryScale,
            y + geometryScale - self.scrollOffset)
    end
    local cellW = width / 2
    for index, field in ipairs(DERIVED) do
        local row = math.floor((index - 1) / 2)
        local column = (index - 1) % 2
        local rowY = bodyY + row * rowH
        if rowY + rowH >= y and rowY <= self._bodyBottom then
            local cellX = x + column * cellW
            graphics.setFont(font(graphics, fontSize))
            setTextColor(graphics, {0.76, 0.74, 0.68, 1})
            text(graphics, field.label, cellX + 6 * geometryScale, rowY + geometryScale)
            setTextColor(graphics, {0.92, 0.88, 0.79, 1})
            local value = getDerivedValue(field.id, state, game, world, playerId)
            centered(graphics, value, cellX + cellW * 0.42,
                rowY + geometryScale, cellW * 0.55 - 4 * geometryScale)
        end
    end
    return titleH + rows * rowH
end

local function localizeSkill(skill)
    local localized = SKILL_TEXT[skill.id]
    local name = localized and localized.name or skill.name or "大剑技能"
    local description = localized and localized.description or skill.description or "大剑战技。"
    return name, description
end

local function drawSkillRows(graphics, self, x, y, width, state, options, ability, progression, playerId, scale, compact)
    local geometryScale = compact and 1 or scale
    local fontScale = math.min(2, scale)
    local rowH = math.max(compact and 52 or 58, math.floor((compact and 61 or 69) * scale + 0.5))
    local fontSize = math.max(7, math.floor(9 * fontScale + 0.5))
    local titleSize = math.max(9, math.floor(12 * fontScale + 0.5))
    for index, skill in ipairs(options) do
        local rowY = y + (index - 1) * rowH - self.scrollOffset
        if rowY + rowH >= y and rowY <= self._bodyBottom then
            local unlocked = skill.unlocked == true or (ability and ability.abilities and ability.abilities[skill.id] == true)
            local name, description = localizeSkill(skill)
            local buttonW = math.max(66, math.floor(104 * scale + 0.5))
            local buttonH = math.max(18, math.floor(22 * scale + 0.5))
            local buttonX = x + width - buttonW - 4 * geometryScale
            graphics.setFont(font(graphics, titleSize))
            setTextColor(graphics, {0.91, 0.86, 0.75, 1})
            text(graphics, name, x + 7 * geometryScale, rowY + 4 * geometryScale)
            local buttonLabel
            local canUnlock = not unlocked and callCanUnlock(progression, playerId, skill, state)
            if unlocked then
                buttonLabel = skill.slot and ("已学 · 槽" .. tostring(skill.slot)) or "已学会"
            elseif canUnlock then
                buttonLabel = "解锁 · " .. tostring(finiteNumber(skill.cost, 1)) .. "点"
            else
                buttonLabel = "技能点不足"
            end
            local buttonY = rowY + 3 * geometryScale
            local buttonVisible = buttonY >= y and buttonY + buttonH <= self._bodyBottom
            drawButton(graphics, self, {x = buttonX, y = buttonY, width = buttonW, height = buttonH},
                buttonLabel, canUnlock, math.max(7, math.floor(8 * fontScale + 0.5)),
                buttonVisible and "unlock" or nil, skill.id, scale)
            graphics.setFont(font(graphics, fontSize))
            setTextColor(graphics, {0.72, 0.71, 0.66, 1})
            if type(graphics.printf) == "function" then
                graphics.printf(description, x + 7 * geometryScale,
                    rowY + math.max(25 * geometryScale, math.floor(28 * scale + 0.5)),
                    width - 14 * geometryScale, "left")
            else
                text(graphics, description, x + 7 * geometryScale, rowY + 28 * geometryScale)
            end
            if index < #options then
                graphics.setColor(0.48, 0.44, 0.36, 0.32)
                graphics.line(x + 5 * geometryScale, rowY + rowH - geometryScale,
                    x + width - 5 * geometryScale, rowY + rowH - geometryScale)
            end
        end
    end
    return rowH * #options
end

local function drawHeader(graphics, self, x, y, width, height, state, compact, scale, geometryScale)
    local fontScale = math.min(2, scale)
    local titleSize = math.max(11, math.floor(16 * fontScale + 0.5))
    graphics.setFont(font(graphics, titleSize))
    setTextColor(graphics, {0.91, 0.84, 0.68, 1})
    text(graphics, "角色与战技", x + 2 * geometryScale, y + 4 * geometryScale)
    local pointSize = math.max(8, math.floor(10 * fontScale + 0.5))
    graphics.setFont(font(graphics, pointSize))
    setTextColor(graphics, {0.88, 0.77, 0.51, 1})
    local pointText = "Lv." .. tostring(math.floor(finiteNumber(state.level, 1)))
        .. "　属性点 " .. tostring(math.floor(finiteNumber(state.attributePoints, 0)))
        .. "　技能点 " .. tostring(math.floor(finiteNumber(state.skillPoints, 0)))
    if type(graphics.printf) == "function" then
        graphics.printf(pointText, x + width * 0.43, y + 6 * geometryScale,
            width * 0.57 - 2 * geometryScale, "right")
    end
    if not compact then
        graphics.setColor(0.52, 0.47, 0.38, 0.45)
        graphics.line(x + 2 * geometryScale, y + height - geometryScale,
            x + width - 2 * geometryScale, y + height - geometryScale)
    end
end

local function drawTabs(graphics, self, x, y, width, scale, geometryScale)
    local gap = 6 * geometryScale
    local tabW = (width - gap) / 2
    local tabH = math.max(22, math.floor(27 * scale + 0.5))
    local tabs = {{id = "attributes", label = "属性"}, {id = "skills", label = "大剑战技"}}
    for index, tab in ipairs(tabs) do
        local tabX = x + (index - 1) * (tabW + gap)
        local active = self.activeTab == tab.id
        Skin.drawFrame(active and "button_a" or "button_d", tabX, y, tabW, tabH, scale)
        local ix, iy, iw, ih = Skin.getFrameInterior(active and "button_a" or "button_d",
            tabX, y, tabW, tabH, scale)
        local tabFont = math.max(8, math.floor(10 * math.min(2, scale) + 0.5))
        graphics.setFont(font(graphics, tabFont))
        setTextColor(graphics, active and {0.94, 0.87, 0.71, 1} or {0.65, 0.63, 0.57, 1})
        centered(graphics, tab.label, ix, iy + math.max(0, (ih - tabFont) / 2), iw)
        addButton(self, {kind = "tab", value = tab.id, x = tabX, y = y, width = tabW, height = tabH, enabled = true})
    end
    return tabH
end


local function drawFooter(graphics, footerX, footerW, footerY, footerH, scale, geometryScale, canScroll)
    Skin.drawFrame("status_bar", footerX, footerY, footerW, footerH, scale)
    local ix, iy, iw, ih = Skin.getFrameInterior("status_bar", footerX, footerY, footerW, footerH, scale)
    local fontSize = math.max(8, math.floor(9 * math.min(2, scale) + 0.5))
    graphics.setFont(font(graphics, fontSize))
    setTextColor(graphics, {0.88, 0.85, 0.76, 1})
    local hint = canScroll
        and "点击分配/解锁 · ↑↓滚动 · K/Esc关闭"
        or "点击分配/解锁 · K/Esc关闭"
    centered(graphics, hint, ix, iy + math.max(0, (ih - fontSize) / 2), iw)
end

local function drawModal(self, context, progression)
    local graphics = graphicsApi()
    if not graphics or not self.visible then return false end
    local game, world, playerId, activeProgression = contextValues(context, progression)
    activeProgression = activeProgression or progression
    if playerId == nil then return false end
    local width = graphics.getWidth and graphics.getWidth() or 640
    local height = graphics.getHeight and graphics.getHeight() or 480
    local layout = getModalLayout(width, height)
    if not layout then return false end
    local compact, scale, geometryScale = layout.compact, layout.scale, layout.geometryScale
    local panel = layout.panel
    local panelX, panelY, panelW, panelH = panel.x, panel.y, panel.width, panel.height
    local headerH, footerH = layout.headerHeight, layout.footerHeight
    local bodyTop, bodyBottom = layout.bodyTop, layout.bodyBottom
    local footerY, bodyH = panelY + panelH - 12 * geometryScale - footerH - 4 * geometryScale,
        layout.bodyHeight
    local state = getState(world, playerId, activeProgression)
    local ability = getComponent(world, playerId, "Ability") or {}
    local options = getSkillOptions(activeProgression, playerId, ability)
    local contentHeight = 0
    self._buttons = {}
    self._panel = panel
    self._layout = layout
    self._bodyBottom = bodyBottom
    if type(graphics.push) == "function" then pcall(graphics.push, "all") end
    local ok = pcall(function()
        graphics.setColor(0.015, 0.018, 0.02, 0.70)
        graphics.rectangle("fill", 0, 0, width, height)
        Skin.drawFrame("main_frame", panelX, panelY, panelW, panelH, scale)
        local frameX, frameY, frameW, frameH = Skin.getFrameInterior("main_frame",
            panelX, panelY, panelW, panelH, scale)
        drawHeader(graphics, self, frameX, frameY, frameW, headerH, state, compact, scale, geometryScale)

        local contentX, contentY = frameX, bodyTop
        local contentW = frameW
        if compact then
            local tabsH = drawTabs(graphics, self, contentX, contentY, contentW, scale, geometryScale)
            contentY = contentY + tabsH + 4 * geometryScale
            bodyH = math.max(20, bodyBottom - contentY)
            self._bodyBottom = bodyBottom
            local oldScissor = false
            if type(graphics.setScissor) == "function" then
                graphics.setScissor(contentX, contentY, contentW, bodyH)
                oldScissor = true
            end
            local offset = self.scrollOffset
            if self.activeTab == "skills" then
                contentHeight = drawSkillRows(graphics, self, contentX, contentY, contentW, state,
                    options, ability, activeProgression, playerId, scale, true)
            else
                local attrHeight = drawAttributeRows(graphics, self, contentX, contentY, contentW,
                    state, activeProgression, playerId, scale, true)
                contentHeight = attrHeight + 5 * geometryScale + drawDerivedRows(graphics, self,
                    contentX, contentY + attrHeight + 3 * geometryScale, contentW, state,
                    game, world, playerId, scale, true)
            end
            if oldScissor then graphics.setScissor() end
            self.maxScroll = math.max(0, contentHeight - bodyH)
            self.scrollOffset = clamp(offset, 0, self.maxScroll)
        else
            local gap = 16 * geometryScale
            local columnW = (contentW - gap) / 2
            local leftX = contentX
            local rightX = contentX + columnW + gap
            self._bodyBottom = bodyBottom
            local sectionFont = math.max(10, math.floor(12 * math.min(2, scale) + 0.5))
            graphics.setFont(font(graphics, sectionFont))
            setTextColor(graphics, {0.79, 0.72, 0.57, 1})
            text(graphics, "基础属性", leftX + 4 * geometryScale, contentY)
            centered(graphics, "大剑战技", rightX, contentY, columnW)
            local listY = contentY + 22 * geometryScale
            local skillViewH = math.max(1, bodyBottom - listY)
            local skillRowH = math.max(58, math.floor(69 * scale + 0.5))
            self.maxScroll = math.max(0, skillRowH * #options - skillViewH)
            local skillOffset = clamp(self.scrollOffset, 0, self.maxScroll)
            self.scrollOffset = 0
            if type(graphics.setScissor) == "function" then
                graphics.setScissor(leftX, listY, columnW, skillViewH)
            end
            local attrHeight = drawAttributeRows(graphics, self, leftX, listY, columnW,
                state, activeProgression, playerId, scale, false)
            drawDerivedRows(graphics, self, leftX, listY + attrHeight + 8 * geometryScale,
                columnW, state, game, world, playerId, scale, false)
            if type(graphics.setScissor) == "function" then graphics.setScissor() end
            self.scrollOffset = skillOffset
            if type(graphics.setScissor) == "function" then
                graphics.setScissor(rightX, listY, columnW, skillViewH)
            end
            contentHeight = drawSkillRows(graphics, self, rightX, listY, columnW,
                state, options, ability, activeProgression, playerId, scale, false)
            if type(graphics.setScissor) == "function" then graphics.setScissor() end
        end
        drawFooter(graphics, frameX, frameW, footerY, footerH, scale,
            geometryScale, self.maxScroll > 0)
    end)
    if type(graphics.pop) == "function" then pcall(graphics.pop) end
    return ok
end

local function createModal(callbacks)
    local modal = {
        visible = false,
        activeTab = "attributes",
        scrollOffset = 0,
        maxScroll = 0,
        _buttons = {},
        _panel = nil,
        _layout = nil,
        callbacks = callbacks or {},
    }

    function modal:open()
        self.visible = true
        self.activeTab = "attributes"
        self.scrollOffset = 0
        self.maxScroll = 0
        self._buttons = {}
        callCallback(self.callbacks, "onOpen", self)
        return true
    end

    function modal:close()
        if not self.visible then return false end
        self.visible = false
        self.scrollOffset = 0
        self.maxScroll = 0
        self._buttons = {}
        callCallback(self.callbacks, "onClose", self)
        return true
    end

    function modal:reset()
        self.visible = false
        self.activeTab = "attributes"
        self.scrollOffset = 0
        self.maxScroll = 0
        self._buttons = {}
        self._panel = nil
        self._bodyBottom = 0
        callCallback(self.callbacks, "onReset", self)
    end

    function modal:isOpen()
        return self.visible == true
    end

    function modal:setTab(tab)
        if tab ~= "attributes" and tab ~= "skills" then return false end
        self.activeTab = tab
        self.scrollOffset = 0
        return true
    end

    function modal:scrollBy(delta)
        if not self.visible then return false end
        self.scrollOffset = clamp(self.scrollOffset + finiteNumber(delta, 0), 0, self.maxScroll or 0)
        return true
    end

    function modal:spendAttribute(playerId, progression, stat)
        if not ATTRIBUTE_LOOKUP[stat] or type(progression) ~= "table" or type(progression.allocateAttribute) ~= "function" then
            return false, "invalid attribute allocation"
        end
        if type(progression.canAllocateAttribute) == "function" then
            local ok, allowed, reason = pcall(progression.canAllocateAttribute, progression, playerId, stat)
            if not ok or allowed ~= true then return false, reason or "cannot allocate attribute" end
        end
        local ok, result, detail = pcall(progression.allocateAttribute, progression, playerId, stat)
        if not ok then return false, result end
        if result then
            callCallback(self.callbacks, "onAttributeSpent", playerId, stat, detail)
        end
        return result == true, detail
    end

    function modal:unlockSkill(playerId, progression, abilityId)
        if type(abilityId) ~= "string" or type(progression) ~= "table" or type(progression.unlockSkill) ~= "function" then
            return false, "invalid skill unlock"
        end
        if type(progression.canUnlockSkill) == "function" then
            local ok, allowed, reason = pcall(progression.canUnlockSkill, progression, playerId, abilityId)
            if not ok or allowed ~= true then return false, reason or "cannot unlock skill" end
        end
        local ok, result, detail = pcall(progression.unlockSkill, progression, playerId, abilityId)
        if not ok then return false, result end
        if result then
            callCallback(self.callbacks, "onSkillUnlocked", playerId, abilityId, detail)
        end
        return result == true, detail
    end

    function modal:handleKey(key)
        if not self.visible then return false end
        if key == "tab" then
            self:setTab(self.activeTab == "attributes" and "skills" or "attributes")
            return true
        elseif key == "up" then
            self:scrollBy(-24)
            return true
        elseif key == "down" then
            self:scrollBy(24)
            return true
        elseif key == "pageup" then
            self:scrollBy(-100)
            return true
        elseif key == "pagedown" then
            self:scrollBy(100)
            return true
        end
        -- K and Escape belong to the game-level modal controller.
        return false
    end

    function modal:handleMouse(x, y, button, context, progression)
        if not self.visible or button ~= 1 then return self.visible == true end
        local game, world, playerId, activeProgression = contextValues(context, progression)
        activeProgression = activeProgression or progression
        local panel = self._panel
        if panel and (x < panel.x or x > panel.x + panel.width or y < panel.y or y > panel.y + panel.height) then
            return false
        end
        for _, item in ipairs(self._buttons) do
            if x >= item.x and x <= item.x + item.width and y >= item.y and y <= item.y + item.height then
                if item.kind == "tab" then
                    self:setTab(item.value)
                    return true
                elseif item.kind == "attribute" and item.enabled then
                    self:spendAttribute(playerId, activeProgression, item.value)
                    return true
                elseif item.kind == "unlock" and item.enabled then
                    self:unlockSkill(playerId, activeProgression, item.value)
                    return true
                end
                return true
            end
        end
        return panel ~= nil
    end

    function modal:handleWheel(delta)
        if not self.visible then return false end
        self:scrollBy(-finiteNumber(delta, 0) * 24)
        return true
    end

    function modal:draw(context, progression)
        return drawModal(self, context, progression)
    end

    return modal
end

CharacterModal.create = createModal
CharacterModal.createModal = createModal
CharacterModal.getLayoutBounds = getModalLayout
return CharacterModal
