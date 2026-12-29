local Config = require("src.config")
local Coordinates = require("src.core.coordinates")
local Skin = require("src.ui.skin")
local Layout = require("src.ui.layout_2k")
local Names = require("src.ui.names")
local Content = require("src.core.content")
local Presentation = require("src.ui.content_presentation")

local CombatFeedback = {}

local LABEL_DURATION = 0.9
local LABEL_DRIFT = 38
local LOG_LIMIT = 80
local SCREEN_FONT_SIZE = 30
local FONT_SIZE = SCREEN_FONT_SIZE
-- Labels that land on the same actor, or on world positions close enough for
-- their text to overlap, are stacked into deterministic lanes instead of
-- sharing one y. The lane height covers the font plus the whole drift, so two
-- lanes can never cross while both labels are alive.
local LABEL_LANE_HEIGHT = FONT_SIZE + LABEL_DRIFT + 2
local LABEL_MAX_LANES = 6
local LABEL_OVERLAP_X = 2
local LABEL_OVERLAP_Y = 1

local COLORS = {
    white = {1, 0.97, 0.88, 1},
    red = {1, 0.39, 0.32, 1},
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
    bleed = "流血", stun = "眩晕", knockback = "击退",
    poisoned = "中毒", poison = "中毒", weakened = "虚弱", slowed = "迟缓",
}

