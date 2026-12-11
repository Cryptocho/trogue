local Config = require("src.config")
local Coordinates = require("src.core.coordinates")
local Skin = require("src.ui.skin")

local CombatFeedback = {}

local LABEL_DURATION = 0.9
local LABEL_DRIFT = 18
local LOG_LIMIT = 80
local FONT_SIZE = 8

local COLORS = {
    white = {1, 0.97, 0.88, 1},
    red = {0.95, 0.27, 0.25, 1},
    gold = {1, 0.68, 0.18, 1},
    steel = {0.48, 0.72, 0.88, 1},
    gray = {0.72, 0.74, 0.76, 1},
    green = {0.32, 0.95, 0.48, 1},
    purple = {0.82, 0.47, 0.95, 1},
    yellow = {1, 0.83, 0.32, 1},
    cyan = {0.35, 0.9, 1, 1},
    log = {0.9, 0.88, 0.8, 1},
}

local STATUS_NAMES = {
    bleeding = "流血",
    bleed = "流血",
    stunned = "眩晕",
    stun = "眩晕",
    knockback = "击退",
    confused = "困惑",
    gs_stance_buff = "大剑架势",
    gs_stance_heavy_buff = "重装架势",
    gs_stance_light_buff = "轻装架势",
    gs_brutal_training_buff = "残酷训练",
    strength = "强健",
    passive_strength_buff = "力量",
    shield = "护盾",
    burning = "燃烧",
    poisoned = "中毒",
    poison = "中毒",
    weakened = "虚弱",
    slowed = "迟缓",
}

local STATUS_COLORS = {
    bleeding = COLORS.red,
    bleed = COLORS.red,
    stunned = COLORS.yellow,
    stun = COLORS.yellow,
    knockback = COLORS.yellow,
    confused = COLORS.purple,
    gs_stance_buff = COLORS.gold,
    gs_stance_heavy_buff = COLORS.gold,
    gs_stance_light_buff = COLORS.gold,
    gs_brutal_training_buff = COLORS.gold,
    strength = COLORS.steel,
    passive_strength_buff = COLORS.steel,
    shield = COLORS.steel,
    burning = COLORS.red,
    poisoned = COLORS.purple,
    poison = COLORS.purple,
    weakened = COLORS.gray,
    slowed = COLORS.steel,
}

-- The stance weight companions are applied, refreshed and removed together
-- with the stance itself, so their own feedback would duplicate the stance
-- line and overlap its floating label. The HUD chips still show both.
local COMPANION_STATUS = {
    gs_stance_heavy_buff = true,
    gs_stance_light_buff = true,
}

local function isCompanionStatus(buffId)
    local id = type(buffId) == "string" and buffId:lower() or ""
    return COMPANION_STATUS[id] == true
end

local ITEM_NAMES = {
    weapon_greatsword = "大剑",
    weapon_shortsword = "短剑",
    weapon_battle_axe = "战斧",
    weapon_dagger = "匕首",
    weapon_spear = "长矛",
    weapon_mace = "钉头锤",
    weapon_longbow = "长弓",
    weapon_fire_wand = "火焰法杖",
    weapon_longsword = "长剑",
    weapon_iron_sword = "铁剑",
    equipment_leather_armor = "皮甲",
    equipment_iron_helmet = "铁盔",
    equipment_chainmail = "锁子甲",
    consumable_bandage = "绷带",
    consumable_health_potion = "生命药水",
    consumable_energy_potion = "能量药水",
}

local COMPASS_NAMES = {
    n = "北方",
    ne = "东北方",
    e = "东方",
    se = "东南方",
    s = "南方",
    sw = "西南方",
    w = "西方",
    nw = "西北方",
}

local function isFinite(value)
    return type(value) == "number"
        and value == value
        and value ~= math.huge
        and value ~= -math.huge
end

local function copyColor(color)
    local source = color or COLORS.log
    return {
        source[1] or source.r or 1,
        source[2] or source.g or 1,
        source[3] or source.b or 1,
        source[4] or source.a or 1,
    }
end

local function rounded(value)
    if not isFinite(value) then return 0 end
    return math.floor(value + 0.5)
end

local function getComponent(world, entityId, componentName)
    if not world or entityId == nil then return nil end
    if type(world.getComponent) == "function" then
        local ok, value = pcall(world.getComponent, world, entityId, componentName)
        if ok then return value end
    end
    local storage = world.components and world.components[componentName]
    return storage and storage[entityId] or nil
end

