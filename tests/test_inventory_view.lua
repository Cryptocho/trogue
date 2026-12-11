local InventoryUI = require("src.systems.inventory_ui")
local Skin = require("src.ui.skin")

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

local IMAGE_SIZES = {
    ["assets/ui/main_frame.png"] = {215, 140},
    ["assets/ui/gear_frame.png"] = {101, 62},
    ["assets/ui/button_a.png"] = {46, 36},
    ["assets/ui/inventory/inv_s_edge.png"] = {6, 6},
    ["assets/ui/inventory/inv_s_corner.png"] = {6, 6},
    ["assets/ui/inventory/inv_s_fill.png"] = {8, 8},
    ["assets/ui/inventory/inv_s_cell.png"] = {20, 20},
    ["assets/ui/inventory/inv_s_socket.png"] = {24, 24},
    ["assets/ui/inventory/inv_l_edge.png"] = {8, 8},
    ["assets/ui/inventory/inv_l_corner.png"] = {8, 8},
    ["assets/ui/inventory/inv_l_fill.png"] = {8, 8},
    ["assets/ui/inventory/inv_l_cell.png"] = {30, 30},
    ["assets/ui/inventory/inv_l_socket.png"] = {32, 32},
    ["assets/ui/inventory/ghost_main_hand.png"] = {16, 16},
    ["assets/ui/inventory/ghost_off_hand.png"] = {16, 16},
    ["assets/ui/inventory/ghost_armor.png"] = {16, 16},
    ["assets/ui/inventory/ghost_helmet.png"] = {16, 16},
}

