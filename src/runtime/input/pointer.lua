local Viewport = require("src.ui.viewport")
local InventoryUI = require("src.systems.inventory_ui")
local Layout2K = require("src.ui.layout_2k")
local ShopUI = require("src.ui.shop_ui")
local StoryObjectView = require("src.ui.story_object_view")

local Pointer = {}

function Pointer.install(game, love, RuntimeInput)
    local function canWorldInput()
        return RuntimeInput.canWorldInput(game)
    end
    local function isWorldPointerBlocked(x, y)
        return RuntimeInput.isWorldPointerBlocked(x, y)
    end
    local function getStoryView()
        return require("src.ui.story_view")
    end

    local function wheelmoved(x, y)
        if RuntimeInput.activeTarget(game) == "dev" then
            game.devOverlay:wheelmoved(x, y)
            return
        end
        if game.characterModal and game.characterModal:isOpen() then
            game.characterModal:handleWheel(y)
        end
    end

    local function mousemoved(x, y)
        local target = RuntimeInput.activeTarget(game)
        if target == "dev" then
            x, y = Viewport.mouseToLogical(x, y, love.graphics)
            if x then game.devOverlay:mousemoved(x, y) end
            return
        end
        if target == "shop" then
            local logicalX, logicalY = Viewport.mouseToLogical(x, y, love.graphics)
            if logicalX then ShopUI.handleMouseMoved(logicalX, logicalY, game) end
            return
        end
        if RuntimeInput.isGameplayAllowed(game) and game.inventoryVisible then
            local logicalX, logicalY = Viewport.mouseToLogical(x, y, love.graphics)
            InventoryUI:handleMouseMoved(logicalX, logicalY)
        end
    end

    local function mousepressed(x, y, button)
        x, y = Viewport.mouseToLogical(x, y, love.graphics)
        if not x then return end
        local target = RuntimeInput.activeTarget(game)
        if target ~= "world" then RuntimeInput.cancelMovement(game) end
        if target == "dev" then
            local entry = game.devOverlay:mousepressed(x, y, button)
            if entry then
                local started = game:launchDevScenario(entry)
                if started then game.devOverlay:close() end
            end
            return
        end
        if target == "terminal" then return end
        if target == "shop" then
            local shiftDown = love.keyboard and love.keyboard.isDown
                and (love.keyboard.isDown("lshift") or love.keyboard.isDown("rshift"))
            ShopUI.handleMousePress(x, y, button, game, shiftDown == true)
            return
        end
        if target == "story" then
            if game.storyIntro and game.storyIntro.phase == "dispatch" then
                if button == 1 then game:skipStoryIntro() end
                return
            end
            local StoryView = getStoryView()
            if StoryView and StoryView.hitTest and button == 1 then
                local kind, index = StoryView.hitTest(game, x, y)
                if kind then
                    RuntimeInput.cancelMovement(game)
                    game:storyPanelMouse(kind, index)
                end
            end
            return
        end
        local characterOpen = target == "character"
        if game.story and RuntimeInput.storyOverlayBlocksWorld(game) then
            RuntimeInput.cancelMovement(game)
            return
        end
        local StoryView = getStoryView()
        if game.story and StoryView and StoryView.hitTest and button == 1 then
            local kind, index = StoryView.hitTest(game, x, y)
            if kind then
                if canWorldInput() then game:storyPanelMouse(kind, index) end
                return
            end
        end
        -- Console clicks are consumed before the backpack sees an outside click
        -- as the start of a held-item drop.
        if isWorldPointerBlocked(x, y) then
            if button ~= 1 then return end
            local kind, index = Layout2K.hitTest(x, y, "hud")
            if kind == "badge" then
                if characterOpen then game.characterModal:close()
                else game:openCharacterModal() end
            elseif kind == "bag_hint" then
                game:setInventoryVisible(not game.inventoryVisible)
            elseif kind == "hotbar" and not characterOpen and not game.inventoryVisible then
                if game.inputSystem then
                    game.inputSystem:handleKey(tostring(index), nil, false)
                    game.selectedAbility = game.inputSystem:getPendingAbility()
                end
            end
            return
        end
        if button == 1 then RuntimeInput.cancelMovement(game) end
        if characterOpen then
            game.characterModal:handleMouse(x, y, button, game, game.progression)
            return
        end
        if game.inventoryVisible then
            InventoryUI:handleMouse(x, y, button, game.world)
            return
        end
        if game.story and button == 1 and game.inputSystem
            and not game.inputSystem:isInAimMode() and canWorldInput() then
            local picked = StoryObjectView.pickObject(game, x, y)
            if picked and game:approachStoryObject(picked) then return end
            local tileX, tileY = game.inputSystem:_screenToWorldTile(x, y)
            if tileX then
                for _, object in ipairs(game.storyScene and game.storyScene.objects or {}) do
                    if object.interactive and not object.entrance
                        and object.x == tileX and object.y == tileY then
                        if game:approachStoryObject(object.id) then return end
                    end
                end
            end
        end
        if game.inputSystem then
            if button == 1 then
                if game.inputSystem:isInAimMode() then
                    game.inputSystem:handleAimClick(x, y)
                else
                    game.inputSystem:handleClick(x, y)
                end
            elseif button == 2 and game.inputSystem:isInAimMode() then
                game.inputSystem:cancelAim()
            end
            game.selectedAbility = game.inputSystem:getPendingAbility()
        end
    end

    local function mousereleased(x, y, button)
        local target = RuntimeInput.activeTarget(game)
        if target ~= "shop" then return end
        x, y = Viewport.mouseToLogical(x, y, love.graphics)
        if not x then return end
        ShopUI.handleMouseRelease(x, y, button, game)
    end

    love.wheelmoved = wheelmoved
    love.mousemoved = mousemoved
    love.mousepressed = mousepressed
    love.mousereleased = mousereleased
end

return Pointer
