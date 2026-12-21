local Content = require("src.core.content")
local ECS = require("src.core.ecs")
local EventBus = require("src.core.events")
local RuleEngine = require("src.core.rule_engine")
local RunSystems = require("src.core.run_systems")

local function copyTable(value, seen)
    if type(value) ~= "table" then return value end
    seen = seen or {}
    if seen[value] then return seen[value] end
    local result = {}
    seen[value] = result
    for key, child in pairs(value) do result[copyTable(key, seen)] = copyTable(child, seen) end
    return result
end

local function expectError(run, fragments)
    local ok, result = pcall(run)
    assert(not ok, "expected an error")
    local message = tostring(result)
    for _, fragment in ipairs(fragments) do
        assert(message:find(fragment, 1, true),
            "expected error to contain '" .. fragment .. "': " .. message)
    end
    return message
end

local function newRenderers()
    local mapRenderer = {
        name = "MapRenderer",
        priority = 0,
        state = {starts = 0},
        init = function(self) self.state.starts = self.state.starts + 1 end,
    }
    local renderSystem = {
        name = "RenderSystem",
        priority = 4,
        state = {starts = 0},
        init = function(self) self.state.starts = self.state.starts + 1 end,
    }
    return {MapRenderer = mapRenderer, RenderSystem = renderSystem}
end

local function newWorld(content, renderers)
    local world = ECS.createWorld()
    local events = EventBus.createEventBus()
    world.eventBus = events
    local ruleEngine = RuleEngine.createRuleEngine(world, events)
    RunSystems.installContent(ruleEngine, content)
    local systems = RunSystems.installSystems(world, ruleEngine, content, renderers, copyTable)
    return world, events, ruleEngine, systems
end

local function positionOf(world, target)
    for index, system in ipairs(world.systems) do
        if system == target then return index end
    end
end

local function emptyCatalog()
    return Content.fromPlugins({
        {plugin = {id = "empty"}, origin = "src/content/test/empty/plugin.lua"},
    })
end

