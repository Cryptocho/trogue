-- Trogue M4 character panel: one fixed 2560x1440 page inside the right dock.
--
-- Attributes on the left, all six Greatsword skills on the right, always
-- visible without scrolling. Legacy abilities that have no hotbar slot are
-- never listed here.
local Layout = require("src.ui.layout_2k")
local Skin = require("src.ui.skin")
local Names = require("src.ui.names")

local CharacterModal = {}

local ATTRIBUTE_IDS = {"strength", "agility", "sensing", "spirit", "magic"}
local DERIVED_IDS = {"hp", "energy", "damage", "defense", "hitRate", "dodge", "critChance", "blockChance"}
local SKILL_ORDER = {
    "basic_attack",
    "gs_step_slash",
    "gs_heavy_cleave",
    "gs_stance",
    "gs_wolf_leap",
    "gs_brutal_training",
}
local AbilityDef = require("src.data.definitions.ability")
local SKILL_SLOT_LABEL = {
    basic_attack = "1", gs_step_slash = "2", gs_heavy_cleave = "3",
    gs_stance = "4", gs_wolf_leap = "5", gs_brutal_training = "被动",
}
local SLOT_ORDER = {"main_hand", "off_hand", "armor", "helmet"}

CharacterModal.SKILL_ORDER = SKILL_ORDER

local lastButtons = {}

local function graphicsApi()
    local loveApi = rawget(_G, "love")
    if type(loveApi) ~= "table" or type(loveApi.graphics) ~= "table" then return nil end
    return loveApi.graphics
end

local function finiteNumber(value, fallback)
    if type(value) == "number" and value == value
        and value ~= math.huge and value ~= -math.huge then
        return value
    end
    return fallback or 0
end

local function setColor(graphics, color, alpha)
    graphics.setColor(color[1], color[2], color[3], (color[4] or 1) * (alpha or 1))
end

local drawText = Skin.text

local function hovered(rect)
    if not love.mouse or not love.mouse.getPosition then return false end
    return Layout.inside(rect, love.mouse.getPosition())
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
        local ok, id = pcall(game.getPlayerId, game)
        if ok and id ~= nil then return id end
    end
    if world and type(world.query) == "function" then
        local ok, players = pcall(world.query, world, {"Player", "Position"})
        if ok and type(players) == "table" and players[1] then
            return players[1].id or players[1].entityId
        end
    end
    return nil
end

local function getSkillOptions(progression, playerId, ability)
    local byId = {}
    if progression and type(progression.getSkillOptions) == "function" then
        local ok, options = pcall(progression.getSkillOptions, progression, playerId)
        if ok and type(options) == "table" then
            for _, option in ipairs(options) do
                if type(option) == "table" and type(option.id) == "string" then
                    byId[option.id] = option
                end
            end
        end
    end
    local result = {}
    for _, id in ipairs(SKILL_ORDER) do
        local option = byId[id] or {}
        local unlocked = option.unlocked
        if unlocked == nil then
            unlocked = type(ability) == "table" and type(ability.abilities) == "table"
                and ability.abilities[id] == true
        end
        result[#result + 1] = {
            id = id,
            name = Names.SKILL[id] or id,
            description = Names.SKILL_DESC[id],
            cost = finiteNumber(option.cost, 1),
            unlocked = unlocked == true,
            available = option.available ~= false,
        }
    end
    return result
end

local function getState(world, playerId, progression)
    if progression and type(progression.getState) == "function" then
        local ok, state = pcall(progression.getState, progression, playerId)
        if ok and type(state) == "table" then return state end
    end
    return {}
end

local function attributeValue(state, statId)
    local attributes = state.attributes or state.stats or {}
    return finiteNumber(attributes[statId], 0)
end

local function callCallback(callbacks, name, ...)
    if type(callbacks) ~= "table" or type(callbacks[name]) ~= "function" then return end
    pcall(callbacks[name], ...)
end

