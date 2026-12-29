-- Weapon tree definitions are owned by their ordered content plugins.
local Content = require("src.core.content")

local function fail(origin, treeId, field, message)
    error(("SkillTrees: %s: tree '%s' field '%s': %s"):format(
        origin, tostring(treeId), field, message), 2)
end

local function arrayLength(value)
    if type(value) ~= "table" then return nil end
    local count, maxIndex = 0, 0
    for key in pairs(value) do
        if type(key) ~= "number" or key < 1 or key % 1 ~= 0 then return nil end
        count = count + 1
        maxIndex = math.max(maxIndex, key)
    end
    if count ~= maxIndex then return nil end
    return maxIndex
end

-- Universal active skill appended after each weapon's fixed slots. The sword
-- tree leaves the eighth slot open; the dagger tree uses the ninth slot.
local COMMON_HOTBAR = {"search"}

local function appendCommonHotbar(hotbar)
    for _, abilityId in ipairs(COMMON_HOTBAR) do
        local present = false
        for _, existing in ipairs(hotbar) do
            if existing == abilityId then present = true break end
        end
        if not present then hotbar[#hotbar + 1] = abilityId end
    end
    return hotbar
end

local function build(plugins, pluginOrigins)
    local trees = {
        order = {}, treeBySkill = {}, requires = {}, names = {}, hints = {}, costs = {},
        exclusiveGroups = {}, exclusiveWith = {}, hotbars = {}, hotbarReplacements = {},
        replacementOptions = {}, replacementSlots = {}, weaponTrees = {}, titles = {},
        initialSelection = {}, layouts = {},
    }

    for _, plugin in ipairs(plugins) do
        local source = plugin.tree
        if source ~= nil then
            local treeId = plugin.id
            local origin = pluginOrigins and pluginOrigins[treeId]
                or ("origin unavailable for plugin '" .. tostring(treeId) .. "'")
            if type(treeId) ~= "string" or treeId == "" then
                fail(origin, treeId, "id", "expected a non-empty tree id")
            end
            if trees[treeId] ~= nil or treeId == "hotbar" or treeId == "fromPlugins" then
                fail(origin, treeId, "id", "duplicate or reserved tree id '" .. treeId .. "'")
            end
            if type(source) ~= "table" then
                fail(origin, treeId, "tree", "expected a table")
            end
            if type(source.title) ~= "string" or source.title == "" then
                fail(origin, treeId, "title", "expected a non-empty string")
            end

            local skillCount = arrayLength(source.skills)
            if not skillCount or skillCount == 0 then
                fail(origin, treeId, "skills", "expected a non-empty dense skill list")
            end
            local hotbarCount = arrayLength(source.hotbar)
            if not hotbarCount then
                fail(origin, treeId, "hotbar", "expected a dense ability id list")
            end
            for index = 1, hotbarCount do
                if type(source.hotbar[index]) ~= "string" or source.hotbar[index] == "" then
                    fail(origin, treeId, "hotbar[" .. index .. "]",
                        "expected a non-empty ability id")
                end
            end

            local layout = source.layout
            if type(layout) ~= "table" then
                fail(origin, treeId, "layout", "expected a table")
            end
            if type(layout.tab) ~= "table" then
                fail(origin, treeId, "layout.tab", "expected a rectangle")
            end
            for _, key in ipairs({"x", "y", "w", "h"}) do
                local value = layout.tab[key]
                if type(value) ~= "number" or (key == "w" or key == "h") and value <= 0 then
                    fail(origin, treeId, "layout.tab." .. key, "expected a valid number")
                end
            end
            if arrayLength(layout.nodes) ~= skillCount then
                fail(origin, treeId, "layout.nodes", "expected one node per skill")
            end
            for index, node in ipairs(layout.nodes) do
                if type(node) ~= "table" or type(node.x) ~= "number" or type(node.y) ~= "number" then
                    fail(origin, treeId, "layout.nodes[" .. index .. "]",
                        "expected a point with numeric x and y")
                end
            end

            local selection = source.initialSelection or 1
            if type(selection) ~= "number" or selection % 1 ~= 0
                or selection < 1 or selection > skillCount then
                fail(origin, treeId, "initialSelection", "must select a skill from 1 to "
                    .. skillCount)
            end

            local ids = {}
            local replacements = source.hotbarReplacements
            if replacements ~= nil and type(replacements) ~= "table" then
                fail(origin, treeId, "hotbarReplacements", "expected a table")
            end
            trees.order[#trees.order + 1] = treeId
            trees[treeId], trees.hotbars[treeId] = ids, source.hotbar
            trees.hotbarReplacements[treeId] = replacements or {}
            trees.replacementOptions[treeId], trees.replacementSlots[treeId] = {}, {}
            trees.weaponTrees[treeId] = treeId
            trees.titles[treeId] = source.title
            trees.initialSelection[treeId] = selection
            trees.layouts[treeId] = layout

            for index, skill in ipairs(source.skills) do
                local field = "skills[" .. index .. "]"
                if type(skill) ~= "table" then
                    fail(origin, treeId, field, "expected a skill table")
                end
                local skillId = skill.id
                if type(skillId) ~= "string" or skillId == "" then
                    fail(origin, treeId, field .. ".id", "expected a non-empty skill id")
                end
                if trees.treeBySkill[skillId] then
                    local previousTree = trees.treeBySkill[skillId]
                    local previousOrigin = pluginOrigins and pluginOrigins[previousTree]
                        or ("origin unavailable for plugin '" .. previousTree .. "'")
                    fail(origin, treeId, field .. ".id", "duplicate skill id '" .. skillId
                        .. "' (also declared in tree '" .. previousTree .. "' from " .. previousOrigin .. ")")
                end

                local requires = skill.requires
                if requires == nil then requires = {} end
                if not arrayLength(requires) then
                    fail(origin, treeId, "skills." .. skillId .. ".requires",
                        "expected a dense prerequisite id list")
                end
                local exclusiveWith = skill.exclusiveWith
                if exclusiveWith == nil then exclusiveWith = {} end
                if not arrayLength(exclusiveWith) then
                    fail(origin, treeId, "skills." .. skillId .. ".exclusiveWith",
                        "expected a dense skill id list")
                end
                for _, list in ipairs({requires, exclusiveWith}) do
                    for _, reference in ipairs(list) do
                        if type(reference) ~= "string" or reference == "" then
                            fail(origin, treeId, "skills." .. skillId,
                                "requires and exclusiveWith entries must be non-empty ids")
                        end
                    end
                end

                ids[#ids + 1] = skillId
                trees.treeBySkill[skillId] = treeId
                trees.requires[skillId] = requires
                trees.names[skillId] = skill.name
                trees.hints[skillId] = skill.hint
                trees.costs[skillId] = skill.cost
                trees.exclusiveGroups[skillId] = skill.exclusiveGroup
                trees.exclusiveWith[skillId] = exclusiveWith
            end

            for _, skillId in ipairs(ids) do
                for _, prerequisite in ipairs(trees.requires[skillId]) do
                    if trees.treeBySkill[prerequisite] ~= treeId then
                        fail(origin, treeId, "skills." .. skillId .. ".requires",
                            "unknown prerequisite '" .. prerequisite .. "'")
                    end
                end
            end

            for skillId, baseId in pairs(trees.hotbarReplacements[treeId]) do
                local slot
                for index, abilityId in ipairs(source.hotbar) do
                    if abilityId == baseId then slot = index; break end
                end
                trees.replacementSlots[treeId][skillId] = slot
            end
            -- Skill order is the stable priority when loading conflicting old saves.
            for _, skillId in ipairs(ids) do
                local baseId = trees.hotbarReplacements[treeId][skillId]
                if baseId then
                    local options = trees.replacementOptions[treeId][baseId] or {}
                    options[#options + 1] = skillId
                    trees.replacementOptions[treeId][baseId] = options
                end
            end
        end
    end

    for _, treeId in ipairs(trees.order) do
        local origin = pluginOrigins and pluginOrigins[treeId]
            or ("origin unavailable for plugin '" .. treeId .. "'")
        for _, skillId in ipairs(trees[treeId]) do
            for _, reference in ipairs(trees.exclusiveWith[skillId]) do
                if not trees.treeBySkill[reference] then
                    fail(origin, treeId, "skills." .. skillId .. ".exclusiveWith",
                        "unknown mutually exclusive skill '" .. reference .. "'")
                end
            end
        end
    end

    function trees.hotbar(weaponId, learnedSet)
        local treeId = trees.weaponTrees[weaponId]
        local template = treeId and trees.hotbars[treeId]
        local hotbar = {"basic_attack"}
        if template then
            hotbar = {}
            for index, abilityId in ipairs(template) do hotbar[index] = abilityId end
        end
        learnedSet = learnedSet or {}
        if template then
            local replacements = trees.hotbarReplacements[treeId]
            for _, skillId in ipairs(trees[treeId]) do
                local baseId = replacements[skillId]
                if baseId and learnedSet[skillId] then
                    for index, abilityId in ipairs(hotbar) do
                        if abilityId == baseId then
                            hotbar[index] = skillId
                            break
                        end
                    end
                end
            end
        end
        return appendCommonHotbar(hotbar)
    end

    return trees
end

local catalog = Content.get()
local Trees = build(catalog.plugins, catalog.origins.plugins)
Trees.fromPlugins = build
return Trees