return function(register)
    register("RunSystems installs actual content into two fresh worlds", function()
        local content = Content.get()
        local renderers = newRenderers()
        local worlds, engines, assembled = {}, {}, {}
        for index = 1, 2 do
            local world, _, engine, systems = newWorld(content, renderers)
            worlds[index], engines[index], assembled[index] = world, engine, systems
            assert(engine.abilities.bandit_strike, "plugin bandit ability was not installed")
            assert(engine.abilities.wolf_pounce, "plugin wolf ability was not installed")
            assert(systems.InputSystem.turnSystem == systems.TurnSystem)
            assert(systems.InputSystem.ruleEngine == engine)
            assert(systems.MovementSystem.ruleEngine == engine)
            assert(systems.InventorySystem.ruleEngine == engine)
            assert(systems.AISystem.ruleEngine == engine)
            assert(positionOf(world, systems.InputSystem) < positionOf(world, systems.FogOfWar),
                "InputSystem must initialize before FogOfWar")
        end
        assert(engines[1] ~= engines[2] and engines[1].abilities ~= engines[2].abilities)
        assert(assembled[1].InputSystem ~= assembled[2].InputSystem)
        assert(assembled[1].InputSystem.keyBuffer ~= assembled[2].InputSystem.keyBuffer)
        assert(assembled[1].MapRenderer.state ~= assembled[2].MapRenderer.state)
        assert(renderers.MapRenderer.state.starts == 0 and renderers.RenderSystem.state.starts == 0,
            "renderer templates must remain unchanged")
    end)

    register("RunSystems plugin systems subscribe in each fresh world", function()
        local observed = {}
        local pluginSystem = {
            name = "PluginObserver",
            state = {starts = 0},
            init = function(self, world)
                self.state.starts = self.state.starts + 1
                world.eventBus:on("PluginPing", function(data)
                    observed[#observed + 1] = data.world
                end)
            end,
        }
        local content = Content.fromPlugins({
            {
                origin = "src/content/test/observer/plugin.lua",
                plugin = {
                    id = "observer",
                    systems = {pluginSystem},
                    prototypes = {
                        test_mage = {
                            Ability = {abilities = {plugin_spell = true}},
                            Weapon = {weaponId = "fists"},
                        },
                    },
                    install = function(engine) engine.abilities.plugin_spell = {} end,
                },
            },
        })
        local renderers = newRenderers()
        local firstWorld, firstEvents = newWorld(content, renderers)
        local secondWorld, secondEvents = newWorld(content, renderers)
        local firstSystem = firstWorld:getSystem("PluginObserver")
        local secondSystem = secondWorld:getSystem("PluginObserver")
        assert(firstSystem ~= secondSystem and firstSystem.state ~= secondSystem.state)
        assert(firstSystem.state.starts == 1 and secondSystem.state.starts == 1)
        firstEvents:emit("PluginPing", {world = "first"})
        secondEvents:emit("PluginPing", {world = "second"})
        assert(table.concat(observed, ",") == "first,second")
    end)

    register("RunSystems validates names and core conflicts before init", function()
        local renderers = newRenderers()
        local content = Content.fromPlugins({
            {
                origin = "src/content/test/conflict/plugin.lua",
                plugin = {id = "conflict", systems = {{name = "InputSystem"}}},
            },
        })
        local world = ECS.createWorld()
        local events = EventBus.createEventBus()
        world.eventBus = events
        local engine = RuleEngine.createRuleEngine(world, events)
        expectError(function() RunSystems.installSystems(world, engine, content, renderers, copyTable) end, {
            "duplicate system name 'InputSystem'",
            "core default systems (InputSystem)",
            "src/content/test/conflict/plugin.lua",
        })
        assert(#world.systems == 0, "no system init may run before name preflight finishes")

        content = Content.fromPlugins({
            {
                origin = "src/content/test/invalid/plugin.lua",
                plugin = {id = "invalid", systems = {{name = "  "}}},
            },
        })
        expectError(function()
            RunSystems.installSystems(world, RuleEngine.createRuleEngine(world, events),
                content, renderers, copyTable)
        end, {"src/content/test/invalid/plugin.lua", "name must be a non-empty string"})
        assert(#world.systems == 0)

        content = Content.fromPlugins({
            {origin = "first.lua", plugin = {id = "first", systems = {{name = "Shared"}}}},
            {origin = "second.lua", plugin = {id = "second", systems = {{name = "Shared"}}}},
        })
        expectError(function()
            RunSystems.installSystems(world, RuleEngine.createRuleEngine(world, events),
                content, renderers, copyTable)
        end, {"duplicate system name 'Shared'", "first.lua", "second.lua"})
        assert(#world.systems == 0)

        renderers.MapRenderer.name = false
        expectError(function()
            RunSystems.installSystems(world, RuleEngine.createRuleEngine(world, events),
                emptyCatalog(), renderers, copyTable)
        end, {"core default system name must be a non-empty string"})
        assert(#world.systems == 0)
    end)

    register("RunSystems reports unknown plugin prototype ability and weapon references", function()
        local function installInvalidPrototype(prototype)
            local content = Content.fromPlugins({
                {
                    origin = "src/content/enemies/new_enemy/plugin.lua",
                    plugin = {id = "new_enemy", prototypes = {new_enemy = prototype}},
                },
            })
            local world = ECS.createWorld()
            local events = EventBus.createEventBus()
            world.eventBus = events
            local engine = RuleEngine.createRuleEngine(world, events)
            RunSystems.installContent(engine, content)
        end

        expectError(function()
            installInvalidPrototype({Ability = {abilities = {new_enemy_attack = true}}})
        end, {
            "src/content/enemies/new_enemy/plugin.lua",
            "prototype 'new_enemy' references unknown ability 'new_enemy_attack'",
        })
        expectError(function()
            installInvalidPrototype({Weapon = {weaponId = "missing_weapon"}})
        end, {
            "src/content/enemies/new_enemy/plugin.lua",
            "prototype 'new_enemy' references unknown weapon 'missing_weapon'",
        })
    end)
end
