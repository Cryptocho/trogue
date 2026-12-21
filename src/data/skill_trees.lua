-- Weapon tree definitions are owned by their ordered content plugins.
local Content = require("src.core.content")

local function build(plugins)
    local trees = {
        order = {}, treeBySkill = {}, requires = {}, names = {}, hints = {}, costs = {},
        exclusiveGroups = {}, exclusiveWith = {}, hotbars = {}, hotbarReplacements = {},
        replacementOptions = {}, replacementSlots = {}, weaponTrees = {}, titles = {},
        initialSelection = {}, layouts = {},
    }

    for _, plugin in ipairs(plugins) do
        local source = plugin.tree
        if source then
            local treeId, ids = plugin.id, {}
            if trees[treeId] then error("SkillTrees: duplicate tree id '" .. treeId .. "'", 2) end
            trees.order[#trees.order + 1] = treeId
            trees[treeId], trees.hotbars[treeId] = ids, source.hotbar
            trees.hotbarReplacements[treeId] = source.hotbarReplacements or {}
            trees.replacementOptions[treeId], trees.replacementSlots[treeId] = {}, {}
            trees.weaponTrees[treeId] = treeId
            trees.titles[treeId] = source.title
            trees.initialSelection[treeId] = source.initialSelection or 1
            trees.layouts[treeId] = source.layout

            for _, skill in ipairs(source.skills) do
                if trees.treeBySkill[skill.id] then
                    error("SkillTrees: duplicate skill id '" .. skill.id .. "'", 2)
                end
                ids[#ids + 1] = skill.id
                trees.treeBySkill[skill.id] = treeId
                trees.requires[skill.id] = skill.requires or {}
                trees.names[skill.id] = skill.name
                trees.hints[skill.id] = skill.hint
                trees.costs[skill.id] = skill.cost
                trees.exclusiveGroups[skill.id] = skill.exclusiveGroup
                trees.exclusiveWith[skill.id] = skill.exclusiveWith or {}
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
        for _, skillId in ipairs(trees[treeId]) do
            for _, parentId in ipairs(trees.requires[skillId]) do
                if trees.treeBySkill[parentId] ~= treeId then
                    error("SkillTrees: unknown prerequisite '" .. parentId .. "' for '" .. skillId .. "'", 2)
                end
            end
        end
    end

    function trees.hotbar(weaponId, learnedSet)
        local treeId = trees.weaponTrees[weaponId]
        local template = treeId and trees.hotbars[treeId]
        if not template then return nil end
        local hotbar = {}
        for index, abilityId in ipairs(template) do hotbar[index] = abilityId end
        learnedSet = learnedSet or {}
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
        return hotbar
    end

    return trees
end

local Trees = build(Content.get().plugins)
Trees.fromPlugins = build
return Trees
