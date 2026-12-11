-- HUD art placement: the HUD wraps its whole draw in pcall, so a drawing bug
-- silently blanks the HUD instead of failing. These tests draw the real HUD
-- through a recording graphics double and assert both that nothing was
-- swallowed and that art, fills and text land inside the real frame interiors.
local GameHUD = require("src.ui.game_hud")
local Skin = require("src.ui.skin")

local IMAGE_SIZES = {
    ["assets/ui/main_frame.png"] = {215, 140},
    ["assets/ui/end_banner.png"] = {217, 57},
    ["assets/ui/status_bar.png"] = {217, 23},
    ["assets/ui/gear_frame.png"] = {101, 62},
    ["assets/ui/button_a.png"] = {46, 36},
    ["assets/ui/button_d.png"] = {45, 36},
    ["assets/icons/skill_basic_attack.png"] = {64, 64},
    ["assets/icons/skill_step_slash.png"] = {64, 64},
    ["assets/icons/skill_heavy_cleave.png"] = {64, 64},
    ["assets/icons/skill_gs_stance.png"] = {64, 64},
    ["assets/icons/skill_wolf_leap.png"] = {64, 64},
    ["assets/icons/skill_brutal_training.png"] = {64, 64},
    ["assets/icons/status_bleed.png"] = {32, 32},
    ["assets/icons/status_stun.png"] = {32, 32},
    ["assets/icons/status_confused.png"] = {32, 32},
    ["assets/icons/status_stance.png"] = {32, 32},
}

local function assertTrue(value, message)
    if not value then error(message or "expected true", 2) end
end

local function assertNear(actual, expected, message, epsilon)
    epsilon = epsilon or 0.00001
    if type(actual) ~= "number" or math.abs(actual - expected) > epsilon then
        error((message or "values differ") .. ": expected " .. tostring(expected)
            .. ", got " .. tostring(actual), 2)
    end
end