local function isPlayer(world, entityId)
    if entityId == nil then return false end
    if world and type(world.hasComponent) == "function" then
        local ok, result = pcall(world.hasComponent, world, entityId, "Player")
        if ok then return result == true end
    end
    return getComponent(world, entityId, "Player") ~= nil
end

local function getTile(world, entityId, eventData)
    local position = getComponent(world, entityId, "Position")
    if position and isFinite(position.x) and isFinite(position.y) then
        return position.x, position.y
    end

    eventData = eventData or {}
    local tileX = eventData.tileX or eventData.targetX
    local tileY = eventData.tileY or eventData.targetY
    if isFinite(tileX) and isFinite(tileY) then
        return tileX, tileY
    end

    local explicit = eventData.position
    if explicit and isFinite(explicit.x) and isFinite(explicit.y) then
        return explicit.x, explicit.y
    end
    return nil, nil
end

local function statusName(buffId)
    local id = type(buffId) == "string" and buffId:lower() or ""
    -- Never fall back to the raw identifier: a status the table does not know
    -- is still announced, but only as a generic status.
    return STATUS_NAMES[id] or "状态"
end

local function statusColor(buffId)
    local id = type(buffId) == "string" and buffId:lower() or ""
    return STATUS_COLORS[id] or COLORS.purple
end

local function itemName(itemId)
    if type(itemId) ~= "string" then return "物品" end
    return ITEM_NAMES[itemId] or ("物品（" .. itemId .. "）")
end

local function bossDisplayName(name)
    if type(name) ~= "string" or name == "" then
        return "狂怒蓝狼（Mad Blue Wolf）"
    end
    local lower = name:lower()
    if lower == "the mad blue wolf" or lower == "mad blue wolf" or lower == "mad_blue_wolf" then
        return "狂怒蓝狼（" .. name .. "）"
    end
    return name
end

local function createLabel(self, entityId, text, color, eventData)
    local tileX, tileY = getTile(self.world, entityId, eventData)
    if tileX == nil or tileY == nil or type(text) ~= "string" or text == "" then
        return false
    end

    self.labels[#self.labels + 1] = {
        text = text,
        color = copyColor(color),
        tileX = tileX,
        tileY = tileY,
        elapsed = 0,
        duration = LABEL_DURATION,
    }
    return true
end

local function entityIsBoss(world, entityId)
    local actor = getComponent(world, entityId, "Actor")
    if actor and (actor.isBoss == true or actor.prototypeId == "mad_blue_wolf" or actor.id == "mad_blue_wolf") then
        return true
    end
    local boss = getComponent(world, entityId, "Boss")
    return boss ~= nil
end

local function addDamageLog(self, data, amount, isCrit, isBlocked, isDot, isCollision)
    local sourceIsPlayer = isPlayer(self.world, data.source)
    local targetIsPlayer = isPlayer(self.world, data.target)
    local amountText = tostring(amount)
    local statusId = self.pendingTicks[data.target]
    if not statusId then
        local buffs = getComponent(self.world, data.target, "Buffs")
        local active = buffs and buffs.activeBuffs
        if active then
            for buffId, buffData in pairs(active) do
                local definition = buffData.definition
                if definition and definition.tickEffect then
                    statusId = buffId
                    break
                end
            end
        end
    end

    local label, labelColor
    if isCollision then
        label = "撞墙 -" .. amountText
        labelColor = COLORS.yellow
    elseif isDot then
        label = statusName(statusId) .. " -" .. amountText
        labelColor = statusColor(statusId)
    elseif isBlocked then
        label = "格挡 -" .. amountText
        labelColor = COLORS.steel
    elseif isCrit then
        label = "暴击 -" .. amountText .. "!"
        labelColor = COLORS.gold
    else
        label = "-" .. amountText
        labelColor = sourceIsPlayer and COLORS.white or COLORS.red
    end
    createLabel(self, data.target, label, labelColor, data)

    local verb
    if isCollision then
        verb = "撞墙受到 " .. amountText .. " 点伤害"
    elseif isDot then
        verb = statusName(statusId) .. "造成 " .. amountText .. " 点伤害"
    elseif isBlocked then
        verb = "格挡攻击，仍受到 " .. amountText .. " 点伤害"
    elseif isCrit then
        verb = "暴击造成 " .. amountText .. " 点伤害"
    elseif sourceIsPlayer then
        verb = "你造成 " .. amountText .. " 点伤害"
    elseif targetIsPlayer then
        verb = "你受到 " .. amountText .. " 点伤害"
    else
        verb = "造成 " .. amountText .. " 点伤害"
    end
    self:addLog(verb, labelColor)
    if isDot then self.pendingTicks[data.target] = nil end
end


