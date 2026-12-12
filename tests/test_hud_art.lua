-- HUD art contract for the fixed 2560x1440 composition, checked through a
-- recording graphics double: nothing is swallowed, every drawn primitive stays
-- on the canvas, and the art lands on the layout rectangles at native scale.
local GameHUD = require("src.ui.game_hud")
local Layout = require("src.ui.layout_2k")
local Skin = require("src.ui.skin")

local function assertTrue(value, message)
    if not value then error(message or "expected true", 2) end
end

local IMAGE_SIZES = {
    ["assets/ui/panel_9slice.png"] = {12, 12},
    ["assets/ui/plate_soft.png"] = {64, 64},
    ["assets/ui/cell.png"] = {36, 36},
    ["assets/ui/socket.png"] = {36, 36},
    ["assets/ui/tex_slate.png"] = {64, 64},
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
            local turn, slate
            for _, call in ipairs(calls.prints) do
                if call.text == "回合 19" then turn = true end
            end
            for _, draw in ipairs(calls.draws) do
                if draw.path == "assets/ui/tex_slate.png" then slate = true end
            end
            assertTrue(turn and slate, "read the live turn and draw the generated slate")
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
                if draw.path == "assets/ui/panel_9slice.png"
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
