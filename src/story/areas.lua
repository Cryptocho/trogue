-- Content-area validation and route data shared by story navigation.
local Areas = {}

local CELL_TRAVEL_MINUTES = 60

local function invalidPluginField(origin, areaId, field, message)
    error(origin .. ": area '" .. areaId .. "' " .. field .. " " .. message)
end

local function validateChoices(origin, areaId, field, choices, kind)
    if type(choices) ~= "table" then
        invalidPluginField(origin, areaId, field, "must be a list")
    end
    local count, largestIndex = 0, 0
    for index in pairs(choices) do
        if type(index) ~= "number" or index < 1 or index % 1 ~= 0 then
            invalidPluginField(origin, areaId, field, "must be a list")
        end
        count = count + 1
        if index > largestIndex then largestIndex = index end
    end
    if count == 0 or largestIndex ~= count then
        invalidPluginField(origin, areaId, field, "must be a non-empty contiguous list")
    end
    local maximum = kind == "note" and 2 or 3
    if count > maximum then
        invalidPluginField(origin, areaId, field,
            "supports at most " .. maximum .. " choices for " .. kind .. " panels")
    end

    local ids = {}
    for index = 1, largestIndex do
        local option = choices[index]
        local optionField = field .. "[" .. index .. "]"
        if type(option) ~= "table" then
            invalidPluginField(origin, areaId, optionField, "must be a table")
        end
        if type(option.id) ~= "string" or option.id == "" then
            invalidPluginField(origin, areaId, optionField .. ".id", "must be a non-empty string")
        end
        if ids[option.id] then
            invalidPluginField(origin, areaId, optionField .. ".id", "duplicates another choice ID")
        end
        ids[option.id] = true
        if type(option.label) ~= "string" or not option.label:match("%S") then
            invalidPluginField(origin, areaId, optionField .. ".label", "must be a non-empty string")
        end
        if option.detail ~= nil and type(option.detail) ~= "string" then
            invalidPluginField(origin, areaId, optionField .. ".detail", "must be a string")
        end
        if option.extra ~= nil and type(option.extra) ~= "table" then
            invalidPluginField(origin, areaId, optionField .. ".extra", "must be a table")
        end
        if option.id == "close" then
            if option.onChoose ~= nil then
                invalidPluginField(origin, areaId, optionField .. ".onChoose", "is not supported for close")
            end
        elseif type(option.onChoose) ~= "function" then
            invalidPluginField(origin, areaId, optionField .. ".onChoose",
                "is required for a non-close custom choice")
        end
    end
end

local function validateInteraction(origin, areaId, interactionId, interaction)
    local field = "interactions." .. interactionId
    if type(interaction) ~= "table" then
        invalidPluginField(origin, areaId, field, "must be a table")
    end
    if type(interaction.text) ~= "string" or not interaction.text:match("%S") then
        invalidPluginField(origin, areaId, field .. ".text", "must be a non-empty string")
    end
    if interaction.title ~= nil
        and (type(interaction.title) ~= "string" or not interaction.title:match("%S")) then
        invalidPluginField(origin, areaId, field .. ".title", "must be a non-empty string")
    end
    if interaction.kind ~= nil
        and interaction.kind ~= "inspect" and interaction.kind ~= "dialogue" and interaction.kind ~= "note" then
        invalidPluginField(origin, areaId, field .. ".kind", "must be 'inspect', 'dialogue' or 'note'")
    end
    if interaction.context ~= nil and type(interaction.context) ~= "string" then
        invalidPluginField(origin, areaId, field .. ".context", "must be a string")
    end
    if interaction.inspectArt ~= nil then
        if interaction.kind == "note" then
            invalidPluginField(origin, areaId, field .. ".inspectArt",
                "is only supported for inspect or dialogue panels")
        end
        local art = interaction.inspectArt
        if type(art) ~= "table" or type(art.image) ~= "string" or not art.image:match("%S") then
            invalidPluginField(origin, areaId, field .. ".inspectArt",
                "needs a non-empty image")
        end
        if type(art.scale) ~= "number" or art.scale ~= art.scale or art.scale <= 0
            or art.scale >= math.huge then
            invalidPluginField(origin, areaId, field .. ".inspectArt.scale",
                "must be a positive finite number")
        end
    end
    if interaction.journal ~= nil then
        local journal = interaction.journal
        if type(journal) ~= "table" or type(journal.id) ~= "string" or journal.id == ""
            or type(journal.text) ~= "string" or not journal.text:match("%S") then
            invalidPluginField(origin, areaId, field .. ".journal", "needs a non-empty id and text")
        end
    end
    if interaction.choices ~= nil then
        validateChoices(origin, areaId, field .. ".choices", interaction.choices, interaction.kind or "inspect")
    end
end

