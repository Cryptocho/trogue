-- One 2560×1440 stage. The cut plates have their own native dimensions;
-- only unadorned ink, leather and well interiors can repeat.
local Skin = {}

Skin.UI_ART = 2

Skin.PAL = {
    void = {10, 12, 17},
    voidHi = {15, 18, 25},
    outline = {8, 9, 11},
    brassHi = {232, 190, 124},
    focus = {255, 220, 137},
    text = {246, 237, 218},
    textDim = {176, 177, 184},
    hp = {168, 50, 46},
    hpBg = {42, 21, 22},
    mp = {47, 110, 168},
    danger = {224, 86, 74},
    good = {111, 191, 115},
    info = {127, 178, 217},
    plate = {12, 15, 19},
}

-- Normalize once for LÖVE 11's 0–1 colour API.
for _, c in pairs(Skin.PAL) do
    for i = 1, 3 do c[i] = c[i] / 255 end
end

local FONT_PATH = "assets/fonts/NotoSansCJKsc-Regular.otf"

-- The serif is a subset for display text. Keep full CJK coverage for new names.
local DISPLAY_FONT = "assets/ui/NotoSerifCJKsc-SemiBold.otf"
local paths = {
    boss = "assets/ui/insignia_wolf.png",
    satchel = "assets/ui/insignia_satchel.png",
    texVoid = "assets/ui/tex_void.png",
    oak_search = "assets/story/oak_search.png",
}

local imageCache = {}
local fontCache = {}

local function finite(value)
    return type(value) == "number"
        and value == value and value ~= math.huge and value ~= -math.huge
end

local function graphicsApi()
    local runtimeLove = rawget(_G, "love")
    if type(runtimeLove) ~= "table" or type(runtimeLove.graphics) ~= "table" then
        return nil
    end
    return runtimeLove.graphics
end

local function loadImage(graphics, name)
    local cached = imageCache[name]
    if cached ~= nil then return cached end
    local path = paths[name] or "assets/ui/" .. name .. ".png"
    local ok, image = pcall(graphics.newImage, path)
    if not ok or not image then
        imageCache[name] = false
        return false
    end
    if image.setFilter then image:setFilter("nearest", "nearest") end
    if name == "texVoid" and image.setWrap then image:setWrap("repeat", "repeat") end
    local w, h = image:getDimensions()
    local entry = {image = image, width = w, height = h, quads = {}}
    imageCache[name] = entry
    return entry
end

local function withGraphicsState(graphics, callback)
    graphics.push("all")
    local ok, err = pcall(callback)
    graphics.pop()
    if not ok then error(err, 0) end
    return true
end

-- Cache the cropped last repeat as well as the full patches. Never change
-- the caller's scissor: it already clips the fitted physical viewport.
local function crop(g, art, x, y, u, v, w, h, scale)
    local key = table.concat({u, v, w, h}, ":")
    local quad = art.quads[key]
    if not quad then
        quad = g.newQuad(u, v, w, h, art.width, art.height)
        art.quads[key] = quad
    end
    g.draw(art.image, quad, x, y, 0, scale, scale)
end

local function tiled(g, art, x, y, width, height, insetX, insetY, scale)
    local l, t = insetX * scale, insetY * scale
    local endX, endY = x + width - l, y + height - t
    local u2, v2 = art.width - insetX, art.height - insetY
    local dx, dy = (u2 - insetX) * scale, (v2 - insetY) * scale
    if width < 2*l or height < 2*t or dx <= 0 or dy <= 0 then return false end
    local function row(py, v, h)
        crop(g, art, x, py, 0, v, insetX, h, scale)
        for px = x + l, endX - 1, dx do
            crop(g, art, px, py, insetX, v, math.min(dx, endX - px) / scale, h, scale)
        end
        crop(g, art, endX, py, u2, v, insetX, h, scale)
    end
    row(y, 0, insetY)
    for py = y + t, endY - 1, dy do
        row(py, insetY, math.min(dy, endY - py) / scale)
    end
    row(endY, v2, insetY)
    return true
