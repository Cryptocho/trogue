-- Input routing owns modal priority so every callback takes the same path.
local RuntimeInput = {}
local Viewport = require("src.ui.viewport")
local InventoryUI = require("src.systems.inventory_ui")
local Layout2K = require("src.ui.layout_2k")
local ShopUI = require("src.ui.shop_ui")
local RothenforstInteriors = require("src.story.rothenforst_interiors")

function RuntimeInput.isGameplayAllowed(game)
    if game.gameState ~= "playing" then return false end
    if game.runLifecycle then
        return game.runLifecycle:isGameplayActionAllowed() == true
    end
    return true
end

function RuntimeInput.storyOverlayBlocksWorld(game)
    return game.story ~= nil and (
        game.story.panel ~= nil
        or game.shopSession ~= nil
        or (game.storyIntro and game.storyIntro.phase == "dispatch")
        or game.storyAction ~= nil
        or game.story.phase == "departed"
    )
end

function RuntimeInput.canWorldInput(game)
    if not RuntimeInput.isGameplayAllowed(game) or RuntimeInput.storyOverlayBlocksWorld(game) then return false end
    if game.inventoryVisible or (game.characterModal and game.characterModal:isOpen()) then return false end
    if game.turnSystem and not game.turnSystem:isInputAllowed() then return false end
    return true
end

function RuntimeInput.isWorldPointerBlocked(x, y)
    return Layout2K.inside(Layout2K.CONSOLE, x, y)
end

function RuntimeInput.updateHeld(game, love)
    if RuntimeInput.storyOverlayBlocksWorld(game) then
        game._down_tab, game._down_i, game._down_p = false, false, false
        return
    end
    for _, key in ipairs({"tab", "i"}) do
        if love.keyboard.isDown(key) then
            if not game["_down_" .. key] then
                game["_down_" .. key] = true
                if game.characterModal and game.characterModal:isOpen() then
                    if key == "tab" then game.characterModal:handleKey("tab") end
                elseif RuntimeInput.isGameplayAllowed(game) then
                    game:setInventoryVisible(not game.inventoryVisible)
                end
            end
        else
            game["_down_" .. key] = false
        end
    end
    if love.keyboard.isDown("p") then
        if not game._down_p then
            game._down_p = true
            if RuntimeInput.isGameplayAllowed(game) and not game.inventoryVisible
                and not (game.characterModal and game.characterModal:isOpen()) and game.inputSystem then
                game.inputSystem:handlePickup()
            end
        end
    else
        game._down_p = false
    end
end

