local function makeGame()
    local env = {}
    for key, value in pairs(_G) do env[key] = value end
    env.love = {
        graphics = {getDimensions = function() return 2560, 1440 end},
        event = {quit = function() end},
        mouse = {getPosition = function() return 1280, 720 end},
        keyboard = {isDown = function() return false end},
    }
    local game = assert(loadfile("src/main.lua", "t", env))()
    return game, env.love
end

local function equal(actual, expected, message)
    if actual ~= expected then
        error((message or "values differ") .. ": expected " .. tostring(expected)
            .. ", got " .. tostring(actual), 2)
    end
end

return function(register)
    register("F1 owns keyboard, pointer motion, and release until its overlay is dismissed", function()
        local game, love = makeGame()
        local session = {drag = {itemKey = 4}, mx = 10, my = 20}
        game.shopSession = session

        love.keypressed("f1")
        equal(game.devOverlay:isOpen(), true)
        love.keypressed("down")
        love.mousemoved(800, 600)
        love.mousereleased(800, 600, 1)
        equal(game.shopSession, session, "shop remains open behind the F1 overlay")
        equal(session.mx, 10, "overlay pointer motion does not reach the shop")
        equal(session.my, 20, "overlay pointer motion does not reach the shop")
        equal(session.drag.itemKey, 4, "overlay release does not end the shop drag")

        love.keypressed("escape")
        equal(game.devOverlay:isOpen(), false, "Escape dismisses F1 before the shop")
        equal(game.shopSession, session, "cancelling F1 preserves the merchant session")

        game.shopSession = nil
        love.keypressed("i")
        equal(game.inventoryVisible, true, "keyboard opens inventory")
        love.keyreleased("i")
        love.keypressed("i")
        equal(game.inventoryVisible, false, "release re-arms the toggle after mixed modal input")
    end)
end
