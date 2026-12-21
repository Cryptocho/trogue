local Content = require("src.core.content")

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
