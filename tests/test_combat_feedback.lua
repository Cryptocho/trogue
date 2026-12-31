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
    register("charge effects use their own countdown, not the permanent storage sentinel", function()
        local _, bus, feedback, player = createFixture()
        local charge = {duration = -1, permanent = true, turnsRemaining = 1}
        local entries = require("src.ui.names").statuses({activeBuffs = {gs_heavy_lunge_charge = charge}})
        assert(entries[1].duration == "1" and not entries[1].permanent)
        bus:emit("BuffAdded", {entity = player, buffId = "gs_heavy_lunge_charge", duration = -1})
        bus:emit("ChargeResolved", {entity = player, abilityId = "gs_heavy_lunge", hit = false})
        bus:emit("EnergyRestored", {target = player, effectId = "gs_unstoppable", actualAmount = 3})
        local logs = feedback:getLog()
        assert(containsText(logs, "重斩蓄势，冲锋中无法行动"))
        assert(containsText(logs, "箭步重斩落空"))
        assert(containsText(logs, "所向披靡：恢复 3 点精力"))
    end)

    register("real greatsword kill proc reaches localized combat feedback", function()
        local world = ECS.createWorld()
        local bus = EventBus.createEventBus()
        world.eventBus = bus
        local engine = require("src.core.rule_engine").createRuleEngine(world, bus)
        for _, plugin in ipairs(require("src.core.content").get().plugins) do
            if plugin.id == "greatsword" then plugin.install(engine); break end
        end
        local player = world:spawn({
            Player = {},
            Weapon = {weaponId = "greatsword"},
            Ability = {abilities = {gs_unstoppable = true}},
            Stats = {current = {energy = 10}, max = {energy = 50}},
            Buffs = {activeBuffs = {}},
        })
        local feedback = CombatFeedback.createCombatFeedback(world, bus)
        bus:emit("EntityDied", {entity = 99, killer = player, attackWeaponId = "greatsword"})
        assert(containsText(feedback:getLog(), "所向披靡：恢复 5 点精力"))
        assert(world:getComponent(player, "Stats").current.energy == 15)
    end)

    register("dagger charge and injury feedback uses localized skill and body names", function()
        local _, bus, feedback, player, enemy = createFixture()
        bus:emit("ChargeRecovered", {entity = player, abilityId = "dg_step", charges = 1, maxCharges = 2})
        bus:emit("DamageDealt", {source = player, target = enemy, abilityId = "dg_hunt", actualDamage = 9})
        bus:emit("LimbCrippled", {entity = enemy, part = "leftLeg"})
        bus:emit("AbilityUseFailed", {entity = player, abilityId = "dg_hunt", reason = "Not enough energy"})
        local logs = feedback:getLog()
        assert(containsText(logs, "碎步恢复 1 次，当前 1/2"))
        assert(containsText(logs, "狩猎：你造成 9 点伤害"))
        assert(containsText(logs, "敌人左腿致残"))
        assert(containsText(logs, "狩猎：精力不足"))
    end)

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

    register("clearing floating labels preserves the combat history", function()
        local _, bus, feedback, player, enemy = createFixture()
        bus:emit("DamageDealt", {
            source = player, target = enemy, actualDamage = 4, wasCrit = false, isDot = false,
        })
        local history = feedback:getLog()
        assert(#feedback.labels == 1)
        assert(#history == 1)

        feedback:clearLabels()

        assert(#feedback.labels == 0)
        local retained = feedback:getLog()
        assert(#retained == #history)
        assert(retained[1].text == history[1].text)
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

    register("a real expiration emits a single end record and never shows a negative passive duration", function()
        local _, bus, feedback, player = createFixture()
        local event = {entity = player, buffId = "shield", reason = "expired"}
        bus:emit("BuffRemoved", event)
        bus:emit("BuffExpired", event)
        assert(#feedback:getLog() == 1 and #feedback.labels == 1)
        bus:emit("BuffAdded", {entity = player, buffId = "gs_brutal_training_buff", duration = -1, permanent = true})
        assert(feedback:getLog()[2].text == "获得残酷训练（常驻）")
    end)

    register("adjacent floating CJK labels avoid each other, the actor and any duplicate boss bar", function()
        local world, bus, feedback, player, enemy = createFixture()
        local skin = require("src.ui.skin")
        local actors = {enemy, world:spawn({Actor = {isBoss = true}, Position = {x = 4, y = 3}})}
        for _, id in ipairs(actors) do
            world:setComponent(id, "Stats", {current = {hp = 8}, max = {hp = 15}})
            world:setComponent(id, "Renderable", {inkHeight = 16, inkWidth = 12})
        end
        bus:emit("DamageDealt", {source = player, target = actors[1], actualDamage = 24, wasCrit = true})
        bus:emit("DamageDealt", {source = player, target = actors[2], actualDamage = 11, wasBlocked = true})
        local oldLove, bars = rawget(_G, "love"), 0
        _G.love = {graphics = {
            push = function() end, pop = function() end, setColor = function() end,
            setFont = function() end, draw = function() end, print = function() end,
            rectangle = function(_, _, _, w, h) if w == 68 and h == 10 then bars = bars + 1 end end,
            newFont = function(_, size)
                return {getWidth = function() return 114 end, getHeight = function() return size end}
            end,
        }}
        skin.resetCachesForTests()
        local ok, err = pcall(feedback.drawScreen, feedback,
            function(x, y) return 1000 + x * 5, 500 + y * 5 end, function() return true end)
        _G.love = oldLove
        skin.resetCachesForTests()
        assert(ok, err)
        local a, b = feedback.labels[1], feedback.labels[2]
        assert(a.drawn and b.drawn and a.drawY < 660 and b.drawY < 660)
        assert(math.abs(a.drawX - b.drawX) >= 114 or math.abs(a.drawY - b.drawY) >= 34)
        assert(bars == 1, "hurt boss has no second world health bar")
    end)

    register("floating labels draw in screen space at a native font size", function()
        local world, bus, feedback, player, enemy = createFixture()
        bus:emit("DamageDealt", {source = player, target = enemy, actualDamage = 9, isDot = false})
        bus:emit("EntityDied", {entity = enemy, killer = player})
        world:removeComponent(enemy, "Position")
        world:despawn(enemy, "death")

        local calls, sizes = {}, {}
        local oldLove = rawget(_G, "love")
        local graphics = {
            push = function() end,
            pop = function() end,
            setColor = function() end,
            setFont = function() end,
            ellipse = function() end,
            rectangle = function() end,
            draw = function() end,
            newFont = function(_, size)
                sizes[#sizes + 1] = size
                return {getWidth = function(_, text) return #text * size / 2 end,
                    getHeight = function() return size end}
            end,
            newImage = function() error("the screen pass must not load images for text") end,
            print = function(text, x, y) calls[#calls + 1] = {text = text, x = x, y = y} end,
        }
        _G.love = {graphics = graphics}
        local project = function(worldX, worldY) return 1280 + worldX * 5, 720 + worldY * 5 end
        local visible = function() return true end
        feedback:drawScreen(project, visible)
        -- the legacy world-space entry point must stay a no-op
        local before = #calls
        feedback:drawWorld(5, 7)
        assert(#calls == before, "drawWorld must not draw anything")
        _G.love = oldLove

        local damageDraw
        for _, call in ipairs(calls) do
            if call.text == "-9" then damageDraw = call; break end
        end
        assert(damageDraw ~= nil, "captured floating label must still draw after the target despawns")
        assert(damageDraw.x > 1000, "label must be positioned in screen pixels")
        -- tile (3,3) projects to y = 720 + (3-1)*16*5 = 880; the label sits above it
        assert(damageDraw.y < 880, "label must sit above the actor's tile")
        for _, size in ipairs(sizes) do
            assert(size >= 20, "floating text must use a native font size, got " .. tostring(size))
        end

        feedback:update(0.45)
        assert(#feedback.labels == 2)
        feedback:update(0.6)
        assert(#feedback.labels == 0)
    end)

    register("combat feedback logs loot, XP, boss discovery, and boss defeat", function()
        local world, bus, feedback, player, enemy = createFixture()
        local boss = world:spawn({
            Actor = {prototypeId = "mad_blue_wolf", displayName = "狂怒蓝狼",
                isBoss = true, bossHint = "狼嚎", bossEmblem = "boss"},
            Position = {x = 8, y = 9},
            Buffs = {activeBuffs = {}},
        })
        local otherBoss = world:spawn({
            Actor = {prototypeId = "hill_troll", displayName = "山地巨人", isBoss = true},
            Position = {x = 10, y = 9},
            Buffs = {activeBuffs = {}},
        })

        bus:emit("XPGained", {entity = player, amount = 25, source = player, target = enemy})
        bus:emit("LevelUp", {entity = player, level = 2})
        bus:emit("PickupSucceeded", {entity = player, itemId = "consumable_bandage", itemKey = 1})
        bus:emit("BossHint", {entity = boss, direction = "ne"})
        bus:emit("BossHint", {entity = boss, direction = "s"})
        bus:emit("BossHint", {entity = otherBoss, direction = "s"})
        bus:emit("BossHint", {entity = otherBoss, direction = "s"})
        bus:emit("BossSighted", {entity = boss, name = "狂怒蓝狼"})
        bus:emit("BossSighted", {entity = boss, name = "狂怒蓝狼"})
        bus:emit("BossSighted", {entity = otherBoss, name = "山地巨人"})
        bus:emit("EntityDied", {entity = boss, killer = player})
        bus:emit("EntityDied", {entity = otherBoss, killer = player})

        local logs = feedback:getLog()
        assert(containsText(logs, "获得 +25 经验"))
        assert(containsText(logs, "等级提升至 Lv.2"))
        assert(containsText(logs, "拾取：绷带"))
        assert(containsText(logs, "远处传来狼嚎，似乎在东北方……"))
        assert(containsText(logs, "远处传来山地巨人的动静，似乎在南方……"))
        assert(containsText(logs, "发现首领：狂怒蓝狼"))
        assert(containsText(logs, "发现首领：山地巨人"))
        assert(containsText(logs, "狂怒蓝狼已被击败！"))
        assert(containsText(logs, "山地巨人已被击败！"))
        assert(containsText(feedback.labels, "狂怒蓝狼倒下"))
        assert(containsText(feedback.labels, "山地巨人倒下"))

        local hintCount = 0
        local sightingCount = 0
        for _, entry in ipairs(logs) do
            if entry.text:find("远处传来", 1, true) and entry.text:find("似乎在", 1, true) then
                hintCount = hintCount + 1
            end
            if entry.text:find("发现首领：", 1, true) then sightingCount = sightingCount + 1 end
        end
        assert(hintCount == 2 and sightingCount == 2, "boss cues deduplicate per entity, not per run")

        for i = 1, CombatFeedback.LOG_LIMIT + 1 do
            feedback:addLog("记录" .. tostring(i))
        end
        logs = feedback:getLog()
        assert(#logs == CombatFeedback.LOG_LIMIT)
        assert(logs[1].text == "记录2")
        assert(logs[#logs].text == "记录" .. tostring(CombatFeedback.LOG_LIMIT + 1))
    end)

    register("trap escape feedback is tied to its ability and never leaks to other escapes", function()
        local _, bus, feedback, player = createFixture()
        bus:emit("TrapResolved", {entity = player, escaped = true})
        bus:emit("TrapResolved", {entity = player, escaped = true, escapeAbilityId = "gs_wolf_leap"})
        bus:emit("TrapResolved", {entity = player, escaped = false, escapeAbilityId = "gs_wolf_leap"})
        local logs = feedback:getLog()
        assert(containsText(logs, "避开了猎夹"))
        assert(containsText(logs, "狼跃避开了猎夹"))
        assert(containsText(logs, "踩中了猎夹"))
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
            feedback:update(CombatFeedback.LABEL_DURATION + 0.1)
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

    register("status bursts do not displace the last hit on a neighbouring actor", function()
        local _, bus, feedback, player, enemy = createFixture()
        bus:emit("DamageDealt", {source = player, target = enemy, actualDamage = 12})
        for _ = 1, 12 do
            bus:emit("BuffAdded", {entity = player, buffId = "bleeding", duration = 3})
        end
        assert(#feedback.labels == CombatFeedback.LABEL_MAX_LANES)
        assert(feedback.labels[1].text == "-12" and feedback.labels[1].entity == enemy)
    end)

    register("floating labels stack in deterministic lanes and release them", function()
        local _, bus, feedback, player, enemy = createFixture()
        bus:emit("BuffAdded", {entity = enemy, buffId = "bleeding", duration = 3})
        bus:emit("BuffAdded", {entity = enemy, buffId = "stunned", duration = 2})
        bus:emit("BuffAdded", {entity = enemy, buffId = "confused", duration = 1})
        assert(#feedback.labels == 3, "three labels are alive on one actor")
        assert(feedback.labels[1].lane == 0 and feedback.labels[2].lane == 1
            and feedback.labels[3].lane == 2, "labels take the lowest free lanes")

        local offsets = {}
        for index, label in ipairs(feedback.labels) do
            offsets[index] = CombatFeedback.labelOffsetY(label)
        end
        for index = 2, #offsets do
            assert(offsets[index - 1] - offsets[index] >= CombatFeedback.LABEL_FONT_SIZE,
                "adjacent lanes stay at least one font height apart")
        end

        -- A drifting lane 0 label never crosses the lane above it.
        feedback.labels[1].elapsed = feedback.labels[1].duration - 0.01
        local drifted = CombatFeedback.labelOffsetY(feedback.labels[1])
        local fresh = CombatFeedback.labelOffsetY(feedback.labels[2])
        assert(drifted - fresh >= CombatFeedback.LABEL_FONT_SIZE,
            "a drifting lower lane never reaches the lane above it")

        -- An adjacent actor shares the lane pool, so its text cannot collide.
        bus:emit("BuffAdded", {entity = player, buffId = "shield", duration = 4})
        local neighbour = feedback.labels[#feedback.labels]
        assert(neighbour.lane == 3, "an adjacent actor takes the next free lane")

        -- Expiry releases lanes for reuse.
        feedback:update(CombatFeedback.LABEL_DURATION + 0.1)
        assert(#feedback.labels == 0, "labels expire after their bounded lifetime")
        bus:emit("BuffAdded", {entity = enemy, buffId = "bleeding", duration = 3})
        assert(feedback.labels[1].lane == 0, "a released lane is reused")

        -- A burst stays bounded and retires the oldest entry.
        for _ = 1, 12 do
            bus:emit("BuffAdded", {entity = enemy, buffId = "bleeding", duration = 3})
        end
        assert(#feedback.labels <= CombatFeedback.LABEL_MAX_LANES,
            "the label stack stays bounded")
        local lanes = {}
        for _, label in ipairs(feedback.labels) do
            assert(lanes[label.lane] == nil, "no two live labels share a lane")
            lanes[label.lane] = true
        end
    end)
end
