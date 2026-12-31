-- HUD art contract for the fixed 2560x1440 composition, checked through a
-- recording graphics double: nothing is swallowed, every drawn primitive stays
-- on the canvas, and the art lands on the layout rectangles at native scale.
local GameHUD = require("src.ui.game_hud")
local Layout = require("src.ui.layout_2k")
local Skin = require("src.ui.skin")
local Viewport = require("src.ui.viewport")
local CharacterModal = require("src.ui.character_modal")
local Names = require("src.ui.names")
local Ability = require("src.data.definitions.ability")
local Coordinates = require("src.core.coordinates")
local RenderSystem = require("src.systems.render")
local Trees = require("src.data.skill_trees")
local RuleEngine = require("src.core.rule_engine")
local EventBus = require("src.core.events")
local Content = require("src.core.content")
local ECS = require("src.core.ecs")

local function assertTrue(value, message)
    if not value then error(message or "expected true", 2) end
end

local function makeRuleEngine()
    local engine = RuleEngine.createRuleEngine(ECS.createWorld(), EventBus.createEventBus())
    Content.get().install(engine)
    return engine
end

local IMAGE_SIZES = {
    ["assets/ui/belt.png"] = {772, 56},
    ["assets/ui/binding.png"] = {442, 656},
    ["assets/ui/wash.png"] = {320, 113},
    ["assets/ui/swipe.png"] = {320, 47},
    ["assets/ui/vermilion.png"] = {320, 32},
    ["assets/ui/dart.png"] = {32, 32},
    ["assets/ui/corners.png"] = {12, 12},
    ["assets/ui/life.png"] = {144, 16},
    ["assets/ui/energy.png"] = {144, 16},
    ["assets/ui/fang.png"] = {692, 24},
    ["assets/ui/blade.png"] = {420, 55},
    ["assets/ui/sprig.png"] = {500, 31},
    ["assets/ui/pine.png"] = {600, 69},
    ["assets/ui/camp.png"] = {780, 81},
    ["assets/ui/ruins.png"] = {1280, 592},
    ["assets/ui/cell.png"] = {36, 36},
    ["assets/ui/socket.png"] = {36, 36},
    ["assets/ui/tex_void.png"] = {128, 128},
    ["assets/ui/insignia_satchel.png"] = {32, 32},
    ["assets/ui/insignia_helmet.png"] = {32, 32},
    ["assets/ui/insignia_wolf.png"] = {32, 32},
    ["assets/ui/lock.png"] = {16, 16},
    ["assets/ui/victory.png"] = {416, 116},
    ["assets/ui/gameover.png"] = {416, 116},
    ["assets/icons/item_weapon_greatsword.png"] = {32, 32},
    ["assets/icons/item_weapon_dagger.png"] = {32, 32},
}
for _, filename in pairs(Names.SKILL_ICONS) do IMAGE_SIZES["assets/icons/" .. filename] = {32, 32} end
for _, filename in pairs(GameHUD.BUFF_ICONS) do
    IMAGE_SIZES["assets/icons/" .. filename] = {32, 32}
    IMAGE_SIZES["assets/icons/overhead/" .. filename] = {16, 16}
end

