local function makeGame()
    local env = {}
    for key, value in pairs(_G) do env[key] = value end
    local quits = {}
    env.love = {
        graphics = {getDimensions = function() return 2560, 1440 end},
        event = {quit = function(code) quits[#quits + 1] = code end},
        mouse = {getPosition = function() return 1280, 720 end},
        keyboard = {isDown = function() return false end},
    }
    local baseRequire = require
    env.require = function(name)
        if name == "src.systems.map_renderer" or name == "src.systems.render" then
            local module = assert(loadfile(name:gsub("%.", "/") .. ".lua", "t", env))()
            module.init = nil
            return module
        end
        return baseRequire(name)
    end
    local game = assert(loadfile("src/main.lua", "t", env))()
    game.smokeMode = true
    assert(game:initializeFreshRun())
    game.storyIntro.phase = "ready"
    game.storyIntro.elapsed = game.storyIntro.duration
    return game, env.love, quits
end

return function(register)
    register("true story intro and ending Esc exit without dismissing the root", function()
        local game, love, quits = makeGame()
        assert(game.story.panel.kind == "intro")
        love.keypressed("escape")
        assert(quits[1] == 0, "Escape at the intro root should exit normally")
        assert(game.story.panel.kind == "intro", "root Escape must not clear the intro state")

        quits[1] = nil
        game.story.phase = "departed"
        game.story.panel = {kind = "ending", selected = 1, choices = {{id = "quit"}}}
        love.keypressed("backspace")
        assert(#quits == 0 and game.story.panel.kind == "ending",
            "Backspace must not dismiss the departure ending")
        love.keypressed("escape")
        assert(quits[1] == 0 and game.story.panel.kind == "ending",
            "Escape at the departure ending exits without leaving a stuck departed run")
    end)

    register("story wolf-action lock blocks keyboard and mouse route controls", function()
        local game, love = makeGame()
        game.story.panel = nil
        game.story.phase = "camp"
        game.storyAction = {action = "howl", elapsed = 0, duration = 0.9}
        local opened = 0
        game.story.openMap = function() opened = opened + 1 end
        local clicks = 0
        game.inputSystem.handleClick = function() clicks = clicks + 1 end
        love.keypressed("m")
        love.mousepressed(1280, 720, 1)
        assert(opened == 0, "map cannot open during the wolf action animation")
        assert(clicks == 0, "world clicks cannot issue tactics during the wolf action animation")
    end)

    register("area transfer clears floating combat labels but keeps the log", function()
        local game = makeGame()
        assert(game:startStorySurvivor("sword"))
        game.story.panel, game.story.phase = nil, "camp"
        local feedback = game.combatFeedback
        local playerId = game:getPlayerId()
        game.events:emit("DamageDealt", {
            source = playerId, target = playerId, actualDamage = 2,
            wasCrit = false, wasBlocked = false, isDot = false,
        })
        local history = feedback:getLog()
        assert(#feedback.labels > 0 and #history > 0)

        game.story.pendingTravelArea = "convoy"
        game.story.pendingTravelCostMinutes = 120
        game.story.pendingTravelFrom = "village"
        local arrived, reason = game:arriveStoryArea("convoy")
        assert(arrived, reason)

        assert(#feedback.labels == 0, "map transitions should not carry combat float text")
        local retained = feedback:getLog()
        assert(#retained == #history and retained[#retained].text == history[#history].text,
            "combat history remains available after travel")
    end)

    register("inventory and character panels keep keys without leaking story shortcuts", function()
        local game, love = makeGame()
        game.story.panel = nil
        game.story.phase = "camp"
        local journalOpens, inventoryKeys, modalKeys = 0, {}, 0
        game.story.openJournal = function() journalOpens = journalOpens + 1 end
        local ui = require("src.systems.inventory_ui")
        local oldHandleKey = ui.handleKey
        ui.handleKey = function(_, key) inventoryKeys[#inventoryKeys + 1] = key end
        game.inventoryVisible = true
        love.keypressed("right", nil, true)
        love.keypressed("j")
        assert(inventoryKeys[1] == "right" and inventoryKeys[2] == "j",
            "repeated/modal keys still reach the open inventory")
        assert(journalOpens == 0, "J cannot escape the inventory modal")
        love.keypressed("i")
        assert(game.inventoryVisible == false, "I closes the open inventory modal")
        ui.handleKey = oldHandleKey

        game.characterModal = {
            isOpen = function() return true end,
            handleKey = function(_, key) modalKeys = modalKeys + 1 end,
            close = function() end,
        }
        love.keypressed("f")
        love.keypressed("m")
        assert(modalKeys == 2, "character-modal keys remain navigable")
        assert(journalOpens == 0, "M/J/F do not become world clues through the character modal")
    end)
end
