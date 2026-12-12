-- Trogue M4 skin: thin slate panels, complete slot wells, soft text plates.
--
-- Material language ("ink and slate"): one UI art pixel = 2 screen pixels.
-- A panel edge is exactly 4 art pixels (8 screen px) and is drawn as a full
-- nine-slice, so no edge can ever open a gap. Corners are mitred, not decorated:
-- no rivets or studs. Engraving and texture are separate, unscaled assets.
local Skin = {}

Skin.UI_ART = 2

Skin.PAL = {
    void = {10, 12, 17},
    voidHi = {15, 18, 25},
    outline = {8, 9, 11},
    brass = {122, 101, 65},
    brassHi = {217, 181, 106},
    focus = {232, 198, 106},
    gap = {16, 20, 24},
    bevel = {42, 49, 56},
    body = {21, 26, 31},
    title = {28, 34, 40},
    rim = {57, 66, 75},
    well = {14, 18, 22},
    text = {230, 223, 207},
    textDim = {154, 163, 168},
    hp = {168, 50, 46},
    hpBg = {42, 21, 22},
    mp = {47, 110, 168},
    mpBg = {19, 33, 44},
    danger = {224, 86, 74},
    good = {111, 191, 115},
    info = {127, 178, 217},
    plate = {12, 15, 19},
}

-- Hex palette above, normalized once for LÖVE 11's 0–1 colour API.
for _, c in pairs(Skin.PAL) do
    for i = 1, 3 do c[i] = c[i] / 255 end
end

local FONT_PATH = "assets/fonts/NotoSansCJKsc-Regular.otf"

