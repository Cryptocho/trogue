-- Bandit camp story area: scene layout and reachability, random roster
-- bounds, map travel and camp interactions, generated art specs, and the
-- RuleEngine/AI path that lets archers actually shoot from 2-5 tiles.
local Scenes = require("src.story.scenes")
local StoryAreas = require("src.core.story_areas")
local Entities = require("src.data.prototypes.entities")
local BanditAbilities = require("src.content.enemies.bandits.abilities")
local AIAbilities = require("src.core.ai_abilities")
local ECS = require("src.core.ecs")
local EventBus = require("src.core.events")
local RuleEngine = require("src.core.rule_engine")
local Terrain = require("src.core.terrain")
local Prologue = require("src.story.prologue")
local Layout = require("src.ui.story_layout")
local Viewport = require("src.ui.viewport")
local Config = require("src.config")

local function assertTrue(value, message)
    if not value then error(message or "expected true", 2) end
end

local function assertFalse(value, message)
    if value then error(message or "expected false", 2) end
end

local function assertEqual(actual, expected, message)
    if actual ~= expected then
        error((message or "values differ") .. ": expected " .. tostring(expected)
            .. ", got " .. tostring(actual), 2)
    end
end

local function readPngHeader(path)
    local handle = io.open(path, "rb")
    if not handle then return nil end
    local data = handle:read(33)
    handle:close()
    if not data or #data < 33 or data:sub(1, 8) ~= "\137PNG\r\n\26\n" then return nil end
    local function be32(offset)
        local a, b, c, d = data:byte(offset, offset + 3)
        return ((a * 256 + b) * 256 + c) * 256 + d
    end
    return {
        width = be32(17), height = be32(21),
        bitDepth = data:byte(25), colourType = data:byte(26),
    }
end

local function tileKey(x, y) return y * 1000 + x end

local function blockedTiles(scene)
    local blocked = {}
    for y, row in ipairs(scene.mapData) do
        for x = 1, #row do
            if StoryAreas.mapIsSolid("bandit_camp", scene.mapData, x, y) then
                blocked[tileKey(x, y)] = true
            end
        end
    end
    for _, object in ipairs(scene.objects) do
        if object.solid then blocked[tileKey(object.x, object.y)] = true end
    end
    return blocked
end