local function validateArea(area, origin, id, knownAreaIds)
    if type(area.name) ~= "string" or area.name == "" then
        error(origin .. ": area '" .. id .. "' needs a non-empty name")
    end
    if type(area.buildScene) ~= "function" then
        error(origin .. ": area '" .. id .. "' needs buildScene")
    end
    if area.isKnown ~= nil and type(area.isKnown) ~= "function" then
        error(origin .. ": area '" .. id .. "' isKnown must be a function")
    end
    if area.drawGround ~= nil and type(area.drawGround) ~= "function" then
        error(origin .. ": area '" .. id .. "' drawGround must be a function")
    end
    if area.ground ~= nil and (type(area.ground) ~= "table"
        or type(area.ground.image) ~= "string" or area.ground.image == "") then
        error(origin .. ": area '" .. id .. "' ground needs an image")
    end
    if area.mapOrder ~= nil and (type(area.mapOrder) ~= "number"
        or area.mapOrder ~= area.mapOrder or math.abs(area.mapOrder) >= math.huge) then
        error(origin .. ": area '" .. id .. "' mapOrder must be a number")
    end
    if area.travelCosts ~= nil then
        if type(area.travelCosts) ~= "table" then
            error(origin .. ": area '" .. id .. "' travelCosts must be a table")
        end
        local targets = {}
        for target in pairs(area.travelCosts) do targets[#targets + 1] = target end
        table.sort(targets, function(left, right)
            return type(left) .. ":" .. tostring(left) < type(right) .. ":" .. tostring(right)
        end)
        for _, target in ipairs(targets) do
            if type(target) ~= "string" or not knownAreaIds[target] then
                error(origin .. ": area '" .. id .. "' has a route to an unknown area ID")
            end
            if target == "thorsby" then
                error(origin .. ": area '" .. id .. "' has a route to unavailable built-in area 'thorsby'")
            end
            local cost = area.travelCosts[target]
            if type(cost) ~= "number" or cost ~= cost or cost < 0
                or cost >= math.huge or cost % 1 ~= 0 then
                error(origin .. ": area '" .. id .. "' has an invalid travel cost to '" .. target .. "'")
            end
        end
    end
    if area.interactions ~= nil then
        if type(area.interactions) ~= "table" then
            invalidPluginField(origin, id, "interactions", "must be a table")
        end
        local interactionIds = {}
        for interactionId in pairs(area.interactions) do
            if type(interactionId) ~= "string" or interactionId == "" then
                invalidPluginField(origin, id, "interactions", "keys must be non-empty strings")
            end
            interactionIds[#interactionIds + 1] = interactionId
        end
        table.sort(interactionIds)
        for _, interactionId in ipairs(interactionIds) do
            validateInteraction(origin, id, interactionId, area.interactions[interactionId])
        end
    end
end

function Areas.create(catalog, builtInAreaIds, interiorAreas, overworldAreaIndex)
    local contentAreas = catalog.areas or {}
    local knownAreaIds = {}
    for id in pairs(builtInAreaIds) do knownAreaIds[id] = true end
    for id in pairs(interiorAreas or {}) do knownAreaIds[id] = true end
    -- Keep the unavailable built-in explicit so plugin routes get its clearer error.
    knownAreaIds.thorsby = true

    local pluginAreaIds = {}
    for id in pairs(contentAreas) do pluginAreaIds[#pluginAreaIds + 1] = id end
    table.sort(pluginAreaIds)
    for _, id in ipairs(pluginAreaIds) do
        local origin = catalog.origins and catalog.origins.areas and catalog.origins.areas[id]
        if builtInAreaIds[id] or id == "thorsby" then
            error("content area ID conflicts with built-in story area: " .. id
                .. (origin and " (from " .. origin .. ")" or ""))
        end
        knownAreaIds[id] = true
    end
    for _, id in ipairs(pluginAreaIds) do
        local origin = catalog.origins and catalog.origins.areas and catalog.origins.areas[id]
            or ("content area " .. id)
        validateArea(contentAreas[id], origin, id, knownAreaIds)
    end

    local routes = {
        village = {convoy = 3 * CELL_TRAVEL_MINUTES, forest = 4 * CELL_TRAVEL_MINUTES},
        convoy = {village = 3 * CELL_TRAVEL_MINUTES, forest = CELL_TRAVEL_MINUTES},
        forest = {
            village = 4 * CELL_TRAVEL_MINUTES,
            convoy = CELL_TRAVEL_MINUTES,
            church = 0,
        },
        church = {forest = 0},
    }
    local registry = {areas = contentAreas, ids = pluginAreaIds}

    function registry:destinationCost(from, to)
        local source, destination = contentAreas[from], contentAreas[to]
        if source and source.travelCosts and source.travelCosts[to] ~= nil then
            return source.travelCosts[to]
        end
        if destination and destination.travelCosts and destination.travelCosts[from] ~= nil then
            return destination.travelCosts[from]
        end
        local fromIndex, toIndex = overworldAreaIndex[from], overworldAreaIndex[to]
        if fromIndex ~= nil and toIndex ~= nil then
            return math.abs(toIndex - fromIndex) * CELL_TRAVEL_MINUTES
        end
        return routes[from] and routes[from][to]
    end

    function registry:pluginDestinationKnown(story, destination)
        local area = contentAreas[destination]
        return area ~= nil and (not area.isKnown or area.isKnown(story))
    end

    return registry
end

return Areas
