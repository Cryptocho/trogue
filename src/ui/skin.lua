local Skin = {}

-- Insets match the generated PixelLab element metadata; keep this module independent
-- from any particular HUD or inventory layout.
local ASSETS = {
    main_frame = {
        path = "assets/ui/main_frame.png",
        left = 12, right = 12, top = 12, bottom = 12,
    },
    end_banner = {
        path = "assets/ui/end_banner.png",
        left = 12, right = 12, top = 12, bottom = 12,
    },
    status_bar = {
        path = "assets/ui/status_bar.png",
        left = 10, right = 10, top = 8, bottom = 8,
    },
    gear_frame = {
        path = "assets/ui/gear_frame.png",
        left = 10, right = 10, top = 10, bottom = 10,
    },
    character_frame = {
        path = "assets/ui/character_frame.png",
        left = 10, right = 10, top = 10, bottom = 10,
    },
    button_a = {
        path = "assets/ui/button_a.png",
        left = 8, right = 8, top = 8, bottom = 8,
    },
    button_b = {
        path = "assets/ui/button_b.png",
        left = 8, right = 8, top = 8, bottom = 8,
    },
    button_c = {
        path = "assets/ui/button_c.png",
        left = 8, right = 8, top = 8, bottom = 8,
    },
    button_d = {
        path = "assets/ui/button_d.png",
        left = 8, right = 8, top = 8, bottom = 8,
    },
}

local FONT_PATH = "assets/fonts/NotoSansCJKsc-Regular.otf"
local imageCache = {}
local fontCache = {}

local function finite(value)
    return type(value) == "number"
        and value == value
        and value ~= math.huge
        and value ~= -math.huge
end

local function graphicsApi()
    local runtimeLove = rawget(_G, "love")
    if type(runtimeLove) ~= "table" or type(runtimeLove.graphics) ~= "table" then
        return nil
    end
    return runtimeLove.graphics
end

local function loadAsset(graphics, name, spec)
    local cached = imageCache[name]
    if cached == false then
        return nil
    elseif cached then
        return cached
    end

    if type(graphics.newImage) ~= "function" or type(graphics.newQuad) ~= "function" then
        imageCache[name] = false
        return nil
    end

    local ok, image = pcall(graphics.newImage, spec.path)
    if not ok or image == nil or type(image.getDimensions) ~= "function" then
        imageCache[name] = false
        return nil
    end

    local dimensionsOk, imageWidth, imageHeight = pcall(image.getDimensions, image)
    if not dimensionsOk or not finite(imageWidth) or not finite(imageHeight)
        or imageWidth <= 0 or imageHeight <= 0
        or spec.left <= 0 or spec.right <= 0 or spec.top <= 0 or spec.bottom <= 0
        or spec.left + spec.right >= imageWidth
        or spec.top + spec.bottom >= imageHeight then
        imageCache[name] = false
        return nil
    end

    local sourceX = {0, spec.left, imageWidth - spec.right}
    local sourceY = {0, spec.top, imageHeight - spec.bottom}
    local sourceWidth = {spec.left, imageWidth - spec.left - spec.right, spec.right}
    local sourceHeight = {spec.top, imageHeight - spec.top - spec.bottom, spec.bottom}
    local quads = {}

    for row = 1, 3 do
        quads[row] = {}
        for column = 1, 3 do
            local quadOk, quad = pcall(
                graphics.newQuad,
                sourceX[column], sourceY[row],
                sourceWidth[column], sourceHeight[row],
                imageWidth, imageHeight
            )
            if not quadOk or quad == nil then
                imageCache[name] = false
                return nil
            end
            quads[row][column] = quad
        end
    end

    if type(image.setFilter) == "function" then
        pcall(image.setFilter, image, "nearest", "nearest")
    end

    cached = {
        image = image,
        quads = quads,
        sourceWidth = sourceWidth,
        sourceHeight = sourceHeight,
        left = spec.left,
        right = spec.right,
        top = spec.top,
        bottom = spec.bottom,
    }
    imageCache[name] = cached
    return cached