local function subscribe(bus, eventName, handler, priority)
    if bus and type(bus.on) == "function" then
        bus:on(eventName, handler, priority)
    end
end

local function createCombatFeedback(world, bus)
    local self = {
        world = world,
        bus = bus,
        labels = {},
        log = {},
        clock = 0,
        pendingTicks = {},
        handledDeaths = {},
        bossSighted = false,
        bossHintLogged = false,
    }

    function self:addLog(text, color)
        if type(text) ~= "string" or text == "" then return false end
        self.log[#self.log + 1] = {
            text = text,
            message = text,
            color = copyColor(color),
            time = self.clock,
        }
        if #self.log > LOG_LIMIT then
            table.remove(self.log, 1)
        end
        return true
    end

    -- Returns oldest-first snapshots. The HUD can render only the last 6–7 records.
    function self:getLog()
        local copy = {}
        for i, entry in ipairs(self.log) do
            copy[i] = {
                text = entry.text,
                message = entry.message,
                color = copyColor(entry.color),
                time = entry.time,
            }
        end
        return copy
    end

    function self:update(dt)
        if not isFinite(dt) or dt <= 0 then return end
        self.clock = self.clock + dt
        for i = #self.labels, 1, -1 do
            local label = self.labels[i]
            label.elapsed = label.elapsed + dt
            if label.elapsed >= label.duration then
                table.remove(self.labels, i)
            end
        end
    end

    function self:drawWorld(offsetX, offsetY, ...)
        local runtimeLove = rawget(_G, "love")
        local graphics = runtimeLove and runtimeLove.graphics
        if not graphics or type(graphics.print) ~= "function" or #self.labels == 0 then return end

        offsetX = isFinite(offsetX) and offsetX or 0
        offsetY = isFinite(offsetY) and offsetY or 0

        if type(graphics.push) == "function" then graphics.push("all") end
        local font = Skin.getFont(FONT_SIZE)
        if font and type(graphics.setFont) == "function" then graphics.setFont(font) end

        for _, label in ipairs(self.labels) do
            local progress = math.min(1, math.max(0, label.elapsed / label.duration))
            local alpha = 1 - progress
            local worldX, worldY = Coordinates.tileToWorld(label.tileX, label.tileY)
            local x = worldX + offsetX + Config.TILE_SIZE / 2
            local y = worldY + offsetY - 8 - LABEL_DRIFT * progress
            local width = font and type(font.getWidth) == "function" and font:getWidth(label.text) or (#label.text * FONT_SIZE * 0.55)
            x = x - width / 2

            graphics.setColor(0.02, 0.02, 0.02, alpha)
            graphics.print(label.text, x - 1, y - 1)
            graphics.print(label.text, x + 1, y - 1)
            graphics.print(label.text, x - 1, y + 1)
            graphics.print(label.text, x + 1, y + 1)
            local color = label.color
            graphics.setColor(color[1], color[2], color[3], (color[4] or 1) * alpha)
            graphics.print(label.text, x, y)
        end

        if type(graphics.pop) == "function" then graphics.pop() end
    end

    subscribe(bus, "DamageDealt", function(data)
        if type(data) ~= "table" or data.target == nil then return end
        local amount = rounded(data.actualDamage ~= nil and data.actualDamage or data.amount)
        local isDot = data.isDot == true
        local isCollision = data.isCollision == true
        local isBlocked = data.wasBlocked == true or data.blocked == true
        local isCrit = data.wasCrit == true
        addDamageLog(self, data, amount, isCrit, isBlocked, isDot, isCollision)
    end)

    subscribe(bus, "AttackMissed", function(data)
        if type(data) ~= "table" then return end
        local sourceIsPlayer = isPlayer(self.world, data.source)
        local targetIsPlayer = isPlayer(self.world, data.target)
        local text = sourceIsPlayer and "未命中" or (targetIsPlayer and "闪避" or "未命中")
        createLabel(self, data.target, text, COLORS.gray, data)
        self:addLog(sourceIsPlayer and "你的攻击未命中" or (targetIsPlayer and "你闪避了攻击" or "攻击未命中"), COLORS.gray)
    end)

    subscribe(bus, "HealingApplied", function(data)
        if type(data) ~= "table" or data.target == nil then return end
        local amount = rounded(data.amount)
        local buffId = self.pendingTicks[data.target]
        if buffId then
            local name = statusName(buffId)
            createLabel(self, data.target, name .. " +" .. tostring(amount), statusColor(buffId), data)
            self:addLog(name .. "恢复 " .. tostring(amount) .. " 点生命", statusColor(buffId))
            self.pendingTicks[data.target] = nil
        else
            createLabel(self, data.target, "+" .. tostring(amount) .. " 生命", COLORS.green, data)
            self:addLog("恢复 " .. tostring(amount) .. " 点生命", COLORS.green)
        end
    end)

    subscribe(bus, "BuffAdded", function(data)
        if type(data) ~= "table" or data.entity == nil then return end
        if isCompanionStatus(data.buffId) then return end
        local name = statusName(data.buffId)
        local duration = isFinite(data.duration) and ("（" .. tostring(rounded(data.duration)) .. "回合）") or ""
        createLabel(self, data.entity, name, statusColor(data.buffId), data)
        self:addLog("获得" .. name .. duration, statusColor(data.buffId))
    end)

    local function handleBuffRemoved(data)
        if type(data) ~= "table" or data.entity == nil then return end
        if isCompanionStatus(data.buffId) then return end
        local name = statusName(data.buffId)
        createLabel(self, data.entity, name .. "结束", COLORS.gray, data)
        self:addLog(name .. "效果结束", COLORS.gray)
    end
    subscribe(bus, "BuffExpired", handleBuffRemoved)
    subscribe(bus, "BuffRemoved", handleBuffRemoved)

    -- Capture timed status ticks before RuleEngine resolves their nested damage event.
    subscribe(bus, "BuffTickRequest", function(data)
        if type(data) == "table" and data.entity ~= nil then
            self.pendingTicks[data.entity] = data.buffId
        end
    end, -100)

    subscribe(bus, "EntityDied", function(data)
        if type(data) ~= "table" or data.entity == nil or self.handledDeaths[data.entity] then return end
        self.handledDeaths[data.entity] = true
        local playerId = nil
        if self.world and type(self.world.query) == "function" then
            local ok, players = pcall(self.world.query, self.world, {"Player"})
            if ok and type(players) == "table" and players[1] then playerId = players[1].id end
        end
        local boss = entityIsBoss(self.world, data.entity)
        if isPlayer(self.world, data.entity) then
            createLabel(self, data.entity, "你已倒下", COLORS.red, data)
            self:addLog("你已倒下", COLORS.red)
        elseif boss then
            createLabel(self, data.entity, "首领倒下", COLORS.gold, data)
            self:addLog("狂怒蓝狼已被击败！", COLORS.gold)
        elseif playerId ~= nil and data.killer == playerId then
            createLabel(self, data.entity, "击杀", COLORS.gold, data)
            self:addLog("敌人被击败", COLORS.gold)
        else
            self:addLog("敌人倒下", COLORS.gray)
        end
    end, -100)

    subscribe(bus, "XPGained", function(data)
        if type(data) ~= "table" then return end
        local amount = rounded(data.amount)
        local text = "+" .. tostring(amount) .. " 经验"
        createLabel(self, data.entity, text, COLORS.cyan, data)
        self:addLog("获得 " .. text, COLORS.cyan)
    end)

    subscribe(bus, "LevelUp", function(data)
        if type(data) ~= "table" then return end
        local level = isFinite(data.level) and rounded(data.level) or "?"
        local text = "升级！ Lv." .. tostring(level)
        createLabel(self, data.entity, text, COLORS.gold, data)
        self:addLog("等级提升至 Lv." .. tostring(level), COLORS.gold)
    end)

    subscribe(bus, "PickupSucceeded", function(data)
        if type(data) ~= "table" then return end
        local name = itemName(data.itemId)
        createLabel(self, data.entity, "拾取 " .. name, COLORS.gold, data)
        self:addLog("拾取：" .. name, COLORS.gold)
    end)

    subscribe(bus, "BossSighted", function(data)
        if self.bossSighted then return end
        data = type(data) == "table" and data or {}
        self.bossSighted = true
        local name = bossDisplayName(data.name)
        createLabel(self, data.entity, "发现首领", COLORS.gold, data)
        self:addLog("发现首领：" .. name, COLORS.gold)
    end)

    subscribe(bus, "BossHint", function(data)
        if self.bossHintLogged then return end
        data = type(data) == "table" and data or {}
        self.bossHintLogged = true
        local direction = COMPASS_NAMES[data.direction] or "远处"
        self:addLog("远处传来狼嚎，似乎在" .. direction .. "……", COLORS.gray)
    end)

    return self
end

CombatFeedback.createCombatFeedback = createCombatFeedback
CombatFeedback.create = createCombatFeedback
CombatFeedback.LABEL_DURATION = LABEL_DURATION
CombatFeedback.LABEL_DRIFT = LABEL_DRIFT
CombatFeedback.LOG_LIMIT = LOG_LIMIT

return CombatFeedback