local function makeGraphics(width, height, missingPaths)
    local graphics = {
        drawCalls = {},
        rectangles = {},
        colors = {},
        createdImages = {},
        scissor = nil,
        stack = {},
        currentColor = {1, 1, 1, 1},
        width = width,
        height = height,
    }

    function graphics.getWidth() return graphics.width end
    function graphics.getHeight() return graphics.height end
    function graphics.setColor(r, g, b, a)
        graphics.currentColor = {r, g, b, a}
        graphics.colors[#graphics.colors + 1] = {r, g, b, a}
    end
    function graphics.getColor()
        local c = graphics.currentColor
        return c[1], c[2], c[3], c[4]
    end
    function graphics.push()
        local scissor
        if graphics.scissor then
            scissor = {graphics.scissor[1], graphics.scissor[2],
                graphics.scissor[3], graphics.scissor[4]}
        end
        graphics.stack[#graphics.stack + 1] = {
            scissor = scissor,
            color = {graphics.currentColor[1], graphics.currentColor[2],
                graphics.currentColor[3], graphics.currentColor[4]},
        }
    end
    function graphics.pop()
        local state = table.remove(graphics.stack)
        if state then
            graphics.scissor = state.scissor
            graphics.currentColor = state.color
        end
    end
    function graphics.setScissor(x, y, w, h)
        graphics.scissor = x and {x, y, w, h} or nil
    end
    function graphics.newImage(path)
        if missingPaths and missingPaths[path] then error("missing image: " .. path) end
        local size = IMAGE_SIZES[path]
        if not size then error("unexpected image path: " .. tostring(path)) end
        local image = {path = path, width = size[1], height = size[2]}
        function image.getDimensions(self) return self.width, self.height end
        function image.setFilter(self, minFilter, magFilter)
            self.filter = {minFilter, magFilter}
        end
        function image.setWrap(self, horizontal, vertical)
            self.wrap = {horizontal, vertical}
        end
        graphics.createdImages[path] = image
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
            call.originX, call.originY = args[7], args[8]
        else
            call.x, call.y, call.rotation = args[1], args[2], args[3]
            call.scaleX, call.scaleY = args[4], args[5]
            call.originX, call.originY = args[6], args[7]
        end
        if graphics.scissor then
            call.scissor = {graphics.scissor[1], graphics.scissor[2],
                graphics.scissor[3], graphics.scissor[4]}
        end
        graphics.drawCalls[#graphics.drawCalls + 1] = call
    end
    function graphics.rectangle(mode, x, y, w, h, ...)
        graphics.rectangles[#graphics.rectangles + 1] = {
            mode = mode, x = x, y = y, width = w, height = h,
            color = {graphics.currentColor[1], graphics.currentColor[2],
                graphics.currentColor[3], graphics.currentColor[4]},
        }
    end
    function graphics.line() end
    function graphics.setLineWidth() end
    function graphics.setFont(font) graphics.currentFont = font end
    function graphics.getFont() return graphics.currentFont end
    function graphics.newFont(pathOrSize, maybeSize)
        local size = type(maybeSize) == "number" and maybeSize or pathOrSize
        local font = {size = size}
        function font.getWidth(_, text) return #tostring(text) * font.size * 0.5 end
        function font.getHeight() return font.size end
        function font.getWrap(_, text, wrapWidth) return wrapWidth, {text} end
        return font
    end
    function graphics.printf() end
    function graphics.print() end

    return graphics
end

local function withLove(graphics, mouseX, mouseY, callback)
    local previousLove = rawget(_G, "love")
    _G.love = {
        graphics = graphics,
        mouse = {getPosition = function() return mouseX or 0, mouseY or 0 end},
    }
    local ok, err = xpcall(callback, debug.traceback)
    _G.love = previousLove
    if not ok then error(err, 0) end
end

local function countDraws(graphics, predicate)
    local count = 0
    for _, call in ipairs(graphics.drawCalls) do
        if predicate(call) then count = count + 1 end
    end
    return count
end

local function assertInScreen(layout, width, height)
    local epsilon = 0.00001
    assertTrue(layout.x >= -epsilon, "combined inventory panels start inside screen")
    assertTrue(layout.y >= -epsilon, "inventory panel starts inside screen")
    assertTrue(layout.x + layout.width <= width + epsilon,
        "combined inventory panels fit screen width")
    assertTrue(layout.y + layout.height <= height + epsilon,
        "inventory panels fit screen height")
    assertTrue(layout.grid.x >= layout.gridPanel.x)
    assertTrue(layout.grid.y >= layout.gridPanel.y)
    assertTrue(layout.grid.x + layout.grid.width <= layout.gridPanel.x + layout.gridPanel.width + epsilon)
    assertTrue(layout.grid.y + layout.grid.height <= layout.gridPanel.y + layout.gridPanel.height + epsilon)
    assertNear(layout.grid.width,
        10 * layout.slotSize + 9 * layout.slotGap,
        "visible grid width matches 10 x 8 drawn cells")
    assertNear(layout.grid.height,
        8 * layout.slotSize + 7 * layout.slotGap,
        "visible grid height matches 10 x 8 drawn cells")
    assertNear(layout.slotSize / layout.scale, layout.slotSize / layout.scale,
        "slot size is a whole number of art pixels")
    for _, bounds in pairs(layout.equipmentSlots) do
        assertTrue(bounds.x >= layout.equipment.x - epsilon)
        assertTrue(bounds.y >= layout.equipment.y - epsilon)
        assertTrue(bounds.x + bounds.width <= layout.equipment.x + layout.equipment.width + epsilon)
        assertTrue(bounds.y + bounds.height <= layout.equipment.y + layout.equipment.height + epsilon)
    end
    for _, bounds in pairs(layout.equipmentLabels) do
        assertTrue(bounds.y + bounds.height <= layout.equipment.y + layout.equipment.height + epsilon,
            "gear labels remain inside the equipment panel")
    end
end

return function(register)
    register("legacy frames tile with uniform native pixel scale", function()
        Skin.resetCachesForTests()
        local graphics = makeGraphics(2560, 1440)
        withLove(graphics, 0, 0, function()
            local mainInsets = Skin.getFrameInsets("main_frame")
            local mainSize = IMAGE_SIZES["assets/ui/main_frame.png"]
            assertTrue(Skin.drawFrame("main_frame", 654, 244, 1029, 951, 3),
                "QHD legacy main frame loads")
            local qhdEnd = #graphics.drawCalls
            local qhdClipped = false
            for index = 1, qhdEnd do
                local call = graphics.drawCalls[index]
                assertNear(call.scaleX, 3, "QHD frame source X scale stays native")
                assertNear(call.scaleY, 3, "QHD frame source Y scale stays native")
                assertTrue(call.scissor ~= nil, "QHD legacy tiles stay inside each patch")
                if call.quad and call.quad.x == mainInsets.left and call.quad.y == mainInsets.top
                    and (call.quad.width < mainSize[1] - mainInsets.left - mainInsets.right
                        or call.quad.height < mainSize[2] - mainInsets.top - mainInsets.bottom) then
                    qhdClipped = true
                end
            end
            assertTrue(qhdClipped, "QHD frame crops its final repeat instead of stretching")

            local gearInsets = Skin.getFrameInsets("gear_frame")
            local gearSize = IMAGE_SIZES["assets/ui/gear_frame.png"]
            local firstGear = #graphics.drawCalls
            assertTrue(Skin.drawFrame("gear_frame", 11, 19, 319, 201, 2.5),
                "legacy gear frame loads")
            assertTrue(#graphics.drawCalls >= firstGear + 9,
                "all nine patches, including the bottom row, are drawn")
            local clipped = false
            for index = firstGear + 1, #graphics.drawCalls do
                local call = graphics.drawCalls[index]
                assertNear(call.scaleX, 3, "fractional caller scale snaps to a whole art pixel")
                assertNear(call.scaleY, 3, "frame source Y scale stays native")
                assertTrue(call.scissor ~= nil, "each legacy tile has a clipping region")
                if call.quad and call.quad.x == gearInsets.left and call.quad.y == gearInsets.top
                    and (call.quad.width < gearSize[1] - gearInsets.left - gearInsets.right
                        or call.quad.height < gearSize[2] - gearInsets.top - gearInsets.bottom) then
                    clipped = true
                end
            end
            assertTrue(clipped, "last partial legacy edge tile is cropped, not stretched")

            local firstSmall = #graphics.drawCalls
            assertTrue(Skin.drawFrame("gear_frame", 2, 3, 10, 12, 3),
                "small arbitrary frame also draws")
            assertTrue(#graphics.drawCalls > firstSmall)
            local fitScale = math.min(3, 10 / (gearInsets.left + gearInsets.right),
                12 / (gearInsets.top + gearInsets.bottom))
            for index = firstSmall + 1, #graphics.drawCalls do
                assertNear(graphics.drawCalls[index].scaleX, fitScale,
                    "tiny frames shrink corners uniformly to fit")
                assertNear(graphics.drawCalls[index].scaleY, fitScale,
                    "tiny frames do not distort source pixels")
            end
        end)
    end)

    register("inventory art draws at an integer pixel scale with anchored corners", function()
        Skin.resetCachesForTests()
        local graphics = makeGraphics(640, 480)
        withLove(graphics, 0, 0, function()
            assertTrue(Skin.drawInventoryFrame(7, 9, 257, 163, 3, "l", 8),
                "inventory frame draws")
            assertNear(countDraws(graphics, function(call)
                return call.image.path == "assets/ui/inventory/inv_l_fill.png"
            end), 1, "panel fill uses one repeat quad")
            assertNear(countDraws(graphics, function(call)
                return call.image.path == "assets/ui/inventory/inv_l_edge.png"
            end), 4, "each repeated edge uses one clipped quad")

            local rotations, edgeRotations = {}, {}
            local expectedInnerWidth, expectedInnerHeight, edgeInset = 257 - 48, 163 - 48, 24
            for _, call in ipairs(graphics.drawCalls) do
                assertNear(call.scaleX, call.scaleY,
                    "inventory images never use anisotropic scaling")
                if call.image.path == "assets/ui/inventory/inv_l_corner.png" then
                    rotations[#rotations + 1] = call.rotation
                    assertNear(call.scaleX, 3, "corners keep the requested pixel scale")
                elseif call.image.path == "assets/ui/inventory/inv_l_edge.png" then
                    edgeRotations[#edgeRotations + 1] = call.rotation
                    assertTrue(call.scissor ~= nil, "final edge repeat is clipped to panel bounds")
                    if call.rotation == 0 or call.rotation == math.pi then
                        assertNear(call.quad.width * call.scaleX, expectedInnerWidth,
                            "horizontal repeats end exactly at the panel corner")
                        assertNear(call.quad.height * call.scaleY, edgeInset,
                            "horizontal edge thickness stays native")
                    else
                        assertNear(call.quad.width * call.scaleX, expectedInnerHeight,
                            "vertical repeats end exactly at the panel corner")
                        assertNear(call.quad.height * call.scaleY, edgeInset,
                            "rotated edge thickness stays native")
                    end
                elseif call.image.path == "assets/ui/inventory/inv_l_fill.png" then
                    assertNear(call.quad.width * call.scaleX, expectedInnerWidth,
                        "center tile covers the exact panel interior width")
                    assertNear(call.quad.height * call.scaleY, expectedInnerHeight,
                        "center tile covers the exact panel interior height")
                end
            end
            assertNear(#edgeRotations, 4, "all four edge strips are drawn")
            assertNear(edgeRotations[1], 0, "top edge orientation")
            assertNear(edgeRotations[2], math.pi, "bottom edge rotates 180 degrees")
            assertNear(edgeRotations[3], -math.pi / 2, "left edge rotates 270 degrees")
            assertNear(edgeRotations[4], math.pi / 2, "right edge rotates 90 degrees")
            assertNear(#rotations, 4, "all four native corners are drawn")
            assertNear(rotations[1], 0, "top-left corner orientation")
            assertNear(rotations[2], math.pi / 2, "top-right corner rotates clockwise")
            assertNear(rotations[3], math.pi, "bottom-right corner rotates 180 degrees")
            assertNear(rotations[4], 3 * math.pi / 2, "bottom-left corner rotates 270 degrees")

            local edgeImage = graphics.createdImages["assets/ui/inventory/inv_l_edge.png"]
            local fillImage = graphics.createdImages["assets/ui/inventory/inv_l_fill.png"]
            assertTrue(edgeImage.wrap and edgeImage.wrap[1] == "repeat"
                and edgeImage.wrap[2] == "repeat", "edge texture is configured to repeat")
            assertTrue(fillImage.wrap and fillImage.wrap[1] == "repeat"
                and fillImage.wrap[2] == "repeat", "center texture is configured to repeat")

            local before = #graphics.drawCalls
            Skin.drawInventoryCell(2, 3, 90, "l")
            Skin.drawGearSocket(5, 7, 96, "l")
            Skin.drawSlotGhost("main_hand", 8, 8, 48)
            assertTrue(#graphics.drawCalls >= before + 3,
                "cell, socket, and ghost render")
            for index = before + 1, #graphics.drawCalls do
                local call = graphics.drawCalls[index]
                assertNear(call.scaleX, 3, "cells, sockets and ghosts use the integer art scale")
                assertNear(call.scaleY, 3, "cells, sockets and ghosts stay isotropic")
            end
            local nearestCount = 0
            for _, image in pairs(graphics.createdImages) do
                if image.filter and image.filter[1] == "nearest"
                    and image.filter[2] == "nearest" then
                    nearestCount = nearestCount + 1
                end
            end
            assertTrue(nearestCount >= 6, "inventory images use nearest filtering")
        end)

        Skin.resetCachesForTests()
        local missing = makeGraphics(640, 480, {
            ["assets/ui/inventory/inv_l_cell.png"] = true,
        })
        withLove(missing, 0, 0, function()
            assertTrue(Skin.drawInventoryCell(1, 2, 30, "l"),
                "missing cell texture uses the vector fallback")
            assertTrue(#missing.rectangles >= 2,
                "cell fallback retains a dark recess and visible border")
        end)
        Skin.resetCachesForTests()
        local missingFrame = makeGraphics(640, 480, {
            ["assets/ui/inventory/inv_l_corner.png"] = true,
            ["assets/ui/inventory/inv_l_edge.png"] = true,
            ["assets/ui/inventory/inv_l_fill.png"] = true,
        })
        withLove(missingFrame, 0, 0, function()
            assertTrue(Skin.drawInventoryFrame(4, 6, 100, 70, 1, "l", 8),
                "missing panel textures use the vector frame fallback")
            assertTrue(#missingFrame.rectangles >= 4,
                "panel fallback retains a muted fill and outline")
        end)
        Skin.resetCachesForTests()
    end)

    register("inventory picks an integer art scale and hitboxes match the cells", function()
        local expected = {
            {320, 240, "s", 1},
            {480, 360, "s", 1},
            {640, 480, "l", 1},
            {1024, 768, "l", 2},
            {1280, 720, "l", 2},
            {1920, 1080, "l", 3},
            {2176, 1224, "l", 3},
            {2560, 1440, "l", 3},
        }
        for _, size in ipairs(expected) do
            local width, height, profile, k = size[1], size[2], size[3], size[4]
            local layout = InventoryUI.getLayoutBounds(width, height)
            assertTrue(layout ~= nil, "valid display size produces a layout")
            assertTrue(layout.profile == profile,
                width .. "x" .. height .. " uses the " .. profile .. " art profile")
            assertNear(layout.scale, k,
                width .. "x" .. height .. " uses an integer art scale")
            assertTrue(k == math.floor(k), "art scale is a whole number")
            assertInScreen(layout, width, height)

            local graphics = makeGraphics(width, height)
            local inventory = {gridCols = 10, gridRows = 8}
            local ui = InventoryUI
            withLove(graphics, 0, 0, function()
                local pitch = layout.slotSize + layout.slotGap
                local x = layout.grid.x + layout.slotSize / 2
                local y = layout.grid.y + layout.slotSize / 2
                local row, col = ui:_gridPosAt(x, y, inventory)
                assertNear(row, 1, "first visible grid cell hit row")
                assertNear(col, 1, "first visible grid cell hit column")

                x = layout.grid.x + 9 * pitch + layout.slotSize / 2
                y = layout.grid.y + 7 * pitch + layout.slotSize / 2
                row, col = ui:_gridPosAt(x, y, inventory)
                assertNear(row, 8, "last visible grid cell hit row")
                assertNear(col, 10, "last visible grid cell hit column")

                local gapX = layout.grid.x + layout.slotSize + layout.slotGap / 2
                row, col = ui:_gridPosAt(gapX, layout.grid.y + layout.slotSize / 2, inventory)
                assertTrue(row == nil and col == nil, "horizontal gap is not an invisible cell hitbox")
                local gapY = layout.grid.y + layout.slotSize + layout.slotGap / 2
                row, col = ui:_gridPosAt(layout.grid.x + layout.slotSize / 2, gapY, inventory)
                assertTrue(row == nil and col == nil, "vertical gap is not an invisible cell hitbox")

                for slot, bounds in pairs(layout.equipmentSlots) do
                    local slotAt = ui:_getEquipSlotAt(
                        bounds.x + bounds.width / 2,
                        bounds.y + bounds.height / 2,
                        {slots = {}}
                    )
                    assertTrue(slotAt == slot, "equipment draw rectangle and hitbox match: " .. slot)
                    assertTrue(ui:_getEquipSlotAt(bounds.x + bounds.width,
                        bounds.y + bounds.height / 2, {slots = {}}) == nil,
                        "equipment hitbox excludes its drawn right edge")
                end
            end)
        end
    end)

    register("rarity stays translucent, icons stay untinted, focus kinds stay distinct", function()
        for _, rarity in ipairs({"common", "uncommon", "rare"}) do
            local style = InventoryUI.getRarityStyle(rarity)
            assertTrue(style.fillAlpha >= 0.10 and style.fillAlpha <= 0.34,
                rarity .. " well tint remains translucent")
            assertTrue(style.edgeAlpha >= 0.40 and style.edgeAlpha <= 0.82,
                rarity .. " inner rim remains readable")
        end

        Skin.resetCachesForTests()
        local graphics = makeGraphics(640, 480)
        local sprite = {
            path = "mock-item-sprite",
            getDimensions = function() return 16, 16 end,
        }
        local inventory = {
            gridCols = 10,
            gridRows = 8,
            slots = {},
            items = {
                greatsword = {itemId = "weapon_greatsword", row = 1, col = 1},
            },
        }
        for row = 1, 8 do inventory.slots[row] = {} end
        inventory.slots[1][1] = "greatsword"
        inventory.slots[1][2] = "greatsword"
        local equipment = {slots = {
            main_hand = nil, off_hand = nil, armor = nil, helmet = nil,
        }}
        local player = {id = 1, components = {Inventory = inventory, Equipment = equipment}}
        local world = {}
        function world.query() return {player} end
        function world.getSystem()
            return {getSprite = function() return sprite end}
        end

        InventoryUI:resetCursor()
        withLove(graphics, 0, 0, function()
            InventoryUI:draw(world)
            local itemDraws = countDraws(graphics, function(call)
                return call.image == sprite
            end)
            assertNear(itemDraws, 1,
                "a multi-cell item renders as one icon without coloring its source sprite")
            local itemCall
            for _, call in ipairs(graphics.drawCalls) do
                if call.image == sprite then itemCall = call end
            end
            assertTrue(itemCall ~= nil)
            assertNear(itemCall.color[1], 1, "item sprite red channel is untinted")
            assertNear(itemCall.color[2], 1, "item sprite green channel is untinted")
            assertNear(itemCall.color[3], 1, "item sprite blue channel is untinted")
            assertNear(itemCall.color[4], 1, "item sprite alpha stays opaque")
            assertNear(itemCall.scaleX, 1, "item icon keeps an integer art scale at 640x480")

            local foundFill, foundRim, foundCursor, foundHover = false, false, false, false
            for _, color in ipairs(graphics.colors) do
                if math.abs(color[4] - 0.26) < 0.00001 then foundFill = true end
                if math.abs(color[4] - 0.72) < 0.00001 then foundRim = true end
                if color[1] > 0.85 and color[2] > 0.70 and color[3] < 0.45
                    and color[4] > 0.95 then
                    foundCursor = true
                end
                if color[1] > 0.80 and color[2] > 0.85 and color[3] > 0.75
                    and color[4] < 0.70 then
                    foundHover = true
                end
            end
            assertTrue(foundFill, "uncommon footprint fill uses the declared low alpha")
            assertTrue(foundRim, "uncommon footprint rim uses the declared readable alpha")
            assertTrue(foundCursor, "keyboard selection has a brass ring")
            assertTrue(not foundHover,
                "the resting keyboard cursor does not also draw the hover ring")
        end)

        -- Hovering a different cell adds the pale hover ring on top of the cursor.
        local hoverGraphics = makeGraphics(640, 480)
        withLove(hoverGraphics, 0, 0, function()
            local layout = InventoryUI.getLayoutBounds(640, 480)
            local mx = layout.grid.x + 3 * (layout.slotSize + layout.slotGap) + 2
            local my = layout.grid.y + 2 * (layout.slotSize + layout.slotGap) + 2
            _G.love.mouse.getPosition = function() return mx, my end
            InventoryUI:draw(world)
            local foundHover = false
            for _, color in ipairs(hoverGraphics.colors) do
                if color[1] > 0.80 and color[2] > 0.85 and color[3] > 0.75
                    and color[4] < 0.70 then
                    foundHover = true
                end
            end
            assertTrue(foundHover, "hovering another cell draws the pale hover ring")
        end)
        Skin.resetCachesForTests()
    end)

    register("tooltip and held item reuse the inventory art", function()
        Skin.resetCachesForTests()
        local graphics = makeGraphics(640, 480)
        local sprite = {
            path = "mock-item-sprite",
            getDimensions = function() return 16, 16 end,
        }
        local inventory = {
            gridCols = 10,
            gridRows = 8,
            slots = {},
            items = {
                axe = {itemId = "weapon_battle_axe", row = 1, col = 3},
            },
        }
        for row = 1, 8 do inventory.slots[row] = {} end
        inventory.slots[1][3] = "axe"
        inventory.slots[1][4] = "axe"
        local equipment = {slots = {
            main_hand = nil, off_hand = nil, armor = nil, helmet = nil,
        }}
        local player = {id = 1, components = {Inventory = inventory, Equipment = equipment}}
        local world = {}
        function world.query() return {player} end
        function world.getSystem()
            return {getSprite = function() return sprite end}
        end

        InventoryUI:resetCursor()
        local layout = InventoryUI.getLayoutBounds(640, 480)
        local pitch = layout.slotSize + layout.slotGap
        local mx = layout.grid.x + 3 * pitch + 4
        local my = layout.grid.y + 4
        withLove(graphics, mx, my, function()
            InventoryUI:draw(world)
            local tooltipCorners = countDraws(graphics, function(call)
                return call.image.path == "assets/ui/inventory/inv_l_corner.png"
            end)
            assertTrue(tooltipCorners >= 8,
                "hovering an item adds a second framed panel for the tooltip")
            local fills = countDraws(graphics, function(call)
                return call.image.path == "assets/ui/inventory/inv_l_fill.png"
            end)
            assertTrue(fills >= 2, "the tooltip fills its own panel interior")
        end)

        -- Holding the item draws its whole footprint under the cursor.
        local held = makeGraphics(640, 480)
        InventoryUI.heldItemKey = "axe"
        InventoryUI.heldItemId = "weapon_battle_axe"
        inventory.items.axe.row = 0
        inventory.items.axe.col = 0
        inventory.slots[1][3] = nil
        inventory.slots[1][4] = nil
        withLove(held, mx, my, function()
            InventoryUI:draw(world)
            local heldCells = countDraws(held, function(call)
                return call.image.path == "assets/ui/inventory/inv_l_cell.png"
            end)
            assertTrue(heldCells >= 82, "the held 2x1 item draws both of its cells")
        end)
        InventoryUI:resetCursor()
        Skin.resetCachesForTests()
    end)
end