local STATUS_COLORS = {
    bleeding = COLORS.red,
    bleed = COLORS.red,
    stunned = COLORS.yellow,
    stun = COLORS.yellow,
    knockback = COLORS.yellow,
    confused = COLORS.purple,
    heroic = COLORS.gold,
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
-- Stance weight companions ride the plugin-owned stance presentation so their
-- duplicate status lines stay silent while their HUD chips remain visible.
local WEAPON_BUFFS = Presentation.collect(Content.get().plugins, "buffs")
local ENERGY_RESTORED = Presentation.collect(Content.get().plugins, "feedback.energyRestored")
local TRAP_ESCAPES = Presentation.collect(Content.get().plugins, "feedback.trapEscapes")

local function isCompanionStatus(buffId)
    local id = type(buffId) == "string" and buffId:lower() or ""
    local definition = WEAPON_BUFFS[id]
    return definition and definition.companion == true
end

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
    return Names.BUFF[id] or STATUS_NAMES[id] or "状态"
end

local function statusColor(buffId)
    local id = type(buffId) == "string" and buffId:lower() or ""
    local presentationColor = WEAPON_BUFFS[id] and WEAPON_BUFFS[id].color
    if presentationColor then return COLORS[presentationColor] or COLORS.purple end
    return STATUS_COLORS[id] or COLORS.purple
end

-- Lowest free lane for a label at this world position. Lanes are recomputed
-- from the live labels every time, so an expired label releases its lane.
local function acquireLane(self, tileX, tileY)
    local used = {}
    local oldest, oldestStatus
    for _, label in ipairs(self.labels) do
        if math.abs(label.tileX - tileX) <= LABEL_OVERLAP_X
            and math.abs(label.tileY - tileY) <= LABEL_OVERLAP_Y then
            local lane = label.lane or 0
            used[lane] = true
            if not oldest or label.elapsed > oldest.elapsed then oldest = label end
            if label.statusId and (not oldestStatus or label.elapsed > oldestStatus.elapsed) then
                oldestStatus = label
            end
        end
    end
    for lane = 0, LABEL_MAX_LANES - 1 do
        if not used[lane] then return lane, nil end
    end
    -- Status events already have a persistent icon and log entry. Their
    -- history must never displace the only hit visible on another actor.
    local retire = oldestStatus or oldest
    return retire.lane, retire
end

local LABEL_BASE_OFFSET = 12

local function labelOffsetY(label)
    return -LABEL_BASE_OFFSET - (label.lane or 0) * LABEL_LANE_HEIGHT
        - LABEL_DRIFT * math.min(1, math.max(0, label.elapsed / label.duration))
end

local function createLabel(self, entityId, text, color, eventData, statusId)
    local tileX, tileY = getTile(self.world, entityId, eventData)
    if tileX == nil or tileY == nil or type(text) ~= "string" or text == "" then
        return false
    end

    local lane, retire = acquireLane(self, tileX, tileY)
    if statusId and retire and not retire.statusId then return false end
    if retire then
        for index = #self.labels, 1, -1 do
            if self.labels[index] == retire then
                table.remove(self.labels, index)
                break
            end
        end
    end

    self.labels[#self.labels + 1] = {
        entity = entityId,
        statusId = statusId,
        text = text,
        color = copyColor(color),
        tileX = tileX,
        tileY = tileY,
        lane = lane,
        elapsed = 0,
        duration = LABEL_DURATION,
    }
    return true
end

local function entityIsBoss(world, entityId, actorOverride)
    local actor = actorOverride or getComponent(world, entityId, "Actor")
    if actor and actor.isBoss == true then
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
    local skill = sourceIsPlayer and not isDot and not isCollision and Names.SKILL[data.abilityId]
    if skill and data.abilityId ~= "basic_attack" then verb = skill .. "：" .. verb end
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
        bossSighted = {},
        bossHintLogged = {},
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

    function self:clearLabels()
        self.labels = {}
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

    -- Only this pass projects moving entities into native screen pixels.
    -- Reserve ink, not transparent canvas padding. A measured layout then
    -- resolves overlaps across tiles (including diagonals and different ages).
    function self:drawScreen(project, visible)
        local g = love and love.graphics
        if not g or not g.print or not project then return false end
        local obstacles, actors, targets = {Layout.CONSOLE, Layout.BOSS}, {}, {}
        local function overlaps(x, y, w, h)
            for _, other in ipairs(obstacles) do
                if x < other.x + other.w + 4 and x + w + 4 > other.x
                    and y < other.y + other.h + 4 and y + h + 4 > other.y then return true end
            end
            return false
        end
        local function reserve(x, y, w, h)
            local rect = {x = x, y = y, w = w, h = h}
            obstacles[#obstacles + 1] = rect
            return rect
        end
        -- A transition may be directly below a wounded player. Protect the
        -- lantern and its arrow without revealing an unseen exit.
        local map = self.world.getSystem and self.world:getSystem("MapRenderer")
        local gate = map and (map.entrancePos or map.exitPos)
        if gate and (not visible or visible(gate.x, gate.y)) then
            local gx, gy = project(Coordinates.tileToWorld(gate.x, gate.y))
            reserve(gx + 12, gy, Layout.TILE - 24, Layout.TILE)
        end
        local function place(cx, bottom, w, h, owner)
            -- If another actor stands north of the recipient, going straight
            -- up would put damage over the wrong head. Prefer the recipient's
            -- feet, or their free shoulder before shifting to a second row.
            if owner then
                for _, other in ipairs(actors) do
                    if other ~= owner and math.abs(cx - other.x) < 48 and other.y < owner.y
                        and owner.y - other.y <= Layout.TILE * 1.6 then
                        for _, offset in ipairs({{0, 9}, {50 + w / 2, -h - 9}, {-50 - w / 2, -h - 9},
                                {0, 15 + h}, {0, 21 + 2 * h}}) do
                            local x = math.floor(cx + offset[1] - w / 2)
                            local y = math.floor(owner.y + offset[2])
                            if x >= 8 and x + w <= Layout.W - 8 and y >= 8 and y + h < Layout.CONSOLE.y
                                and not overlaps(x, y, w, h) then return reserve(x, y, w, h) end
                        end
                    end
                end
            end
            for lift = 0, 360, 8 do
                local y = math.floor(bottom - h - lift)
                if y < 8 then break end
                for _, dx in ipairs({0, -20, 20, -40, 40}) do
                    local x = math.floor(cx + dx - w / 2)
                    if x >= 8 and x + w <= Layout.W - 8 and y + h <= Layout.H - 8
                        and not overlaps(x, y, w, h) then return reserve(x, y, w, h) end
                end
            end
            -- At the topmost visible row there may be no room above an
            -- actor. Prefer the nearest free flank to covering another face.
            for _, dx in ipairs({-84, 84, -164, 164}) do
                for down = 0, 160, 8 do
                    local x, y = math.floor(cx + dx - w / 2), math.floor(bottom + down)
                    if y >= 8 and y + h <= Layout.H - 8 and x >= 8 and x + w <= Layout.W - 8
                        and not overlaps(x, y, w, h) then return reserve(x, y, w, h) end
                end
            end
        end
        g.push("all")
        local scale = Layout.WORLD_SCALE
        for _, entity in ipairs(self.world:query({"Position", "Stats", "Renderable"})) do
            local c, id = entity.components, entity.id
            local p, tween, art = c.Position, c.PositionTween, c.Renderable
            if c.Player or (c.Actor and (not visible or visible(p.x, p.y))) then
                local rx, ry = p.x, p.y
                if tween and tween.active then rx, ry = tween.visualX, tween.visualY end
                local wx, wy = Coordinates.tileToWorld(rx, ry)
                local sx, sy = project(wx + Config.TILE_SIZE / 2, wy + Config.TILE_SIZE)
                local w = (art.inkWidth or Config.TILE_SIZE) * scale
                local h = (art.inkHeight or Config.TILE_SIZE) * scale
                sx, sy = math.floor(sx + 0.5), math.floor(sy + 0.5)
                reserve(sx - w / 2, sy - h, w, h)
                local actor = {x = sx, y = sy, top = sy - h, id = id, c = c}
                actors[#actors + 1], targets[id] = actor, actor
            end
        end
        table.sort(actors, function(a, b)
            if a.y ~= b.y then return a.y < b.y end
            return a.x < b.x
        end)
        for _, actor in ipairs(actors) do
            local c = actor.c
            if c.Player then
                -- Four quiet corner marks distinguish the player's occupied
                -- tile from the sprite, whose sword extends above it.
                for _, dx in ipairs({-1, 1}) do
                    for _, dy in ipairs({-1, 1}) do
                        local x, y = actor.x + dx * 38, actor.y - 40 + dy * 38
                        g.setColor(0.05, 0.05, 0.06, 0.75)
                        g.rectangle("fill", x - dx * 2, y - dy * 2, -dx * 14, -dy * 4)
                        g.rectangle("fill", x - dx * 2, y - dy * 2, -dx * 4, -dy * 14)
                        g.setColor(0.98, 0.83, 0.44, 0.95)
                        g.rectangle("fill", x, y, -dx * 14, -dy * 3)
                        g.rectangle("fill", x, y, -dx * 3, -dy * 14)
                    end
                end
            elseif not entityIsBoss(self.world, actor.id) then
                local stats = c.Stats
                local hp, maxHp = stats.current.hp or 0, stats.max.hp or 0
                local hurt = hp > 0 and hp < maxHp
                local alert = c.AIState and (c.AIState.state == "alerted" or c.AIState.state == "chasing")
                local active = Names.statuses(c.Buffs)
                local shown = math.min(2, #active)
                local overflow = #active - shown
                local count = shown + (overflow > 0 and 1 or 0)
                local height = (count > 0 and 58 or 0) + ((hurt or alert) and 12 or 0)
                local width = math.max(count * 38, hurt and 68 or (alert and 14 or 0))
                local row = height > 0 and place(actor.x, actor.top - 5, width, height)
                if row then
                    actor.top = row.y
                    local y, cx = row.y + height - 12, row.x + width / 2
                    if hurt then
                        local ratio = hp / maxHp
                        g.setColor(0.04, 0.05, 0.06, 1)
                        g.rectangle("fill", cx - 34, y, 68, 10)
                        g.setColor(0.23, 0.16, 0.15, 1)
                        g.rectangle("fill", cx - 32, y + 2, 64, 6)
                        g.setColor(0.82, 0.27, 0.19, 1)
                        g.rectangle("fill", cx - 32, y + 2, math.max(1, math.floor(64 * ratio)), 6)
                    elseif alert then
                        g.setColor(0.05, 0.05, 0.06, 0.85)
                        g.rectangle("fill", cx - 7, y - 2, 14, 14)
                        g.setColor(0.98, 0.65, 0.21, 1)
                        for j = -4, 4, 2 do
                            g.rectangle("fill", cx - 5 + math.abs(j), y + 4 + j, 10 - 2 * math.abs(j), 2)
                        end
                    end
                    for i = 1, count do
                        local x = cx - count * 19 + (i - 1) * 38
                        g.setColor(0.035, 0.05, 0.06, 0.95)
                        g.rectangle("fill", x, row.y, 36, 56)
                        if i <= shown then
                            local entry = active[i]
                            if entry.icon then Skin.icon("overhead/" .. entry.icon, x + 2, row.y + 1) end
                            Skin.text(g, entry.permanent and "∞" or entry.duration, x, row.y + 33,
                                36, 20, Skin.PAL.brassHi, "center")
                        else
                            Skin.text(g, "+" .. overflow, x, row.y + 17, 36, 20, Skin.PAL.text, "center")
                        end
                    end
                end
            end
        end
        local f = Skin.getFont(SCREEN_FONT_SIZE)
        if f then g.setFont(f) end
        local outlines = {{-2,0},{2,0},{0,-2},{0,2},{-2,-2},{2,2},{2,-2},{-2,2}}
        local drawn, newest = 0, {}
        for i = #self.labels, 1, -1 do
            local label = self.labels[i]
            label.drawn, label.drawX, label.drawY = false, nil, nil
            label.repeatCount = 1
            local key = tostring(label.entity) .. ":" .. label.text
            if newest[key] then
                newest[key].repeatCount = newest[key].repeatCount + 1
                label.repeatCount = 0
            else
                newest[key] = label
            end
        end
        for i = #self.labels, 1, -1 do
            if drawn == LABEL_MAX_LANES then break end
            local label = self.labels[i]
            local actor = targets[label.entity]
            -- Ongoing status information belongs to its icon and log entry.
            -- Keep event records for the UI's short-lived history without
            -- echoing every gain and removal in front of the actor.
            if not label.statusId and label.repeatCount > 0
                and (actor or not visible or visible(label.tileX, label.tileY)) then
                local wx, wy = Coordinates.tileToWorld(label.tileX, label.tileY)
                local sx, sy = project(wx + Config.TILE_SIZE / 2, wy)
                if actor then sx, sy = actor.x, actor.top end
                local progress = math.min(1, label.elapsed / label.duration)
                local value = label.text .. (label.repeatCount > 1 and " ×" .. label.repeatCount or "")
                local w = f and f:getWidth(value) or #value * 16
                local box = place(sx, sy - 8 - LABEL_DRIFT * progress, w + 8, SCREEN_FONT_SIZE + 8, actor)
                if box then
                    -- Keep the hit readable during its rise, then release it
                    -- quickly rather than leaving a faint dark outline behind.
                    local alpha = math.min(1, (1 - progress) * 6)
                    local x = box.x + 4
                    local y = box.y + 4 + math.floor((SCREEN_FONT_SIZE - (f and f:getHeight() or 30)) / 2)
                    g.setColor(0.02, 0.03, 0.04, 0.95 * alpha)
                    for _, o in ipairs(outlines) do g.print(value, x + o[1], y + o[2]) end
                    local color = label.color
                    g.setColor(color[1], color[2], color[3], (color[4] or 1) * alpha)
                    g.print(value, x, y)
                    label.drawn, label.drawX, label.drawY = true, x, y
                    drawn = drawn + 1
                end
            end
        end
        g.pop()
        return true
    end

    -- Legacy world-space entry point: the screen pass replaced it. Kept as a
    -- no-op so an older caller cannot draw blurry text inside the zoom.
    function self:drawWorld()
        return false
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

    subscribe(bus, "LimbCrippled", function(data)
        local part = Names.LIMB[data.part]
        if not part then return end
        local actor = getComponent(self.world, data.entity, "Actor")
        local who = isPlayer(self.world, data.entity) and "你的" or Names.actorLabel(actor)
        self:addLog(who .. part .. "致残", COLORS.red)
        createLabel(self, data.entity, part .. "致残", COLORS.red, data)
    end)

    subscribe(bus, "ChargeRecovered", function(data)
        local name = Names.SKILL[data.abilityId]
        if name and isPlayer(self.world, data.entity) then
            self:addLog(string.format("%s恢复 1 次，当前 %d/%d", name, data.charges, data.maxCharges), COLORS.cyan)
        end
    end)

    subscribe(bus, "EnergyRestored", function(data)
        local template = ENERGY_RESTORED[data.effectId]
        if template and isPlayer(self.world, data.target) then
            self:addLog(string.format(template, rounded(data.actualAmount or data.amount)), COLORS.cyan)
        end
    end)

    subscribe(bus, "ChargeResolved", function(data)
        local name = Names.SKILL[data.abilityId]
        if name and data.hit == false and isPlayer(self.world, data.entity) then
            self:addLog(name .. "落空", COLORS.gray)
        end
    end)

    subscribe(bus, "TrapResolved", function(data)
        if isPlayer(self.world, data.entity) then
            local text = data.escaped and TRAP_ESCAPES[data.escapeAbilityId]
                or (data.escaped and "避开了猎夹" or "踩中了猎夹")
            self:addLog(text, COLORS.gold)
        end
    end)

    subscribe(bus, "AbilityUseFailed", function(data)
        local name = Names.SKILL[data.abilityId]
        if not name or not isPlayer(self.world, data.entity) then return end
        local reason = data.reason
        if reason == "charging" then reason = "冲锋中，无法行动"
        elseif reason == "stunned" then reason = "眩晕中，无法行动"
        elseif reason == "Not enough energy" then reason = "精力不足"
        elseif reason == "Required weapon is not equipped" then reason = "请先装备对应武器"
        elseif reason and reason:find("On cooldown", 1, true) then reason = "冷却中"
        elseif not reason or not reason:find("[\128-\255]") then reason = "当前目标不可用" end
        self:addLog(name .. "：" .. reason, COLORS.gray)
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
        local chargeMessage = WEAPON_BUFFS[data.buffId] and WEAPON_BUFFS[data.buffId].chargeMessage
        if chargeMessage then
            self:addLog(string.format(chargeMessage, name), statusColor(data.buffId))
            return
        end
        local permanent = data.permanent or data.duration == -1
        local duration = permanent and "（常驻）" or
            (isFinite(data.duration) and ("（" .. tostring(rounded(data.duration)) .. "回合）") or "")
        createLabel(self, data.entity, name, statusColor(data.buffId), data, data.buffId)
        local actor = getComponent(self.world, data.entity, "Actor")
        local who = actor and (actor.prototypeId or actor.displayName) and Names.actorLabel(actor) or ""
        self:addLog(who .. "获得" .. name .. duration, statusColor(data.buffId))
    end)

    local function handleBuffRemoved(data)
        if type(data) ~= "table" or data.entity == nil then return end
        if isCompanionStatus(data.buffId) then return end
        local name = statusName(data.buffId)
        createLabel(self, data.entity, name .. "结束", COLORS.gray, data, data.buffId)
        self:addLog(name .. "效果结束", COLORS.gray)
    end
    subscribe(bus, "BuffExpired", handleBuffRemoved)
    subscribe(bus, "BuffRemoved", function(data)
        -- RuleEngine also emits BuffExpired for these same two removals.
        if data and (data.reason == "expired" or data.reason == "absorbed") then return end
        handleBuffRemoved(data)
    end)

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
        local boss = entityIsBoss(self.world, data.entity, data.actor)
        if isPlayer(self.world, data.entity) then
            createLabel(self, data.entity, "你已倒下", COLORS.red, data)
            self:addLog("你已倒下", COLORS.red)
        elseif boss then
            local actor = data.actor or getComponent(self.world, data.entity, "Actor")
            local name = Names.actorLabel(actor)
            createLabel(self, data.entity, name .. "倒下", COLORS.gold, data)
            self:addLog(name .. "已被击败！", COLORS.gold)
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
        local name = Names.item(data.itemId)
        createLabel(self, data.entity, "拾取 " .. name, COLORS.gold, data)
        self:addLog("拾取：" .. name, COLORS.gold)
    end)

    subscribe(bus, "BossSighted", function(data)
        data = type(data) == "table" and data or {}
        if data.entity ~= nil then
            if self.bossSighted[data.entity] then return end
            self.bossSighted[data.entity] = true
        end
        local actor = data.entity ~= nil and getComponent(self.world, data.entity, "Actor") or nil
        local name = actor and Names.actorLabel(actor) or data.name or "首领"
        self:addLog("发现首领：" .. name, COLORS.gold)
    end)

    subscribe(bus, "BossHint", function(data)
        data = type(data) == "table" and data or {}
        if data.entity ~= nil then
            if self.bossHintLogged[data.entity] then return end
            self.bossHintLogged[data.entity] = true
        end
        local direction = COMPASS_NAMES[data.direction] or "远处"
        local actor = data.entity ~= nil and getComponent(self.world, data.entity, "Actor") or nil
        local hint = actor and actor.bossHint
        local text = hint and ("远处传来" .. hint .. "，似乎在" .. direction .. "……")
            or (actor and ("远处传来" .. Names.actorLabel(actor) .. "的动静，似乎在" .. direction .. "……")
                or ("远处似乎有动静，似乎在" .. direction .. "……"))
        self:addLog(text, COLORS.gray)
    end)

    return self
end

CombatFeedback.createCombatFeedback = createCombatFeedback
CombatFeedback.create = createCombatFeedback
CombatFeedback.LABEL_DURATION = LABEL_DURATION
CombatFeedback.LABEL_DRIFT = LABEL_DRIFT
CombatFeedback.LABEL_LANE_HEIGHT = LABEL_LANE_HEIGHT
CombatFeedback.LABEL_MAX_LANES = LABEL_MAX_LANES
CombatFeedback.LABEL_FONT_SIZE = FONT_SIZE
CombatFeedback.labelOffsetY = labelOffsetY
CombatFeedback.LOG_LIMIT = LOG_LIMIT

return CombatFeedback
