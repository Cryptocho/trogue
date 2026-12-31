local Content = require("src.core.content")
local RuleEngine = require("src.core.rule_engine")
local ECS = require("src.core.ecs")
local EventBus = require("src.core.events")
local Terrain = require("src.core.terrain")
local AbilityDef = require("src.data.definitions.ability")
local EffectDef = require("src.data.definitions.effect")
local BuffDef = require("src.data.definitions.buff")

local function expectError(run, fragments)
    local ok, err = pcall(run)
    assert(not ok, "expected an error")
    local message = tostring(err)
    for _, fragment in ipairs(fragments) do
        assert(message:find(fragment, 1, true), "expected error to contain '" .. fragment .. "': " .. message)
    end
    return message
end

local function plugin(id, extra)
    local result = {id = id}
    for key, value in pairs(extra or {}) do result[key] = value end
    return result
end

local function entry(value, origin)
    return {plugin = value, origin = origin}
end

local function engine()
    local result = {abilities = {}, effects = {}, buffs = {}, abilityHooks = {}}
    function result:registerAbilityHooks(id, hooks) self.abilityHooks[id] = hooks end
    result.setAbilityHooks = result.registerAbilityHooks
    return result
end

local function freshWorldEngine()
    local world = ECS.createWorld()
    local events = EventBus.createEventBus()
    world.eventBus = events
    return RuleEngine.createRuleEngine(world, events)
end

local function withLove(filesystem, run)
    local previousLove = rawget(_G, "love")
    rawset(_G, "love", {filesystem = filesystem})
    local ok, result = pcall(run)
    rawset(_G, "love", previousLove)
    if not ok then error(result, 0) end
    return result
end