end

local function pushState(graphics)
    local ok = pcall(graphics.push, "all")
    if not ok then
        ok = pcall(graphics.push)
    end
    return ok
end

local function withGraphicsState(graphics, callback)
    if type(graphics.push) ~= "function" or type(graphics.pop) ~= "function" then
        return false
    end
    if not pushState(graphics) then
        return false
    end

    local drawOk = pcall(callback)
    local restoreOk = pcall(graphics.pop)
    return drawOk and restoreOk
end

local function scaledEdges(total, first, last)
    local sum = first + last
    if total >= sum then
        return first, last
    end
    if sum <= 0 then
        return 0, 0
    end
    local firstDestination = total * first / sum
    return firstDestination, total - firstDestination
end

local function drawNineSlice(graphics, asset, x, y, width, height)
    local leftDestination, rightDestination = scaledEdges(width, asset.left, asset.right)
    local topDestination, bottomDestination = scaledEdges(height, asset.top, asset.bottom)
    local destinationX = {x, x + leftDestination, x + width - rightDestination}
    local destinationY = {y, y + topDestination, y + height - bottomDestination}
    local destinationWidth = {
        leftDestination,
        width - leftDestination - rightDestination,
        rightDestination,
    }
    local destinationHeight = {
        topDestination,
        height - topDestination - bottomDestination,
        bottomDestination,
    }

    graphics.setColor(1, 1, 1, 1)
    for row = 1, 3 do
        for column = 1, 3 do
            local sourceW = asset.sourceWidth[column]
            local sourceH = asset.sourceHeight[row]
            local destinationW = destinationWidth[column]
            local destinationH = destinationHeight[row]
            if sourceW > 0 and sourceH > 0 and destinationW > 0 and destinationH > 0 then
                graphics.draw(
                    asset.image,
                    asset.quads[row][column],
                    destinationX[column], destinationY[row],
                    0,
                    destinationW / sourceW, destinationH / sourceH
                )
            end
        end
    end
end

local function drawFallback(graphics, x, y, width, height)
    if type(graphics.rectangle) ~= "function" or type(graphics.setColor) ~= "function" then
        return false
    end
    return withGraphicsState(graphics, function()
        graphics.setColor(0.055, 0.06, 0.055, 0.76)
        graphics.rectangle("fill", x, y, width, height)
        if width >= 2 and height >= 2 then
            graphics.setColor(0.43, 0.40, 0.33, 0.82)
            graphics.rectangle("line", x + 0.5, y + 0.5, width - 1, height - 1)
        end
    end)
end

-- Draw a generated frame, banner, bar, or button. Unknown/broken assets use a
-- restrained vector fallback and return false; a real nine-slice returns true.
function Skin.drawFrame(name, x, y, width, height)
    if not finite(x) or not finite(y) or not finite(width) or not finite(height)
        or width <= 0 or height <= 0 then
        return false
    end

    local graphics = graphicsApi()
    if not graphics then
        return false
    end

    local spec = type(name) == "string" and ASSETS[name] or nil
    if spec and type(graphics.setColor) == "function" and type(graphics.draw) == "function" then
        local loadOk, asset = pcall(loadAsset, graphics, name, spec)
        if loadOk and asset then
            local drawOk = withGraphicsState(graphics, function()
                drawNineSlice(graphics, asset, x, y, width, height)
            end)
            if drawOk then
                return true
            end
        end
    end

    drawFallback(graphics, x, y, width, height)
    return false
end

-- Lazily cache a bundled Simplified Chinese font without changing graphics state.
function Skin.getFont(size)
    local graphics = graphicsApi()
    if not graphics or type(graphics.newFont) ~= "function" or not finite(size) or size <= 0 then
        return nil
    end

    size = math.max(1, math.floor(size + 0.5))
    local cached = fontCache[size]
    if cached == false then
        return nil
    elseif cached then
        return cached
    end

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

return Skin