function RuntimeInput.install(game, love)
    local function isGameplayAllowed() return RuntimeInput.isGameplayAllowed(game) end
    local function canWorldInput() return RuntimeInput.canWorldInput(game) end
    local function storyOverlayBlocksWorld() return RuntimeInput.storyOverlayBlocksWorld(game) end
    local function isWorldPointerBlocked(x, y)
        return RuntimeInput.isWorldPointerBlocked(x, y)
    end
    local function handleWorldKey(key, scancode, isrepeat)
        if game.inputSystem then
            game.inputSystem:handleKey(key, scancode, isrepeat)
            game.selectedAbility = game.inputSystem:getPendingAbility()
        end
    end
    local function getStoryView()
        return require("src.ui.story_view")
    end

    local function keypressed(key, scancode, isrepeat)
        if key == "f1" then
            if isrepeat then return end
            if game.devOverlay then
                if game.devOverlay:isOpen() then game.devOverlay:close()
                else game.devOverlay:open() end
            end
            return
        end
        if game.devOverlay and game.devOverlay:isOpen() then
            if isrepeat then return end
            local entry = game.devOverlay:keypressed(key)
            if entry then
                local started = game:launchDevScenario(entry)
                if started then game.devOverlay:close() end
            end
            return
        end
        if key == "escape" and isrepeat then return end
        if not isGameplayAllowed() then
            if isrepeat then return end
            if key == "escape" then
                love.event.quit(0)
                return
            end
            if game.runLifecycle and (key == "r" or key == "enter" or key == "return") then
                local lifecycleKey = key == "return" and "enter" or key
                local handled, reason = game.runLifecycle:handleKey(lifecycleKey)
                if not handled and reason then print(reason) end
            end
            return
        end

        if game.shopSession then
            if not isrepeat then ShopUI.handleKey(key, game) end
            return
        end

        if game.story and game.story.panel then
            local kind = game.story.panel.kind
            if key == "escape" and (kind == "intro" or kind == "ending") then
                love.event.quit(0)
                return
            end
            if key == "backspace" and kind == "ending" then return end
            local navigationKey = key == "up" or key == "down" or key == "left" or key == "right"
                or key == "w" or key == "a" or key == "s" or key == "d"
            if isrepeat and not navigationKey then return end
            game:handleStoryPanelKey(key)
            return
        end

        local toggleKey = key == "tab" or key == "i"
        local toggleLatch = toggleKey and ("_down_" .. key) or nil
        local toggleWasDown = toggleLatch and game[toggleLatch] or false
        if toggleLatch and not isrepeat then game[toggleLatch] = true end

        local characterOpen = game.characterModal and game.characterModal:isOpen()
        if key == "escape" then
            if game.gameState ~= "playing" then
                love.event.quit(0)
                return
            end
            if characterOpen then
                game.characterModal:close()
                return
            end
            if game.inventoryVisible then
                game:setInventoryVisible(false)
                return
            end
            if game.inputSystem and game.inputSystem:isInAimMode() then
                game.inputSystem:cancelAim()
                game.selectedAbility = nil
                return
            end
            love.event.quit(0)
            return
        end

        if characterOpen then
            if key == "k" then game.characterModal:close()
            else game.characterModal:handleKey(key) end
            return
        end

        if game.inventoryVisible and key == "k" then
            game:openCharacterModal()
            return
        end

        if game.inventoryVisible then
            if toggleKey then
                if not isrepeat and not toggleWasDown then game:setInventoryVisible(false) end
            else
                InventoryUI:handleKey(key, game.world)
            end
            return
        end

        if isrepeat then return end
        if toggleKey then
            if toggleWasDown then return end
            if canWorldInput() then game:setInventoryVisible(true) end
            return
        elseif key == "p" then
            local alreadyDown = game._down_p
            game._down_p = true
            if alreadyDown then return end
        end

        if game.story and canWorldInput() then
            if key == "m" then
                if game.currentMapType ~= "thorsby"
                    and not RothenforstInteriors.isInterior(game.currentMapType) then
                    game:openStoryMap()
                end
                return
            end
            if key == "j" then game:openStoryJournal(); return end
            if key == "r" then game:searchNearby(); return end
            if key == "f" then
                game:updateStoryFocus()
                if game.storyFocus then game:interactStoryObject(game.storyFocus.id) end
                return
            end
        end

        if game.story and not canWorldInput() then return end
        if key == "k" then
            game:openCharacterModal()
            return
        end
        handleWorldKey(key, scancode, isrepeat)
    end

    local function keyreleased(key)
        if key == "tab" or key == "i" then
            game["_down_" .. key] = false
        elseif key == "p" then
            game._down_p = false
        end
    end

    local function wheelmoved(x, y)
        if game.devOverlay and game.devOverlay:isOpen() then
            game.devOverlay:wheelmoved(x, y)
            return
        end
        if game.characterModal and game.characterModal:isOpen() then
            game.characterModal:handleWheel(y)
        end
    end

    local function mousemoved(x, y)
        if game.devOverlay and game.devOverlay:isOpen() then
            x, y = Viewport.mouseToLogical(x, y, love.graphics)
            if x then game.devOverlay:mousemoved(x, y) end
            return
        end
        if isGameplayAllowed() and game.shopSession then
            local logicalX, logicalY = Viewport.mouseToLogical(x, y, love.graphics)
            if logicalX then ShopUI.handleMouseMoved(logicalX, logicalY, game) end
            return
        end
        if isGameplayAllowed() and game.inventoryVisible then
            local logicalX, logicalY = Viewport.mouseToLogical(x, y, love.graphics)
            InventoryUI:handleMouseMoved(logicalX, logicalY)
        end
    end

    local function mousepressed(x, y, button)
        x, y = Viewport.mouseToLogical(x, y, love.graphics)
        if not x then return end
        if game.devOverlay and game.devOverlay:isOpen() then
            local entry = game.devOverlay:mousepressed(x, y, button)
            if entry then
                local started = game:launchDevScenario(entry)
                if started then game.devOverlay:close() end
            end
            return
        end
        if not isGameplayAllowed() then return end
        if game.shopSession then
            local shiftDown = love.keyboard and love.keyboard.isDown
                and (love.keyboard.isDown("lshift") or love.keyboard.isDown("rshift"))
            ShopUI.handleMousePress(x, y, button, game, shiftDown == true)
            return
        end
        if game.story and game.story.panel then
            if game.storyIntro and game.storyIntro.phase == "dispatch" then
                if button == 1 then game:skipStoryIntro() end
                return
            end
            local StoryView = getStoryView()
            if StoryView and StoryView.hitTest and button == 1 then
                local kind, index = StoryView.hitTest(game, x, y)
                if kind then game:storyPanelMouse(kind, index) end
            end
            return
        end
        local characterOpen = game.characterModal and game.characterModal:isOpen()
        if game.story and storyOverlayBlocksWorld() then return end
        local StoryView = getStoryView()
        if game.story and StoryView and StoryView.hitTest and button == 1 then
            local kind, index = StoryView.hitTest(game, x, y)
            if kind then
                if canWorldInput() then game:storyPanelMouse(kind, index) end
                return
            end
        end
        -- Consume console clicks before the backpack can interpret an outside
        -- click as the start of a held-item drop.
        if isWorldPointerBlocked(x, y) then
            if button ~= 1 then return end
            local kind, index = Layout2K.hitTest(x, y, "hud")
            if kind == "badge" then
                if characterOpen then game.characterModal:close() else game:openCharacterModal() end
            elseif kind == "bag_hint" then
                game:setInventoryVisible(not game.inventoryVisible)
            elseif kind == "hotbar" and not characterOpen and not game.inventoryVisible then
                handleWorldKey(tostring(index), nil, false)
            end
            return
        end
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
            local picked = StoryView and StoryView.pickObject
                and StoryView.pickObject(game, x, y)
            if picked and game:approachStoryObject(picked) then return end
            local tileX, tileY = game.inputSystem:_screenToWorldTile(x, y)
            if tileX then
                for _, object in ipairs(game.storyScene and game.storyScene.objects or {}) do
                    if object.interactive and object.x == tileX and object.y == tileY then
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
        if game.devOverlay and game.devOverlay:isOpen() then return end
        if not isGameplayAllowed() or not game.shopSession then return end
        x, y = Viewport.mouseToLogical(x, y, love.graphics)
        if not x then return end
        ShopUI.handleMouseRelease(x, y, button, game)
    end

    love.keypressed = keypressed
    love.keyreleased = keyreleased
    love.wheelmoved = wheelmoved
    love.mousemoved = mousemoved
    love.mousepressed = mousepressed
    love.mousereleased = mousereleased
end

return RuntimeInput
