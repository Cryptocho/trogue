-- HUD art contract for the fixed 2560x1440 composition, checked through a
-- recording graphics double: nothing is swallowed, every drawn primitive stays
-- on the canvas, and the art lands on the layout rectangles at native scale.
local GameHUD = require("src.ui.game_hud")
local Layout = require("src.ui.layout_2k")
local Skin = require("src.ui.skin")
local Viewport = require("src.ui.viewport")
local CharacterModal = require("src.ui.character_modal")
local Names = require("src.ui.names")
local Coordinates = require("src.core.coordinates")
local RenderSystem = require("src.systems.render")

local function assertTrue(value, message)
    if not value then error(message or "expected true", 2) end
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
    ["assets/ui/insignia_wolf.png"] = {32, 32},
    ["assets/ui/lock.png"] = {16, 16},
    ["assets/ui/victory.png"] = {416, 116},
    ["assets/ui/gameover.png"] = {416, 116},
    ["assets/icons/skill_basic_attack.png"] = {32, 32},
    ["assets/icons/skill_step_slash.png"] = {32, 32},
    ["assets/icons/skill_heavy_cleave.png"] = {32, 32},
    ["assets/icons/skill_gs_stance.png"] = {32, 32},
    ["assets/icons/skill_wolf_leap.png"] = {32, 32},
    ["assets/icons/skill_brutal_training.png"] = {32, 32},
    ["assets/icons/status_bleed.png"] = {32, 32},
    ["assets/icons/status_stun.png"] = {32, 32},
    ["assets/icons/status_confused.png"] = {32, 32},
    ["assets/icons/status_shield.png"] = {32, 32},
    ["assets/icons/status_burning.png"] = {32, 32},
    ["assets/icons/status_strength.png"] = {32, 32},
    ["assets/icons/status_passive_strength.png"] = {32, 32},
    ["assets/icons/status_stance.png"] = {32, 32},
    ["assets/icons/status_stance_heavy.png"] = {32, 32},
    ["assets/icons/status_stance_light.png"] = {32, 32},
    ["assets/icons/status_brutal_training.png"] = {32, 32},
}
for _, filename in pairs(GameHUD.BUFF_ICONS) do
    IMAGE_SIZES["assets/icons/overhead/" .. filename] = {16, 16}
end

local function makeGraphics(width, height)
    local calls = {draws = {}, rects = {}, prints = {}, fonts = {}, images = {}, colors = {}}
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
        line = function() end,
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
                sx = sx or 1, sy = sy or 1}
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

local function makeWorld(playerId)
    local components = {
        Player = {level = 2, attributePoints = 1, skillPoints = 1, turnCount = 7},
        Stats = {current = {hp = 61, energy = 32}, max = {hp = 100, energy = 50}},
        Ability = {abilities = {basic_attack = true, gs_step_slash = true},
            hotbar = {"basic_attack", "gs_step_slash", "gs_heavy_cleave", "gs_stance", "gs_wolf_leap"},
            skillPoints = 1},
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
        getComponent = function(_, id, name) return components[name] end,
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
            assertTrue(printed["+8"] and printed["常驻"], "overflow and passive durations")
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
            GameHUD.create():draw({world = makeWorld(1), gameState = "playing"})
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
                    for index = 1, 5 do
                        local slot = Layout.hotbarSlot(index)
                        if draw.x == slot.x and draw.y == slot.y then
                            hotbarCells = hotbarCells + 1
                        end
                    end
                end
            end
            assertTrue(panelFound, "console panel must be drawn at Layout.CONSOLE")
            assertTrue(hotbarCells >= 5, "five hotbar wells must be drawn at the layout slots")
        end)
    end)

    register("sliced artwork keeps its aspect and both fixed plates fit their hit bounds", function()
        withLove(function(_, calls)
            local world = makeWorld(1)
            GameHUD.draw({world = world, gameState = "playing", visibleBoss = {id = 2}})
            local modal = CharacterModal.create()
            modal:open()
            modal:draw({world = world})
            local fixed = {["assets/ui/belt.png"] = Layout.CONSOLE, ["assets/ui/binding.png"] = Layout.DOCK}
            for _, draw in ipairs(calls.draws) do
                assertTrue(draw.sx == draw.sy, draw.path .. " art must not stretch")
                local box = fixed[draw.path]
                if box then
                    local size = IMAGE_SIZES[draw.path]
                    assertTrue(draw.x == box.x and draw.y == box.y
                        and size[1] * draw.sx == box.w and size[2] * draw.sy == box.h, draw.path)
                    fixed[draw.path] = nil
                end
            end
            assertTrue(not next(fixed), "both plates are exercised")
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
                if print.text == "1" or print.text == "2" or print.text == "3"
                    or print.text == "4" or print.text == "5" then
                    numbers = numbers + 1
                    assertTrue(print.y < Layout.HOTBAR.y,
                        "hotkey number must sit in the label strip above the well")
                end
            end
            assertTrue(numbers >= 5, "five hotkey numbers must be drawn")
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
            assertTrue(icons >= 5, "skill icons must be drawn")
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
            GameHUD.draw({world = makeWorld(1), gameState = "playing",
                visibleBoss = {id = 2, name = "The Mad Blue Wolf"}})
            local found = false
            for index = before + 1, #calls.prints do
                if calls.prints[index].text == "狂怒蓝狼" then found = true end
            end
            assertTrue(found, "boss banner must show the canonical boss name")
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