end

local function fallback(g, x, y, w, h, alpha)
    local c = Skin.PAL.plate
    g.setColor(c[1], c[2], c[3], alpha or 1)
    g.rectangle("fill", x, y, w, h)
end

-- Tight ink marks for names, dry-brush washes for the longer marginalia.
function Skin.drawSoftPlate(x, y, w, h, alpha)
    local g = graphicsApi()
    if not g or w <= 0 or h <= 0 then return false end
    local small = h < 100
    local art = loadImage(g, small and "swipe" or "wash")
    local scale = w >= 300 and h >= 80 and 2 or 1
    return withGraphicsState(g, function()
        g.setColor(1, 1, 1, alpha or 1)
        if art and tiled(g, art, x, y, w, h, small and 28 or 44, small and 10 or 22, scale) then return end
        fallback(g, x, y, w, h, alpha)
    end)
end

local function well(name, x, y, w, h)
    local g = graphicsApi()
    if not g or w <= 0 or h <= 0 then return false end
    local art = loadImage(g, name)
    return withGraphicsState(g, function()
        g.setColor(1, 1, 1, 1)
        if art and art.width == 36 and art.height == 36 then
            if w == 72 and h == 72 then
                g.draw(art.image, x, y, 0, 2, 2)
                return
            end
            if tiled(g, art, x, y, w, h, 5, 5, 2) then return end
        end
        fallback(g, x, y, w, h)
    end)
end

function Skin.drawCell(x, y, width, height)
    return well("cell", x, y, width, height or width)
end

function Skin.drawSocket(x, y, size)
    return well("socket", x, y, size, size)
end

-- Extend only the plain leather between the two end caps.
function Skin.drawBelt(box)
    local g = graphicsApi()
    local art = loadImage(g, "belt")
    if not art then return Skin.drawSoftPlate(box.x, box.y, box.w, box.h) end
    g.setColor(1, 1, 1, 1)
    local middle = art.width / 2
    local scale = Skin.UI_ART
    local extra = box.w / scale - art.width
    crop(g, art, box.x, box.y, 0, 0, middle, art.height, scale)
    crop(g, art, box.x + middle * scale, box.y, middle - extra, 0, extra, art.height, scale)
    crop(g, art, box.x + (middle + extra) * scale, box.y, middle, 0, middle, art.height, scale)
end

-- ---------------------------------------------------------------- textures
function Skin.drawTexture(name, x, y, w, h, alpha)
    if not finite(x) or not finite(y) or not finite(w) or not finite(h)
        or w <= 0 or h <= 0 then
        return false
    end
    local graphics = graphicsApi()
    if not graphics then return false end
    local asset = loadImage(graphics, name)
    if not asset then return false end
    local dimsOk, iw, ih = pcall(asset.image.getDimensions, asset.image)
    if not dimsOk or not finite(iw) or not finite(ih) or iw <= 0 or ih <= 0 then return false end
    return withGraphicsState(graphics, function()
        local quadOk, quad = pcall(graphics.newQuad, 0, 0, w / Skin.UI_ART, h / Skin.UI_ART, iw, ih)
        if not quadOk or quad == nil then return end
        graphics.setColor(1, 1, 1, finite(alpha) and alpha or 1)
        graphics.draw(asset.image, quad, x, y, 0, Skin.UI_ART, Skin.UI_ART)
    end)
end

-- The empty part of the enamel track is a muted print of the same art.
function Skin.drawMeter(name, x, y, amount)
    local g = graphicsApi()
    local art = loadImage(g, name)
    if not art then return false end
    g.setColor(0.36, 0.36, 0.40, 1)
    g.draw(art.image, x, y, 0, 2, 2)
    if amount > 0 then
        g.setColor(1, 1, 1, 1)
        crop(g, art, x, y, 0, 0, amount / 2, art.height, 2)
    end
    return true
end

