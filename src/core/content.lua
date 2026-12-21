local Content = {}
local cloneDefinition = require("src.core.definition_copy").clone

local STATIC_FIELDS = {"areas", "prototypes", "weapons", "items"}
local ENGINE_FIELDS = {"abilities", "effects", "buffs", "abilityHooks"}

local function fail(message)
    error("Content: " .. message, 3)
end

local function sortedKeys(values)
    local keys = {}
    for key in pairs(values) do keys[#keys + 1] = key end
    table.sort(keys, function(left, right)
        local leftType, rightType = type(left), type(right)
        if leftType ~= rightType then return leftType < rightType end
        return tostring(left) < tostring(right)
    end)
    return keys
end

local function arrayLength(values, label, origin)
    if type(values) ~= "table" then fail(origin .. ": " .. label .. " must be an array") end
    local count, maxIndex = 0, 0
    for key in pairs(values) do
        if type(key) ~= "number" or key < 1 or key % 1 ~= 0 then
            fail(origin .. ": " .. label .. " must be a dense array")
        end
        count = count + 1
        maxIndex = math.max(maxIndex, key)
    end
    if count ~= maxIndex then fail(origin .. ": " .. label .. " must be a dense array") end
    return maxIndex
end

local function snapshotValue(value, seen)
    if type(value) ~= "table" then return {value = value} end
    seen = seen or {}
    if seen[value] then return seen[value] end
    local result = {reference = value, entries = {}}
    seen[value] = result
    for key, child in pairs(value) do
        result.entries[key] = snapshotValue(child, seen)
    end
    return result
end

local function childPath(path, key)
    if type(key) == "string" then
        return path == "" and key or path .. "." .. key
    end
    return path .. "[" .. tostring(key) .. "]"
end

local function snapshotDifference(value, previous, path, seen)
    if previous.reference == nil then
        if value ~= previous.value then return path end
        return nil
    end
    if type(value) ~= "table" or value ~= previous.reference then return path end
    seen = seen or {}
    if seen[previous] then return nil end
    seen[previous] = true
    for key, child in pairs(previous.entries) do
        if value[key] == nil then return childPath(path, key) end
        local difference = snapshotDifference(value[key], child, childPath(path, key), seen)
        if difference then return difference end
    end
    for key in pairs(value) do
        if previous.entries[key] == nil then return childPath(path, key) end
    end
    return nil
end

local function snapshotMatches(value, previous)
    return snapshotDifference(value, previous, "") == nil
end

local function hookExtension(previous, nextHooks)
    if type(previous) ~= "table" or type(nextHooks) ~= "table" then return false end
    if previous.reference == nextHooks then return false end
    local added = false
    for key, child in pairs(previous.entries) do
        if nextHooks[key] == nil or not snapshotMatches(nextHooks[key], child) then return false end
    end
    for key in pairs(nextHooks) do
        if previous.entries[key] == nil then added = true end
    end
    return added
end

local function validatePlugin(plugin, origin)
    if type(plugin.id) ~= "string" or plugin.id == "" then
        fail(origin .. ": plugin id must be a non-empty string")
    end
    if plugin.install ~= nil and type(plugin.install) ~= "function" then
        fail(origin .. ": install must be a function")
    end

    local requires = {}
    if plugin.requires ~= nil then
        for index = 1, arrayLength(plugin.requires, "requires", origin) do
            local id = plugin.requires[index]
            if type(id) ~= "string" or id == "" then
                fail(origin .. ": requires[" .. index .. "] must be a non-empty plugin id")
            end
            for _, previous in ipairs(requires) do
                if previous == id then fail(origin .. ": duplicate required plugin id '" .. id .. "'") end
            end
            requires[#requires + 1] = id
        end
        table.sort(requires)
    end

    if plugin.systems ~= nil then
        for index = 1, arrayLength(plugin.systems, "systems", origin) do
            if type(plugin.systems[index]) ~= "table" then
                fail(origin .. ": systems[" .. index .. "] must be a system template table")
            end
        end
    end
    return requires
end

local function addStaticFields(catalog, origins, plugin, origin)
    for _, field in ipairs(STATIC_FIELDS) do
        local values = plugin[field]
        if values ~= nil then
            if type(values) ~= "table" then fail(origin .. ": " .. field .. " must be a table") end
            for _, id in ipairs(sortedKeys(values)) do
                if type(id) ~= "string" or id == "" then
                    fail(origin .. ": " .. field .. " contains an invalid id " .. tostring(id))
                end
                if type(values[id]) ~= "table" then
                    fail(origin .. ": " .. field .. "[" .. id .. "] must be a table")
                end
                local previous = origins[field][id]
                if previous then
                    fail("duplicate " .. field .. " id '" .. id .. "' from " .. previous .. " and " .. origin)
                end
                catalog[field][id] = values[id]
                origins[field][id] = origin
            end
        end
    end
end

local function snapshot(engine, owners, origin)
    local result = {}
    for _, field in ipairs(ENGINE_FIELDS) do
        local map = engine[field]
        if type(map) ~= "table" then fail(origin .. ": engine." .. field .. " must be a table") end
        local values = {}
        for id, value in pairs(map) do
            values[id] = snapshotValue(value)
            owners[field][id] = owners[field][id] or "pre-existing engine registration"
        end
        result[field] = {map = map, values = values}
    end
    return result
end

local function isolateNewRegistrations(engine, previous)
    for _, field in ipairs(ENGINE_FIELDS) do
        local map = engine[field]
        if type(map) == "table" then
            local oldValues = previous[field].values
            for id, value in pairs(map) do
                local old = oldValues[id]
                local oldValue = old and (old.reference or old.value)
                if not old or value ~= oldValue then
                    map[id] = cloneDefinition(value)
                end
            end
        end
    end
end

local function detachDefinitions(engine)
    for _, field in ipairs(ENGINE_FIELDS) do
        if type(engine[field]) == "table" then
            engine[field] = cloneDefinition(engine[field])
        end
    end
end

local function checkRegistrations(engine, previous, owners, origin)
    for _, field in ipairs(ENGINE_FIELDS) do
        local map = engine[field]
        if map ~= previous[field].map then fail(origin .. ": install replaced engine." .. field) end
        for id in pairs(previous[field].values) do
            if map[id] == nil then
                fail("plugin " .. origin .. " removed engine." .. field .. " id '" .. tostring(id)
                    .. "' registered by " .. owners[field][id])
            end
        end
        for id, value in pairs(map) do
            local old = previous[field].values[id]
            if old == nil then
                owners[field][id] = origin
            else
                local owner = owners[field][id] or "pre-existing engine registration"
                local difference = snapshotDifference(value, old, "")
                if not difference then
                    -- Existing entries are unchanged.
                elseif field == "abilityHooks" and hookExtension(old, value) then
                    owners[field][id] = owner .. " + " .. origin
                else
                    local location = difference ~= "" and (" at '" .. difference .. "'") or ""
                    fail("duplicate engine." .. field .. " id '" .. tostring(id) .. "' from "
                        .. owner .. " and " .. origin .. location)
                end
            end
        end
    end
end

function Content.fromPlugins(entries)
    if type(entries) ~= "table" then fail("fromPlugins expects an array") end
    local count = arrayLength(entries, "plugin entries", "catalog")
    if count == 0 then fail("no plugins were discovered") end

    local records = {}
    for index = 1, count do
        local entry = entries[index]
        if type(entry) ~= "table" or type(entry.plugin) ~= "table" then
            fail("plugin entry " .. index .. " must contain a plugin table")
        end
        if type(entry.origin) ~= "string" or entry.origin == "" then
            fail("plugin entry " .. index .. " must contain an origin")
        end
        records[#records + 1] = {plugin = entry.plugin, origin = entry.origin}
    end
    table.sort(records, function(left, right) return left.origin < right.origin end)

    local byId, pluginOrigins = {}, {}
    for _, record in ipairs(records) do
        local id = record.plugin.id
        record.requires = validatePlugin(record.plugin, record.origin)
        local previous = pluginOrigins[id]
        if previous then fail("duplicate plugin id '" .. id .. "' from " .. previous .. " and " .. record.origin) end
        byId[id] = record
        pluginOrigins[id] = record.origin
    end
    for _, record in ipairs(records) do
        for _, dependency in ipairs(record.requires) do
            if not byId[dependency] then
                fail(record.origin .. ": plugin '" .. record.plugin.id .. "' requires missing plugin '" .. dependency .. "'")
            end
        end
    end

    local state, installOrder = {}, {}
    local function visit(record, chain)
        local id = record.plugin.id
        if state[id] == "done" then return end
        if state[id] == "visiting" then
            local cycle = {}
            for _, item in ipairs(chain) do
                cycle[#cycle + 1] = "'" .. item.plugin.id .. "' (" .. item.origin .. ")"
            end
            cycle[#cycle + 1] = "'" .. id .. "' (" .. record.origin .. ")"
            fail("plugin dependency cycle: " .. table.concat(cycle, " -> "))
        end
        state[id] = "visiting"
        chain[#chain + 1] = record
        for _, dependency in ipairs(record.requires) do visit(byId[dependency], chain) end
        chain[#chain] = nil
        state[id] = "done"
        installOrder[#installOrder + 1] = record
    end
    for _, record in ipairs(records) do visit(record, {}) end

    local catalog = {areas = {}, prototypes = {}, weapons = {}, items = {}, plugins = {}}
    local origins = {plugins = pluginOrigins, areas = {}, prototypes = {}, weapons = {}, items = {}}
    for _, record in ipairs(records) do
        addStaticFields(catalog, origins, record.plugin, record.origin)
    end
    for _, record in ipairs(installOrder) do catalog.plugins[#catalog.plugins + 1] = record.plugin end
    catalog.origins = origins
    catalog.install = function(engine)
        if type(engine) ~= "table" then fail("install expects an engine table") end
        local owners = {abilities = {}, effects = {}, buffs = {}, abilityHooks = {}}
        for _, record in ipairs(installOrder) do
            if record.plugin.install then
                local before = snapshot(engine, owners, record.origin)
                local ok, err = pcall(record.plugin.install, engine)
                if not ok then
                    detachDefinitions(engine)
                    fail(record.origin .. " (plugin '" .. record.plugin.id .. "') install failed: " .. tostring(err))
                end
                local valid, validationError = pcall(checkRegistrations, engine, before, owners, record.origin)
                if not valid then
                    detachDefinitions(engine)
                    error(validationError, 0)
                end
                -- Successful registrations publish engine-owned templates; later plugins should look
                -- definitions up on the engine instead of retaining static source tables.
                isolateNewRegistrations(engine, before)
            end
        end
    end
    return catalog
end

local function shellQuote(value)
    return "'" .. value:gsub("'", "'\\''") .. "'"
end

local function discoverHeadless(root)
    local command = "find " .. shellQuote(root)
        .. " -mindepth 3 -maxdepth 3 -type f -name plugin.lua -print"
        .. " && printf '__TROGUE_CONTENT_DISCOVERY_OK__\\n'"
    local pipe, openError = io.popen(command, "r")
    if not pipe then fail("cannot enumerate " .. root .. ": " .. tostring(openError)) end
    local paths = {}
    local complete = false
    for path in pipe:lines() do
        if path == "__TROGUE_CONTENT_DISCOVERY_OK__" then complete = true
        else paths[#paths + 1] = path end
    end
    pipe:close()
    if not complete then fail("cannot enumerate " .. root) end
    table.sort(paths)
    local entries = {}
    for _, path in ipairs(paths) do
        local chunk, loadError = loadfile(path)
        if not chunk then fail(path .. ": " .. tostring(loadError)) end
        local loaded, plugin = pcall(chunk)
        if not loaded then fail(path .. ": " .. tostring(plugin)) end
        entries[#entries + 1] = {plugin = plugin, origin = path}
    end
    return Content.fromPlugins(entries)
end

local function loveCall(filesystem, method, ...)
    local ok, first, second = pcall(filesystem[method], ...)
    if not ok then fail("LÖVE filesystem." .. method .. " failed: " .. tostring(first)) end
    return first, second
end

local function discoverLove(root, filesystem)
    local info = loveCall(filesystem, "getInfo", root)
    if not info or info.type ~= "directory" then fail("content directory is missing: " .. root) end
    local source = loveCall(filesystem, "getSource")
    if type(source) ~= "string" or source == "" then fail("cannot identify the LÖVE game source") end
    local groups = loveCall(filesystem, "getDirectoryItems", root)
    if type(groups) ~= "table" then fail("cannot list content directory " .. root) end
    table.sort(groups)

    local entries = {}
    for _, group in ipairs(groups) do
        local groupPath = root .. "/" .. group
        local groupInfo = loveCall(filesystem, "getInfo", groupPath)
        if groupInfo and groupInfo.type == "directory" then
            local plugins = loveCall(filesystem, "getDirectoryItems", groupPath)
            if type(plugins) ~= "table" then fail("cannot list content group " .. groupPath) end
            table.sort(plugins)
            for _, name in ipairs(plugins) do
                local pluginDir = groupPath .. "/" .. name
                local pluginInfo = loveCall(filesystem, "getInfo", pluginDir)
                if pluginInfo and pluginInfo.type == "directory" then
                    local path = pluginDir .. "/plugin.lua"
                    local fileInfo = loveCall(filesystem, "getInfo", path)
                    if fileInfo and fileInfo.type == "file" then
                        local realDirectory = loveCall(filesystem, "getRealDirectory", path)
                        if realDirectory ~= source then fail("plugin source is not in the game source: " .. path) end
                        local chunk, loadError = loveCall(filesystem, "load", path)
                        if type(chunk) ~= "function" then fail(path .. ": " .. tostring(loadError)) end
                        local loaded, plugin = pcall(chunk)
                        if not loaded then fail(path .. ": " .. tostring(plugin)) end
                        entries[#entries + 1] = {plugin = plugin, origin = path}
                    end
                end
            end
        end
    end
    return Content.fromPlugins(entries)
end

function Content.discover(root)
    local inLove = type(love) == "table" and type(love.filesystem) == "table"
        and type(love.filesystem.getInfo) == "function"
        and type(love.filesystem.getDirectoryItems) == "function"
        and type(love.filesystem.getRealDirectory) == "function"
        and type(love.filesystem.getSource) == "function"
        and type(love.filesystem.load) == "function"
    root = root or (inLove and "content" or "src/content")
    if type(root) ~= "string" or root == "" then fail("content root must be a path") end
    if inLove then return discoverLove(root, love.filesystem) end
    return discoverHeadless(root)
end

local cached
function Content.get()
    if not cached then cached = Content.discover() end
    return cached
end

return Content