local function makeGraphics(width, height)
    local graphics = {
        drawCalls = {}, rectangles = {}, prints = {}, printfs = {},
        currentColor = {1, 1, 1, 1}, width = width, height = height, scissor = nil,
    }
    function graphics.getWidth() return graphics.width end
    function graphics.getHeight() return graphics.height end
    function graphics.getDimensions() return graphics.width, graphics.height end
    function graphics.setColor(r, g, b, a) graphics.currentColor = {r, g, b, a} end
    function graphics.getColor()
        local c = graphics.currentColor
        return c[1], c[2], c[3], c[4]
    end
    function graphics.push() end
    function graphics.pop() end
    function graphics.setScissor(x, y, w, h) graphics.scissor = x and {x, y, w, h} or nil end
    function graphics.line() end
    function graphics.setLineWidth() end
    function graphics.newImage(path)
        local size = IMAGE_SIZES[path]
        if not size then error("unexpected image path: " .. tostring(path)) end
        local image = {path = path, width = size[1], height = size[2]}
        function image.getDimensions(self) return self.width, self.height end
        function image.getWidth(self) return self.width end
        function image.getHeight(self) return self.height end
        function image.setFilter() end
        function image.setWrap() end
        return image
    end
    function graphics.newQuad(x, y, w, h, sw, sh)
        return {x = x, y = y, width = w, height = h, textureWidth = sw, textureHeight = sh}
    end
    function graphics.draw(image, ...)
        local args = {...}
        local call = {image = image, color = {
            graphics.currentColor[1], graphics.currentColor[2],
            graphics.currentColor[3], graphics.currentColor[4],
        }}
        if type(args[1]) == "table" then
            call.quad = args[1]
            call.x, call.y, call.rotation = args[2], args[3], args[4]
            call.scaleX, call.scaleY = args[5], args[6]
        else
            call.x, call.y, call.rotation = args[1], args[2], args[3]
            call.scaleX, call.scaleY = args[4], args[5]
        end
        graphics.drawCalls[#graphics.drawCalls + 1] = call
    end
    function graphics.rectangle(mode, x, y, w, h)
        graphics.rectangles[#graphics.rectangles + 1] = {
            mode = mode, x = x, y = y, width = w, height = h,
            color = {graphics.currentColor[1], graphics.currentColor[2],
                graphics.currentColor[3], graphics.currentColor[4]},
        }
    end
    function graphics.setFont(font) graphics.currentFont = font end
    function graphics.getFont() return graphics.currentFont end
    function graphics.newFont(pathOrSize, maybeSize)
        local size = type(maybeSize) == "number" and maybeSize or pathOrSize
        if type(size) ~= "number" then size = 12 end
        local font = {size = size}
        function font.getWidth(_, text) return #tostring(text) * font.size * 0.5 end
        function font.getHeight() return font.size end
        function font.getWrap(_, text, wrapWidth) return wrapWidth, {text} end
        return font
    end
    function graphics.print(text, x, y)
        graphics.prints[#graphics.prints + 1] = {text = tostring(text), x = x, y = y}
    end
    function graphics.printf(text, x, y, width, align)
        graphics.printfs[#graphics.printfs + 1] = {
            text = tostring(text), x = x, y = y, width = width, align = align,
            fontSize = graphics.currentFont and graphics.currentFont.size or 12,
        }
    end
    return graphics
end

local function withLove(graphics, callback)
    local previous = rawget(_G, "love")
    _G.love = {graphics = graphics}
    local ok, err = xpcall(callback, debug.traceback)
    _G.love = previous
    if not ok then error(err, 0) end
end

local function makeWorld(buffs, bossBuffs)
    return {
        getComponent = function(_, id, name)
            if name == "Player" then
                return {level = 3, attributePoints = 1, skillPoints = 2}
            end
            if name == "Stats" then
                return {current = {hp = 80, energy = 40}, max = {hp = 100, energy = 50}}
            end
            if name == "Ability" then
                return {
                    abilities = {basic_attack = true, gs_step_slash = true},
                    hotbar = {"basic_attack", "gs_step_slash", "gs_heavy_cleave",
                        "gs_stance", "gs_wolf_leap"},
                    cooldowns = {},
                }
            end
            if name == "Buffs" then
                if id == 7 then return bossBuffs end
                return buffs
            end
            if name == "Actor" then return {isBoss = id == 7} end
            return nil
        end,
        query = function() return {{id = 1}} end,
    }
end

local function makeGame(world, state, feedback)
    return {
        world = world,
        gameState = state,
        getPlayerId = function() return 1 end,
        combatFeedback = feedback,
        enemiesKilled = 4,
        turnCount = 21,
    }
end

local function inside(rect, x, y, w, h, tolerance)
    tolerance = tolerance or 0.5
    return rect.x >= x - tolerance and rect.y >= y - tolerance
        and rect.x + rect.width <= x + w + tolerance
        and rect.y + rect.height <= y + h + tolerance
end

local function drawsOf(graphics, path)
    local found = {}
    for _, call in ipairs(graphics.drawCalls) do
        if call.image and call.image.path == path then found[#found + 1] = call end
    end
    return found
end

local function textsOf(graphics)
    local all = {}
    for _, entry in ipairs(graphics.prints) do all[#all + 1] = entry end
    for _, entry in ipairs(graphics.printfs) do all[#all + 1] = entry end
    return all
end

return function(register)
    register("HUD draws every state without swallowing an error", function()
        local states = {
            {name = "bare", buffs = nil, state = nil, feedback = nil, boss = false},
            {name = "buffs", buffs = {activeBuffs = {stunned = {duration = 2}}},
                state = nil, feedback = nil, boss = false},
            {name = "log", buffs = nil, state = nil,
                feedback = {getLog = function() return {{text = "命中"}} end}, boss = false},
            {name = "boss", buffs = nil, state = nil, feedback = nil, boss = true},
            {name = "victory", buffs = nil, state = "victory", feedback = nil, boss = false},
            {name = "gameover", buffs = nil, state = "gameover", feedback = nil, boss = false},
        }
        for _, case in ipairs(states) do
            local graphics = makeGraphics(2560, 1440)
            withLove(graphics, function()
                local world = makeWorld(case.buffs, {activeBuffs = {bleeding = {duration = 2}}})
                local game = makeGame(world, case.state, case.feedback)
                assertTrue(GameHUD.draw(game), case.name .. " HUD draw returned false")
                if case.boss then
                    assertTrue(GameHUD.drawBossBar(world, {id = 7, isBoss = true}, "狂暴蓝狼"),
                        case.name .. " boss bar draw returned false")
                end
            end)
        end
    end)

    register("status art reaches mapped buff chips and text-only chips keep labels", function()
        local graphics = makeGraphics(2560, 1440)
        withLove(graphics, function()
            local buffs = {activeBuffs = {
                bleeding = {duration = 3},
                stunned = {duration = 2},
                confused = {duration = 1},
                gs_stance_buff = {duration = 4},
                shield = {duration = 5},
            }}
            local game = makeGame(makeWorld(buffs, nil), nil, nil)
            assertTrue(GameHUD.draw(game), "buff HUD draw returned false")
            for _, path in ipairs({
                "assets/icons/status_bleed.png",
                "assets/icons/status_stun.png",
                "assets/icons/status_confused.png",
                "assets/icons/status_stance.png",
            }) do
                assertTrue(#drawsOf(graphics, path) > 0, path .. " is drawn on its chip")
            end
            local joined = {}
            for _, entry in ipairs(textsOf(graphics)) do joined[#joined + 1] = entry.text end
            local all = table.concat(joined, "|")
            assertTrue(all:find("流血", 1, true) ~= nil, "bleeding chip keeps its label")
            assertTrue(all:find("眩晕", 1, true) ~= nil, "stunned chip keeps its label")
            assertTrue(all:find("困惑", 1, true) ~= nil, "confused chip keeps its label")
            assertTrue(all:find("护盾", 1, true) ~= nil, "shield chip keeps its text-only label")
            assertTrue(all:find("90", 1, true) ~= nil or all:find("3", 1, true) ~= nil,
                "chips keep their remaining duration")
            for _, entry in ipairs(graphics.printfs) do
                local needed = #entry.text * entry.fontSize * 0.5
                assertTrue(entry.width >= needed - 0.5,
                    "printed text fits its box: " .. entry.text .. " needs " .. tostring(needed)
                    .. " but has " .. tostring(entry.width))
            end
        end)
    end)

    register("status and skill icons draw at an exact power-of-two scale", function()
        local graphics = makeGraphics(2560, 1440)
        withLove(graphics, function()
            local buffs = {activeBuffs = {bleeding = {duration = 3}, stunned = {duration = 2}}}
            assertTrue(GameHUD.draw(makeGame(makeWorld(buffs, nil), nil, nil)),
                "HUD draw returned false")
            local icons = 0
            for _, call in ipairs(graphics.drawCalls) do
                local path = call.image and call.image.path or ""
                if path:find("assets/icons/", 1, true) == 1 then
                    icons = icons + 1
                    assertNear(call.scaleX, call.scaleY, path .. " keeps square pixels")
                    local allowed = false
                    for _, scale in ipairs({1, 0.5, 0.25, 0.125}) do
                        if math.abs(call.scaleX - scale) < 0.00001 then allowed = true end
                    end
                    assertTrue(allowed, path .. " draws at an exact decimation, got "
                        .. tostring(call.scaleX))
                end
            end
            assertTrue(icons >= 6, "hotbar skill icons and status icons are drawn")
        end)
    end)

    register("bar fills stay inside their frame rectangle", function()
        local graphics = makeGraphics(2560, 1440)
        withLove(graphics, function()
            assertTrue(GameHUD.draw(makeGame(makeWorld(nil, nil), nil, nil)),
                "HUD draw returned false")
            local layout = GameHUD.getLayoutBounds(2560, 1440)
            local bars = {
                {rect = layout.bar, color = {0.57, 0.18, 0.17}},
                {rect = layout.energyBar, color = {0.21, 0.39, 0.54}},
            }
            for _, bar in ipairs(bars) do
                local found = false
                for _, rect in ipairs(graphics.rectangles) do
                    local c = rect.color
                    if math.abs(c[1] - bar.color[1]) < 0.01
                        and math.abs(c[2] - bar.color[2]) < 0.01
                        and math.abs(c[3] - bar.color[3]) < 0.01 then
                        found = true
                        assertTrue(inside(rect, bar.rect.x, bar.rect.y,
                            bar.rect.width, bar.rect.height),
                            "bar fill stays inside its frame rectangle")
                        assertTrue(rect.height >= bar.rect.height * 0.5,
                            "bar fill keeps a usable height")
                    end
                end
                assertTrue(found, "bar fill is drawn")
            end
        end)
    end)

    register("boss name, statuses and health stay inside the banner interior", function()
        local graphics = makeGraphics(2560, 1440)
        withLove(graphics, function()
            local world = makeWorld(nil, {activeBuffs = {bleeding = {duration = 2}}})
            assertTrue(GameHUD.drawBossBar(world, {id = 7, isBoss = true}, "狂暴蓝狼"),
                "boss bar draw returned false")
            local bounds = GameHUD.getLayoutBounds(2560, 1440).boss
            local ix, iy, iw, ih = Skin.getFrameInterior("end_banner",
                bounds.x, bounds.y, bounds.width, bounds.height, bounds.scale)
            local nameFound = false
            for _, entry in ipairs(graphics.prints) do
                if entry.text:find("狂暴蓝狼", 1, true) then
                    nameFound = true
                    assertTrue(entry.x >= ix - 0.5 and entry.y >= iy - 0.5,
                        "boss name starts inside the banner interior")
                end
            end
            assertTrue(nameFound, "boss name is drawn")
            local barFound = false
            for _, rect in ipairs(graphics.rectangles) do
                local c = rect.color
                if math.abs(c[1] - 0.52) < 0.01 and math.abs(c[2] - 0.14) < 0.01 then
                    barFound = true
                    assertTrue(inside(rect, ix, iy, iw, ih),
                        "boss health stays inside the banner interior")
                end
            end
            assertTrue(barFound, "boss health bar is drawn")
            assertTrue(#drawsOf(graphics, "assets/icons/status_bleed.png") > 0,
                "boss status art is drawn")
        end)
    end)

    register("run end title and actions stay inside the frame interiors", function()
        for _, state in ipairs({"victory", "gameover"}) do
            local graphics = makeGraphics(2560, 1440)
            withLove(graphics, function()
                assertTrue(GameHUD.draw(makeGame(makeWorld(nil, nil), state, nil)),
                    state .. " draw returned false")
                local layout = GameHUD.getLayoutBounds(2560, 1440)
                local panel = layout.runEnd
                local x = (2560 - panel.width) / 2
                local y = (1440 - panel.height) / 2
                local ix, iy, iw, ih = Skin.getFrameInterior("main_frame",
                    x, y, panel.width, panel.height, panel.scale)
                local titleFound, actionFound = false, false
                for _, entry in ipairs(graphics.printfs) do
                    if entry.text:find("狂狼已败", 1, true) or entry.text:find("本次冒险结束", 1, true) then
                        titleFound = true
                        assertTrue(entry.x >= ix - 0.5 and entry.y >= iy - 0.5
                            and entry.x + entry.width <= ix + iw + 0.5,
                            state .. " title stays inside the panel interior")
                    end
                    if entry.text:find("[R]", 1, true) then
                        actionFound = true
                        assertTrue(entry.x >= ix - 0.5 and entry.y >= iy - 0.5
                            and entry.y <= iy + ih + 0.5
                            and entry.x + entry.width <= ix + iw + 0.5,
                            state .. " action hint stays inside the panel interior")
                    end
                end
                assertTrue(titleFound, state .. " title is drawn")
                assertTrue(actionFound, state .. " action hint is drawn")
            end)
        end
    end)
end
