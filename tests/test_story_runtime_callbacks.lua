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

local function findWolfHint(game)
    for _, entry in ipairs(game.combatFeedback:getLog()) do
        if entry.text:find("远处传来狼嚎", 1, true) then return entry.text end
    end
    return nil
end

local function countWolfHints(game)
    local count = 0
    for _, entry in ipairs(game.combatFeedback:getLog()) do
        if entry.text:find("远处传来狼嚎", 1, true) then count = count + 1 end
    end
    return count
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

    register("true-story wolf defeat grants progression and persists without ending the run", function()
        local game = makeGame()
        assert(game:startStorySurvivor("sword"))
        game.story.panel, game.story.phase = nil, "camp"
        assert(not findWolfHint(game), "the village must not reveal the forest direction")
        local bossHints = {}
        game.events:on("BossHint", function(data) bossHints[#bossHints + 1] = data end)
        game.runLifecycle = require("src.core.run_lifecycle").createRunLifecycle(
            game, game.world, game.events, {
                playerId = game:getPlayerId(),
                initializeFreshRun = function(currentGame) return currentGame:initializeFreshRun() end,
            })

        -- Stage the existing story travel hand-offs rather than simulating a
        -- player walkthrough; the forest is reached through the convoy route.
        game.story.pendingTravelArea = "convoy"
        game.story.pendingTravelCostMinutes = 180
        game.story.pendingTravelFrom = "village"
        local arrived, reason = game:arriveStoryArea("convoy")
        assert(arrived, reason)
        assert(not findWolfHint(game), "the convoy must not reveal the forest direction")
        game.story.jobStatus = "marked"
        game.story.pendingTravelArea = "forest"
        game.story.pendingTravelCostMinutes = 60
        game.story.pendingTravelFrom = "convoy"
        arrived, reason = game:arriveStoryArea("forest")
        assert(arrived, reason)

        local world, playerId = game.world, game:getPlayerId()
        local wolfId = assert(game.bossSpawn and game.bossSpawn.entity, "forest should spawn its story wolf")
        assert(#bossHints == 1, "first real forest arrival should emit one hint")
        assert(bossHints[1].entity == wolfId
            and bossHints[1].direction == game.bossSpawn.direction,
            "direction cue must use the generated living wolf spawn")
        local compass = {
            n = "北方", ne = "东北方", e = "东方", se = "东南方",
            s = "南方", sw = "西南方", w = "西方", nw = "西北方",
        }
        local expectedHint = "远处传来狼嚎，似乎在" .. compass[game.bossSpawn.direction] .. "……"
        assert(findWolfHint(game) == expectedHint,
            "BossHint feedback should show the authored Chinese compass clue")
        local wolf = assert(world:getComponent(wolfId, "Actor"))
        assert(wolf.isBoss and wolf.prototypeId == "mad_blue_wolf")
        local player = assert(world:getComponent(playerId, "Player"))
        local xpEvents = {}
        game.events:on("XPGained", function(data) xpEvents[#xpEvents + 1] = data end)

        local playerPosition = assert(world:getComponent(playerId, "Position"))
        local lootId = world:spawn({
            Position = {x = playerPosition.x, y = playerPosition.y},
            InventoryItem = {itemId = "story_persistence_test_loot", quantity = 2},
        })
        local fog = assert(game:getSystem("FogOfWar"))
        fog.explored[1][1] = true

        local survivor
        for _, result in ipairs(world:query({"Actor", "AIState", "Stats", "Position"})) do
            if result.id ~= wolfId then survivor = result; break end
        end
        assert(survivor, "forest should retain another actor besides the wolf")
        local survivorPrototypeId = survivor.components.Actor.prototypeId
        local survivorHp = survivor.components.Stats.current.hp
        assert(survivorHp > 1, "fixture actor must have room to record damage")
        survivorHp = survivorHp - 1
        survivor.components.Stats.current.hp = survivorHp
        local survivorPosition = {
            x = survivor.components.Position.x,
            y = survivor.components.Position.y,
        }

        game.events:emit("EntityDied", {entity = wolfId, killer = playerId})
        assert(game.story.wolfDefeated and game.bossDefeated, "wolf death updates the story outcome")
        assert(game.gameState == "playing" and game.runLifecycle:isGameplayActionAllowed(),
            "the optional wolf must not end or lock normal story play")
        assert(#xpEvents == 1 and xpEvents[1].target == wolfId and xpEvents[1].amount == wolf.xpReward,
            "the real death event awards the wolf's progression XP")
        assert(player.level > 1 or (player.currentXP or 0) > 0,
            "wolf XP advances the survivor's progression")

        arrived, reason = game:arriveStoryArea("church")
        assert(arrived, reason)
        arrived, reason = game:arriveStoryArea("forest")
        assert(arrived, reason)
        assert(#bossHints == 1, "returning after wolf death must neither duplicate nor emit the hint")
        assert(countWolfHints(game) == 1, "the forest direction must remain a one-shot clue")

        local wolves = 0
        for _, result in ipairs(world:query({"Actor"})) do
            if result.components.Actor.prototypeId == "mad_blue_wolf" then wolves = wolves + 1 end
        end
        assert(wolves == 0, "a defeated story wolf must not respawn on forest reload")
        assert(world:getComponent(wolfId, "Actor") == nil, "the original defeated wolf stays gone")
        assert(game.visibleBoss == nil, "the defeated wolf is no longer visible as a boss")
        assert(fog.explored[1][1] == true, "forest exploration survives the area reload")

        local restoredLoot
        for _, result in ipairs(world:query({"InventoryItem", "Position"})) do
            if result.id == lootId or result.components.InventoryItem.itemId == "story_persistence_test_loot" then
                restoredLoot = result
                break
            end
        end
        assert(restoredLoot and restoredLoot.components.InventoryItem.quantity == 2,
            "loose loot survives leaving and revisiting the forest")

        local restoredSurvivor
        for _, result in ipairs(world:query({"Actor", "AIState", "Stats", "Position"})) do
            if result.components.Actor.prototypeId == survivorPrototypeId
                and result.components.Stats.current.hp == survivorHp
                and result.components.Position.x == survivorPosition.x
                and result.components.Position.y == survivorPosition.y then
                restoredSurvivor = result
                break
            end
        end
        assert(restoredSurvivor, "a surviving actor retains its damaged HP across the area reload")
        assert(game.gameState == "playing" and game.runLifecycle:isGameplayActionAllowed(),
            "normal play remains available after returning to the forest")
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
