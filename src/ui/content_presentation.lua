local ContentPresentation = {}

local function readPath(presentation, path)
    local value = presentation
    for key in path:gmatch("[^.]+") do
        if type(value) ~= "table" then return nil end
        value = value[key]
    end
    return value
end

function ContentPresentation.collect(plugins, field)
    assert(type(field) == "string" and field ~= "", "presentation field is required")
    local values, owners = {}, {}
    for _, plugin in ipairs(plugins or {}) do
        local entries = readPath(plugin.presentation, field)
        if entries ~= nil then
            assert(type(entries) == "table",
                "presentation field '" .. field .. "' must be a table in plugin '" .. tostring(plugin.id) .. "'")
            for id, value in pairs(entries) do
                local owner = owners[id]
                if owner then
                    error("duplicate presentation id '" .. tostring(id) .. "' in '" .. field
                        .. "' from plugins '" .. owner .. "' and '" .. tostring(plugin.id) .. "'", 2)
                end
                values[id], owners[id] = value, tostring(plugin.id)
            end
        end
    end
    return values
end

return ContentPresentation
