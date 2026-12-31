local Trees = require("src.data.skill_trees")
local Layout = require("src.ui.layout_2k")
local CharacterModal = require("src.ui.character_modal")
local Ability = require("src.data.definitions.ability")
local Skin = require("src.ui.skin")

local function equal(actual, expected, message)
    if actual ~= expected then
        error((message or "values differ") .. ": expected " .. tostring(expected)
            .. ", got " .. tostring(actual), 2)
    end
end

local function treePlugin(id, skills)
    local nodes = {}
    for index = 1, #skills do nodes[index] = {x = index * 10, y = 20} end
    return {
        id = id,
        tree = {
            title = id,
            skills = skills,
            hotbar = {"basic_attack"},
            layout = {tab = {x = 0, y = 0, w = 10, h = 10}, nodes = nodes},
        },
    }
end

return function(register)
    register("weapon tree plugins preserve order, authored layout, names and initial selection", function()
        equal(Trees.order[1], "greatsword")
        equal(Trees.order[2], "dagger")
        equal(#Trees.greatsword, 12)
        equal(#Trees.dagger, 10)
        equal(Trees.titles.greatsword, "大剑")
        equal(Trees.titles.dagger, "匕首")
        equal(Trees.initialSelection.greatsword, 1)
        equal(Trees.initialSelection.dagger, 2)
        equal(Trees.names.gs_step_slash, "前踏斩")
        equal(Trees.costs.gs_step_slash, 0)
        equal(Trees.requires.gs_grip[1], "gs_oath")
        equal(Trees.exclusiveGroups.gs_wolf_slash, Trees.exclusiveGroups.gs_heavy_lunge)
        equal(Layout.K.nodes.greatsword[1].x, 1750)
        equal(Layout.K.nodes.greatsword[1].y, 218)
        equal(Layout.K.nodes.dagger[10].x, 2350)
        equal(Layout.K.tabs.greatsword.x, 1740)
        equal(Layout.K.tabs.dagger.x, 2000)

        local modal = CharacterModal.create()
        modal:setTab("greatsword")
        equal(modal.selection, 1)
        modal:setTab("dagger")
        equal(modal.selection, 2)
        modal:setTab("attributes")
        equal(modal.selection, 1)
    end)

    register("weapon tree hotbar replacements retain authored fixed slots", function()
        local template = Trees.hotbar("greatsword")
        equal(template[6], "gs_lunge")
        local upgraded = Trees.hotbar("greatsword", {gs_wolf_slash = true})
        equal(upgraded[6], "gs_wolf_slash")
        upgraded[1] = "changed"
        equal(Trees.hotbar("greatsword")[1], "basic_attack")
        equal(Trees.hotbar("greatsword", {gs_heavy_lunge = true})[6], "gs_heavy_lunge")
        equal(Trees.hotbar("greatsword")[8], "search", "greatsword hotbar appends 探查")
        equal(Trees.hotbar("dagger")[2], "dg_ambush")
        equal(Trees.hotbar("dagger")[9], "search", "dagger hotbar appends 探查 after its eight slots")
        equal(Trees.hotbar("fists")[1], "basic_attack")
        equal(Trees.hotbar("fists")[2], "search", "the universal hotbar also covers unarmed play")
    end)

    register("character details draw a runtime-only weapon ability definition", function()
        local id = "gs_step_slash"
        local builtin = Ability.builtin[id]
        local previousLove = rawget(_G, "love")
        local printed = {}
        local graphics = {
            getDimensions = function() return 2560, 1440 end,
            push = function() end,
            pop = function() end,
            setColor = function() end,
            setLineWidth = function() end,
            line = function() end,
            rectangle = function() end,
            setFont = function() end,
            print = function(value) printed[#printed + 1] = tostring(value) end,
            newImage = function() error("test uses fallback UI art") end,
            newFont = function(_, size)
                return {
                    getWidth = function(_, value) return #value * size * 0.5 end,
                    getHeight = function() return size end,
                }
            end,
        }
        local runtime = {
            id = id, name = "运行时战技", description = "仅由插件注册的战技说明。",
            mode = Ability.Mode.ACTIVATED, cooldown = 2, hotbarSlot = 2,
            targetType = "single",
        }
        Ability.builtin[id] = nil
        _G.love = {graphics = graphics, mouse = {getPosition = function() return 0, 0 end}}
        Skin.resetCachesForTests()

        local ok, err = pcall(function()
            local world = {
                getComponent = function(_, _, name)
                    if name == "Player" then return {level = 1, skillPoints = 0} end
                    if name == "Weapon" then return {weaponId = "greatsword"} end
                end,
            }
            local game = {
                world = world,
                ruleEngine = {
                    getAbilityDef = function(_, abilityId)
                        if abilityId == id then return runtime end
                        return Ability.builtin[abilityId]
                    end,
                    getEnergyCost = function() return 7 end,
                },
                getPlayerId = function() return 1 end,
            }
            local progression = {
                getState = function() return {} end,
                getSkillOptions = function()
                    local result = {}
                    for _, treeId in ipairs(Trees.order) do
                        for _, skillId in ipairs(Trees[treeId]) do
                            local definition = game.ruleEngine:getAbilityDef(skillId)
                            local slot
                            for index, hotbarId in ipairs(Trees.hotbars[treeId]) do
                                if hotbarId == skillId then slot = index end
                            end
                            slot = Trees.replacementSlots[treeId][skillId] or slot
                            result[#result + 1] = {
                                id = skillId, name = Trees.names[skillId],
                                description = definition and definition.description or "",
                                mode = definition and definition.mode,
                                unlocked = skillId == id, available = false,
                                reason = skillId == id and "已习得" or "",
                                cost = Trees.costs[skillId] or 1, slot = slot,
                                hotbar = skillId == id, treeId = treeId,
                                requires = Trees.requires[skillId],
                                exclusiveWith = Trees.exclusiveWith[skillId],
                            }
                        end
                    end
                    return result
                end,
            }
            local modal = CharacterModal.create()
            modal:open()
            modal:setTab("greatsword")
            equal(modal:draw(game, progression), true)
        end)

        Ability.builtin[id] = builtin
        Skin.resetCachesForTests()
        _G.love = previousLove
        if not ok then error(err, 0) end
        local output = table.concat(printed, "\n")
        equal(output:find(runtime.description, 1, true) ~= nil, true)
        equal(output:find("快捷键 2　精力 7　冷却 2 回合", 1, true) ~= nil, true)
    end)

    register("skill tree aggregation rejects duplicate skill ids", function()
        local first = treePlugin("one", {{id = "same", name = "one", requires = {}}})
        local second = treePlugin("two", {{id = "same", name = "two", requires = {}}})
        local ok, message = pcall(Trees.fromPlugins, {first, second})
        equal(ok, false)
        equal(message:find("duplicate skill id 'same'", 1, true) ~= nil, true)
    end)

    register("duplicate skill diagnostics include both plugin origins", function()
        local first = treePlugin("origin_one", {{id = "same", requires = {}}})
        local second = treePlugin("origin_two", {{id = "same", requires = {}}})
        local firstOrigin, secondOrigin = "/one/plugin.lua", "/two/plugin.lua"
        local ok, message = pcall(Trees.fromPlugins, {first, second}, {
            origin_one = firstOrigin, origin_two = secondOrigin,
        })
        equal(ok, false)
        equal(message:find(firstOrigin, 1, true) ~= nil, true)
        equal(message:find(secondOrigin, 1, true) ~= nil, true)
    end)

    register("skill tree aggregation rejects unknown prerequisites", function()
        local plugin = treePlugin("one", {
            {id = "node", name = "Node", requires = {"missing"}},
        })
        local ok, message = pcall(Trees.fromPlugins, {plugin})
        equal(ok, false)
        equal(message:find("unknown prerequisite 'missing'", 1, true) ~= nil, true)
    end)

    local function expectRejected(plugin, field, detail)
        local origin = "/synthetic/" .. plugin.id .. "/plugin.lua"
        local ok, message = pcall(Trees.fromPlugins, {plugin}, {[plugin.id] = origin})
        equal(ok, false, "malformed tree should be rejected")
        equal(message:find(origin, 1, true) ~= nil, true, "error includes plugin origin")
        equal(message:find("tree '" .. plugin.id .. "'", 1, true) ~= nil, true,
            "error includes tree id")
        equal(message:find("field '" .. field .. "'", 1, true) ~= nil, true,
            "error includes field")
        if detail then
            equal(message:find(detail, 1, true) ~= nil, true, "error includes invalid value")
        end
    end

    register("skill tree aggregation rejects missing consumer-required structure", function()
        local missingLayout = treePlugin("missing_layout", {{id = "node", requires = {}}})
        missingLayout.tree.layout = nil
        expectRejected(missingLayout, "layout")

        local missingHotbar = treePlugin("missing_hotbar", {{id = "node", requires = {}}})
        missingHotbar.tree.hotbar = nil
        expectRejected(missingHotbar, "hotbar")

        local missingTitle = treePlugin("missing_title", {{id = "node", requires = {}}})
        missingTitle.tree.title = nil
        expectRejected(missingTitle, "title")

        local emptySkills = treePlugin("empty_skills", {})
        expectRejected(emptySkills, "skills")

        local nilSkills = treePlugin("nil_skills", {})
        nilSkills.tree.skills = nil
        expectRejected(nilSkills, "skills")

        local missingNodes = treePlugin("missing_nodes", {{id = "node", requires = {}}})
        missingNodes.tree.layout.nodes = {}
        expectRejected(missingNodes, "layout.nodes", "one node per skill")

        local missingTab = treePlugin("missing_tab", {{id = "node", requires = {}}})
        missingTab.tree.layout.tab = nil
        expectRejected(missingTab, "layout.tab", "rectangle")
    end)

    register("skill tree aggregation validates skill ids, prerequisite lists and selection", function()
        local missingId = treePlugin("missing_id", {{name = "Node", requires = {}}})
        expectRejected(missingId, "skills[1].id", "non-empty skill id")

        local malformedRequires = treePlugin("malformed_requires", {
            {id = "node", requires = "not a list"},
        })
        expectRejected(malformedRequires, "skills.node.requires", "dense prerequisite id list")

        local falseRequires = treePlugin("false_requires", {{id = "node", requires = false}})
        expectRejected(falseRequires, "skills.node.requires", "dense prerequisite id list")

        local falseExclusive = treePlugin("false_exclusive", {
            {id = "node", requires = {}, exclusiveWith = false},
        })
        expectRejected(falseExclusive, "skills.node.exclusiveWith", "dense skill id list")

        local falseReplacements = treePlugin("false_replacements", {{id = "node", requires = {}}})
        falseReplacements.tree.hotbarReplacements = false
        expectRejected(falseReplacements, "hotbarReplacements", "expected a table")

        local invalidSelection = treePlugin("invalid_selection", {{id = "node", requires = {}}})
        invalidSelection.tree.initialSelection = 2
        expectRejected(invalidSelection, "initialSelection", "1 to 1")
    end)

    register("skill tree aggregation rejects dangling local skill references", function()
        local badPrerequisite = treePlugin("bad_prerequisite", {
            {id = "node", requires = {"missing"}},
        })
        expectRejected(badPrerequisite, "skills.node.requires", "unknown prerequisite 'missing'")

        local badExclusive = treePlugin("bad_exclusive", {
            {id = "node", requires = {}, exclusiveWith = {"missing"}},
        })
        expectRejected(badExclusive, "skills.node.exclusiveWith",
            "unknown mutually exclusive skill 'missing'")
    end)

    register("skill tree exclusive references may point to another tree", function()
        local first = treePlugin("first_tree", {
            {id = "first_skill", requires = {}, exclusiveWith = {"later_skill"}},
        })
        local later = treePlugin("later_tree", {{id = "later_skill", requires = {}}})
        local catalog = Trees.fromPlugins({first, later}, {
            first_tree = "/synthetic/first_tree/plugin.lua",
            later_tree = "/synthetic/later_tree/plugin.lua",
        })
        equal(catalog.treeBySkill.later_skill, "later_tree")
        equal(catalog.exclusiveWith.first_skill[1], "later_skill")
    end)

    register("skill tree ids cannot collide with catalog fields or methods", function()
        for _, id in ipairs({"order", "layouts", "hotbar", "fromPlugins"}) do
            expectRejected(treePlugin(id, {{id = "node", requires = {}}}), "id",
                "reserved tree id '" .. id .. "'")
        end
    end)

    register("skill tree fromPlugins accepts runtime-defined abilities with supplied origins", function()
        local plugin = treePlugin("runtime_tree", {
            {id = "runtime_skill"},
        })
        plugin.tree.hotbar = {"runtime_base"}
        plugin.tree.hotbarReplacements = {runtime_skill = "runtime_base"}
        local origin = "/synthetic/runtime_tree/plugin.lua"
        local catalog = Trees.fromPlugins({plugin}, {[plugin.id] = origin})
        equal(catalog.order[1], "runtime_tree")
        equal(catalog.treeBySkill.runtime_skill, "runtime_tree")
        equal(catalog.hotbar("runtime_tree", {runtime_skill = true})[1], "runtime_skill")
        equal(catalog.replacementSlots.runtime_tree.runtime_skill, 1)
    end)
end