-- Fixed-size illustrations. Never scale an engraving to fit another panel.
function Skin.drawArt(name, x, y, scale, alpha, tint)
    local graphics = graphicsApi()
    if not graphics then return false end
    local asset = loadImage(graphics, name)
    if not asset then return false end
    scale = scale or Skin.UI_ART
    if tint then graphics.setColor(tint[1], tint[2], tint[3], alpha or 1)
    else graphics.setColor(1, 1, 1, alpha or 1) end
    graphics.draw(asset.image, x, y, 0, scale, scale)
    return true
end

-- The binding has three laces on the left and a bookmark on the right.
-- Keep all lettering on the hide between them.
function Skin.drawBinding(dock, title, summary)
    local g = graphicsApi()
    if not Skin.drawArt("binding", dock.x, dock.y) then fallback(g, dock.x, dock.y, dock.w, dock.h) end
    local x, y = dock.x + 70, dock.y + 38
    Skin.drawArt("vermilion", x - 24, y + 1, 1, 0.72)
    Skin.text(g, title, x, y, 280, 34, Skin.PAL.text, "left", true)
    Skin.text(g, summary, x + 300, y + 7, 396, 23, Skin.PAL.brassHi, "right")
    Skin.drawArt("sprig", x + 142, dock.y + 1224, 1, 0.72)
end

function Skin.icon(filename, x, y, scale, alpha)
    local graphics = graphicsApi()
    if not graphics or not filename then return false end
    local key = "icon:" .. filename
    paths[key] = paths[key] or "assets/icons/" .. filename
    local asset = loadImage(graphics, key)
    if not asset then return false end
    graphics.setColor(1, 1, 1, alpha or 1)
    graphics.draw(asset.image, math.floor(x), math.floor(y), 0, scale or 2, scale or 2)
    return true
end

-- The line box is one em high. Noto CJK's ascent/descent includes leading;
-- centre that leading about the line and snap both axes to screen pixels.
function Skin.text(graphics, value, x, y, width, size, color, align, shadow)
    local f = Skin.getFont(size)
    if not f then return end
    graphics.setFont(f)
    value = tostring(value)
    if align == "center" then x = x + (width - f:getWidth(value)) / 2
    elseif align == "right" then x = x + width - f:getWidth(value) end
    -- Noto CJK's visual centre sits slightly below its metric midpoint.
    x = math.floor(x + 0.5)
    y = math.floor(y + (size - f:getHeight()) / 2 - 1.5)
    if shadow then
        graphics.setColor(0.02, 0.03, 0.04, 0.86)
        graphics.print(value, x + 2, y + 2)
    end
    graphics.setColor(color[1], color[2], color[3], color[4] or 1)
    graphics.print(value, x, y)
end

function Skin.fit(f, text, width)
    if not f or f:getWidth(text) <= width then return text end
    local line = ""
    for char in text:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
        if f:getWidth(line .. char .. "…") > width then break end
        line = line .. char
    end
    return line .. "…"
end

