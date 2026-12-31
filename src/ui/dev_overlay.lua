local Skin = require("src.ui.skin")
local Layout = require("src.ui.layout_2k")
local P, text = Skin.PAL, Skin.text
local ink, seal = {0.16, 0.11, 0.09}, {0.43, 0.14, 0.09}
local Overlay = {}

-- Read down the left leaf, then the right. Keep the last line clear of the
-- engraved scenery along the bottom of the journal.
local ROWS, HEIGHT = 8, 98
local SPREAD = ROWS * 2
local slots = {}
for i = 0, SPREAD - 1 do
    slots[i + 1] = {
        x = 422 + math.floor(i / ROWS) * 916, y = 254 + i % ROWS * HEIGHT,
        w = 800, h = HEIGHT,
    }
end
local back = {x = 1888, y = 1304, w = 256, h = 76}
local previous = {x = 410, y = 1304, w = 148, h = 76}
local following = {x = 662, y = 1304, w = 148, h = 76}

local function drawRow(g, box, entry, selected)
    local x, w = box.x + 60, box.w - 110
    local lines = Skin.wrap(entry.description, w, 23)
    local y = box.y + (lines[2] and 0 or 13)
    if selected then
        Skin.drawSoftPlate(box.x, box.y, box.w, box.h, 0.15)
        Skin.drawArt("dart", x - 40, y + 5, 1)
    end
    local title = Skin.fit(Skin.getFont(30), entry.title, w - 188)
    local group = Skin.fit(Skin.getFont(22), entry.group, 164)
    text(g, title, x, y + 6, w, 30, selected and seal or ink)
    text(g, group, x, y + 12, w, 22, seal, "right")
    text(g, lines[1], x, y + 42, w, 23, ink)
    if lines[2] then
        text(g, Skin.fit(Skin.getFont(23), table.concat(lines, "", 2), w), x, y + 69, w, 23, ink)
    end
end

local function drawButton(g, box, label, hovered)
    if hovered then Skin.drawArt("dart", box.x + 2, box.y + 22, 1) end
    text(g, label, box.x, box.y + 26, box.w, 24, hovered and P.focus or P.text, "center", true)
end

function Overlay.create(entries)
    local menu = {}
    local visible, selected, hover = false, 1, nil
    local pages = math.ceil(#entries / SPREAD)
    local function first()
        return selected - (selected - 1) % SPREAD
    end

    local function hit(x, y)
        if not x or not y then return end
        if Layout.inside(back, x, y) then return back end
        local start = first()
        if start > 1 and Layout.inside(previous, x, y) then return previous end
        if start + SPREAD <= #entries and Layout.inside(following, x, y) then return following end
        for i, box in ipairs(slots) do
            local index = start + i - 1
            if entries[index] and Layout.inside(box, x, y) then return index end
        end
    end

    function menu:open()
        visible = true
    end

    function menu:isOpen() return visible end

    function menu:close()
        visible, hover = false, nil
    end

    function menu:keypressed(key)
        if not visible then return end
        hover = nil
        if key == "escape" then self:close()
        elseif key == "return" or key == "enter" or key == "kpenter" then return entries[selected]
        elseif key == "up" or key == "w" then selected = selected - 1
        elseif key == "down" or key == "s" then selected = selected + 1
        elseif (key == "left" or key == "a") and entries[selected - ROWS] then selected = selected - ROWS
        elseif (key == "right" or key == "d") and entries[selected + ROWS] then selected = selected + ROWS
        elseif key == "home" then selected = 1
        elseif key == "end" then selected = #entries
        elseif key == "pageup" and first() > 1 then selected = selected - SPREAD
        elseif key == "pagedown" and first() + SPREAD <= #entries then selected = selected + SPREAD end
        selected = math.max(1, math.min(selected, #entries))
    end

    function menu:mousemoved(x, y)
        if not visible then return end
        hover = hit(x, y)
        if type(hover) == "number" then selected = hover end
    end

    function menu:mousepressed(x, y, button)
        if not visible or button ~= 1 then return end
        self:mousemoved(x, y)
        if hover == back then self:close()
        elseif hover == previous then self:keypressed("pageup")
        elseif hover == following then self:keypressed("pagedown")
        elseif hover then return entries[selected] end
    end

    function menu:wheelmoved(_, y)
        if y > 0 then self:keypressed("pageup")
        elseif y < 0 then self:keypressed("pagedown") end
    end

    function menu:draw()
        if not visible then return end
        local g = love.graphics
        g.push("all")
        g.setColor(P.void[1], P.void[2], P.void[3], 0.90)
        g.rectangle("fill", 0, 0, Layout.W, Layout.H)
        if not Skin.drawArt("journal", 320, 54) then
            g.setColor(0.88, 0.77, 0.59)
            g.rectangle("fill", 352, 96, 1856, 1090)
        end
        text(g, "场景目录", 478, 150, 400, 46, ink)
        text(g, "共 " .. #entries .. " 个场景", 866, 168, 306, 24, seal, "right")
        Skin.drawArt("pine", 466, 192, 1, 0.88, ink)
        text(g, "跳转会替换本局进度", 1398, 164, 380, 27, seal)
        text(g, "仅查看或关闭目录不影响进度", 1760, 168, 328, 23, ink, "right")
        Skin.drawArt("sprig", 1388, 206, 1, 0.88, ink)
        local start = first()
        for i, box in ipairs(slots) do
            local index = start + i - 1
            if not entries[index] then break end
            drawRow(g, box, entries[index], index == selected)
        end
        if pages > 1 then
            if start > 1 then drawButton(g, previous, "上一页", hover == previous) end
            if start + SPREAD <= #entries then drawButton(g, following, "下一页", hover == following) end
            text(g, math.ceil(selected / SPREAD) .. " / " .. pages, 558, 1330, 104, 24, P.brassHi, "center")
        end
        text(g, "方向键 / W A S D 选择场景　　Enter 或单击跳转", 820, 1330, 920, 24, P.text, "center", true)
        drawButton(g, back, "Esc / F1  关闭", hover == back)
        g.pop()
    end

    return menu
end

return Overlay