return function(register)
    register("Content merges deterministic static catalogs and records origins", function()
        local systemTemplate = {name = "example"}
        local areaDef = {map = "area"}
        local prototype = {Position = {x = 1, y = 2}}
        local weapon = {damage = 9}
        local item = {name = "raw item"}
        local catalog = Content.fromPlugins({
            entry(plugin("leaf", {
                requires = {"root"},
                areas = {oak = areaDef},
                prototypes = {guard = prototype},
                weapons = {greatsword = weapon},
                items = {token = item},
                systems = {systemTemplate},
            }), "src/content/weapons/leaf/plugin.lua"),
            entry(plugin("root"), "src/content/areas/root/plugin.lua"),
        })

        assert(catalog.plugins[1].id == "root" and catalog.plugins[2].id == "leaf")
        assert(catalog.areas.oak == areaDef and catalog.prototypes.guard == prototype)
        assert(catalog.weapons.greatsword == weapon and catalog.items.token == item)
        assert(catalog.plugins[2].systems[1] == systemTemplate)
        assert(catalog.origins.plugins.leaf == "src/content/weapons/leaf/plugin.lua")
        assert(catalog.origins.areas.oak == "src/content/weapons/leaf/plugin.lua")
        assert(catalog.origins.prototypes.guard == "src/content/weapons/leaf/plugin.lua")
        assert(catalog.origins.weapons.greatsword == "src/content/weapons/leaf/plugin.lua")
        assert(catalog.origins.items.token == "src/content/weapons/leaf/plugin.lua")
    end)

    register("Content rejects duplicate plugin and keyed IDs with both origins", function()
        expectError(function()
            Content.fromPlugins({entry(plugin("same"), "first.lua"), entry(plugin("same"), "second.lua")})
        end, {"duplicate plugin id 'same'", "first.lua", "second.lua"})

        for _, field in ipairs({"areas", "prototypes", "weapons", "items"}) do
            expectError(function()
                Content.fromPlugins({
                    entry(plugin("one", {[field] = {shared = {}}}), "one.lua"),
                    entry(plugin("two", {[field] = {shared = {}}}), "two.lua"),
                })
            end, {"duplicate " .. field .. " id 'shared'", "one.lua", "two.lua"})
        end
    end)

    register("Content validates missing and cyclic plugin requirements", function()
        expectError(function()
            Content.fromPlugins({entry(plugin("consumer", {requires = {"absent"}}), "consumer.lua")})
        end, {"consumer.lua", "requires missing plugin 'absent'"})
        expectError(function()
            Content.fromPlugins({
                entry(plugin("a", {requires = {"b"}}), "a.lua"),
                entry(plugin("b", {requires = {"a"}}), "b.lua"),
            })
        end, {"plugin dependency cycle", "a.lua", "b.lua"})
    end)

    register("Content installs in dependency order once per fresh engine", function()
        local installed = {}
        local baseHook = function() end
        local base = plugin("base", {
            install = function(target)
                installed[#installed + 1] = "base"
                target.abilities.base = {}
                target:registerAbilityHooks("basic_attack", {validate = baseHook})
            end,
        })
        local extension = plugin("extension", {
            requires = {"base"},
            install = function(target)
                installed[#installed + 1] = "extension"
                target.effects.extension = {}
                local old = target.abilityHooks.basic_attack
                target:registerAbilityHooks("basic_attack", {validate = old.validate, prepare = function() end})
            end,
        })
        local catalog = Content.fromPlugins({
            entry(extension, "z-extension.lua"), entry(base, "a-base.lua"),
        })
        local first, second = engine(), engine()
        catalog.install(first)
        catalog.install(second)
        assert(table.concat(installed, ",") == "base,extension,base,extension")
        assert(first.abilityHooks.basic_attack.prepare and second.abilityHooks.basic_attack.prepare)
        assert(first.abilityHooks.basic_attack ~= second.abilityHooks.basic_attack)
    end)

    register("Content preserves real greatsword and dagger hook composition and events", function()
        local catalog = Content.fromPlugins({
            entry(plugin("greatsword", {
                install = function(target) require("src.content.weapons.greatsword.plugin").install(target) end,
            }), "greatsword/plugin.lua"),
            entry(plugin("dagger", {
                requires = {"greatsword"},
                install = function(target) require("src.content.weapons.dagger.plugin").install(target) end,
            }), "dagger/plugin.lua"),
        })
        local rules = freshWorldEngine()
        catalog.install(rules)

        local basic = rules.abilityHooks.basic_attack
        assert(type(basic.validate) == "function" and type(basic.prepare) == "function")
        assert(rules.events.listeners.TurnEnd and #rules.events.listeners.TurnEnd > 0)
        assert(rules.events.listeners.AttackBlocked and #rules.events.listeners.AttackBlocked > 0)
    end)

    register("Rule engines isolate nested builtin definitions while retaining functions", function()
        local first = freshWorldEngine()
        local originalName = AbilityDef.builtin.punch.name
        local originalEffect = AbilityDef.builtin.punch.effects[1]
        local originalAbsorb = BuffDef.builtin.shield.statModifiers.damageAbsorb
        local rangeFunc = AbilityDef.builtin.punch.rangeFunc

        first.abilities.punch.name = "mutated"
        first.abilities.punch.effects[1] = "mutated_effect"
        first.buffs.shield.statModifiers.damageAbsorb = 999

        local second = freshWorldEngine()
        assert(AbilityDef.builtin.punch.name == originalName)
        assert(AbilityDef.builtin.punch.effects[1] == originalEffect)
        assert(BuffDef.builtin.shield.statModifiers.damageAbsorb == originalAbsorb)
        assert(second.abilities.punch.name == originalName)
        assert(second.abilities.punch.effects[1] == originalEffect)
        assert(second.buffs.shield.statModifiers.damageAbsorb == originalAbsorb)
        assert(first.abilities.punch ~= AbilityDef.builtin.punch)
        assert(first.abilities.punch.effects ~= AbilityDef.builtin.punch.effects)
        assert(first.abilities.punch.rangeFunc == rangeFunc)
    end)

    register("bare engines keep a generic attack and weapon plugins own isolated definitions", function()
        local first = freshWorldEngine()
        assert(first.abilities.basic_attack)
        assert(first.effects.weapon_attack_damage)
        assert(first.abilities.gs_step_slash == nil)
        assert(first.effects.gs_step_slash_damage == nil)
        assert(AbilityDef.builtin.gs_step_slash == nil)
        assert(AbilityDef.builtin.dg_ambush == nil)
        assert(EffectDef.builtin.gs_step_slash_damage == nil)
        assert(EffectDef.builtin.dg_ambush_damage == nil)
        assert(BuffDef.builtin.gs_stance_buff == nil)
        assert(BuffDef.builtin.dg_mastery_buff == nil)

        local function stats()
            return {
                base = {strength = 10, agility = 5, sensing = 5},
                current = {hp = 100, energy = 50},
                max = {hp = 100, energy = 50},
                computed = {
                    hitRate = 0, dodge = 0, blockChance = 0, blockPower = 0,
                    critChance = 0, critMultiplier = 1.5, defense = 0, damageReduction = 0,
                },
                modifiers = {},
            }
        end
        local player = first.world:spawn({
            Player = {}, Position = {x = 2, y = 2}, Weapon = {weaponId = "fists"},
            Ability = {abilities = {basic_attack = true}, cooldowns = {}, charges = {}},
            Stats = stats(),
        })
        local enemy = first.world:spawn({
            Actor = {}, Position = {x = 3, y = 2}, Stats = stats(),
        })
        Terrain.set(first.world, Terrain.create({"..........", "..........", ".........."}, "forest"))
        local oldRandom = math.random
        math.random = function() return 0 end
        local attackOk, used, reason = pcall(function()
            return first:tryUseAbility(player, "basic_attack", 3, 2)
        end)
        math.random = oldRandom
        assert(attackOk, used)
        assert(used, reason)
        assert(first.world:getComponent(enemy, "Stats").current.hp < 100,
            "the base attack resolves without weapon plugins")

        local catalog = Content.fromPlugins({
            entry(require("src.content.weapons.greatsword.plugin"), "greatsword/plugin.lua"),
            entry(require("src.content.weapons.dagger.plugin"), "dagger/plugin.lua"),
        })
        local second = freshWorldEngine()
        catalog.install(first)
        catalog.install(second)

        assert(first.abilities.gs_step_slash and first.abilities.dg_ambush)
        assert(first.effects.gs_step_slash_damage and first.effects.dg_ambush_damage)
        assert(first.buffs.gs_stance_buff and first.buffs.dg_mastery_buff)
        assert(first.abilities.gs_step_slash ~= second.abilities.gs_step_slash)
        assert(first.abilities.gs_step_slash.attackMetadata ~= second.abilities.gs_step_slash.attackMetadata)
        assert(first.effects.gs_step_slash_damage ~= second.effects.gs_step_slash_damage)
        assert(first.effects.gs_step_slash_damage.valueFormula ~= second.effects.gs_step_slash_damage.valueFormula)
        assert(first.buffs.gs_stance_buff ~= second.buffs.gs_stance_buff)
        assert(first.abilities.gs_step_slash ~= require("src.content.weapons.greatsword.definitions").abilities.gs_step_slash)

        first.abilities.gs_step_slash.attackMetadata.damageFormula.basePercent = 99
        first.effects.gs_step_slash_damage.valueFormula.basePercent = 99
        first.buffs.gs_stance_buff.statModifiers.tenacity = 99
        assert(second.abilities.gs_step_slash.attackMetadata.damageFormula.basePercent == 0.2)
        assert(second.effects.gs_step_slash_damage.valueFormula.basePercent == 0.2)
        assert(second.buffs.gs_stance_buff.statModifiers.tenacity == 5)
        assert(first.abilityHooks.basic_attack and second.abilityHooks.dg_ambush)

        local greatsword = require("src.content.weapons.greatsword.plugin")
        local directFirst = freshWorldEngine()
        local directSecond = freshWorldEngine()
        greatsword.install(directFirst)
        greatsword.install(directSecond)
        assert(directFirst.abilities.gs_step_slash ~= directSecond.abilities.gs_step_slash)
        assert(directFirst.abilities.gs_step_slash ~= require(
            "src.content.weapons.greatsword.definitions").abilities.gs_step_slash)
    end)

    register("Content rejects nested changes across plugin origins", function()
        local changes = {
            {"replace", function(definition) definition.details = {damage = 4} end, "details"},
            {"remove", function(definition) definition.details.damage = nil end, "details.damage"},
            {"add", function(definition) definition.details.extra = 5 end, "details.extra"},
            {"change", function(definition) definition.details.damage = 9 end, "details.damage"},
        }
        for _, field in ipairs({"abilities", "effects", "buffs", "abilityHooks"}) do
            for _, change in ipairs(changes) do
                local shared = {name = "Shared", details = {damage = 4}}
                local catalog = Content.fromPlugins({
                    entry(plugin("base", {
                        install = function(target) target[field].shared = shared end,
                    }), "base/plugin.lua"),
                    entry(plugin("mutator", {
                        requires = {"base"},
                        install = function(target) change[2](target[field].shared) end,
                    }), "mutator/plugin.lua"),
                })

                local target = engine()
                expectError(function() catalog.install(target) end, {
                    "engine." .. field, "id 'shared'", change[3], "base/plugin.lua", "mutator/plugin.lua",
                })
                assert(shared.details.damage == 4 and shared.details.extra == nil,
                    field .. " " .. change[1] .. " mutated its shared original")
            end
        end
    end)

    register("Content rejects a second plugin renaming a prior ability", function()
        local shared = {name = "Original"}
        local catalog = Content.fromPlugins({
            entry(plugin("first", {
                install = function(target) target.abilities.foo = shared end,
            }), "first/plugin.lua"),
            entry(plugin("second", {
                requires = {"first"},
                install = function(target) target.abilities.foo.name = "Changed" end,
            }), "second/plugin.lua"),
        })

        expectError(function() catalog.install(engine()) end, {
            "duplicate engine.abilities id 'foo' from first/plugin.lua and second/plugin.lua at 'name'",
        })
        assert(shared.name == "Original")
    end)

    register("Content copies static plugin definitions per engine install", function()
        local shared = {name = "Static plugin ability", data = {power = 3}}
        local catalog = Content.fromPlugins({entry(plugin("static", {
            install = function(target) target.abilities.static_plugin = shared end,
        }), "static/plugin.lua")})
        local first, second = engine(), engine()
        catalog.install(first)
        catalog.install(second)

        assert(first.abilities.static_plugin ~= shared)
        assert(second.abilities.static_plugin ~= shared
            and second.abilities.static_plugin ~= first.abilities.static_plugin)
        first.abilities.static_plugin.data.power = 50
        assert(second.abilities.static_plugin.data.power == 3 and shared.data.power == 3)
    end)

    register("Content isolates plugin definitions after failed installs and runtime mutation", function()
        local shared = {name = "Static plugin ability", data = {power = 3}}
        local catalog = Content.fromPlugins({entry(plugin("broken", {
            install = function(target)
                target.abilities.static_plugin = shared
                error("failure after registration")
            end,
        }), "broken/plugin.lua")})
        local first, second = engine(), engine()

        expectError(function() catalog.install(first) end, {"failure after registration"})
        assert(first.abilities.static_plugin ~= shared)
        first.abilities.static_plugin.data.power = 50
        assert(shared.data.power == 3)

        expectError(function() catalog.install(second) end, {"failure after registration"})
        assert(second.abilities.static_plugin ~= first.abilities.static_plugin)
        assert(second.abilities.static_plugin.data.power == 3)
        assert(shared.data.power == 3)
    end)

    register("Failed builtin mutation does not escape its fresh world", function()
        local originalAbsorb = BuffDef.builtin.shield.statModifiers.damageAbsorb
        local catalog = Content.fromPlugins({entry(plugin("bad-builtin", {
            install = function(target)
                target.buffs.shield.statModifiers.damageAbsorb = 999
                error("failed after mutation")
            end,
        }), "bad-builtin/plugin.lua")})

        expectError(function() catalog.install(freshWorldEngine()) end, {"failed after mutation"})
        assert(BuffDef.builtin.shield.statModifiers.damageAbsorb == originalAbsorb)
        local nextEngine = freshWorldEngine()
        assert(nextEngine.buffs.shield.statModifiers.damageAbsorb == originalAbsorb)
    end)

    register("Failed or rejected nested table assignments are detached from shared values", function()
        local originalAbsorb = BuffDef.builtin.shield.statModifiers.damageAbsorb
        local failedShared = {damageAbsorb = 80}
        local failedCatalog = Content.fromPlugins({entry(plugin("failed-nested", {
            install = function(target)
                target.buffs.shield.statModifiers = failedShared
                error("failure after nested assignment")
            end,
        }), "failed-nested/plugin.lua")})
        local failedEngine = freshWorldEngine()
        expectError(function() failedCatalog.install(failedEngine) end, {"failure after nested assignment"})
        assert(failedEngine.buffs.shield.statModifiers ~= failedShared)
        failedEngine.buffs.shield.statModifiers.damageAbsorb = 12
        assert(failedShared.damageAbsorb == 80)

        local rejectedShared = {damageAbsorb = 90}
        local rejectedCatalog = Content.fromPlugins({entry(plugin("rejected-nested", {
            install = function(target) target.buffs.shield.statModifiers = rejectedShared end,
        }), "rejected-nested/plugin.lua")})
        local rejectedEngine = freshWorldEngine()
        expectError(function() rejectedCatalog.install(rejectedEngine) end, {
            "duplicate engine.buffs id 'shield'", "pre-existing engine registration",
            "rejected-nested/plugin.lua", "statModifiers",
        })
        assert(rejectedEngine.buffs.shield.statModifiers ~= rejectedShared)
        rejectedEngine.buffs.shield.statModifiers.damageAbsorb = 12
        assert(rejectedShared.damageAbsorb == 90)
        assert(BuffDef.builtin.shield.statModifiers.damageAbsorb == originalAbsorb)
        assert(freshWorldEngine().buffs.shield.statModifiers.damageAbsorb == originalAbsorb)
    end)

    register("Content reports both origins when a table replaces non-table hooks", function()
        local catalog = Content.fromPlugins({
            entry(plugin("legacy", {
                install = function(current) current.abilityHooks.basic_attack = function() end end,
            }), "legacy.lua"),
            entry(plugin("replacement", {
                install = function(current)
                    current:registerAbilityHooks("basic_attack", {prepare = function() end})
                end,
            }), "replacement.lua"),
        })
        expectError(function() catalog.install(engine()) end, {
            "duplicate engine.abilityHooks id 'basic_attack'", "legacy.lua", "replacement.lua",
        })
    end)

    register("Content rejects duplicate engine definitions and non-composable hooks", function()
        for _, field in ipairs({"abilities", "effects", "buffs"}) do
            local target = engine()
            target[field].builtin = {}
            local catalog = Content.fromPlugins({entry(plugin("bad", {
                install = function(current) current[field].builtin = {} end,
            }), "src/content/enemies/bad/plugin.lua")})
            expectError(function() catalog.install(target) end, {
                "duplicate engine." .. field .. " id 'builtin'", "pre-existing engine registration",
                "src/content/enemies/bad/plugin.lua",
            })
        end

        local target = engine()
        target.abilityHooks.basic_attack = {validate = function() end}
        local catalog = Content.fromPlugins({entry(plugin("bad-hook", {
            install = function(current)
                current:registerAbilityHooks("basic_attack", {prepare = function() end})
            end,
        }), "bad-hook.lua")})
        expectError(function() catalog.install(target) end, {
            "duplicate engine.abilityHooks id 'basic_attack'", "bad-hook.lua",
        })

        target = engine()
        target.abilityHooks.basic_attack = {validate = function() end}
        catalog = Content.fromPlugins({entry(plugin("mutate-hook", {
            install = function(current)
                current.abilityHooks.basic_attack.prepare = function() end
            end,
        }), "mutate-hook.lua")})
        expectError(function() catalog.install(target) end, {
            "duplicate engine.abilityHooks id 'basic_attack'", "pre-existing engine registration", "mutate-hook.lua",
        })

        target = engine()
        target.buffs.keep = {}
        catalog = Content.fromPlugins({entry(plugin("remove", {
            install = function(current) current.buffs.keep = nil end,
        }), "remove.lua")})
        expectError(function() catalog.install(target) end, {
            "removed engine.buffs id 'keep'", "pre-existing engine registration", "remove.lua",
        })
    end)

    register("Content reports loader errors with plugin origins", function()
        local catalog = Content.fromPlugins({entry(plugin("broken", {
            install = function() error("boom") end,
        }), "broken/plugin.lua")})
        expectError(function() catalog.install(engine()) end, {"broken/plugin.lua", "plugin 'broken'", "boom"})
    end)

    register("Content discovery uses sorted LÖVE source files and rejects save-dir injection", function()
        local root = "content"
        local paths = {
            [root] = {type = "directory"},
            [root .. "/weapons"] = {type = "directory"},
            [root .. "/weapons/a"] = {type = "directory"},
            [root .. "/weapons/a/plugin.lua"] = {type = "file"},
            [root .. "/weapons/z"] = {type = "directory"},
            [root .. "/weapons/z/plugin.lua"] = {type = "file"},
        }
        local modules = {
            [root .. "/weapons/a/plugin.lua"] = plugin("a"),
            [root .. "/weapons/z/plugin.lua"] = plugin("z", {requires = {"a"}}),
        }
        local fs = {
            getSource = function() return "trusted-game" end,
            getInfo = function(path) return paths[path] end,
            getDirectoryItems = function(path)
                if path == root then return {"weapons"} end
                if path == root .. "/weapons" then return {"z", "a"} end
                return {}
            end,
            getRealDirectory = function() return "trusted-game" end,
            load = function(path) return function() return modules[path] end end,
        }
        local catalog = withLove(fs, Content.discover)
        assert(catalog.plugins[1].id == "a" and catalog.plugins[2].id == "z")

        fs.getRealDirectory = function(path)
            if path:match("/plugin%.lua$") then return "save-directory" end
            return "trusted-game"
        end
        expectError(function() withLove(fs, Content.discover) end, {"not in the game source", "plugin.lua"})
    end)

    register("Content discovery reports compile and module execution failures with source paths", function()
        local root, path = "content", "content/enemies/broken/plugin.lua"
        local fs = {
            getSource = function() return "trusted-game" end,
            getInfo = function(value)
                if value == root or value == "content/enemies" or value == "content/enemies/broken" then
                    return {type = "directory"}
                end
                if value == path then return {type = "file"} end
            end,
            getDirectoryItems = function(value)
                if value == root then return {"enemies"} end
                if value == "content/enemies" then return {"broken"} end
                return {}
            end,
            getRealDirectory = function() return "trusted-game" end,
            load = function() return nil, "syntax error" end,
        }
        expectError(function() withLove(fs, function() Content.discover(root) end) end, {path, "syntax error"})
        fs.load = function() return function() error("plugin chunk failed") end end
        expectError(function() withLove(fs, function() Content.discover(root) end) end, {
            path, "plugin chunk failed",
        })
    end)

    register("Content discovery fails closed when a source directory cannot be enumerated", function()
        expectError(function() Content.discover("/no-such-trogue-content-root") end, {"cannot enumerate"})
    end)
end