-- ---------------------------------------------------------------- drawing
local function addButton(self, button)
    self._buttons[#self._buttons + 1] = button
    lastButtons = self._buttons
end

local function drawAttributeRows(graphics, self, state, canAllocate)
    local pal = Skin.PAL
    local header = Layout.K.attrHeader
    drawText(graphics, "基础属性", header.x, header.y + 4, header.w, 24, pal.brassHi, "left")
    drawText(graphics, string.format("经验 %d / %d", state.currentXP or 0, state.nextLevelXP or 50),
        header.x, header.y + 6, header.w - 10, 20, pal.textDim, "right")
    for index, statId in ipairs(ATTRIBUTE_IDS) do
        local row = Layout.attributeRow(index)
        drawText(graphics, Names.ATTRIBUTE[statId], row.x, row.y + 18, 160, 24, pal.text, "left")
        drawText(graphics, tostring(math.floor(attributeValue(state, statId) + 0.5)),
            row.x + 180, row.y + 18, 80, 24, pal.text, "right")
        local plus = Layout.attributePlus(index)
        Skin.drawCell(plus.x, plus.y, plus.w)
        if canAllocate and hovered(plus) then Skin.drawFocusRing(plus.x, plus.y, plus.w, "hover") end
        drawText(graphics, "+", plus.x, plus.y + 8, plus.w, 24,
            canAllocate and pal.brassHi or pal.textDim, "center")
        addButton(self, {kind = "attr_plus", id = statId, index = index,
            x = plus.x, y = plus.y, w = plus.w, h = plus.h, enabled = canAllocate == true})
        graphics.setColor(pal.gap[1], pal.gap[2], pal.gap[3], 1)
        graphics.rectangle("fill", row.x, row.y + row.h - 2, row.w, 2)
    end
end

local function drawDerivedRows(graphics, world, playerId)
    local pal = Skin.PAL
    local header = Layout.K.derivedHeader
    local values = Names.combatStats(world, playerId)
    drawText(graphics, "战斗属性", header.x, header.y + 4, header.w, 24, pal.brassHi, "left")
    for index, id in ipairs(DERIVED_IDS) do
        local row = Layout.derivedRow(index)
        drawText(graphics, Names.DERIVED[id], row.x, row.y + 8, 90, 22, pal.textDim, "left")
        drawText(graphics, values[id], row.x + 50, row.y + 8, 100, 21,
            pal.text, "right")
    end
end

local function drawStatusBlock(graphics, world, playerId)
    local pal = Skin.PAL
    local header = Layout.K.statusHeader
    drawText(graphics, "当前状态", header.x, header.y + 4, header.w, 24, pal.brassHi, "left")
    local buffs = getComponent(world, playerId, "Buffs")
    local rows = Names.statuses(buffs)
    if #rows == 0 then
        drawText(graphics, "无", Layout.K.statusRow0.x, Layout.K.statusRow0.y + 6, 200, 22,
            pal.textDim, "left")
        return
    end
    local compact = #rows > 6
    for index, entry in ipairs(rows) do
        local row = Layout.K.statusRow0
        local line = compact and math.floor((index - 1) / 2) or (index - 1)
        local x = row.x + (compact and (index - 1) % 2 * 170 or 0)
        local y = row.y + line * row.h
        if entry.icon then Skin.icon("overhead/" .. entry.icon, x, y + 2) end
        drawText(graphics, entry.name, x + 38, y + 6, 100, 20, pal.text)
        local suffix = entry.duration .. ((compact or entry.permanent) and "" or " 回合")
        drawText(graphics, suffix, x + 120, y + 6, compact and 42 or 200, 20, pal.textDim, "right")
    end
end

local function drawEquipmentBlock(graphics, world, playerId)
    local pal = Skin.PAL
    local header = Layout.K.equipHeader
    drawText(graphics, "已装备", header.x, header.y + 4, header.w, 24, pal.brassHi, "left")
    local equip = getComponent(world, playerId, "Equipment")
    local inventory = getComponent(world, playerId, "Inventory")
    local slots = equip and equip.slots or {}
    for index, slotId in ipairs(SLOT_ORDER) do
        local row = Layout.K.equipRow0
        local y = row.y + (index - 1) * row.h
        drawText(graphics, Names.SLOT[slotId], row.x, y + 6, 120, 22, pal.textDim, "left")
        local key = slots[slotId]
        local item = key and inventory and inventory.items and inventory.items[key]
        drawText(graphics, item and Names.item(item.itemId) or "空", row.x + 120, y + 6,
            row.w - 120, 22, item and pal.text or pal.textDim, "right")
    end
end

local function drawSkillRows(graphics, self, options, canUnlock)
    local pal = Skin.PAL
    local header = Layout.K.skillHeader
    drawText(graphics, "大剑战技", header.x, header.y + 4, header.w, 24, pal.brassHi, "left")
    for index, option in ipairs(options) do
        local row = Layout.skillRow(index)
        if hovered(row) then
            setColor(graphics, pal.brassHi, 0.05)
            graphics.rectangle("fill", row.x, row.y, row.w, row.h - 2)
        end
        setColor(graphics, pal.bevel)
        graphics.rectangle("fill", row.x, row.y + row.h - 2, row.w, 2)
        Skin.drawCell(row.x + 4, row.y + 12, 72)
        Skin.icon(Names.SKILL_ICONS[option.id], row.x + 8, row.y + 16)
        drawText(graphics, SKILL_SLOT_LABEL[option.id], row.x + 4, row.y + 94,
            72, 20, pal.brassHi, "center")
        drawText(graphics, option.name, row.x + 94, row.y + 16, 158, 26, pal.text, "left")
        local def = AbilityDef.builtin[option.id]
        local meta = option.id == "gs_brutal_training" and "被动效果" or
            string.format("精力 %d　冷却 %d 回合", def.cost.energy or 0, def.cooldown)
        drawText(graphics, meta, row.x + 94, row.y + 57, row.w - 108, 20, pal.info)
        for lineIndex, line in ipairs(option.description) do
            drawText(graphics, line, row.x + 94, row.y + 90 + (lineIndex - 1) * 30,
                row.w - 100, 20, pal.textDim)
        end
        -- state chip
        local action = Layout.skillAction(index)
        local label, colour
        if option.unlocked then
            label, colour = "已学", pal.good
        elseif option.available and canUnlock then
            label, colour = "解锁 · " .. tostring(math.floor(option.cost)) .. "点", pal.brassHi
        else
            label, colour = "解锁 · " .. tostring(math.floor(option.cost)) .. "点", pal.textDim
        end
        local enabled = not option.unlocked and option.available and canUnlock
        if not option.unlocked then
            setColor(graphics, enabled and pal.brassHi or pal.rim)
            graphics.rectangle("fill", action.x, action.y, action.w, action.h)
            setColor(graphics, enabled and hovered(action) and pal.bevel or pal.well)
            graphics.rectangle("fill", action.x + 2, action.y + 2, action.w - 4, action.h - 4)
        end
        drawText(graphics, label, action.x, action.y + 6, action.w, 20, colour, "center")
        addButton(self, {kind = "skill_action", id = option.id, index = index,
            x = action.x, y = action.y, w = action.w, h = action.h,
            enabled = enabled})
    end
end

local function drawModal(self, context, progression)
    local graphics = graphicsApi()
    if not graphics then return false end
    local world = type(context) == "table" and context.world or nil
    local playerId = getPlayerId(context, world)
    local state = getState(world, playerId, progression)
    local ability = getComponent(world, playerId, "Ability") or {}
    local player = getComponent(world, playerId, "Player") or {}
    self._buttons = {}
    local dock = Layout.DOCK
    Skin.drawPanel(dock.x, dock.y, dock.w, dock.h)
    local ix, iy, iw = Skin.getPanelInterior(dock.x, dock.y, dock.w, dock.h)
    Skin.drawArt("engraving", ix, iy)
    setColor(graphics, Skin.PAL.brass)
    graphics.rectangle("fill", ix, iy + Layout.DOCK_TITLE_H - 8, iw, 2)
    drawText(graphics, "角色与战技", ix + 16, iy + 12, 400, 30, Skin.PAL.text, "left")
    local points, sp = player.attributePoints or 0, player.skillPoints or 0
    drawText(graphics, string.format("Lv.%d　属性点 %d　技能点 %d", player.level or 1, points, sp),
        ix + 16, iy + 16, iw - 32, 22, Skin.PAL.brassHi, "right")
    setColor(graphics, Skin.PAL.bevel)
    graphics.rectangle("fill", Layout.K.skillColumn.x - 15, Layout.K.body.y, 2, Layout.K.body.h - 16)
    drawAttributeRows(graphics, self, state, points > 0)
    drawDerivedRows(graphics, world, playerId)
    drawStatusBlock(graphics, world, playerId)
    drawEquipmentBlock(graphics, world, playerId)
    drawSkillRows(graphics, self, getSkillOptions(progression, playerId, ability), sp > 0)
    local footer = Layout.K.footer
    setColor(graphics, Skin.PAL.brass)
    graphics.rectangle("fill", footer.x, footer.y - 8, footer.w, 2)
    drawText(graphics, "点击 + 分配属性　·　点击解锁学习战技", footer.x, footer.y + 12,
        footer.w, 21, Skin.PAL.textDim, "left")
    drawText(graphics, "K / Esc 关闭", footer.x, footer.y + 12, footer.w, 21, Skin.PAL.text, "right")
    self._panel = {x = Layout.DOCK.x, y = Layout.DOCK.y, w = Layout.DOCK.w, h = Layout.DOCK.h}
    self._layout = Layout.K
    return true
end

-- ---------------------------------------------------------------- instance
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
        self.scrollOffset = 0
        self.maxScroll = 0
        self._buttons = {}
        callCallback(self.callbacks, "onOpen", self)
        return true
    end

    function modal:close()
        if not self.visible then return false end
        self.visible = false
        self._buttons = {}
        callCallback(self.callbacks, "onClose", self)
        return true
    end

    function modal:reset()
        self.visible = false
        self.scrollOffset = 0
        self.maxScroll = 0
        self._buttons = {}
        self._panel = nil
        callCallback(self.callbacks, "onReset", self)
    end

    function modal:isOpen()
        return self.visible == true
    end

    -- The panel is a single page now; these stay for API compatibility.
    function modal:setTab()
        return true
    end

    function modal:scrollBy()
        return false
    end

    function modal:getButtons()
        return self._buttons
    end

    function modal:spendAttribute(playerId, progression, stat)
        if type(progression) ~= "table" or type(progression.allocateAttribute) ~= "function" then
            return false, "invalid attribute allocation"
        end
        if type(progression.canAllocateAttribute) == "function" then
            local ok, allowed, reason = pcall(progression.canAllocateAttribute, progression, playerId, stat)
            if not ok or allowed ~= true then return false, reason or "cannot allocate attribute" end
        end
        local ok, result, detail = pcall(progression.allocateAttribute, progression, playerId, stat)
        if not ok then return false, result end
        if result then callCallback(self.callbacks, "onAttributeSpent", playerId, stat, detail) end
        return result == true, detail
    end

    function modal:unlockSkill(playerId, progression, abilityId)
        if type(abilityId) ~= "string" or type(progression) ~= "table"
            or type(progression.unlockSkill) ~= "function" then
            return false, "invalid skill unlock"
        end
        if type(progression.canUnlockSkill) == "function" then
            local ok, allowed, reason = pcall(progression.canUnlockSkill, progression, playerId, abilityId)
            if not ok or allowed ~= true then return false, reason or "cannot unlock skill" end
        end
        local ok, result, detail = pcall(progression.unlockSkill, progression, playerId, abilityId)
        if not ok then return false, result end
        if result then callCallback(self.callbacks, "onSkillUnlocked", playerId, abilityId, detail) end
        return result == true, detail
    end

    function modal:handleKey(key)
        if not self.visible then return false end
        if key == "escape" or key == "k" or key == "tab" then
            self:close()
            return true
        end
        return false
    end

    function modal:handleMouse(x, y, button, context, progression)
        if not self.visible then return false end
        if button ~= 1 then return false end
        local world = type(context) == "table" and context.world or nil
        local playerId = getPlayerId(context, world)
        for _, entry in ipairs(self._buttons) do
            if x >= entry.x and x < entry.x + entry.w and y >= entry.y and y < entry.y + entry.h then
                if entry.kind == "attr_plus" then
                    if entry.enabled then self:spendAttribute(playerId, progression, entry.id) end
                    return true
                elseif entry.kind == "skill_action" then
                    if entry.enabled then self:unlockSkill(playerId, progression, entry.id) end
                    return true
                end
            end
        end
        return false
    end

    function modal:handleWheel()
        return false
    end

    function modal:draw(context, progression)
        if not self.visible then return false end
        return drawModal(self, context, progression)
    end

    return modal
end

CharacterModal.create = createModal
CharacterModal.createModal = createModal

function CharacterModal.getButtons()
    return lastButtons
end

function CharacterModal.getLayoutBounds()
    return {
        scale = Layout.UI_ART,
        panel = {x = Layout.DOCK.x, y = Layout.DOCK.y, w = Layout.DOCK.w, h = Layout.DOCK.h},
        body = Layout.K.body,
        skillColumn = Layout.K.skillColumn,
        attrColumn = Layout.K.attrColumn,
        footer = Layout.K.footer,
    }
end

return CharacterModal