-- name -> {path, insets} ; insets are art pixels of the nine-slice rails
local ASSETS = {
    panel = {path = "assets/ui/panel_9slice.png", left = 4, right = 4, top = 4, bottom = 4},
    plate = {path = "assets/ui/plate_soft.png", left = 8, right = 8, top = 8, bottom = 8},
    cell = {path = "assets/ui/cell.png", left = 3, right = 3, top = 3, bottom = 3},
    socket = {path = "assets/ui/socket.png"},
    texSlate = {path = "assets/ui/tex_slate.png", tile = true},
    texVoid = {path = "assets/ui/tex_void.png", tile = true},
    victory = {path = "assets/ui/victory.png"},
    gameover = {path = "assets/ui/gameover.png"},
    engraving = {path = "assets/ui/engraving.png"},
    boss = {path = "assets/ui/insignia_wolf.png"},
    satchel = {path = "assets/ui/insignia_satchel.png"},
    lock = {path = "assets/ui/lock.png"},
    empty_main_hand = {path = "assets/ui/empty_main_hand.png"},
    empty_off_hand = {path = "assets/ui/empty_off_hand.png"},
    empty_armor = {path = "assets/ui/empty_armor.png"},
    empty_helmet = {path = "assets/ui/empty_helmet.png"},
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
    local spec = ASSETS[name]
    if not spec then return nil end
    local cached = imageCache[name]
    if cached == false then return nil end
    if cached then return cached end
    if type(graphics.newImage) ~= "function" then
        imageCache[name] = false
        return nil
    end
    local ok, image = pcall(graphics.newImage, spec.path)
    if not ok or image == nil then
        imageCache[name] = false
        return nil
    end
    if type(image.setFilter) == "function" then
        pcall(image.setFilter, image, "nearest", "nearest")
    end
    if spec.tile and type(image.setWrap) == "function" then
        pcall(image.setWrap, image, "repeat", "repeat")
    end
    local entry = {image = image, spec = spec}
    if spec.left then
        local dimsOk, w, h = pcall(image.getDimensions, image)
        if not dimsOk or not finite(w) or not finite(h) then
            imageCache[name] = false
            return nil
        end
        entry.width, entry.height = w, h
        entry.quads = {}
        local sx = {0, spec.left, w - spec.right}
        local sy = {0, spec.top, h - spec.bottom}
        local sw = {spec.left, w - spec.left - spec.right, spec.right}
        local sh = {spec.top, h - spec.top - spec.bottom, spec.bottom}
        for row = 1, 3 do
            entry.quads[row] = {}
            for column = 1, 3 do
                local quadOk, quad = pcall(graphics.newQuad, sx[column], sy[row],
                    sw[column], sh[row], w, h)
                if not quadOk or quad == nil then
                    imageCache[name] = false
                    return nil
                end
                entry.quads[row][column] = quad
            end
        end
    end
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

-- All of the middle rails are straight and constant along the repeat axis.
-- Scale those flat spans only; corners keep the exact native 2x pixel grid.
-- Avoid thousands of per-frame body quads and never replace a caller's clip.
local function drawPatch(graphics, asset, column, row, x, y, width, height)
    local s = asset.spec
    local qw = column == 2 and asset.width - s.left - s.right or (column == 1 and s.left or s.right)
    local qh = row == 2 and asset.height - s.top - s.bottom or (row == 1 and s.top or s.bottom)
    graphics.draw(asset.image, asset.quads[row][column], x, y, 0, width / qw, height / qh)
end

local function drawNineSlice(graphics, asset, x, y, width, height, scale)
    local spec = asset.spec
    local left, right = spec.left * scale, spec.right * scale
    local top, bottom = spec.top * scale, spec.bottom * scale
    if width <= left + right or height <= top + bottom then return false end
    local dx = {x, x + left, x + width - right}
    local dy = {y, y + top, y + height - bottom}
    local dw = {left, width - left - right, right}
    local dh = {top, height - top - bottom, bottom}
    for row = 1, 3 do
        for column = 1, 3 do
            drawPatch(graphics, asset, column, row, dx[column], dy[row], dw[column], dh[row])
        end
    end
    return true
end

-- ---------------------------------------------------------------- panels
local PANEL_RAIL = 4 * Skin.UI_ART   -- 8 screen px

function Skin.getPanelInterior(x, y, w, h)
    if not finite(x) or not finite(y) or not finite(w) or not finite(h) then
        return x, y, w, h
    end
    if w <= PANEL_RAIL * 2 or h <= PANEL_RAIL * 2 then return x, y, w, h end
    return x + PANEL_RAIL, y + PANEL_RAIL, w - PANEL_RAIL * 2, h - PANEL_RAIL * 2
end

local function drawPanelFallback(graphics, x, y, w, h)
    local pal = Skin.PAL
    graphics.setColor(pal.outline[1], pal.outline[2], pal.outline[3], 1)
    graphics.rectangle("fill", x, y, w, h)
    graphics.setColor(pal.brass[1], pal.brass[2], pal.brass[3], 1)
    graphics.rectangle("fill", x + 2, y + 2, w - 4, h - 4)
    graphics.setColor(pal.gap[1], pal.gap[2], pal.gap[3], 1)
    graphics.rectangle("fill", x + 4, y + 4, w - 8, h - 8)
    graphics.setColor(pal.bevel[1], pal.bevel[2], pal.bevel[3], 1)
    graphics.rectangle("fill", x + 6, y + 6, w - 12, h - 12)
    graphics.setColor(pal.body[1], pal.body[2], pal.body[3], 1)
    graphics.rectangle("fill", x + 8, y + 8, w - 16, h - 16)
end

function Skin.drawPanel(x, y, w, h)
    if not finite(x) or not finite(y) or not finite(w) or not finite(h)
        or w <= 0 or h <= 0 then
        return false
    end
    local graphics = graphicsApi()
    if not graphics then return false end
    local ok = withGraphicsState(graphics, function()
        local asset = loadImage(graphics, "panel")
        graphics.setColor(1, 1, 1, 1)
        if asset and drawNineSlice(graphics, asset, x, y, w, h, Skin.UI_ART) then
            -- body texture, kept very quiet so the panel never reads as decorated
            local ix, iy, iw, ih = Skin.getPanelInterior(x, y, w, h)
            Skin.drawTexture("texSlate", ix, iy, iw, ih, 1)
            return
        end
        drawPanelFallback(graphics, x, y, w, h)
    end)
    return ok
end

-- ---------------------------------------------------------------- wells
local function drawWell(graphics, name, x, y, size)
    local asset = loadImage(graphics, name)
    if asset then
        local dimsOk, w, h = pcall(asset.image.getDimensions, asset.image)
        if dimsOk and finite(w) and finite(h) and w > 0 and h > 0 and size == w * Skin.UI_ART then
            local scale = size / w
            graphics.setColor(1, 1, 1, 1)
            graphics.draw(asset.image, x, y, 0, scale, scale)
            return true
        end
    end
    local pal = Skin.PAL
    local step = 2
    graphics.setColor(pal.outline[1], pal.outline[2], pal.outline[3], 1)
    graphics.rectangle("fill", x, y, size, size)
    graphics.setColor(pal.rim[1], pal.rim[2], pal.rim[3], 1)
    graphics.rectangle("fill", x + step, y + step, size - step * 2, size - step * 2)
    graphics.setColor(pal.well[1], pal.well[2], pal.well[3], 1)
    graphics.rectangle("fill", x + step * 2, y + step * 2, size - step * 4, size - step * 4)
    return false
end

function Skin.drawCell(x, y, width, height)
    height = height or width
    if not finite(x) or not finite(y) or not finite(width) or not finite(height)
        or width <= 0 or height <= 0 then return false end
    local graphics = graphicsApi()
    if not graphics then return false end
    return withGraphicsState(graphics, function()
        if width == 72 and height == 72 then
            drawWell(graphics, "cell", x, y, width)
            return
        end
        local cell = loadImage(graphics, "cell")
        graphics.setColor(1, 1, 1, 1)
        if cell and drawNineSlice(graphics, cell, x, y, width, height, Skin.UI_ART) then return end
        drawPanelFallback(graphics, x, y, width, height)
    end)
end

function Skin.drawSocket(x, y, size)
    if not finite(x) or not finite(y) or not finite(size) or size <= 0 then return false end
    local graphics = graphicsApi()
    if not graphics then return false end
    return withGraphicsState(graphics, function() drawWell(graphics, "socket", x, y, size) end)
end

-- ---------------------------------------------------------------- plates
function Skin.drawSoftPlate(x, y, w, h, alpha)
    if not finite(x) or not finite(y) or not finite(w) or not finite(h)
        or w <= 0 or h <= 0 then
        return false
    end
    alpha = finite(alpha) and math.max(0, math.min(1, alpha)) or 1
    local graphics = graphicsApi()
    if not graphics then return false end
    return withGraphicsState(graphics, function()
        local asset = loadImage(graphics, "plate")
        if asset then
            graphics.setColor(1, 1, 1, alpha)
            if drawNineSlice(graphics, asset, x, y, w, h, Skin.UI_ART) then return end
        end
        local pal = Skin.PAL
        graphics.setColor(pal.plate[1], pal.plate[2], pal.plate[3], 0.72 * alpha)
        graphics.rectangle("fill", x, y, w, h)
    end)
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

-- Fixed-size illustrations. Never scale an engraving to fit another panel.
function Skin.drawArt(name, x, y)
    local graphics = graphicsApi()
    if not graphics then return false end
    local asset = loadImage(graphics, name)
    if not asset then return false end
    graphics.setColor(1, 1, 1, 1)
    graphics.draw(asset.image, x, y, 0, Skin.UI_ART, Skin.UI_ART)
    return true
end

function Skin.icon(filename, x, y, scale, alpha)
    local graphics = graphicsApi()
    if not graphics or not filename then return false end
    local key = "icon:" .. filename
    ASSETS[key] = ASSETS[key] or {path = "assets/icons/" .. filename}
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
            local bracket = math.min(16, math.floor(size / 4))
            graphics.setColor(1, 0.94, 0.72, 1)
            graphics.rectangle("fill", x - bed, y - bed, bracket, 4)
            graphics.rectangle("fill", x - bed, y - bed, 4, bracket)
            graphics.rectangle("fill", x + size + bed - bracket, y - bed, bracket, 4)
            graphics.rectangle("fill", x + size + bed - 4, y - bed, 4, bracket)
            graphics.rectangle("fill", x - bed, y + height + bed - 4, bracket, 4)
            graphics.rectangle("fill", x - bed, y + height + bed - bracket, 4, bracket)
            graphics.rectangle("fill", x + size + bed - bracket, y + height + bed - 4, bracket, 4)
            graphics.rectangle("fill", x + size + bed - 4, y + height + bed - bracket, 4, bracket)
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
    local ok, font = pcall(graphics.newFont, FONT_PATH, size)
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