local function makeGraphics(width, height)
    local calls = {draws = {}, rects = {}, prints = {}, fonts = {}, images = {}, colors = {}, lines = {}}
    local currentFont = {size = 12, getWidth = function() return 40 end,
        getHeight = function() return 24 end}
    local graphics = {
        getWidth = function() return width end,
        getHeight = function() return height end,
        getDimensions = function() return width, height end,
        setColor = function(r, g, b, a)
            calls.colors[#calls.colors + 1] = {r, g, b, a}
        end,
        getColor = function() return 1, 1, 1, 1 end,
        push = function() end,
        pop = function() end,
        setScissor = function() end,
        line = function(...) calls.lines[#calls.lines + 1] = {...} end,
        setLineWidth = function() end,
        ellipse = function() end,
        circle = function() end,
        newFont = function(_, size)
            local f = {size = size, getWidth = function(self, text)
                return (text and #text or 0) * (size or 12) * 0.5 end,
                getHeight = function() return size or 12 end}
            calls.fonts[#calls.fonts + 1] = size
            return f
        end,
        setFont = function(f) currentFont = f end,
        getFont = function() return currentFont end,
        newImage = function(path)
            local size = IMAGE_SIZES[path]
            if not size then error("unexpected image path: " .. tostring(path)) end
            calls.images[#calls.images + 1] = path
            local image = {path = path}
            function image.getDimensions() return size[1], size[2] end
            function image.setFilter() end
            function image.setWrap() end
            return image
        end,
        newQuad = function(x, y, w, h, iw, ih) return {x = x, y = y, w = w, h = h, iw = iw, ih = ih} end,
        -- accepts both love.graphics.draw(image, quad, x, y, r, sx, sy) and
        -- love.graphics.draw(image, x, y, r, sx, sy)
        draw = function(image, a, b, c, d, e, f)
            local quad, x, y, sx, sy
            if type(a) == "table" then
                quad, x, y, sx, sy = a, b, c, e, f
            else
                quad, x, y, sx, sy = nil, a, b, d, e
            end
            calls.draws[#calls.draws + 1] = {path = image and image.path, x = x, y = y,
                sx = sx or 1, sy = sy or 1, quad = quad}
        end,
        rectangle = function(mode, x, y, w, h)
            calls.rects[#calls.rects + 1] = {mode = mode, x = x, y = y, w = w, h = h}
        end,
        print = function(text, x, y)
            calls.prints[#calls.prints + 1] = {text = text, x = x, y = y, size = currentFont.size}
        end,
        printf = function(text, x, y) calls.prints[#calls.prints + 1] = {text = text, x = x, y = y} end,
    }
    return graphics, calls
end

local function makeWorld(playerId, bossActor)
    local components = {
        Player = {level = 2, attributePoints = 1, skillPoints = 1, turnCount = 7},
        Stats = {current = {hp = 61, energy = 32}, max = {hp = 100, energy = 50}},
        Ability = {abilities = {basic_attack = true, gs_step_slash = true, dg_ambush = true,
            search = true},
            hotbar = Trees.hotbar("greatsword"), cooldowns = {}, skillPoints = 1},
        Weapon = {weaponId = "greatsword"},
        Buffs = {activeBuffs = {bleeding = {duration = 3}, stunned = {duration = 1}}},
    }
    return {
        query = function(_, names)
            if names[1] == "Player" then
                return {{id = playerId, entityId = playerId, components = {Player = components.Player,
                    Position = {x = 5, y = 5}}}}
            end
            return {}
        end,
        getComponent = function(_, id, name)
            if id == 2 and bossActor then
                if name == "Actor" then return bossActor end
                if name == "Stats" then return {current = {hp = 75}, max = {hp = 100}} end
            end
            return components[name]
        end,
    }
end

local function withLove(fn)
    local graphics, calls = makeGraphics(2560, 1440)
    local previous = rawget(_G, "love")
    _G.love = {graphics = graphics, mouse = {getPosition = function() return 1280, 720 end}}
    Skin.resetCachesForTests()
    local ok, err = pcall(fn, graphics, calls)
    Skin.resetCachesForTests()
    _G.love = previous
    if not ok then error(err, 0) end
end

return function(register)
    register("runtime-only hotbar skills render their cooldown and detail hint", function()
        local id = "runtime_plugin_skill"
        local name, icon = Names.SKILL[id], Names.SKILL_ICONS[id]
        local imagePath = "assets/icons/skill_runtime_plugin_skill.png"
        local imageSize = IMAGE_SIZES[imagePath]
        local runtime = {
            id = id, name = "运行时技能", description = "只由插件注册的技能说明。",
            cooldown = 4,
        }
        local ok, err = pcall(function()
            Names.SKILL[id], Names.SKILL_ICONS[id] = runtime.name, "skill_runtime_plugin_skill.png"
            IMAGE_SIZES[imagePath] = {32, 32}
            withLove(function(_, calls)
                local world = makeWorld(1)
                local ability = world:getComponent(1, "Ability")
                ability.hotbar[2] = id
                ability.abilities[id] = true
                ability.cooldowns[id] = 2
                local slot = Layout.hotbarSlot(2)
                love.mouse.getPosition = function()
                    return slot.x + slot.w / 2, Layout.HOTBAR_LABEL.y + 10
                end
                local game = {
                    world = world,
                    gameState = "playing",
                    ruleEngine = {
                        getAbilityDef = function(_, abilityId)
                            if abilityId == id then return runtime end
                            return Ability.builtin[abilityId]
                        end,
                        getAbilityInfo = function(_, _, abilityId)
                            if abilityId == id then
                                return {currentCooldown = 2, canUse = true}
                            end
                            return {currentCooldown = 0, canUse = true}
                        end,
                        getEnergyCost = function() return 3 end,
                    },
                }
                assertTrue(Ability.builtin[id] == nil, "the ability must not be a builtin")
                assertTrue(GameHUD.draw(game), "HUD should draw a runtime-only hotbar skill")
                local output = {}
                for _, entry in ipairs(calls.prints) do output[#output + 1] = entry.text end
                local printed = table.concat(output, "\n")
                assertTrue(printed:find(runtime.description, 1, true) ~= nil,
                    "runtime ability details should be visible on hover")
                assertTrue(printed:find("精力 3　冷却 4 回合", 1, true) ~= nil,
                    "runtime ability cooldown metadata should be visible")
            end)
        end)
        Names.SKILL[id], Names.SKILL_ICONS[id] = name, icon
        IMAGE_SIZES[imagePath] = imageSize
        if not ok then error(err, 0) end
    end)

    register("HUD draws every state without swallowing an error", function()
        withLove(function()
            local world = makeWorld(1)
            assertTrue(GameHUD.draw({world = world, gameState = "playing",
                combatFeedback = {getLog = function() return {{text = "你造成 23 点伤害"}} end}}) == true,
                "playing state must draw")
            assertTrue(GameHUD.draw({world = world, gameState = "victory"}) == true,
                "victory state must draw")
            assertTrue(GameHUD.draw({world = world, gameState = "gameover"}) == true,
                "gameover state must draw")
        end)
    end)

    register("hovering a neutral story NPC shows its name instead of an enemy card", function()
        withLove(function(_, calls)
            local function hoverWorld(entity)
                local base = makeWorld(1)
                local player = {}
                for _, name in ipairs({"Player", "Stats", "Ability", "Weapon", "Buffs"}) do
                    player[name] = base.getComponent(base, 1, name)
                end
                local entities = {[1] = player, [7] = entity}
                return {
                    query = function(_, names)
                        if names[1] == "Player" then
                            return {{id = 1, entityId = 1, components = {
                                Player = player.Player, Position = {x = 5, y = 5}}}}
                        end
                        return {}
                    end,
                    getComponent = function(_, id, name)
                        return entities[id] and entities[id][name]
                    end,
                    hasComponent = function(_, id, name)
                        return entities[id] ~= nil and entities[id][name] ~= nil
                    end,
                }
            end
            local function neutralEntity(id, name, interactive)
                local entity = {
                    Actor = {prototypeId = "neutral_" .. id, displayName = name},
                    Stats = {base = {}, computed = {}, modifiers = {},
                        current = {hp = 26, energy = 20}, max = {hp = 26, energy = 20}},
                    Neutral = {id = id}, StoryObject = {id = id}, Buffs = {activeBuffs = {}},
                }
                return entity, {id = id, interactive = interactive, label = name}
            end
            local function printedText()
                local out = {}
                for _, entry in ipairs(calls.prints) do
                    out[#out + 1] = entry.text
                end
                return table.concat(out, "\n")
            end

            local entity, object = neutralEntity("townsfolk_1", "村民", false)
            local game = {
                world = hoverWorld(entity), gameState = "playing",
                turnSystem = {turnCount = 7}, story = {area = "rothenforst"},
                storyScene = {objects = {object}}, hoveredEntity = {id = 7},
            }
            assertTrue(GameHUD.draw(game))
            local neutralText = printedText()
            assertTrue(neutralText:find("村民", 1, true) ~= nil,
                "the neutral hover card names the villager")
            assertTrue(neutralText:find("不会主动攻击", 1, true) ~= nil,
                "the neutral hover card explains the villager is non-hostile")
            assertTrue(not neutralText:find("敌人", 1, true),
                "a neutral villager must not be described as an enemy")

            calls.prints = {}
            local guard, guardObject = neutralEntity("town_guard_1", "守卫", true)
            game.world = hoverWorld(guard)
            game.storyScene = {objects = {guardObject}}
            assertTrue(GameHUD.draw(game))
            local guardText = printedText()
            assertTrue(guardText:find("守卫", 1, true) ~= nil
                and guardText:find("可交谈", 1, true) ~= nil,
                "the guard keeps its profession name and dialogue prompt")
            assertTrue(not guardText:find("敌人", 1, true),
                "an unprovoked guard must not be described as an enemy")

            calls.prints = {}
            local hostile, hostileObject = neutralEntity("town_guard_1", "守卫", true)
            hostile.Neutral = nil
            hostile.AIState = {state = "chasing"}
            hostile.Stats.current.hp = 30
            hostile.Stats.max.hp = 44
            game.world = hoverWorld(hostile)
            game.storyScene = {objects = {hostileObject}}
            assertTrue(GameHUD.draw(game))
            local hostileText = printedText()
            assertTrue(hostileText:find("守卫", 1, true) ~= nil,
                "a provoked guard keeps its name on the enemy card")
            assertTrue(hostileText:find("生命  30/44", 1, true) ~= nil,
                "hostility switches the hover card back to combat stats")
            assertTrue(not hostileText:find("敌人", 1, true),
                "a provoked guard is named rather than shown as generic enemy")
        end)
    end)

    register("game-over heading uses the current story site and victory wording stays fixed", function()
        withLove(function(_, calls)
            local game = {
                world = {},
                gameState = "gameover",
                story = {summary = function() return {location = "老石桥"} end},
            }
            assertTrue(GameHUD.draw(game))
            local printed = {}
            for _, call in ipairs(calls.prints) do printed[#printed + 1] = call.text end
            assertTrue(table.concat(printed, "\n"):find("你倒在了老石桥", 1, true) ~= nil,
                "death card should name the current story site")

            game.gameState = "victory"
            game.storyVictoryActor = {prototypeId = "mad_blue_wolf"}
            assertTrue(GameHUD.draw(game))
            printed = {}
            for _, call in ipairs(calls.prints) do printed[#printed + 1] = call.text end
            assertTrue(table.concat(printed, "\n"):find("狂怒蓝狼已倒下", 1, true) ~= nil,
                "story wolf victory names the actual actor")
            game.storyVictoryActor = {prototypeId = "hill_troll", displayName = "山地巨人"}
            assertTrue(GameHUD.draw(game))
            printed = {}
            for _, call in ipairs(calls.prints) do printed[#printed + 1] = call.text end
            assertTrue(table.concat(printed, "\n"):find("山地巨人已倒下", 1, true) ~= nil,
                "other boss victories must not borrow wolf wording")

            game.gameState, game.story = "gameover", nil
            assertTrue(GameHUD.draw(game))
            printed = {}
            for _, call in ipairs(calls.prints) do printed[#printed + 1] = call.text end
            assertTrue(table.concat(printed, "\n"):find("你倒下了", 1, true) ~= nil,
                "missing story location uses neutral wording")
        end)
    end)

    register("live HUD instance normalizes its palette and paints the terminal snapshot without a player", function()
        withLove(function(_, calls)
            local instance = GameHUD.create()
            local game = {world = makeWorld(1), gameState = "playing", turnSystem = {turnCount = 19}}
            assertTrue(instance:draw(game), "the actual instance must have a draw method")
            local turn, belt
            for _, call in ipairs(calls.prints) do
                if call.text == "回合 19" then turn = true end
            end
            for _, draw in ipairs(calls.draws) do
                if draw.path == "assets/ui/belt.png" then belt = true end
            end
            assertTrue(turn and belt, "read the live turn and draw the generated belt")
            for _, c in ipairs(calls.colors) do
                for i = 1, 3 do assertTrue(c[i] >= 0 and c[i] <= 1, "LÖVE 11 color outside [0,1]") end
            end
            game.world, game.gameState = {}, "gameover"
            game.runSummary = {levelReached = 7, turnsSurvived = 93, enemiesSlain = 15}
            assertTrue(instance:draw(game), "death cannot depend on the despawned player")
            local image, turns
            for _, draw in ipairs(calls.draws) do
                if draw.path == "assets/ui/gameover.png" and draw.sx == 2 then image = true end
            end
            for _, call in ipairs(calls.prints) do if call.text == "93" then turns = true end end
            assertTrue(image and turns, "death artwork and the real snapshot must be visible")
        end)
    end)

    register("polled HUD and character hover share the fitted pointer inverse", function()
        withLove(function(graphics, calls)
            graphics.getDimensions = function() return 1600, 1200 end
            local fit = Viewport.presentation(1600, 1200)
            local slot = Layout.hotbarSlot(1)
            local physicalX = fit.x + (slot.x + slot.w / 2) * fit.scale
            local physicalY = fit.y + (slot.y + slot.h / 2) * fit.scale
            love.mouse.getPosition = function() return physicalX, physicalY end
            local game = {world = makeWorld(1), gameState = "playing"}
            assertTrue(GameHUD.draw(game))
            local sawSkillHint = false
            for _, entry in ipairs(calls.prints) do
                if entry.text == Names.SKILL.basic_attack then sawSkillHint = true end
            end
            assertTrue(sawSkillHint, "fitted HUD polling must hover the logical hotbar slot")
            for _, path in ipairs(calls.images) do
                assertTrue(IMAGE_SIZES[path] ~= nil, "unexpected or legacy UI texture loaded: " .. path)
            end
            assertTrue(#calls.images > 0, "real current UI art was exercised")

            local modal = CharacterModal.create()
            modal:open()
            modal:setTab("attributes")
            local plus = Layout.attributePlus(1)
            physicalX = fit.x + (plus.x + plus.w / 2) * fit.scale
            physicalY = fit.y + (plus.y + plus.h / 2) * fit.scale
            local progression = {
                getState = function() return {attributes = {strength = 5}} end,
                getSkillOptions = function() return {} end,
            }
            calls.colors = {}
            assertTrue(modal:draw({world = makeWorld(1)}, progression))
            local sawModalHover = false
            for _, color in ipairs(calls.colors) do
                if color[1] == 0.86 and color[2] == 0.88 and color[3] == 0.80
                    and color[4] == 0.65 then
                    sawModalHover = true
                end
            end
            assertTrue(sawModalHover, "fitted modal polling must hover the logical attribute button")

            physicalX, physicalY = 800, 100 -- letterbox bar
            calls.colors = {}
            assertTrue(modal:draw({world = makeWorld(1)}, progression))
            sawModalHover = false
            for _, color in ipairs(calls.colors) do
                if color[1] == 0.86 and color[2] == 0.88 and color[3] == 0.80
                    and color[4] == 0.65 then
                    sawModalHover = true
                end
            end
            assertTrue(not sawModalHover, "letterbox bars do not retain stale modal hover")
        end)
    end)

    register("aim preview consumes the fitted logical pointer and ignores letterbox bars", function()
        withLove(function(graphics)
            graphics.getDimensions = function() return 1600, 1200 end
            local fit = Viewport.presentation(1600, 1200)
            local cameraX, cameraY = 10, 10
            local offsetX, offsetY =
                Coordinates.cameraOffsets(cameraX, cameraY, Layout.W, Layout.H, Layout.WORLD_SCALE)
            local targetX, targetY = 12, 10
            local worldX, worldY = Coordinates.tileToWorld(targetX, targetY)
            local logicalX, logicalY = Coordinates.projectWorldPoint(
                worldX + Coordinates.TILE_SIZE / 2,
                worldY + Coordinates.TILE_SIZE / 2, offsetX, offsetY, Layout.WORLD_SCALE)
            local rawX = fit.x + logicalX * fit.scale
            local rawY = fit.y + logicalY * fit.scale
            local pointerX, pointerY = Viewport.mouseToLogical(rawX, rawY, graphics)
            local observedTarget, rangeCalls
            rangeCalls = 0
            local ability = {
                rangeFunc = function(_, _, x, y)
                    observedTarget = {x = x, y = y}
                    rangeCalls = rangeCalls + 1
                    return {{x = x, y = y}}
                end,
                effectAreaFunc = function(_, _, x, y) return {{x = x, y = y}} end,
            }
            local input = {
                ruleEngine = {getAbilityDef = function() return ability end},
                isInAimMode = function() return true end,
                getPendingAbility = function() return "basic_attack" end,
            }
            local map = {
                width = 60, height = 60,
                isSolid = function() return false end,
            }
            local world = {
                getSystem = function(_, name)
                    if name == "InputSystem" then return input end
                    if name == "MapRenderer" then return map end
                end,
                query = function(_, names)
                    if names[1] == "Player" then
                        return {{id = 1, components = {Position = {x = cameraX, y = cameraY}}}}
                    end
                    return {}
                end,
                getSpatialHash = function() error("unrelated skills must not inspect actor occupancy") end,
            }
            local renderer = setmetatable({world = world, _inputSystem = input, _mapRenderer = map},
                {__index = RenderSystem})
            renderer:drawAimPreview(0, 0, cameraX, cameraY, Layout.WORLD_SCALE,
                Layout.W, Layout.H, pointerX, pointerY)
            assertTrue(observedTarget and observedTarget.x == targetX and observedTarget.y == targetY,
                "aim target must follow the fitted inverse pointer transform")

            pointerX, pointerY = Viewport.mouseToLogical(800, 100, graphics)
            assertTrue(pointerX == nil and pointerY == nil, "letterbox pointer is rejected")
            renderer:drawAimPreview(0, 0, cameraX, cameraY, Layout.WORLD_SCALE,
                Layout.W, Layout.H, pointerX, pointerY)
            assertTrue(rangeCalls == 1, "bar pointer must not preview a stale world target")
        end)
    end)

    register("greatsword preview moves empty-step aim into its attack arc through presentation data", function()
        withLove(function(graphics)
            local cameraX, cameraY = 5, 5
            local offsetX, offsetY =
                Coordinates.cameraOffsets(cameraX, cameraY, Layout.W, Layout.H, Layout.WORLD_SCALE)
            local function pointerFor(tileX)
                local worldX, worldY = Coordinates.tileToWorld(tileX, cameraY)
                local logicalX, logicalY = Coordinates.projectWorldPoint(
                    worldX + Coordinates.TILE_SIZE / 2, worldY + Coordinates.TILE_SIZE / 2,
                    offsetX, offsetY, Layout.WORLD_SCALE)
                return logicalX, logicalY
            end
            local observed, requested
            local ability = {
                rangeFunc = function(_, _, x, y)
                    requested = {x = x, y = y}
                    return {{x = x, y = y}}
                end,
                effectAreaFunc = function(sx, sy, tx, ty)
                    observed = {sx = sx, sy = sy, tx = tx, ty = ty}
                    return {{x = tx, y = ty}}
                end,
            }
            local input = {
                ruleEngine = {getAbilityDef = function() return ability end},
                isInAimMode = function() return true end,
                getPendingAbility = function() return "gs_step_slash" end,
            }
            local hasActor = false
            local world = {
                getSystem = function(_, name)
                    if name == "InputSystem" then return input end
                    if name == "MapRenderer" then
                        return {width = 60, height = 60, isSolid = function() return false end}
                    end
                end,
                query = function()
                    return {{id = 1, components = {Position = {x = cameraX, y = cameraY}}}}
                end,
                getSpatialHash = function()
                    return {getAt = function() return hasActor and {2} or {} end}
                end,
                getComponent = function(_, id)
                    return id == 2 and {prototypeId = "goblin"} or nil
                end,
            }
            local renderer = setmetatable({world = world, _inputSystem = input}, {__index = RenderSystem})
            local pointerX, pointerY = pointerFor(cameraX + 1)
            renderer:drawAimPreview(0, 0, cameraX, cameraY, Layout.WORLD_SCALE,
                Layout.W, Layout.H, pointerX, pointerY)
            assertTrue(requested and requested.x == cameraX + 1 and requested.y == cameraY,
                "preview must receive the selected empty neighbor")
            assertTrue(observed ~= nil, "valid target must resolve a plugin preview")
            assertTrue(observed.sx == cameraX + 1 and observed.tx == cameraX + 2,
                "empty step must preview the attack from its landing tile")

            hasActor = true
            renderer:drawAimPreview(0, 0, cameraX, cameraY, Layout.WORLD_SCALE,
                Layout.W, Layout.H, pointerX, pointerY)
            assertTrue(observed.sx == cameraX and observed.tx == cameraX + 1,
                "occupied step aim stays centered on the actor")
        end)
    end)

    register("weapon aim respects fog and combat validators, and marks landings rather than attack arcs", function()
        withLove(function(_, calls)
            local input, map, fog = {}, {width = 60, height = 60}, {}
            local world = makeWorld(1)
            function world:getSystem(name)
                if name == "FogOfWar" then return fog end
            end
            function map:isSolid() return false end
            function fog:isVisible(x, y) return y == 5 and x >= 6 and x <= 7 end
            function input:isInAimMode() return true end
            function input:getPendingAbility() return self.pending end
            local hooks = {}
            input.ruleEngine = makeRuleEngine()
            input.ruleEngine.abilityHooks = hooks
            local renderer = {world = world, _inputSystem = input, _mapRenderer = map}
            for _, id in ipairs({"dg_step", "dg_escape", "gs_wolf_leap"}) do
                hooks[id] = {validate = function(_, context)
                    assertTrue(fog:isVisible(context.targetX, context.targetY))
                    return context.targetX == 6
                end}
                input.pending, calls.rects = id, {}
                RenderSystem.drawAimPreview(renderer, 0, 0, 5, 5, 5, Layout.W, Layout.H, 1360, 720)
                assertTrue(#calls.rects > 4, "a legal landing shows the dotted trajectory")
                for i = 5, #calls.rects do
                    assertTrue(calls.rects[i].w == 1 and calls.rects[i].h == 1, "no damage area for a leap")
                end
                calls.rects = {}
                RenderSystem.drawAimPreview(renderer, 0, 0, 5, 5, 5, Layout.W, Layout.H, 1520, 720)
                assertTrue(#calls.rects == 4, "only one visible legal destination, no path into fog")
            end
        end)
    end)

    register("character modal commits delegate once and preserve rejected progression state", function()
        local modal = CharacterModal.create({
            onAttributeSpent = function() error("callback bug") end,
        })
        local canCalls, allocateCalls = 0, 0
        local progression = {
            canAllocateAttribute = function()
                canCalls = canCalls + 1
                error("redundant availability query")
            end,
            allocateAttribute = function()
                allocateCalls = allocateCalls + 1
                return false, "not enough points"
            end,
        }
        local ok, reason = modal:spendAttribute(1, progression, "strength")
        assertTrue(not ok, "progression rejection remains a no-op")
        assertTrue(reason == "not enough points")
        assertTrue(canCalls == 0 and allocateCalls == 1,
            "commit calls the validating progression operation exactly once")

        progression.allocateAttribute = function()
            allocateCalls = allocateCalls + 1
            return true, {points = 0}
        end
        ok, reason = pcall(function() modal:spendAttribute(1, progression, "strength") end)
        assertTrue(not ok and tostring(reason):find("callback bug", 1, true),
            "callback errors remain visible after a successful commit")

        local unlockChecks, unlockCalls = 0, 0
        local rejected = modal:unlockSkill(1, {
            canUnlockSkill = function()
                unlockChecks = unlockChecks + 1
                error("redundant unlock query")
            end,
            unlockSkill = function()
                unlockCalls = unlockCalls + 1
                return false, "locked by progression"
            end,
        }, "gs_heavy_cleave")
        assertTrue(not rejected)
        assertTrue(unlockChecks == 0 and unlockCalls == 1,
            "skill commit delegates to the single validating operation")
    end)

    register("character modal propagates display, state and progression failures", function()
        withLove(function()
            local modal = CharacterModal.create()
            modal:open()
            local context = {world = makeWorld(1)}

            local ok, err = pcall(function()
                modal:draw(context, {getState = function() error("state bug") end})
            end)
            assertTrue(not ok and tostring(err):find("state bug", 1, true),
                "progression state errors must not be hidden")

            ok, err = pcall(function()
                modal:draw(context, {
                    getState = function() return {} end,
                    getSkillOptions = function() error("progression display bug") end,
                })
            end)
            assertTrue(not ok and tostring(err):find("progression display bug", 1, true),
                "progression display errors must not be hidden")

            local brokenWorld = makeWorld(1)
            brokenWorld.getComponent = function() error("component bug") end
            ok, err = pcall(function()
                modal:draw({world = brokenWorld}, {getState = function() return {} end})
            end)
            assertTrue(not ok and tostring(err):find("component bug", 1, true),
                "component query errors must not be hidden")
        end)
    end)

    register("character modal still renders valid absent optional state", function()
        withLove(function()
            local modal = CharacterModal.create()
            modal:open()
            local world = {
                query = function() return {} end,
                getComponent = function() return nil end,
            }
            assertTrue(modal:draw({world = world}, nil),
                "missing player/progression data is a valid empty display")
        end)
    end)

    register("weapon trees share 2px branches and a single centred arrow per destination", function()
        withLove(function(_, calls)
            local modal = CharacterModal.create()
            local game = {world = makeWorld(1)}
            modal:open()
            local function check(page, selection)
                modal:setTab(page)
                local nodes = Layout.K.nodes[page]
                local focus = nodes[selection]
                modal:handleMouse(focus.x + 68, focus.y + 36, 1, game)
                assertTrue(modal.selection == selection)
                calls.rects, calls.lines = {}, {}
                modal:draw(game)
                assertTrue(#calls.lines == 0, "no diagonal strokes")
                local ink, arrows = {}, 0
                for _, r in ipairs(calls.rects) do
                    -- Ignore the cursor ring around the selected socket.
                    if r.y < focus.y - 2 or r.y >= focus.y + focus.h
                        or r.x < focus.x or r.x >= focus.x + focus.w then
                        assertTrue(r.w == 2 or r.h == 2, "selection must not thicken a branch")
                        if r.w == 14 then arrows = arrows + 1 end
                        for y = r.y, r.y + r.h - 1 do
                            for x = r.x, r.x + r.w - 1 do
                                local pixel = y * Layout.W + x
                                assertTrue(not ink[pixel], "overdraw brightens a shared junction")
                                ink[pixel] = true
                            end
                        end
                    end
                end
                local expected = 0
                for i, id in ipairs(Trees[page]) do
                    if #Trees.requires[id] > 0 then
                        expected = expected + 1
                        local node = nodes[i]
                        local tip = (node.y - 10) * Layout.W + node.x + node.w / 2
                        assertTrue(ink[tip - 1] and ink[tip], "missing centred tip for " .. id)
                    end
                end
                assertTrue(arrows == expected, "one arrowhead per destination")
            end
            check("greatsword", 4)
            check("dagger", 5)
        end)
    end)

    register("weapon previews and mutually exclusive unlocks use progression", function()
        withLove(function(_, calls)
            local world, modal = makeWorld(1), CharacterModal.create()
            local engine = makeRuleEngine()
            local progression = require("src.core.progression").create(world, nil, engine)
            local ability = world:getComponent(1, "Ability")
            local game = {world = world, ruleEngine = engine}
            local function click(box)
                assertTrue(modal:handleMouse(box.x + box.w / 2, box.y + box.h / 2, 1, game, progression))
            end
            local function draw()
                calls.prints = {}
                modal:draw(game, progression)
                local printed = {}
                for _, line in ipairs(calls.prints) do printed[line.text] = true end
                return printed
            end
            modal:open()
            draw()
            click(Layout.K.tabs.dagger)
            click(Layout.K.nodes.dagger[7])
            local preview = draw()
            assertTrue(preview["弱点攻击 · 未学"] and preview["嗜血 · 未学"])
            click(Layout.K.skillAction)
            assertTrue(not ability.abilities.dg_parry, "an unavailable preview cannot spend a point")
            click(Layout.K.tabs.greatsword)
            for i = 2, 8 do ability.abilities[Trees.greatsword[i]] = true end
            click(Layout.K.nodes.greatsword[10])
            local eligible = draw()
            assertTrue(eligible["替换箭步斩，与「箭步重斩」二选一"] and eligible["学习 · 1 技能点"])
            assertTrue(not ability.abilities.gs_wolf_slash, "selecting does not buy")
            click(Layout.K.skillAction)
            assertTrue(draw()["学习成功"])
            assertTrue(ability.hotbar[6] == "gs_wolf_slash")
            click(Layout.K.nodes.greatsword[11])
            assertTrue(draw()["已选择狼跃斩"])
            click(Layout.K.skillAction)
            assertTrue(not ability.abilities.gs_heavy_lunge)
        end)
    end)

    register("dagger HUD shows nine slots, dynamic energy and usable partial charges", function()
        withLove(function(_, calls)
            local world = makeWorld(1)
            local ability = world:getComponent(1, "Ability")
            ability.hotbar, ability.abilities.dg_step = Trees.hotbar("dagger"), true
            ability.charges, ability.cooldowns.dg_step = {dg_step = 1}, 7
            local slot = Layout.hotbarSlot(4)
            love.mouse.getPosition = function() return slot.x + 20, slot.y + 40 end
            local definitions = makeRuleEngine()
            local engine = {
                getAbilityDef = function(_, id) return definitions:getAbilityDef(id) end,
                getAbilityInfo = function() return {canUse = true} end,
                getEnergyCost = function() return 3 end,
            }
            local function draw()
                calls.prints = {}
                GameHUD.draw({world = world, ruleEngine = engine})
                local printed, count = {}, false
                for _, entry in ipairs(calls.prints) do
                    printed[entry.text] = true
                    if entry.text == "7" and entry.y > slot.y then count = true end
                end
                return printed, count
            end
            local partial, shaded = draw()
            assertTrue(partial["8"] and partial["9"] and partial["精力 3　冷却 10 回合"])
            assertTrue(partial["充能 1/2 · 7 回合后恢复"] and not shaded)
            ability.charges.dg_step = 0
            local empty, cooling = draw()
            assertTrue(empty["充能 0/2 · 7 回合后恢复"] and cooling)
            ability.charges, ability.cooldowns.dg_step = nil, nil
            assertTrue(draw()["充能 2/2"])
        end)
    end)

    register("hovered status overflow reveals all timers and distinguishes permanent effects", function()
        withLove(function(_, calls)
            local world = makeWorld(1)
            local buffs = world:getComponent(1, "Buffs").activeBuffs
            for id in pairs(GameHUD.BUFF_ICONS) do buffs[id] = {duration = 3} end
            buffs.gs_brutal_training_buff = {duration = -1, permanent = true}
            love.mouse.getPosition = function() return Layout.STATUS.x + 280, Layout.STATUS.y + 56 end
            GameHUD.create():draw({world = world, gameState = "playing"})
            local printed = {}
            for _, call in ipairs(calls.prints) do
                assertTrue(call.text ~= "-1", "permanent sentinel must not appear")
                printed[call.text] = true
            end
            assertTrue(printed["+" .. (#Names.statuses({activeBuffs = buffs}) - Layout.STATUS_MAX)]
                and printed["常驻"], "overflow and passive durations")
            local names = require("src.ui.names")
            for id in pairs(GameHUD.BUFF_ICONS) do
                assertTrue(printed[names.buff(id)], "missing localized hovered status: " .. id)
            end
        end)
    end)

    register("hovering the third well explains the locked skill in the side margin", function()
        withLove(function(_, calls)
            local well = Layout.hotbarSlot(3)
            love.mouse.getPosition = function() return well.x + 36, well.y + 36 end
            local world = makeWorld(1)
            GameHUD.create():draw({
                world = world, gameState = "playing", ruleEngine = makeRuleEngine(),
            })
            local name, note
            for _, call in ipairs(calls.prints) do
                if call.text == "狠劈" and call.x >= Layout.BAND_RIGHT.x then name = true end
                if call.text == "尚未解锁 · 按 K 查看" then note = true end
            end
            assertTrue(name and note, "must inspect the actual hovered hotbar entry")
        end)
    end)

    register("combat summary uses computed stats and actual equipment, never Stats.max for power", function()
        local world = makeWorld(1)
        local stats = world:getComponent(1, "Stats")
        stats.base = {strength = 10}
        stats.max.damage, stats.max.defense = 999, 999
        stats.computed = {defense = 7, dodge = 5, hitRate = 5, blockChance = 15, critChance = 0.10}
        local weapon = {getResolvedStats = function()
            return {baseDamage = 18, physicalDamageBonus = 5, critChance = 0.05, blockChance = 0.04}
        end}
        local sheet = require("src.ui.names").combatStats(world, 1, weapon)
        assertTrue(sheet.damage == 23 and sheet.defense == 7, "actual weapon and armor")
        assertTrue(sheet.hitRate == "85%" and sheet.critChance == "15%" and sheet.blockChance == "19%",
            "weapon fractions and computed percentage points")
    end)

    register("every HUD primitive stays inside the canvas", function()
        withLove(function(_, calls)
            GameHUD.draw({world = makeWorld(1), gameState = "playing"})
            for _, rect in ipairs(calls.rects) do
                assertTrue(rect.x >= 0 and rect.y >= 0, "rect origin inside canvas")
                assertTrue(rect.x + rect.w <= Layout.W + 1, "rect right edge inside canvas")
                assertTrue(rect.y + rect.h <= Layout.H + 1, "rect bottom edge inside canvas")
            end
            for _, draw in ipairs(calls.draws) do
                assertTrue(draw.x >= 0 and draw.y >= 0, "sprite origin inside canvas")
                assertTrue(draw.x <= Layout.W and draw.y <= Layout.H, "sprite inside canvas")
            end
        end)
    end)

    register("console, hotbar and badge land on the layout rectangles", function()
        withLove(function(_, calls)
            GameHUD.draw({world = makeWorld(1), gameState = "playing"})
            local panelFound, hotbarCells = false, 0
            for _, draw in ipairs(calls.draws) do
                if draw.path == "assets/ui/belt.png"
                    and draw.x == Layout.CONSOLE.x and draw.y == Layout.CONSOLE.y then
                    panelFound = true
                end
                if draw.path == "assets/ui/cell.png" then
                    for index = 1, 8 do
                        local slot = Layout.hotbarSlot(index)
                        if draw.x == slot.x and draw.y == slot.y then
                            hotbarCells = hotbarCells + 1
                        end
                    end
                end
            end
            assertTrue(panelFound, "console panel must be drawn at Layout.CONSOLE")
            assertTrue(hotbarCells == 8, "all eight sword wells must be drawn at the layout slots")
        end)
    end)

    register("sliced artwork keeps its aspect and both fixed plates fit their hit bounds", function()
        withLove(function(_, calls)
            local world = makeWorld(1)
            GameHUD.draw({world = world, gameState = "playing", visibleBoss = {id = 2}})
            local modal = CharacterModal.create()
            modal:open()
            modal:draw({world = world})
            local fixed = {["assets/ui/binding.png"] = Layout.DOCK}
            local edge = Layout.CONSOLE.x
            for _, draw in ipairs(calls.draws) do
                assertTrue(draw.sx == draw.sy, draw.path .. " art must not stretch")
                if draw.path == "assets/ui/belt.png" then
                    assertTrue(draw.x == edge and draw.y == Layout.CONSOLE.y)
                    assertTrue(draw.quad.h * draw.sy == Layout.CONSOLE.h)
                    edge = edge + draw.quad.w * draw.sx
                end
                local box = fixed[draw.path]
                if box then
                    local size = IMAGE_SIZES[draw.path]
                    assertTrue(draw.x == box.x and draw.y == box.y
                        and size[1] * draw.sx == box.w and size[2] * draw.sy == box.h, draw.path)
                    fixed[draw.path] = nil
                end
            end
            assertTrue(not next(fixed) and edge == Layout.CONSOLE.x + Layout.CONSOLE.w,
                "the binding and all three belt slices cover their hit bounds")
        end)
    end)

    register("story targets own their whole hit area, separate from each other and the map pins", function()
        local storyLayout = require("src.ui.story_layout")
        for kind, count in pairs({intro = 1, dialogue = 2, inspect = 3, selection = 3, map = 4,
                note = 2, ending = 2, journal = 1}) do
            local panel = {kind = kind, choices = {}}
            local game = {story = {panel = panel}}
            local ids = {"village", "convoy", "forest", "church"}
            for i = 1, count do panel.choices[i] = {destination = ids[i]} end
            local controls = storyLayout.controls(game)
            for key, box in pairs(controls) do
                assertTrue(box.x >= 0 and box.y >= 0 and box.x + box.w <= Layout.W and box.y + box.h <= Layout.H)
                for other, b in pairs(controls) do
                    assertTrue(key == other or box.x + box.w <= b.x or b.x + b.w <= box.x
                        or box.y + box.h <= b.y or b.y + b.h <= box.y, kind .. " control overlap")
                end
                local hit, index = storyLayout.hitTest(game, storyLayout.target(game, key))
                assertTrue((index or hit) == key, kind .. " hit mismatch")
            end
            if kind == "map" then
                for i, id in ipairs(ids) do
                    local pin = storyLayout.nodes[id]
                    local hit, index = storyLayout.hitTest(game, pin.x + pin.w / 2, pin.y + pin.h / 2)
                    assertTrue(hit == "choice" and index == i)
                end
            end
        end
    end)

    register("hotkey numbers are drawn above the wells, never over an icon", function()
        withLove(function(_, calls)
            GameHUD.draw({world = makeWorld(1), gameState = "playing"})
            local numbers = 0
            for _, print in ipairs(calls.prints) do
                if print.text:match("^[1-7]$") then
                    numbers = numbers + 1
                    assertTrue(print.y < Layout.HOTBAR.y,
                        "hotkey number must sit in the label strip above the well")
                end
            end
            assertTrue(numbers >= 7, "seven hotkey numbers must be drawn")
        end)
    end)

    register("icons are drawn at the native 2x art scale", function()
        withLove(function(_, calls)
            GameHUD.draw({world = makeWorld(1), gameState = "playing"})
            local icons = 0
            for _, draw in ipairs(calls.draws) do
                if type(draw.path) == "string" and draw.path:find("assets/icons/", 1, true) then
                    icons = icons + 1
                    assertTrue(draw.sx == 2 and draw.sy == 2,
                        draw.path .. " must be drawn at 2x, got " .. tostring(draw.sx))
                end
            end
            assertTrue(icons >= 7, "skill icons must be drawn")
        end)
    end)

    register("no HUD text is smaller than 20 px", function()
        withLove(function(_, calls)
            GameHUD.draw({world = makeWorld(1), gameState = "playing"})
            for _, size in ipairs(calls.fonts) do
                assertTrue(size >= 20, "font size " .. tostring(size) .. " is below the 20 px floor")
            end
        end)
    end)

    register("the boss banner only appears for a visible boss", function()
        withLove(function(_, calls)
            GameHUD.draw({world = makeWorld(1), gameState = "playing"})
            for _, print in ipairs(calls.prints) do
                assertTrue(print.text ~= "狂怒蓝狼", "no boss banner without a visible boss")
            end
            local before = #calls.prints
            GameHUD.draw({world = makeWorld(1, {prototypeId = "mad_blue_wolf",
                    displayName = "狂怒蓝狼", bossEmblem = "boss"}),
                gameState = "playing",
                visibleBoss = {id = 2, name = "狂怒蓝狼"}})
            local found, wolfInsignia = false, false
            for index = before + 1, #calls.prints do
                if calls.prints[index].text == "狂怒蓝狼" then found = true end
            end
            for _, path in ipairs(calls.images) do
                if path == "assets/ui/insignia_wolf.png" then wolfInsignia = true end
            end
            assertTrue(found, "boss banner must show the canonical boss name")
            assertTrue(wolfInsignia, "the explicit story wolf marker enables its insignia")
        end)
    end)

    register("non-wolf bosses use their own HUD name and never borrow the wolf insignia", function()
        withLove(function(_, calls)
            GameHUD.draw({
                world = makeWorld(1, {prototypeId = "hill_troll", displayName = "山地巨人", isBoss = true}),
                gameState = "playing", visibleBoss = {id = 2, name = "山地巨人"},
            })
            local found, wolfInsignia = false, false
            for _, print in ipairs(calls.prints) do
                if print.text == "山地巨人" then found = true end
                assertTrue(print.text ~= "狂怒蓝狼", "non-wolf boss must not inherit the wolf label")
            end
            for _, path in ipairs(calls.images) do
                if path == "assets/ui/insignia_wolf.png" then wolfInsignia = true end
            end
            assertTrue(found, "HUD must display the actual boss actor")
            assertTrue(not wolfInsignia, "only the story wolf may use wolf-specific art")
        end)
    end)

    register("no removed ornamental frame asset is ever loaded", function()
        withLove(function(_, calls)
            GameHUD.draw({world = makeWorld(1), gameState = "playing"})
            for _, path in ipairs(calls.images) do
                assertTrue(not path:find("main_frame") and not path:find("gear_frame")
                    and not path:find("status_bar") and not path:find("button_")
                    and not path:find("end_banner") and not path:find("medieval_frame"),
                    "removed frame asset loaded: " .. path)
            end
        end)
    end)
end
