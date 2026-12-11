local CombatFeedback = require("src.systems.combat_feedback")
local ECS = require("src.core.ecs")
local EventBus = require("src.core.events")

local function containsText(entries, text)
    for _, entry in ipairs(entries) do
        if entry.text == text or entry.message == text then return true end
    end
    return false
end

local function createFixture()
    local world = ECS.createWorld()
    local bus = EventBus.createEventBus()
    world.eventBus = bus
    local player = world:spawn({
        Player = {},
        Position = {x = 2, y = 3},
        Buffs = {activeBuffs = {}},
    })
    local enemy = world:spawn({
        Actor = {},
        Position = {x = 3, y = 3},
        Buffs = {activeBuffs = {
            bleeding = {definition = {tickEffect = "bleed_tick"}, duration = 2},
        }},
    })
    return world, bus, CombatFeedback.createCombatFeedback(world, bus), player, enemy
end

return function(register)
    register("combat feedback labels, log, and localized status events", function()
        local world, bus, feedback, player, enemy = createFixture()
        bus:emit("DamageDealt", {
            source = player,
            target = enemy,
            actualDamage = 34,
            wasCrit = true,
            wasBlocked = false,
            isDot = false,
            newHealth = 1,
        })
        assert(feedback.labels[1].text == "暴击 -34!")
        assert(feedback.labels[1].tileX == 3 and feedback.labels[1].tileY == 3)
        assert(feedback:getLog()[1].text == "暴击造成 34 点伤害")

        bus:emit("AttackMissed", {source = player, target = enemy, reason = "dodge"})
        assert(feedback.labels[2].text == "未命中")
        bus:emit("HealingApplied", {source = player, target = player, amount = 12})
        assert(feedback.labels[3].text == "+12 生命")
        bus:emit("BuffAdded", {entity = enemy, buffId = "bleeding", duration = 3, stacks = 1})
        assert(feedback.labels[4].text == "流血")
        bus:emit("BuffExpired", {entity = enemy, buffId = "bleeding"})
        assert(feedback.labels[5].text == "流血结束")

        local logs = feedback:getLog()
        assert(#logs == 5)
        assert(logs[1].time <= logs[#logs].time)
        assert(logs[#logs].text == "流血效果结束")
        logs[1].text = "mutated outside"
        assert(feedback:getLog()[1].text ~= "mutated outside")

        bus:emit("BuffTickRequest", {
            entity = enemy,
            buffId = "bleeding",
            effectId = "bleed_tick",
            source = player,
            stacks = 1,
        })
        bus:emit("DamageDealt", {
            source = player,
            target = enemy,
            actualDamage = 3,
            isDot = true,
            newHealth = 0,
        })
        assert(feedback.labels[#feedback.labels].text == "流血 -3")
        assert(feedback:getLog()[#feedback:getLog()].text == "流血造成 3 点伤害")
        assert(feedback.pendingTicks[enemy] == nil)
    end)

    register("combat feedback distinguishes blocks and wall collisions", function()
        local _, bus, feedback, player, enemy = createFixture()
        bus:emit("DamageDealt", {
            source = enemy,
            target = player,
            actualDamage = 7,
            wasBlocked = true,
            wasCrit = false,
            isDot = false,
        })
        assert(feedback.labels[1].text == "格挡 -7")
        assert(feedback:getLog()[1].text == "格挡攻击，仍受到 7 点伤害")

        bus:emit("DamageDealt", {
            source = player,
            target = enemy,
            actualDamage = 5,
            isDot = false,
            isCollision = true,
        })
        assert(feedback.labels[2].text == "撞墙 -5")
        assert(feedback:getLog()[2].text == "撞墙受到 5 点伤害")
    end)

    register("combat feedback snapshots world positions before despawn", function()
        local world, bus, feedback, player, enemy = createFixture()
        bus:emit("DamageDealt", {
            source = player,
            target = enemy,
            actualDamage = 9,
            isDot = false,
        })
        bus:emit("EntityDied", {entity = enemy, killer = player})
        assert(feedback.labels[2].text == "击杀")
        world:removeComponent(enemy, "Position")
        world:despawn(enemy, "death")

        local calls = {}
        local oldLove = rawget(_G, "love")
        local graphics = {
            push = function() end,
            pop = function() end,
            setColor = function() end,
            setFont = function() end,
            newFont = function(_, size)
                return {getWidth = function(_, text) return #text * size / 2 end}
            end,
            print = function(text, x, y) calls[#calls + 1] = {text = text, x = x, y = y} end,
        }
        _G.love = {graphics = graphics}
        feedback:drawWorld(5, 7)
        _G.love = oldLove

        local damageDraw
        for _, call in ipairs(calls) do
            if call.text == "-9" and call.y == 31 then damageDraw = call; break end
        end
        assert(damageDraw ~= nil, "captured floating label must still draw after target despawns")
        assert(damageDraw.y == 31, "expected captured tile y plus offset and baseline")

        feedback:update(0.45)
        assert(#feedback.labels == 2)
        assert(feedback.labels[1].elapsed == 0.45)
        assert(CombatFeedback.LABEL_DRIFT == 18)
        calls = {}
        _G.love = {graphics = graphics}
        feedback:drawWorld(5, 7)
        _G.love = oldLove
        local driftedDraw
        for _, call in ipairs(calls) do
            if call.text == "-9" and call.y == 22 then driftedDraw = call; break end
        end
        assert(driftedDraw ~= nil, "label rises 18 world pixels during its 0.9 second lifetime")
        feedback:update(0.45)
        assert(#feedback.labels == 0)
    end)

    register("combat feedback logs loot, XP, boss discovery, and boss defeat", function()
        local world, bus, feedback, player, enemy = createFixture()
        local boss = world:spawn({
            Actor = {isBoss = true},
            Position = {x = 8, y = 9},
            Buffs = {activeBuffs = {}},
        })

        bus:emit("XPGained", {entity = player, amount = 25, source = player, target = enemy})
        bus:emit("LevelUp", {entity = player, level = 2})
        bus:emit("PickupSucceeded", {entity = player, itemId = "consumable_bandage", itemKey = 1})
        bus:emit("BossHint", {entity = boss, direction = "ne"})
        bus:emit("BossHint", {entity = boss, direction = "s"})
        bus:emit("BossSighted", {entity = boss, name = "The Mad Blue Wolf"})
        bus:emit("BossSighted", {entity = boss, name = "The Mad Blue Wolf"})
        bus:emit("EntityDied", {entity = boss, killer = player})

        local logs = feedback:getLog()
        assert(containsText(logs, "获得 +25 经验"))
        assert(containsText(logs, "等级提升至 Lv.2"))
        assert(containsText(logs, "拾取：绷带"))
        assert(containsText(logs, "远处传来狼嚎，似乎在东北方……"))
        assert(containsText(logs, "发现首领：狂怒蓝狼（The Mad Blue Wolf）"))
        assert(containsText(logs, "狂怒蓝狼已被击败！"))

        local hintCount = 0
        local sightingCount = 0
        for _, entry in ipairs(logs) do
            if entry.text:find("远处传来狼嚎", 1, true) then hintCount = hintCount + 1 end
            if entry.text:find("发现首领：", 1, true) then sightingCount = sightingCount + 1 end
        end
        assert(hintCount == 1 and sightingCount == 1, "boss cues are once-per-run")

        for i = 1, CombatFeedback.LOG_LIMIT + 1 do
            feedback:addLog("记录" .. tostring(i))
        end
        logs = feedback:getLog()
        assert(#logs == CombatFeedback.LOG_LIMIT)
        assert(logs[1].text == "记录2")
        assert(logs[#logs].text == "记录" .. tostring(CombatFeedback.LOG_LIMIT + 1))
    end)

    register("combat feedback never leaks raw status identifiers", function()
        local _, bus, feedback, player, enemy = createFixture()
        local announced = {
            bleeding = "流血",
            stunned = "眩晕",
            confused = "困惑",
            shield = "护盾",
            burning = "燃烧",
            strength = "强健",
            passive_strength_buff = "力量",
            gs_stance_buff = "大剑架势",
            gs_brutal_training_buff = "残酷训练",
        }
        for id, name in pairs(announced) do
            local labelCount = #feedback.labels
            local logCount = #feedback:getLog()
            bus:emit("BuffAdded", {entity = enemy, buffId = id, duration = 3})
            assert(feedback.labels[#feedback.labels].text == name,
                "status label for " .. id .. " is localized")
            assert(#feedback.labels == labelCount + 1)
            local entry = feedback:getLog()[#feedback:getLog()]
            assert(entry.text == "获得" .. name .. "（3回合）",
                "status log for " .. id .. " is localized, got " .. entry.text)
            assert(#feedback:getLog() == logCount + 1)
            assert(entry.text:find("_", 1, true) == nil, "no raw identifier in " .. entry.text)
        end

        -- Stance weight companions ride along with the stance and stay silent.
        for _, id in ipairs({"gs_stance_heavy_buff", "gs_stance_light_buff"}) do
            local labelCount = #feedback.labels
            local logCount = #feedback:getLog()
            bus:emit("BuffAdded", {entity = player, buffId = id, duration = 10})
            bus:emit("BuffExpired", {entity = player, buffId = id})
            assert(#feedback.labels == labelCount, id .. " adds no floating label")
            assert(#feedback:getLog() == logCount, id .. " adds no log line")
        end

        -- An unknown status is still announced, but never with its identifier.
        bus:emit("BuffAdded", {entity = enemy, buffId = "future_unknown_buff", duration = 2})
        local unknown = feedback:getLog()[#feedback:getLog()]
        assert(unknown.text == "获得状态（2回合）", "unknown status stays generic: " .. unknown.text)
        assert(unknown.text:find("future_unknown_buff", 1, true) == nil)
    end)
end
