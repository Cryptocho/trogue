-- Three leaves in the inventory binding: two weapon diagrams and the character sheet.
local Layout = require("src.ui.layout_2k")
local Viewport = require("src.ui.viewport")
local Skin = require("src.ui.skin")
local Names = require("src.ui.names")
local Trees = require("src.data.skill_trees")
local Ability = require("src.data.definitions.ability")
local K, P, text = Layout.K, Skin.PAL, Skin.text
local CharacterModal = {}

local ATTRIBUTES = {"strength", "agility", "sensing", "spirit", "magic"}
local DERIVED = {"hp", "energy", "damage", "defense", "hitRate", "dodge", "critChance", "blockChance"}
local SLOTS = {"main_hand", "off_hand", "armor", "helmet"}
local PAGES = {}
for _, treeId in ipairs(Trees.order) do PAGES[#PAGES + 1] = treeId end
PAGES[#PAGES + 1] = "attributes"

local function pageTitle(id)
    return id == "attributes" and "属性与装备" or Trees.titles[id]
end

local function playerId(game)
    if game.getPlayerId then return game:getPlayerId() end
    local first = game.world:query({"Player", "Position"})[1]
    return first and first.id
end

local function drawTabs(g, page, equipped, hover)
    for _, id in ipairs(PAGES) do
        local tab = K.tabs[id]
        local active = page == id
        local color = active and P.focus or hover == id and P.text or P.textDim
        if active then Skin.drawSoftPlate(tab.x, tab.y, tab.w, tab.h, 0.92) end
        if id == "attributes" then
            Skin.drawArt("insignia_helmet", tab.x + 28, tab.y + 18, 1)
        else
            Skin.icon("item_weapon_" .. id .. ".png", tab.x + 28, tab.y + 18, 1)
        end
        text(g, pageTitle(id), tab.x + 74, tab.y + 20, 156, 26, color)
        if id == equipped then text(g, "已装备", tab.x + 142, tab.y + 24, 80, 20, P.brassHi) end
        if active then Skin.drawArt("dart", tab.x - 8, tab.y + 18, 1) end
    end
end

local function drawSheet(g, world, id, state, points, hoveredPlus)
    local a = K.attrHeader
    text(g, "基础属性", a.x, a.y, a.w, 26, P.brassHi)
    text(g, string.format("经验 %d / %d", state.currentXP or 0, state.nextLevelXP or 50),
        a.x, a.y + 4, a.w - 10, 20, P.textDim, "right")
    for i, key in ipairs(ATTRIBUTES) do
        local row, plus = Layout.attributeRow(i), Layout.attributePlus(i)
        text(g, Names.ATTRIBUTE[key], row.x, row.y + 18, 160, 24, P.text)
        text(g, (state.attributes or {})[key] or 0, row.x + 180, row.y + 18, 80, 24, P.text, "right")
        if points > 0 then
            Skin.drawSocket(plus.x, plus.y, plus.w)
            if i == hoveredPlus then Skin.drawFocusRing(plus.x, plus.y, plus.w, "hover") end
        end
        text(g, "+", plus.x, plus.y + 8, plus.w, 24, points > 0 and P.brassHi or P.textDim, "center")
    end
    local values = Names.combatStats(world, id)
    text(g, "战斗属性", K.derivedHeader.x, K.derivedHeader.y, 300, 26, P.brassHi)
    for i, key in ipairs(DERIVED) do
        local row = Layout.derivedRow(i)
        text(g, Names.DERIVED[key], row.x, row.y + 8, 90, 22, P.textDim)
        text(g, values[key], row.x + 50, row.y + 8, 100, 21, P.text, "right")
    end
    local equipment = world:getComponent(id, "Equipment")
    local inventory = world:getComponent(id, "Inventory")
    text(g, "已装备", K.equipHeader.x, K.equipHeader.y, 300, 26, P.brassHi)
    for i, slot in ipairs(SLOTS) do
        local row = K.equipRow0
        local y = row.y + (i - 1) * row.h
        local key = equipment and equipment.slots[slot]
        local item = key and inventory and inventory.items[key]
        text(g, Names.SLOT[slot], row.x, y, 120, 22, P.textDim)
        if item then Skin.icon("item_" .. item.itemId .. ".png", row.x + 142, y - 5, 1) end
        text(g, item and Names.item(item.itemId) or "空", row.x + 194, y, row.w - 194, 22,
            item and P.text or P.textDim)
    end
    local statuses = Names.statuses(world:getComponent(id, "Buffs"))
    text(g, "当前状态", K.statusHeader.x, K.statusHeader.y, 300, 26, P.brassHi)
    local row = K.statusRow0
    if #statuses == 0 then text(g, "无", row.x, row.y, 200, 22, P.textDim) end
    for i = 1, math.min(#statuses, 15) do
        local entry = statuses[i]
        local x, y = row.x + (i - 1) % 3 * 250, row.y + math.floor((i - 1) / 3) * row.h
        if entry.icon then Skin.icon("overhead/" .. entry.icon, x, y, 2) end
        text(g, entry.name, x + 38, y + 6, 100, 20, P.text)
        text(g, entry.duration .. (entry.permanent and "" or " 回合"), x + 134, y + 6, 82, 20, P.textDim, "right")
    end
end

local function linkColor(g, learned, focus)
    local c = learned and P.brassHi or P.textDim
    g.setColor(c[1], c[2], c[3], focus and 1 or learned and 0.78 or 0.42)
end

local function drawLinks(g, nodes, ids, options, selection)
    local positions, highlighted, stems = {}, {}, {}
    for i, id in ipairs(ids) do positions[id] = nodes[i] end
    for _, parent in ipairs(Trees.requires[ids[selection]]) do highlighted[parent] = true end

    -- Vertical stems own the 2x2 corners. Butt the horizontal runs against
    -- them, so even the translucent parts of a fork are painted only once.
    for i, id in ipairs(ids) do
        local to = nodes[i]
        local tx, tip = to.x + to.w / 2, to.y - 10
        local start, straight, ready = nil, nil, true
        for _, parent in ipairs(Trees.requires[id]) do
            local from = positions[parent]
            local x, y = from.x + from.w / 2, from.y + from.h + 4
            local learned = options[parent].unlocked
            ready = ready and learned
            local bend = stems[parent]
            if not bend then
                bend = math.floor((y + tip - 6) / 2)
                stems[parent] = bend
                linkColor(g, learned, highlighted[parent])
                g.rectangle("fill", x - 1, y, 2, bend + 2 - y)
            end
            if x == tx then
                straight = bend + 2
            else
                start = math.min(start or bend, bend)
                linkColor(g, learned, i == selection)
                g.rectangle("fill", math.min(x, tx) + 1, bend, math.abs(x - tx) - 2, 2)
            end
        end
        start = straight or start
        if start then
            linkColor(g, ready, i == selection)
            g.rectangle("fill", tx - 1, start, 2, tip - 6 - start)
            for j = 0, 3 do g.rectangle("fill", tx - 1 - j * 2, tip - 2 * j, 2 + j * 4, 2) end
        end
    end
end

local function drawTree(g, page, options, selection, hover)
    local nodes, ids = K.nodes[page], Trees[page]
    g.push("all")
    drawLinks(g, nodes, ids, options, selection)
    g.pop()
    for i, id in ipairs(ids) do
        local node, option = nodes[i], options[id]
        local x, y = node.x + 32, node.y
        local selected = i == selection
        local known, available = option.unlocked, option.available
        if known then Skin.drawSocket(x, y, 72) else Skin.drawCell(x, y, 72) end
        Skin.icon(Names.SKILL_ICONS[id], x + 4, y + 4, 2,
            (known or selected or i == hover) and 1 or available and 0.88 or 0.54)
        if selected or i == hover then Skin.drawFocusRing(x, y, 72, selected and "cursor" or "hover") end
        if available then
            text(g, "+", x + 74, y + 26, 30, 26, P.focus, "center", true)
        elseif not known then
            Skin.drawArt("lock", x + 74, y + 20)
        end
        local color = selected and P.focus or known and P.good or available and P.text or P.textDim
        text(g, Names.SKILL[id], node.x, y + 82, node.w, 23, color, "center", true)
    end
end

local function reasonText(reason)
    if reason == "not enough skill points" then return "技能点不足" end
    if reason and reason:find("[\128-\255]") then return reason end
    return "暂不可学习"
end

local function abilityDefinition(game, id)
    local engine = game and game.ruleEngine
    local runtime = engine and engine.getAbilityDef and engine:getAbilityDef(id)
    return runtime or Ability.builtin[id]
end

local function useHint(def, option)
    if option.hint then return option.hint end
    if (def.mode or option.mode) == Ability.Mode.PASSIVE then
        return "装备对应武器后自动生效，无需施放。"
    end
    if def.targetType == "self" then return "按下快捷键立即施放，无需选择目标。" end
    if def.requiresPassableTarget then return "选择金色标记的空地落脚，右键取消。" end
    if def.targetType == "area" then return "点选敌人所在格，红色轮廓标出斩击范围。" end
    return "点选相邻敌人发动攻击，右键取消。"
end

local function drawDetails(g, game, entity, options, id, hovered, message)
    local x, w = 1750, 736
    local option = options[id]
    local def = abilityDefinition(game, id) or {id = id}
    local skillName = Names.SKILL[id] or id
    Skin.drawArt("blade", 1908, 838, 1, 0.82)
    text(g, skillName, x, 896, 240, 31, P.text)
    local meta = "被动"
    local slot = option.slot or def.hotbarSlot
    if slot then
        local costDefinition = def.id and def or {id = id, cost = def.cost}
        meta = string.format("快捷键 %d　精力 %d　冷却 %d 回合", slot,
            Names.skillCost(game.ruleEngine, entity, costDefinition), def.cooldown or 0)
    end
    text(g, meta, x, 902, w, 22, P.info, "right")
    local lines = Skin.wrap(def.description or option.description or "", w, 23)
    for i, line in ipairs(lines) do text(g, line, x, 948 + (i - 1) * 32, w, 23, P.text) end
    text(g, useHint(def, option), x, 1058, w, 21, P.textDim)
    local parents = Trees.requires[id]
    if #parents == 0 then
        text(g, "起始战技 · 无前置", x, 1114, w, 22, P.textDim)
    else
        text(g, "需全部习得", x, 1114, w, 22, P.textDim)
        for i, parent in ipairs(parents) do
            local known = options[parent].unlocked
            text(g, Names.SKILL[parent] .. (known and " · 已学" or " · 未学"),
                x + 150 + (i - 1) * 222, 1114, 220, 22, known and P.good or P.brassHi)
        end
    end
    local treeId = Trees.treeBySkill[id]
    local replacementBase = Trees.hotbarReplacements[treeId][id]
    local alternate = Trees.exclusiveWith[id][1]
    local blocked = alternate and options[alternate].unlocked
    local warning, color
    if alternate and replacementBase then
        warning = "替换" .. Names.SKILL[replacementBase] .. "，与「"
            .. Names.SKILL[alternate] .. "」二选一"
        color = P.brassHi
    elseif alternate then
        warning = "与「" .. Names.SKILL[alternate] .. "」二选一"
        color = P.brassHi
    elseif option.unlocked and not option.hotbar then
        for _, replacementId in ipairs(Trees.replacementOptions[treeId][id] or {}) do
            if options[replacementId].unlocked then
                warning = "已被「" .. Names.SKILL[replacementId] .. "」替换"
                break
            end
        end
    end
    if warning then text(g, warning, x, 1174, 456, 21, color or P.textDim) end
    local action = K.skillAction
    local label, ink = reasonText(option.reason), P.textDim
    if blocked then label, ink = "已选择" .. Names.SKILL[alternate], P.danger
    elseif option.unlocked then label, ink = "已习得", P.good
    elseif option.available then
        label, ink = "学习 · " .. option.cost .. " 技能点", hovered and P.focus or P.text
        Skin.drawArt("vermilion", action.x - 18, action.y + 18, 1, hovered and 1 or 0.8)
        if hovered then Skin.drawArt("dart", action.x, action.y + 18, 1) end
    end
    text(g, message or label, action.x, action.y + 21, action.w, 24, ink, "center", true)
end

local function drawModal(self, game, progression)
    local g = love and love.graphics
    if not g then return false end
    local world, id = game.world, playerId(game)
    local state = progression and progression.getState and progression:getState(id) or {}
    local player = world:getComponent(id, "Player") or {}
    local weapon = world:getComponent(id, "Weapon")
    local equipped = weapon and Trees.weaponTrees[weapon.weaponId]
    local points = player.attributePoints or 0
    if not self.activeTab then self:setTab(equipped or PAGES[1]) end
    local page = self.activeTab
    local hover, index
    if love.mouse and love.mouse.getPosition then
        local mx, my = love.mouse.getPosition()
        local x, y = Viewport.mouseToLogical(mx, my, g)
        if x then hover, index = Layout.hitTest(x, y, "k", page) end
    end
    Skin.drawBinding(Layout.DOCK, "角色与战技", string.format("Lv.%d　属性点 %d　技能点 %d",
        player.level or 1, points, player.skillPoints or 0))
    drawTabs(g, page, equipped, hover == "tab" and index)
    local footer = K.footer
    local hint = "点选战技查看详情　·　+ 表示可学习"
    if page == "attributes" then
        drawSheet(g, world, id, state, points, hover == "attr_plus" and index)
        hint = "点击 + 分配属性点"
    else
        local options = {}
        if progression and progression.getSkillOptions then
            for _, option in ipairs(progression:getSkillOptions(id)) do options[option.id] = option end
        end
        for _, skill in ipairs(Trees[page]) do options[skill] = options[skill] or {} end
        local selected = Trees[page][self.selection]
        drawTree(g, page, options, self.selection, hover == "skill_node" and index)
        drawDetails(g, game, id, options, selected, hover == "skill_action", self.message)
        self.learnable = options[selected].available and selected or nil
        if equipped ~= page then hint = "当前仅预览　·　关闭后按 I 切换武器" end
    end
    text(g, hint, footer.x, footer.y + 12, footer.w, 21, P.textDim)
    text(g, "K / Esc 关闭", footer.x, footer.y + 12, footer.w, 21, P.text, "right")
    return true
end

local function createModal(callbacks)
    callbacks = callbacks or {}
    local modal = {visible = false}
    function modal:open()
        self.visible, self.activeTab, self.learnable = true, nil, nil
        if callbacks.onOpen then callbacks.onOpen(self) end
        return true
    end
    function modal:close()
        if not self.visible then return false end
        self.visible = false
        if callbacks.onClose then callbacks.onClose(self) end
        return true
    end
    function modal:reset()
        self.visible = false
        if callbacks.onReset then callbacks.onReset(self) end
    end
    function modal:isOpen() return self.visible end
    function modal:setTab(page)
        self.activeTab = page
        self.selection = Trees.initialSelection[page] or 1
        self.learnable, self.message = nil, nil
    end
    function modal:spendAttribute(id, progression, stat)
        local ok, detail = progression:allocateAttribute(id, stat)
        if ok and callbacks.onAttributeSpent then callbacks.onAttributeSpent(id, stat, detail) end
        return ok, detail
    end
    function modal:unlockSkill(id, progression, skill)
        local ok, detail = progression:unlockSkill(id, skill)
        if ok and callbacks.onSkillUnlocked then callbacks.onSkillUnlocked(id, skill, detail) end
        return ok, detail
    end
    function modal:handleKey(key)
        if not self.visible then return false end
        if key == "escape" or key == "k" or key == "tab" then return self:close() end
        if key == "left" or key == "right" then
            for i, page in ipairs(PAGES) do
                if page == self.activeTab then
                    self:setTab(PAGES[(i - 1 + (key == "left" and -1 or 1)) % #PAGES + 1])
                    return true
                end
            end
        end
        return false
    end
    function modal:handleMouse(x, y, button, game, progression)
        if not self.visible or button ~= 1 then return false end
        local kind, index = Layout.hitTest(x, y, "k", self.activeTab)
        if kind == "tab" then
            self:setTab(index)
        elseif kind == "attr_plus" and progression then
            self:spendAttribute(playerId(game), progression, ATTRIBUTES[index])
        elseif kind == "skill_node" then
            self.selection, self.message, self.learnable = index, nil, nil
        elseif kind == "skill_action" and self.learnable then
            local ok, reason = self:unlockSkill(playerId(game), progression, self.learnable)
            self.message, self.learnable = ok and "学习成功" or reasonText(reason), nil
        end
        return kind ~= nil
    end
    function modal:handleWheel() return false end
    function modal:draw(game, progression)
        if not self.visible then return false end
        return drawModal(self, game, progression)
    end
    return modal
end

CharacterModal.create = createModal
function CharacterModal.getLayoutBounds()
    return {scale = Layout.UI_ART, panel = Layout.DOCK, body = K.body, footer = K.footer}
end

return CharacterModal