local function reachableTiles(scene, blocked)
    local reach = {}
    local start = tileKey(scene.spawn.x, scene.spawn.y)
    if blocked[start] then return reach end
    reach[start] = true
    local queue, head = {scene.spawn}, 1
    local height = #scene.mapData
    while head <= #queue do
        local tile = queue[head]
        head = head + 1
        for _, delta in ipairs({{1, 0}, {-1, 0}, {0, 1}, {0, -1}}) do
            local nx, ny = tile.x + delta[1], tile.y + delta[2]
            local row = scene.mapData[ny]
            local key = tileKey(nx, ny)
            if row and nx >= 1 and nx <= #row and not blocked[key] and not reach[key] then
                reach[key] = true
                queue[#queue + 1] = {x = nx, y = ny}
            end
        end
    end
    return reach
end

local function storyAtCamp()
    local story = Prologue.create()
    story:choose("continue")
    story:choose("sword")
    story:choose("confirm_survivor")
    story:choose("camp_leave")
    return story
end

local function makeGame()
    local env = {}
    for key, value in pairs(_G) do env[key] = value end
    local quits = {}
    env.love = {
        graphics = {getDimensions = function() return 2560, 1440 end},
        event = {quit = function(code) quits[#quits + 1] = code end},
        mouse = {getPosition = function() return 1280, 720 end},
        keyboard = {isDown = function() return false end},
    }
    local baseRequire = require
    env.require = function(name)
        if name == "src.systems.map_renderer" or name == "src.systems.render" then
            local module = assert(loadfile(name:gsub("%.", "/") .. ".lua", "t", env))()
            module.init = nil
            return module
        end
        return baseRequire(name)
    end
    local game = assert(loadfile("src/main.lua", "t", env))()
    game.smokeMode = true
    assert(game:initializeFreshRun())
    game.storyIntro.phase = "ready"
    game.storyIntro.elapsed = game.storyIntro.duration
    return game
end

local function withRandom(values, callback)
    local original = math.random
    local index = 0
    math.random = function(lower, upper)
        index = index + 1
        local value = values[math.min(index, #values)] or 0
        if lower ~= nil then
            if upper ~= nil then
                return lower + math.floor(value * (upper - lower + 1))
            end
            return 1 + math.floor(value * lower)
        end
        return value
    end
    local ok, result = pcall(callback)
    math.random = original
    if not ok then error(result, 2) end
    return result
end

local function combatStats(hp, energy, fieldOfView)
    return {
        base = {strength = 10, agility = 0, sensing = 0, spirit = 0, magic = 0, tenacity = 0},
        computed = {
            fieldOfView = fieldOfView, critChance = 0, critMultiplier = 1.5,
            dodge = 0, hitRate = 0, blockChance = 0, blockPower = 0,
            defense = 0, damageReduction = 0, physicalDamageBonus = 0,
            armorPenetration = 0, handsPower = 0,
        },
        current = {hp = hp, energy = energy},
        max = {hp = hp, energy = energy},
        modifiers = {},
    }
end

local function makeAbilityFixture()
    local world = ECS.createWorld()
    local events = EventBus.createEventBus()
    world.eventBus = events
    local rows = {}
    for y = 1, 10 do rows[y] = string.rep(".", 12) end
    local terrain = Terrain.create(rows, "forest")
    Terrain.set(world, terrain)

    local archer = world:spawn({
        Actor = {prototypeId = "bandit_archer_a", displayName = "弓箭土匪"},
        Position = {x = 2, y = 3},
        Weapon = {weaponId = "shortbow"},
        Ability = {
            abilities = {bandit_strike = true, bandit_bow_shot = true},
            cooldowns = {},
        },
        Stats = combatStats(32, 30, 5),
        Buffs = {activeBuffs = {}},
    })
    local player = world:spawn({
        Player = {},
        Position = {x = 7, y = 3},
        Stats = combatStats(100, 50, 5),
        Buffs = {activeBuffs = {}},
    })
    local engine = RuleEngine.createRuleEngine(world, events)
    BanditAbilities.register(engine)
    return {
        world = world, events = events, terrain = terrain,
        engine = engine, archer = archer, player = player,
    }
end

return function(register)
    register("bandit camp scene lays out a reachable clearing with fixed interactive props", function()
        local scene = Scenes.build({area = "bandit_camp", phase = "camp"})
        assertEqual(#scene.mapData, 24, "bandit camp map height")
        for y, row in ipairs(scene.mapData) do
            assertEqual(#row, 40, "bandit camp row " .. y .. " width")
        end
        assertEqual(scene.spawn.x, 17)
        assertEqual(scene.spawn.y, 15)
        assertTrue(StoryAreas.mapIsSolid("bandit_camp", scene.mapData, 21, 9),
            "chief's tent footprint must block movement")

        local requiredArts = {
            btent_big = true, btent_a = true, btent_b = true, bshelter = true,
            bspikes = true, bpalisade = true, bracket = true, bloot = true,
            bbanner = true, bpot = true,
        }
        local interactive = {}
        for _, object in ipairs(scene.objects) do
            if object.art and requiredArts[object.art] then requiredArts[object.art] = false end
            if object.interactive then interactive[object.id] = object end
        end
        for art, missing in pairs(requiredArts) do
            assertFalse(missing, "camp scene missing prop art " .. art)
        end
        assertEqual(#scene.objects > 20 and true, true)

        local expectedInteractive = {
            fire = {x = 21, y = 12, label = "营火"},
            rack = {x = 16, y = 11, label = "兵器架"},
            loot = {x = 25, y = 12, label = "赃物堆"},
        }
        local interactiveCount = 0
        for id, spec in pairs(expectedInteractive) do
            local object = interactive[id]
            assertTrue(object ~= nil, "missing interactive " .. id)
            assertEqual(object.x, spec.x, id .. " x")
            assertEqual(object.y, spec.y, id .. " y")
            assertEqual(object.label, spec.label, id .. " label")
            interactiveCount = interactiveCount + 1
        end
        assertEqual(interactiveCount, 3)

        local blocked = blockedTiles(scene)
        assertFalse(blocked[tileKey(scene.spawn.x, scene.spawn.y)], "spawn must be walkable")
        local reach = reachableTiles(scene, blocked)
        for id, object in pairs(interactive) do
            local adjacent = false
            for _, delta in ipairs({{1, 0}, {-1, 0}, {0, 1}, {0, -1}}) do
                if reach[tileKey(object.x + delta[1], object.y + delta[2])] then
                    adjacent = true
                    break
                end
            end
            assertTrue(adjacent, "no reachable interaction tile beside " .. id)
        end
    end)

    register("bandit camp roster follows the story counts and both chiefs appear across seeds", function()
        local allowed = {
            bandit_spear_a = true, bandit_spear_b = true,
            bandit_blade_a = true, bandit_blade_b = true,
            bandit_archer_a = true, bandit_archer_b = true,
            bandit_barha = true, bandit_babo = true,
        }
        local chiefsSeen = {}
        for seed = 1, 40 do
            math.randomseed(seed)
            local scene = Scenes.build({area = "bandit_camp", phase = "camp"})
            local blocked = blockedTiles(scene)
            local occupied = {[tileKey(scene.spawn.x, scene.spawn.y)] = "spawn"}
            local melee, ranged, chiefs = {}, {}, {}
            for _, enemy in ipairs(scene.enemies) do
                assertTrue(allowed[enemy.type], "unexpected camp enemy " .. tostring(enemy.type))
                local key = tileKey(enemy.x, enemy.y)
                assertTrue(occupied[key] == nil, "duplicate/enemy-on-spawn at " .. enemy.x .. "," .. enemy.y)
                occupied[key] = enemy.type
                assertFalse(blocked[key], "enemy spawned inside a solid at " .. enemy.x .. "," .. enemy.y)
                if enemy.type:find("bandit_spear_", 1, true) or enemy.type:find("bandit_blade_", 1, true) then
                    melee[#melee + 1] = enemy.type
                elseif enemy.type:find("bandit_archer_", 1, true) then
                    ranged[#ranged + 1] = enemy.type
                else
                    chiefs[#chiefs + 1] = enemy
                end
            end
            assertTrue(#melee >= 3 and #melee <= 4, "seed " .. seed .. " melee count " .. #melee)
            local spears, blades = 0, 0
            for _, typeId in ipairs(melee) do
                if typeId:find("bandit_spear_", 1, true) then spears = spears + 1 else blades = blades + 1 end
            end
            assertTrue(spears >= 1 and blades >= 1, "seed " .. seed .. " melee should mix pitchforks and blades")
            assertTrue(#ranged >= 1 and #ranged <= 2, "seed " .. seed .. " ranged count " .. #ranged)
            assertEqual(#chiefs, 1, "seed " .. seed .. " boss count")
            local chief = chiefs[1]
            assertTrue(chief.type == "bandit_barha" or chief.type == "bandit_babo")
            chiefsSeen[chief.type] = true
            if chief.type == "bandit_barha" then
                assertEqual(chief.x, 21); assertEqual(chief.y, 10)
            else
                assertEqual(chief.x, 27); assertEqual(chief.y, 13)
            end
            assertEqual(#scene.enemies, #melee + #ranged + 1)
        end
        assertTrue(chiefsSeen.bandit_barha, "seed sweep must roll Barha at least once")
        assertTrue(chiefsSeen.bandit_babo, "seed sweep must roll Babo at least once")
    end)

    register("bandit camp is a two-cell map round trip with its own interactions and objective", function()
        local story = storyAtCamp()
        assertEqual(story.phase, "camp")
        assertEqual(story.area, "village")
        assertFalse(story:arrive("bandit_camp"), "cannot teleport past the map travel confirmation")

        story:openMap()
        local choices = {}
        for _, entry in ipairs(story.panel.choices) do choices[entry.id] = entry end
        local camp = choices.bandit_camp
        assertTrue(camp ~= nil and camp.enabled, "camp must be listed on the map once the job reaches camp")
        assertEqual(camp.travelCostMinutes, 120, "camp should be two cells from the village")
        assertTrue(camp.detail:find("2格", 1, true) and camp.detail:find("2小时", 1, true))
        assertTrue(camp.detail:find("林间营地方向", 1, true))

        story:choose("bandit_camp")
        assertEqual(story.panel.context, "travel_confirm")
        assertTrue(story.panel.text:find("强盗的营地", 1, true))
        assertTrue(story.panel.text:find("2小时", 1, true))
        local command = story:choose("travel_confirm")
        assertTrue(type(command) == "table" and command.type == "travel"
            and command.area == "bandit_camp")
        assertEqual(story.area, "village")
        assertEqual(story.timeMinutes, 0)
        assertTrue(story:arrive("bandit_camp"))
        assertEqual(story.area, "bandit_camp")
        assertEqual(story.timeMinutes, 120)

        local summary = story:summary()
        assertEqual(summary.location, "强盗的营地")
        assertTrue(summary.objective:find("土匪", 1, true), "camp summary should describe the bandits")
        assertTrue(summary.objective:find("返回索尔比", 1, true))

        local inspections = {
            {id = "fire", title = "营火", text = "余烬"},
            {id = "rack", title = "兵器架", text = "干草叉"},
            {id = "loot", title = "赃物堆", text = "银币"},
        }
        for _, spec in ipairs(inspections) do
            story:interact(spec.id)
            assertTrue(story.panel ~= nil, spec.id .. " interaction should open a panel")
            assertEqual(story.panel.kind, "inspect")
            assertEqual(story.panel.title, spec.title)
            assertTrue(story.panel.text:find(spec.text, 1, true),
                spec.id .. " text should mention " .. spec.text)
            assertEqual(#story.panel.choices, 1)
            assertEqual(story.panel.choices[1].id, "close")
            assertEqual(story:choose("close"), nil)
            assertEqual(story.panel, nil)
        end

        story:openMap()
        local campChoices = {}
        for _, entry in ipairs(story.panel.choices) do campChoices[#campChoices + 1] = entry end
        assertEqual(#campChoices, 2, "from camp only the camp itself and the village are listed")
        assertEqual(campChoices[1].id, "village")
        assertEqual(campChoices[1].travelCostMinutes, 120)
        assertTrue(campChoices[1].detail:find("返索尔比", 1, true))
        assertEqual(campChoices[2].id, "bandit_camp")
        assertEqual(campChoices[2].travelCostMinutes, 0)
        assertTrue(campChoices[2].detail:find("当前位置", 1, true))
        story:choose("village")
        assertEqual(story.panel.context, "travel_confirm")
        assertEqual(story:choose("travel_confirm").area, "village")
        assertTrue(story:arrive("village"))
        assertEqual(story.timeMinutes, 240)
        local home = story:summary()
        assertEqual(home.location, "索尔比")
        assertFalse(home.objective:find("盘踞", 1, true))

        -- The village campfire still belongs to the rest prompt, not the camp inspection.
        story:interact("fire")
        assertEqual(story.panel.title, "营火")
        assertFalse(story.panel.text:find("铁锅吊在余烬上", 1, true))
    end)

    register("bandit prototypes, generated sprites and props meet canvas and silhouette specs", function()
        local spriteSpecs = {
            bandit_spear_a = {32, 32}, bandit_spear_b = {32, 32},
            bandit_blade_a = {32, 32}, bandit_blade_b = {32, 32},
            bandit_archer_a = {32, 32}, bandit_archer_b = {32, 32},
            bandit_babo = {32, 32}, bandit_barha = {40, 40},
        }
        local function checkAsset(path, width, height, label)
            local header = readPngHeader(path)
            assertTrue(header ~= nil, label .. " is missing: " .. path)
            assertEqual(header.width, width, label .. " width")
            assertEqual(header.height, height, label .. " height")
            assertEqual(header.colourType, 6, label .. " must be RGBA")
        end
        local function checkPrototype(id, canvas, weaponId, abilities, isChief)
            local prototype = Entities[id]
            assertTrue(prototype ~= nil, "missing prototype " .. id)
            local renderable = prototype.Renderable
            checkAsset("src/" .. renderable.sprite, canvas, canvas, id .. " sprite")
            assertEqual(renderable.drawWidth * Viewport.WORLD_SCALE, canvas * 3, id .. " screen width")
            assertEqual(renderable.drawHeight * Viewport.WORLD_SCALE, canvas * 3, id .. " screen height")
            local inkWidth = renderable.inkWidth * Viewport.WORLD_SCALE
            local inkHeight = renderable.inkHeight * Viewport.WORLD_SCALE
            local tileScreen = Config.TILE_SIZE * Viewport.WORLD_SCALE
            if isChief == "barha" then
                assertTrue(inkWidth > tileScreen + 2 and inkWidth <= 100,
                    "Barha's silhouette should read larger than a tile")
            else
                assertTrue(inkWidth <= tileScreen + 2, id .. " ink width " .. inkWidth .. " spills a tile")
            end
            assertTrue(inkHeight >= inkWidth * 0.9, id .. " silhouette should stand upright")
            assertEqual(prototype.Weapon.weaponId, weaponId, id .. " weapon")
            for _, abilityId in ipairs(abilities) do
                assertTrue(prototype.Ability.abilities[abilityId] == true, id .. " missing " .. abilityId)
            end
            assertFalse(prototype.Actor.isBoss == true, id .. " must not reuse the wolf boss slot")
            assertTrue(prototype.Actor.xpReward > 0 and prototype.Actor.displayName ~= nil)
            assertTrue(prototype.Stats.current.hp > 0 and prototype.Stats.current.energy > 0)
            assertTrue(prototype.Actor.prototypeId == id)
        end
        checkPrototype("bandit_spear_a", 32, "spear", {"bandit_strike"}, false)
        checkPrototype("bandit_spear_b", 32, "spear", {"bandit_strike"}, false)
        checkPrototype("bandit_blade_a", 32, "shortsword", {"bandit_strike"}, false)
        checkPrototype("bandit_blade_b", 32, "shortsword", {"bandit_strike"}, false)
        checkPrototype("bandit_archer_a", 32, "shortbow", {"bandit_strike", "bandit_bow_shot"}, false)
        checkPrototype("bandit_archer_b", 32, "shortbow", {"bandit_strike", "bandit_bow_shot"}, false)
        checkPrototype("bandit_barha", 40, "mace", {"bandit_strike"}, "barha")
        checkPrototype("bandit_babo", 32, "dagger", {"bandit_strike"}, false)
        assertFalse(Entities.bandit_archer_a.Ability.abilities.bandit_bow_shot == nil)
        assertTrue(Entities.bandit_archer_a.Stats.computed.fieldOfView <= 5,
            "regular bandits should not aggro from across the clearing")
        assertTrue(Entities.bandit_barha.Stats.max.hp > Entities.bandit_spear_a.Stats.max.hp,
            "Barha should be the sturdier chief")
        assertEqual(Entities.bandit_barha.Actor.displayName, "强盗头目·巴尔哈")
        assertEqual(Entities.bandit_babo.Actor.displayName, "强盗头目·巴伯")
        assertEqual(Entities.bandit_barha.Renderable.tileIndex, 16)
        assertEqual(Entities.bandit_babo.Renderable.tileIndex, 17)

        local storyAssets = {
            {name = "btent_big", width = 96, height = 96},
            {name = "btent_a", width = 64, height = 64},
            {name = "btent_b", width = 64, height = 64},
            {name = "bshelter", width = 64, height = 64},
            {name = "bspikes", width = 64, height = 64},
            {name = "bpalisade", width = 64, height = 64},
            {name = "bracket", width = 64, height = 64},
            {name = "bloot", width = 64, height = 64},
            {name = "bbanner", width = 64, height = 96},
            {name = "bpot", width = 64, height = 64},
            {name = "camp_ground", width = 640, height = 384},
            {name = "map_bandit_camp", width = 80, height = 64},
        }
        for _, spec in ipairs(storyAssets) do
            checkAsset("src/assets/story/" .. spec.name .. ".png", spec.width, spec.height, spec.name)
        end
    end)

    register("bandit archers shoot from two to five tiles and only strike up close", function()
        local f = makeAbilityFixture()
        assertEqual(f.engine.abilities.bandit_strike, BanditAbilities.abilityDefinitions.bandit_strike)
        assertEqual(f.engine.effects.bandit_arrow_damage, BanditAbilities.effectDefinitions.bandit_arrow_damage)

        assertEqual(AIAbilities.select(f.engine, f.archer, 7, 3), "bandit_bow_shot", "5 tiles: bow")
        assertEqual(AIAbilities.select(f.engine, f.archer, 4, 3), "bandit_bow_shot", "2 tiles: bow")
        assertEqual(AIAbilities.select(f.engine, f.archer, 3, 3), "bandit_strike", "1 tile: strike")
        assertEqual(AIAbilities.select(f.engine, f.archer, 8, 3), nil, "6 tiles: out of range")
        assertEqual(AIAbilities.select(f.engine, f.archer, 2, 3), nil, "own tile: no melee on self")

        local row = f.terrain.mapData[3]
        f.terrain.mapData[3] = row:sub(1, 3) .. "#" .. row:sub(5)
        assertEqual(AIAbilities.select(f.engine, f.archer, 7, 3), nil,
            "a wall blocks the archer's line of sight")
        row = f.terrain.mapData[3]
        f.terrain.mapData[3] = row:sub(1, 3) .. "." .. row:sub(5)

        local playerStats = f.world:getComponent(f.player, "Stats")
        local used = withRandom({0.5, 0.99, 0.99}, function()
            return f.engine:tryUseAbility(f.archer, "bandit_bow_shot", 7, 3)
        end)
        assertTrue(used, "bow shot at 5 tiles should fire")
        assertEqual(playerStats.current.hp, 91,
            "shortbow base 8 + physical bonus 1 should deal 9 at strength 10")
        local archerAbility = f.world:getComponent(f.archer, "Ability")
        assertEqual(archerAbility.cooldowns.bandit_bow_shot, 1)
        assertFalse(f.engine:tryUseAbility(f.archer, "bandit_bow_shot", 7, 3),
            "bow shot has a one-turn cooldown")
        assertEqual(AIAbilities.select(f.engine, f.archer, 7, 3), nil,
            "cooldown skips the bow when melee is out of reach")

        archerAbility.cooldowns.bandit_bow_shot = 0
        f.world:setComponent(f.player, "Position", {x = 3, y = 3})
        local fired, reason = f.engine:tryUseAbility(f.archer, "bandit_bow_shot", 3, 3)
        assertFalse(fired, "bow shot must be rejected at adjacent range")
        assertEqual(reason, "Target out of range")
        assertEqual(playerStats.current.hp, 91, "rejected shot must not deal damage")
        assertEqual(archerAbility.cooldowns.bandit_bow_shot, 0, "rejected shot must not start cooldown")

        local struck = withRandom({0.5, 0.99, 0.99}, function()
            return f.engine:tryUseAbility(f.archer, "bandit_strike", 3, 3)
        end)
        assertTrue(struck, "strike should work at adjacent range one")
        assertEqual(playerStats.current.hp, 82)
    end)

    register("six-destination story map layout keeps plugin nodes and buttons clickable", function()
        local panel = {
            kind = "map",
            choices = {
                {destination = "village"}, {destination = "bandit_camp"},
                {destination = "oak_hollow"},
                {destination = "convoy"}, {destination = "forest"},
                {destination = "church"},
            },
        }
        local game = {story = {panel = panel}}
        local controls = Layout.controls(game)
        local rects = {}
        for i = 1, 6 do
            local r = controls[i]
            assertTrue(r ~= nil, "missing map choice rect " .. i)
            assertTrue(r.y >= 0 and r.y + r.h <= 1440, "map choice " .. i .. " leaves the 1440 screen")
            assertTrue(r.x >= 0 and r.x + r.w <= 2560, "map choice " .. i .. " leaves the 2560 screen")
            rects[#rects + 1] = {name = "choice" .. i, rect = r}
        end
        assertTrue(controls.back ~= nil, "map back control missing")
        rects[#rects + 1] = {name = "back", rect = controls.back}
        for i = 1, #rects do
            for j = i + 1, #rects do
                local a, b = rects[i].rect, rects[j].rect
                local overlap = a.x < b.x + b.w and b.x < a.x + a.w
                    and a.y < b.y + b.h and b.y < a.y + a.h
                assertFalse(overlap, rects[i].name .. " overlaps " .. rects[j].name)
            end
        end
        for i = 1, 6 do
            local tx, ty = Layout.target(game, "choice", i)
            local kind, index = Layout.hitTest(game, tx, ty)
            assertEqual(kind, "choice")
            assertEqual(index, i)
        end
        local bx, by = Layout.target(game, "back")
        assertEqual(Layout.hitTest(game, bx, by), "back")
        local campNode = Layout.nodes.bandit_camp
        assertTrue(campNode ~= nil, "map node rect missing for bandit_camp")
        assertTrue(campNode.x + campNode.w <= 2560 and campNode.y + campNode.h <= 1440,
            "bandit camp node must sit on the map sheet")
        local nodeKind, nodeIndex = Layout.hitTest(game, campNode.x + campNode.w / 2, campNode.y + campNode.h / 2)
        assertEqual(nodeKind, "choice", "clicking the camp node should pick its route")
        assertEqual(nodeIndex, 2)
        local oakNode = Layout.nodes.oak_hollow
        assertTrue(oakNode ~= nil, "map node rect missing for oak_hollow")
        local oakKind, oakIndex = Layout.hitTest(
            game, oakNode.x + oakNode.w / 2, oakNode.y + oakNode.h / 2)
        assertEqual(oakKind, "choice")
        assertEqual(oakIndex, 3)
    end)

    register("arriving at the bandit camp spawns its roster and keeps survivors across map travel", function()
        local game = makeGame()
        assertTrue(game:startStorySurvivor("sword"))
        game.story.panel, game.story.phase = nil, "camp"
        game.story.pendingTravelArea = "bandit_camp"
        game.story.pendingTravelCostMinutes = 120
        game.story.pendingTravelFrom = "village"
        local arrived, reason = game:arriveStoryArea("bandit_camp")
        assertTrue(arrived, "arrive bandit camp: " .. tostring(reason))
        assertEqual(game.currentMapType, "bandit_camp")
        assertEqual(game.story.area, "bandit_camp")

        local playerId = game:getPlayerId()
        local position = game.world:getComponent(playerId, "Position")
        assertEqual(position.x, 17)
        assertEqual(position.y, 15)
        assertTrue(game.storyAreaStates.bandit_camp ~= nil)
        assertTrue(game.storyScene ~= nil and #game.storyScene.enemies >= 5)
        assertTrue(game.visibleBoss == nil, "bandit chiefs must not take the blue wolf boss slot")

        local fireId = nil
        for _, result in ipairs(game.world:query({"StoryObject", "Position"})) do
            local object = game.world:getComponent(result.id, "StoryObject")
            local pos = game.world:getComponent(result.id, "Position")
            if object.id == "fire" then
                fireId = result.id
                assertEqual(pos.x, 21)
                assertEqual(pos.y, 12)
            end
        end
        assertTrue(fireId ~= nil and game.world:hasComponent(fireId, "Solid"),
            "campfire collider/interactable must spawn in the world")

        local function banditRoster()
            local list, byId = {}, {}
            for _, result in ipairs(game.world:query({"Actor", "Position"})) do
                local actor = game.world:getComponent(result.id, "Actor")
                if actor and actor.prototypeId and actor.prototypeId:find("^bandit_") then
                    local pos = game.world:getComponent(result.id, "Position")
                    local key = actor.prototypeId .. "@" .. pos.x .. "," .. pos.y
                    list[#list + 1] = key
                    byId[result.id] = key
                end
            end
            table.sort(list)
            return list, byId
        end
        local roster, byId = banditRoster()
        assertEqual(#roster, #game.storyScene.enemies)

        local victimId, victimKey
        for id, key in pairs(byId) do
            if not key:find("bandit_barha", 1, true) and not key:find("bandit_babo", 1, true) then
                victimId, victimKey = id, key
                break
            end
        end
        assertTrue(victimId ~= nil, "expected at least one non-chief bandit")
        game.world:despawn(victimId, "killed")
        game.world:processDespawns()

        game.story.pendingTravelArea = "village"
        game.story.pendingTravelCostMinutes = 120
        game.story.pendingTravelFrom = "bandit_camp"
        local left, leftReason = game:arriveStoryArea("village")
        assertTrue(left, "leave bandit camp: " .. tostring(leftReason))
        assertEqual(game.currentMapType, "overworld",
            "the logical village returns on the resident physical map")
        assertEqual(game.story.area, "village")

        game.story.pendingTravelArea = "bandit_camp"
        game.story.pendingTravelCostMinutes = 120
        game.story.pendingTravelFrom = "village"
        local back, backReason = game:arriveStoryArea("bandit_camp")
        assertTrue(back, "return to bandit camp: " .. tostring(backReason))
        assertEqual(game.story.area, "bandit_camp")
        local returned = banditRoster()
        assertEqual(#returned, #roster - 1, "defeated bandit stays dead; survivors restore")
        local expected = {}
        for _, key in ipairs(roster) do
            if key ~= victimKey then expected[#expected + 1] = key end
        end
        for i, key in ipairs(expected) do assertEqual(returned[i], key) end
        local returnedPosition = game.world:getComponent(playerId, "Position")
        assertEqual(returnedPosition.x, 17)
        assertEqual(returnedPosition.y, 15)
    end)
end
