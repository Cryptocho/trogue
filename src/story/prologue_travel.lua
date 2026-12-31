-- Prologue map routes, travel confirmation, and area arrival rules.
local Travel = {}
local Overworld = require("src.story.overworld")
local RothenforstInteriors = require("src.story.rothenforst_interiors")
local AreaRegistry = require("src.story.areas")
local Timber = require("src.story.timber")
local Invitation = require("src.story.prologue_invitation")
local StoryCommon = require("src.story.common")

local CELL_TRAVEL_MINUTES = 60
local AREA_NAMES = {
    village = {name = "索尔比"},
    village_woods = {name = "村外林地"},
    wooded_road = {name = "林间旧路"},
    convoy = {name = "木料旧路"},
    old_bridge = {name = "老石桥"},
    rothenforst = {name = "红林前哨"},
    forest = {name = "东侧林地", mapOrder = 7},
    church = {name = "三圣一教堂", mapOrder = 8},
}

function Travel.create(catalog)
    local overworldAreaIndex = Overworld.index
    local builtInAreaIds = {}
    local builtInMapOrder = {}
    local lastBuiltInMapOrder = 0
    for id, index in pairs(overworldAreaIndex) do
        builtInAreaIds[id] = true
        local position = index + 1
        builtInMapOrder[id] = position
        if position > lastBuiltInMapOrder then lastBuiltInMapOrder = position end
    end
    for id, area in pairs(AREA_NAMES) do
        builtInAreaIds[id] = true
        if area.mapOrder then
            builtInMapOrder[id] = area.mapOrder
            if area.mapOrder > lastBuiltInMapOrder then lastBuiltInMapOrder = area.mapOrder end
        end
    end
    for id in pairs(RothenforstInteriors.areas) do
        builtInAreaIds[id] = true
    end
    local areaRegistry = AreaRegistry.create(catalog, builtInAreaIds,
        RothenforstInteriors.areas, overworldAreaIndex)
    local contentAreas = areaRegistry.areas
    local pluginAreaIds = areaRegistry.ids
    local choice = StoryCommon.choice
    local setPanel = StoryCommon.setPanel

    local function areaName(id)
        local area = contentAreas[id]
        local builtInName = AREA_NAMES[id]
        return (area and area.name) or (builtInName and builtInName.name)
            or RothenforstInteriors.name(id) or id
    end

    local function destinationKnown(story, destination)
        if overworldAreaIndex[destination] ~= nil then
            return destination == story.area or (story.discovered and story.discovered[destination] == true)
        end
        local area = contentAreas[destination]
        if area then return areaRegistry:pluginDestinationKnown(story, destination) end
        local source = contentAreas[story.area]
        if AREA_NAMES[destination] and source and source.travelCosts
            and source.travelCosts[destination] ~= nil then
            return true
        end
        if destination == "village" then return story.area ~= "village" end
        if destination == "convoy" then
            local timber = story.timber
            return timber.jobStatus == "marked" or timber.jobStatus == "at_site"
                or timber.jobStatus == "reported_timber" or timber.jobStatus == "reported_news"
                or timber.jobStatus == "building"
        end
        if destination == "forest" then
            return story.area == "church"
                or (story.area == "convoy" and (story.wolfTrailKnown or story.noteRead))
                or (story.area == "village" and (story.wolfTrailKnown or story.noteRead))
        end
        if destination == "church" then
            return story.omiAtChurch and story.noteRead and story.area == "forest"
        end
        return false
    end

    local function mapChoice(story, destination)
        local area = contentAreas[destination]
        local cost = areaRegistry:destinationCost(story.area, destination)
        local builtInName = AREA_NAMES[destination]
        local label = area and area.name or (builtInName and builtInName.name) or destination
        local detail
        if destination == story.area then
            detail = "当前位置"
        elseif cost == 0 then
            detail = "林间教堂通道 · 不耗时"
        else
            local route
            if destination == "convoy" and story.area == "village" then
                route = "红林前哨方向"
            elseif destination == "convoy" and story.area == "forest" then
                route = "回木料旧路"
            elseif destination == "forest" and story.area == "convoy" then
                route = "向东一格"
            elseif destination == "forest" and story.area == "village" then
                route = "经旧路入林"
            elseif area then
                route = area.mapRoute or "林间道路"
            elseif destination == "village" then
                route = "返索尔比"
            else
                route = "林间道路"
            end
            detail = string.format("%s · %d格 · %s", route,
                math.floor(cost / CELL_TRAVEL_MINUTES), Invitation.formatDuration(cost))
        end
        return choice(destination, label, detail, {
            destination = destination,
            travelCostMinutes = cost or 0,
            enabled = destination == story.area or destinationKnown(story, destination),
        })
    end

    local function openMapPanel(story)
        local order = {}
        for id, position in pairs(builtInMapOrder) do order[id] = position end
        for index, id in ipairs(pluginAreaIds) do
            local area = contentAreas[id]
            order[id] = area.mapOrder or (lastBuiltInMapOrder + index)
        end
        local destinations = {}
        for id, position in pairs(order) do
            destinations[#destinations + 1] = {id = id, position = position}
        end
        table.sort(destinations, function(a, b)
            if a.position == b.position then return a.id < b.id end
            return a.position < b.position
        end)

        local choices = {}
        for _, entry in ipairs(destinations) do
            local id = entry.id
            if id == story.area or (destinationKnown(story, id)
                and areaRegistry:destinationCost(story.area, id) ~= nil) then
                choices[#choices + 1] = mapChoice(story, id)
            end
        end
        if #choices == 0 then choices[1] = mapChoice(story, story.area) end

        local text = "地图只列出已发现的地点；步行仍可沿路继续探索。确认前仍可返回。"
        setPanel(story, "map", "周边地图", nil, nil, text, choices, nil, "map")
    end

    local function openTravelConfirm(story, destination)
        local cost = areaRegistry:destinationCost(story.area, destination)
        if cost == nil or not destinationKnown(story, destination) then return false end
        local destinationName = areaName(destination)
        local journeyText
        if cost == 0 then
            journeyText = "沿林间通道前往" .. destinationName .. "，不耗时。"
        else
            journeyText = string.format("前往%s需要%s；途中会计入三日期限。",
                destinationName, Invitation.formatDuration(cost))
        end
        local crossesDeadline = cost > 0 and story.invitationStatus == "offered"
            and story.timeMinutes < story.deadlineMinutes
            and story.timeMinutes + cost >= story.deadlineMinutes
        if crossesDeadline then journeyText = journeyText .. "此行将越过奥米乌斯的期限。" end
        setPanel(story, "map", "确认行程", nil, nil, journeyText,
            {choice("travel_confirm", "确认出发", journeyText),
                choice("travel_cancel", "返回地图", "不出发、不耗时")},
            nil, "travel_confirm")
        story.panel.destination = destination
        story.panel.warning = crossesDeadline and "途中将越过奥米乌斯的三日期限。" or nil
        story._selectedTravelArea = destination
        story._selectedTravelMinutes = cost
        return true
    end

    local function choose(story, panel, option)
        local id = option.id
        if panel.context == "travel_confirm" then
            if id == "travel_cancel" then
                story._selectedTravelArea = nil
                story._selectedTravelMinutes = nil
                openMapPanel(story)
            elseif id == "travel_confirm" then
                local destination = story._selectedTravelArea
                local cost = story._selectedTravelMinutes
                if not destination or cost == nil or not destinationKnown(story, destination) then
                    story._selectedTravelArea = nil
                    story._selectedTravelMinutes = nil
                    openMapPanel(story)
                    return true
                end
                story.pendingTravelCostMinutes = cost
                story.pendingTravelArea = destination
                story.pendingTravelFrom = story.area
                story._selectedTravelArea = nil
                story._selectedTravelMinutes = nil
                story.panel = nil
                return true, {type = "travel", area = destination}
            end
            return true
        end
        if option.destination and option.destination ~= story.area
            and destinationKnown(story, option.destination) then
            openTravelConfirm(story, option.destination)
        end
        return true
    end

    local function applyArrivalEffects(story, area, from)
        story.area = area
        if not RothenforstInteriors.isInterior(area) then story:discover(area) end
        Timber.arrive(story, area, from)
        Invitation.invitationExpired(story)
    end

    local function walkInto(story, area)
        if overworldAreaIndex[area] == nil then return false end
        if area == story.area then return false end
        local from = story.area
        applyArrivalEffects(story, area, from)
        return true
    end

    local function arrive(story, area)
        if type(area) ~= "string" or area == story.area then return false end
        local from = story.area
        local travelMinutes
        if story.pendingTravelArea ~= nil then
            if area ~= story.pendingTravelArea or story.pendingTravelCostMinutes == nil then return false end
            from = story.pendingTravelFrom or story.area
            travelMinutes = story.pendingTravelCostMinutes
            story.pendingTravelCostMinutes = nil
            story.pendingTravelArea = nil
            story.pendingTravelFrom = nil
        elseif RothenforstInteriors.isInterior(area) then
            if RothenforstInteriors.parent(area) ~= from then return false end
            travelMinutes = 0
        elseif RothenforstInteriors.isInterior(from) then
            if area ~= RothenforstInteriors.parent(from) then return false end
            travelMinutes = 0
        elseif (from == "forest" and area == "church")
            or (from == "church" and area == "forest") then
            travelMinutes = 0
        elseif contentAreas[from] ~= nil
            and overworldAreaIndex[area] ~= nil and area == story.sideReturnArea then
            travelMinutes = 0
        elseif from == "village" and area == "forest" and story.omiAtChurch then
            travelMinutes = 4 * CELL_TRAVEL_MINUTES
        elseif from == "convoy" and area == "forest"
            and story.timber.jobStatus ~= "not_started" and story.timber.jobStatus ~= "requested" then
            travelMinutes = CELL_TRAVEL_MINUTES
        else
            return false
        end

        story.timeMinutes = story.timeMinutes + travelMinutes
        if RothenforstInteriors.isInterior(area) then
            -- Interior visits keep the current overworld return route untouched.
        elseif RothenforstInteriors.isInterior(from) then
            story.sideReturnArea = nil
        elseif area == "church" and from == "forest" then
            story.sideReturnArea = "forest"
        elseif from == "church" and area == "forest" then
            story.sideReturnArea = nil
        elseif contentAreas[area] ~= nil and overworldAreaIndex[from] ~= nil then
            story.sideReturnArea = from
        elseif overworldAreaIndex[area] ~= nil and from ~= area then
            story.sideReturnArea = nil
        end
        applyArrivalEffects(story, area, from)
        return true
    end

    return {
        areaName = areaName,
        contentAreas = contentAreas,
        openMapPanel = openMapPanel,
        choose = choose,
        walkInto = walkInto,
        arrive = arrive,
    }
end

return Travel
