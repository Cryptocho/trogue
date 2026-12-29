local CharacterModal = require("src.ui.character_modal")
local InventoryUI = require("src.systems.inventory_ui")

local function assertEqual(actual, expected, message)
    if actual ~= expected then
        error((message or "values differ") .. ": expected " .. tostring(expected)
            .. ", got " .. tostring(actual), 2)
    end
end

local function assertTrue(value, message)
    if not value then error(message or "expected true", 2) end
end

local function makeGame()
    local env = {}
    for key, value in pairs(_G) do env[key] = value end
    local trace = {quit = nil}
    env.love = {
        graphics = {getDimensions = function() return 2560, 1440 end},
        event = {quit = function(code) trace.quit = code end},
    }
    local game = assert(loadfile("src/main.lua", "t", env))()
    game.characterModal = CharacterModal.create()
    return game, env.love, trace
end

return function(register)
    register("Escape closes modal layers, cancels aim, then cleanly exits once", function()
        local game, callbacks, trace = makeGame()

        callbacks.keypressed("escape", "escape", true)
        assertEqual(trace.quit, nil, "repeat Escape is ignored")

        game.characterModal:open()
        callbacks.keypressed("escape")
        assertTrue(not game.characterModal:isOpen(), "first Escape closes the character modal")
        assertEqual(trace.quit, nil)

        local world = require("src.core.ecs").createWorld()
        local playerId = world:spawn({
            Player = {}, Position = {x = 1, y = 1},
            Inventory = {
                gridCols = 10, gridRows = 8,
                slots = {[1] = {[2] = 2}},
                items = {[2] = {itemId = "consumable_bandage", row = 1, col = 2}},
            },
        })
        game.world, game.playerId = world, playerId
        game.turnCount = 11
        game:setInventoryVisible(true)
        InventoryUI.heldItemKey, InventoryUI.heldItemId = 2, "consumable_bandage"
        callbacks.keypressed("escape")
        assertTrue(not game.inventoryVisible, "Escape closes the backpack")
        assertEqual(world:getComponent(playerId, "Inventory").slots[1][2], 2,
            "closing a held item keeps its original occupied slot")
        assertEqual(world:getComponent(playerId, "Inventory").items[2].itemId,
            "consumable_bandage", "closing never discards the item")
        assertEqual(trace.quit, nil)

        local aim = true
        game.inputSystem = {
            isInAimMode = function() return aim end,
            cancelAim = function() aim = false end,
        }
        game.selectedAbility = "basic_attack"
        callbacks.keypressed("escape")
        assertEqual(aim, false, "Escape cancels active aiming")
        assertEqual(game.selectedAbility, nil)
        assertEqual(trace.quit, nil)
        assertEqual(game.turnCount, 11, "Escape consumes no player turn")

        callbacks.keypressed("escape")
        assertEqual(trace.quit, 0, "unlayered Escape requests a clean process exit")
    end)

    register("inventory toggle respects key release across callback routing", function()
        local game, callbacks = makeGame()
        callbacks.keypressed("i")
        assertTrue(game.inventoryVisible, "I opens the backpack")
        callbacks.keypressed("i")
        assertTrue(game.inventoryVisible, "a held I key cannot toggle the panel twice")
        callbacks.keyreleased("i")
        callbacks.keypressed("i")
        assertTrue(not game.inventoryVisible, "release re-arms I for the next press")
    end)

    register("terminal Escape exits directly and leaves Enter continuation unchanged", function()
        local game, callbacks, trace = makeGame()
        game.gameState = "victory"
        game.inventoryVisible = true
        game.characterModal:open()
        callbacks.keypressed("escape")
        assertEqual(trace.quit, 0)
        assertTrue(game.inventoryVisible and game.characterModal:isOpen(),
            "terminal Escape does not route through prior overlays")

        local handled
        game.runLifecycle = {handleKey = function(_, key)
            handled = key
            return true
        end}
        callbacks.keypressed("enter")
        assertEqual(handled, "enter", "Escape does not replace the existing victory continuation")
        assertEqual(trace.quit, 0)

        local dead, deadCallbacks, deadTrace = makeGame()
        dead.gameState = "gameover"
        deadCallbacks.keypressed("escape")
        assertEqual(deadTrace.quit, 0, "gameover Escape also exits directly")
    end)
end
