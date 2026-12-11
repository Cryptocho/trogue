local Viewport = require("src.ui.viewport")
local GameHUD = require("src.ui.game_hud")
local CharacterModal = require("src.ui.character_modal")
local Skin = require("src.ui.skin")

local function assertEqual(actual, expected, message)
    if actual ~= expected then
        error((message or "values differ") .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual), 2)
    end
end

local function assertTrue(value, message)
    if not value then error(message or "expected true", 2) end
end

local function assertNear(actual, expected, message)
    if math.abs(actual - expected) > 0.001 then
        error((message or "values differ") .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual), 2)
    end
end

local function makeFont(size)
    return {
        size = size,
        getHeight = function(self) return self.size end,
        getWidth = function(self, text) return #tostring(text or "") * self.size * 0.5 end,
        getWrap = function(_, _, text) return 1, {text} end,
    }
end

local function makeGraphics()
    local width, height = 640, 480
    local currentFont = makeFont(12)
    local fontSizes = {}
    local graphics = {
        setColor = function() end,
        rectangle = function() end,
        line = function() end,
        print = function() end,
        printf = function() end,
        setScissor = function() end,
        push = function() end,
        pop = function() end,
        getWidth = function() return width end,
        getHeight = function() return height end,
        setFont = function(value)
            currentFont = value
            if value and value.size then fontSizes[#fontSizes + 1] = value.size end
        end,
        getFont = function() return currentFont end,
        newFont = function(_, size)
            if type(size) ~= "number" then size = 12 end
            return makeFont(size)
        end,
    }
    return graphics, function(w, h) width, height = w, h end, fontSizes
end

local function createModalFixture()
    local state = {
        level = 3,
        currentXP = 0,
        nextLevelXP = 50,
        attributePoints = 1,
        skillPoints = 6,
        base = {strength = 12, agility = 10, sensing = 10, spirit = 10, magic = 10},
        computed = {critChance = 0.1, blockChance = 0.05},
        current = {hp = 40, energy = 20},
        max = {hp = 50, energy = 30},
    }
    local ability = {abilities = {}, cooldowns = {}}
    local components = {
        Player = {level = 3, attributePoints = 1, skillPoints = 6},
        Stats = {base = state.base, computed = state.computed, current = state.current, max = state.max},
        Ability = ability,
    }
    local world = {
        query = function()
            return {{id = 1, components = components}}
        end,
        getComponent = function(_, _, name)
            return components[name]
        end,
    }
    local unlocked = {}
    local options = {
        {id = "gs_heavy_cleave", name = "重劈", cost = 1, slot = 3},
        {id = "gs_stance", name = "大剑架势", cost = 1, slot = 4},
        {id = "gs_wolf_leap", name = "狼跃", cost = 1, slot = 5},
        {id = "gs_brutal_training", name = "残酷训练", cost = 1},
        {id = "skill_five", name = "第五战技", description = "测试滚动。", cost = 1},
        {id = "skill_six", name = "第六战技", description = "测试滚动。", cost = 1},
    }
    local progression = {
        getState = function() return state end,
        getSkillOptions = function() return options end,
        canAllocateAttribute = function() return true end,
        canUnlockSkill = function(_, _, id) return not unlocked[id] end,
        allocateAttribute = function() return true end,
        unlockSkill = function(_, _, id)
            unlocked[id] = true
            return true
        end,
    }
    local context = {
        world = world,
        getPlayerId = function() return 1 end,
    }
    return context, progression, unlocked
end

local function checkViewportLayouts()
    local cases = {
        {320, 240, 0.5},
        {640, 480, 1},
        {1920, 1080, 2.25},
        {2560, 1440, 3},
        {2560, 600, 1.25},
    }
    for _, case in ipairs(cases) do
        local width, height, expectedScale = case[1], case[2], case[3]
        local scale = Viewport.uiScale(width, height)
        assertNear(scale, expectedScale, "shared UI scale for " .. width .. "x" .. height)

        local hud = GameHUD.getLayoutBounds(width, height)
        assertNear(hud.scale, scale, "HUD uses shared scale")
        assertTrue(hud.hotbar.x >= 0 and hud.hotbar.x + hud.hotbar.width <= width,
            "hotbar fits viewport at " .. width .. "x" .. height)
        assertTrue(hud.bar.x >= 0 and hud.bar.x + hud.bar.width <= width,
            "health bar fits viewport")
        assertTrue(hud.energyBar.x >= 0 and hud.energyBar.x + hud.energyBar.width <= width,
            "energy bar fits viewport")
        assertTrue(hud.badge.x >= 0 and hud.badge.x + hud.badge.width <= width,
            "level badge fits viewport")
        assertTrue(hud.boss.x >= 0 and hud.boss.x + hud.boss.width <= width,
            "boss panel fits viewport")
        local terminalX = (width - hud.runEnd.width) / 2
        local terminalY = (height - hud.runEnd.height) / 2
        assertTrue(terminalX >= 0 and terminalX + hud.runEnd.width <= width
            and terminalY >= 0 and terminalY + hud.runEnd.height <= height,
            "terminal panel fits viewport")

        local modal = CharacterModal.getLayoutBounds(width, height)
        assertNear(modal.scale, scale, "modal uses shared scale")
        assertTrue(modal.panel.x >= 0 and modal.panel.y >= 0
            and modal.panel.x + modal.panel.width <= width
            and modal.panel.y + modal.panel.height <= height,
            "character panel fits viewport at " .. width .. "x" .. height)
        assertTrue(modal.bodyHeight > 0 and modal.bodyBottom < modal.panel.y + modal.panel.height,
            "modal body and footer stay inside panel")
    end

    local qhdHud = GameHUD.getLayoutBounds(2560, 1440)
    local qhdInsets = Skin.getFrameInsets("gear_frame")
    assertTrue(qhdHud.hotbar.slotSize >= (qhdInsets.left + qhdInsets.right) * 3 + 64,
        "QHD ability slots hold the real frame rails plus a whole 64 px icon")
    assertTrue(qhdHud.hotbar.slotSize % 1 == 0, "QHD ability slots stay on whole pixels")
    assertTrue(qhdHud.badge.width >= 270, "QHD level badge is proportionally sized")
    local compactModal = CharacterModal.getLayoutBounds(320, 240)
    assertTrue(compactModal.compact, "320x240 modal keeps compact interaction layout")
    assertEqual(compactModal.panel.x, 6, "compact modal keeps centered safe margin")
    assertEqual(compactModal.geometryScale, 1, "compact geometry avoids double scaling")
end

local function checkModalDrawAndHitboxes()
    local graphics, setViewport, fontSizes = makeGraphics()
    local previousLove = rawget(_G, "love")
    _G.love = {graphics = graphics}
    local ok, failure = pcall(function()
        local context, progression, unlocked = createModalFixture()
        local modal = CharacterModal.create()
        modal:open()

        setViewport(320, 240)
        assertTrue(modal:draw(context, progression), "compact modal draws")
        local skillsTab
        for _, button in ipairs(modal._buttons) do
            if button.kind == "tab" and button.value == "skills" then skillsTab = button end
        end
        assertTrue(skillsTab ~= nil, "compact modal exposes the drawn Skills tab hitbox")
        assertTrue(skillsTab.x + skillsTab.width <= modal._panel.x + modal._panel.width
            and skillsTab.y + skillsTab.height <= modal._panel.y + modal._panel.height,
            "compact Skills tab stays inside the modal panel")
        assertTrue(modal:handleMouse(skillsTab.x + skillsTab.width / 2,
            skillsTab.y + skillsTab.height / 2, 1, context, progression),
            "compact Skills tab click is handled")
        assertEqual(modal.activeTab, "skills", "compact click selects Skills")

        assertTrue(modal:draw(context, progression), "compact Skills tab draws")
        local firstUnlock
        for _, button in ipairs(modal._buttons) do
            if button.kind == "unlock" and button.enabled then firstUnlock = button; break end
        end
        assertTrue(firstUnlock ~= nil, "compact Skills list exposes a drawn eligible unlock")
        assertTrue(firstUnlock.x >= modal._panel.x and firstUnlock.x + firstUnlock.width <= modal._panel.x + modal._panel.width,
            "compact unlock button remains inside panel")
        assertTrue(firstUnlock.y + firstUnlock.height <= modal._bodyBottom,
            "compact unlock hitbox matches its visible drawing")
        assertTrue(modal.maxScroll > 0, "compact Skills list can scroll")
        modal:handleWheel(-1)
        assertTrue(modal.scrollOffset > 0, "compact wheel input scrolls the Skills list")
        assertTrue(modal:draw(context, progression), "scrolled compact Skills list redraws")
        local scrolledUnlock
        for _, button in ipairs(modal._buttons) do
            if button.kind == "unlock" and button.enabled then scrolledUnlock = button; break end
        end
        assertTrue(scrolledUnlock ~= nil, "scrolled Skills view keeps actual eligible hitboxes")
        modal:handleMouse(scrolledUnlock.x + scrolledUnlock.width / 2,
            scrolledUnlock.y + scrolledUnlock.height / 2, 1, context, progression)
        assertTrue(next(unlocked) ~= nil, "clicking drawn unlock hitbox reaches the skill action")

        modal:open()
        setViewport(2560, 1440)
        assertTrue(modal:draw(context, progression), "QHD character modal draws")
        assertTrue(modal._panel.width > 3 * 600 - 1 and modal._panel.height > 3 * 440 - 1,
            "QHD character panel geometry scales with viewport")
        local hasUnlock = false
        for _, button in ipairs(modal._buttons) do
            assertTrue(button.x >= modal._panel.x and button.x + button.width <= modal._panel.x + modal._panel.width,
                "QHD modal hitbox stays inside panel")
            assertTrue(button.y >= modal._panel.y and button.y + button.height <= modal._bodyBottom,
                "QHD modal hitbox stays in visible body")
            if button.kind == "unlock" and button.enabled then hasUnlock = true end
        end
        assertTrue(hasUnlock, "QHD visible Skills list includes an eligible hitbox")
        assertTrue(modal.maxScroll > 0, "QHD Skills list retains scrolling")
        local largestFont = 0
        for _, size in ipairs(fontSizes) do largestFont = math.max(largestFont, size) end
        assertTrue(largestFont >= 24, "QHD modal uses readable 24px-plus text")
    end)
    _G.love = previousLove
    if not ok then error(failure, 0) end
end

return function(register)
    register("HUD and modal use shared viewport geometry without clipping", checkViewportLayouts)
    register("compact and QHD character modal hitboxes match drawn controls", checkModalDrawAndHitboxes)
end