-- Noto's CJK text does not have word spaces. Wrap on actual glyph widths,
-- keeping a closing punctuation mark and its preceding character together.
-- Prefer a clause boundary in the latter half of the line. In particular,
-- don't leave one or two characters of a time unit on an isolated line.
function Skin.wrap(s, w, size)
    local font, result = Skin.getFont(size), {}
    local closing = '，。！？、；：”’）】》'
    for chunk in (s .. '\n'):gmatch('(.-)\n') do
        local line, last, boundary = '', '', nil
        for char in chunk:gmatch('[%z\1-\127\194-\244][\128-\191]*') do
            if line ~= '' and font:getWidth(line .. char) > w then
                local cut = boundary or #line
                if closing:find(char, 1, true) then cut = math.min(cut, #line - #last) end
                if char:match('[%d%%]') then
                    local number = line:match('[+%-]?%d+%.?%d*$')
                    if number then cut = math.min(cut, #line - #number) end
                end
                result[#result + 1] = line:sub(1, cut)
                line, boundary = line:sub(cut + 1), nil
            end
            if char ~= ' ' or line ~= '' then line, last = line .. char, char end
            if closing:find(char, 1, true) and font:getWidth(line) >= w * 0.5 then
                boundary = #line
            end
        end
        result[#result + 1] = line
    end
    return result
end

-- ---------------------------------------------------------------- rings
local function drawRing(graphics, x, y, size, thickness, height)
    height = height or size
    graphics.rectangle("fill", x, y, size, thickness)
    graphics.rectangle("fill", x, y + height - thickness, size, thickness)
    graphics.rectangle("fill", x, y + thickness, thickness, height - thickness * 2)
    graphics.rectangle("fill", x + size - thickness, y + thickness, thickness, height - thickness * 2)
end

-- kind: "cursor" (keyboard selection) | "hover" (mouse)
function Skin.drawFocusRing(x, y, size, kind, height)
    height = height or size
    if not finite(x) or not finite(y) or not finite(size) or size <= 0 then return false end
    local graphics = graphicsApi()
    if not graphics then return false end
    local pal = Skin.PAL
    local cursor = kind ~= "hover"
    return withGraphicsState(graphics, function()
        if cursor then
            local bed, ring = 2, 3
            graphics.setColor(pal.outline[1], pal.outline[2], pal.outline[3], 1)
            drawRing(graphics, x - bed, y - bed, size + bed * 2, bed + ring, height + bed * 2)
            graphics.setColor(pal.focus[1], pal.focus[2], pal.focus[3], 1)
            drawRing(graphics, x, y, size, ring, height)
            local art = loadImage(graphics, "corners")
            if art then
                graphics.setColor(1, 1, 1, 1)
                for row = 0, 1 do
                    for col = 0, 1 do
                        crop(graphics, art, x - 2 + col * (size - 8), y - 2 + row * (height - 8),
                            col * 6, row * 6, 6, 6, 2)
                    end
                end
            end
        else
            graphics.setColor(0.86, 0.88, 0.80, 0.65)
            drawRing(graphics, x, y, size, 2, height)
        end
    end)
end

-- Rarity wash: always inside the well, so the neutral rim stays readable and
-- the focus ring keeps owning the rim.
function Skin.drawRarityTint(x, y, w, h, colour, fillAlpha, rimAlpha, rimWidth)
    if not finite(x) or not finite(y) or not finite(w) or not finite(h)
        or w <= 0 or h <= 0 then
        return false
    end
    local graphics = graphicsApi()
    if not graphics then return false end
    colour = type(colour) == "table" and colour or {1, 1, 1}
    local r, g, b = colour[1] or 1, colour[2] or 1, colour[3] or 1
    local rim = finite(rimWidth) and rimWidth > 0 and math.min(rimWidth, w / 2, h / 2) or 2
    return withGraphicsState(graphics, function()
        graphics.setColor(r, g, b, fillAlpha or 0.2)
        graphics.rectangle("fill", x, y, w, h)
        graphics.setColor(r, g, b, rimAlpha or 0.6)
        drawRing(graphics, x, y, w, rim, h)
    end)
end

-- ---------------------------------------------------------------- fonts
function Skin.getFont(size)
    local graphics = graphicsApi()
    if not graphics or type(graphics.newFont) ~= "function"
        or not finite(size) or size <= 0 then
        return nil
    end
    size = math.max(1, math.floor(size + 0.5))
    local cached = fontCache[size]
    if cached == false then return nil end
    if cached then return cached end
    local fontPath = size >= 28 and DISPLAY_FONT or FONT_PATH
    local ok, font = pcall(graphics.newFont, fontPath, size)
    if fontPath == DISPLAY_FONT then
        local fallbackOK, sans = pcall(graphics.newFont, FONT_PATH, size)
        if not ok or not font then ok, font = fallbackOK, sans
        elseif fallbackOK and font.setFallbacks then font:setFallbacks(sans) end
    end
    if not ok or font == nil then
        ok, font = pcall(graphics.newFont, size)
    end
    if not ok or font == nil then
        fontCache[size] = false
        return nil
    end
    fontCache[size] = font
    return font
end

function Skin.resetCachesForTests()
    imageCache = {}
    fontCache = {}
end

return Skin
