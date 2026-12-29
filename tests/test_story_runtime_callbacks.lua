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

local function arriveStoryForest(game)
    game.story.panel, game.story.phase = nil, "camp"
    game.story.pendingTravelArea = "convoy"
    game.story.pendingTravelCostMinutes = 180
    game.story.pendingTravelFrom = "village"
    local arrived, reason = game:arriveStoryArea("convoy")
    assert(arrived, reason)
    game.story.timber.jobStatus = "marked"
    game.story.pendingTravelArea = "forest"
    game.story.pendingTravelCostMinutes = 60
    game.story.pendingTravelFrom = "convoy"
    arrived, reason = game:arriveStoryArea("forest")
    assert(arrived, reason)
    return assert(game.bossSpawn and game.bossSpawn.entity)
end

return function(register)
    register("survivor selection Escape opens a cancel-first exit confirmation", function()
        local game, love, quits = makeGame()
        game.storyIntro.dialogueT = 1
        love.keypressed("enter")
        assert(game.story.panel.kind == "selection", "the opening response should show survivor selection")
        love.keypressed("right")
        love.keypressed("enter")
        assert(game.story.selectedSurvivor == "guard", "the selected survivor should persist")

        local selectionPanel = game.story.panel
        love.keypressed("escape")
        assert(game.exitConfirmation and game.exitConfirmation.selected == 1,
            "Escape should open the dialog with cancel focused")
        assert(game.story.panel == selectionPanel and game.story.selectedSurvivor == "guard",
            "opening the dialog must preserve the selection panel and chosen survivor")
        assert(#quits == 0, "opening the dialog must not exit the game")

        love.keypressed("enter")
        assert(not game.exitConfirmation and #quits == 0,
            "Enter on the default cancel action must return to selection")
        love.keypressed("escape")
        assert(game.exitConfirmation, "Escape should reopen the dialog after canceling")
        love.keypressed("escape")
        assert(not game.exitConfirmation and game.story.panel == selectionPanel
            and game.story.selectedSurvivor == "guard",
            "Escape in the dialog should cancel without changing the selection")
        love.keypressed("escape")
        love.keypressed("down")
        assert(game.exitConfirmation.selected == 2, "keyboard navigation should focus exit")
        love.keypressed("enter")
        assert(#quits == 1 and quits[1] == 0 and not game.exitConfirmation,
            "confirming the focused exit action should quit the game")
    end)

    register("survivor selection back button uses the same mouse exit confirmation", function()
        local game, love, quits = makeGame()
        game.storyIntro.dialogueT = 1
        love.keypressed("enter")
        love.keypressed("right")
        love.keypressed("enter")
        local selectionPanel = game.story.panel

        local Layout = require("src.ui.story_layout")
        local x, y = Layout.target(game, "back")
        love.mousepressed(x, y, 1)
        assert(game.exitConfirmation and game.exitConfirmation.selected == 1,
            "clicking the existing back button should open the cancel-first dialog")
        assert(game.story.panel == selectionPanel and game.story.selectedSurvivor == "guard",
            "opening the mouse dialog must preserve the current selection")
        assert(#quits == 0, "opening by mouse must not exit")

        x, y = Layout.target(game, "exitCancel")
        love.mousepressed(x, y, 1)
        assert(not game.exitConfirmation and game.story.panel == selectionPanel
            and game.story.selectedSurvivor == "guard",
            "mouse cancel should return unchanged to survivor selection")

        x, y = Layout.target(game, "back")
        love.mousepressed(x, y, 1)
        x, y = Layout.target(game, "exitConfirm")
        love.mousepressed(x, y, 1)
        assert(#quits == 1 and quits[1] == 0,
            "clicking confirm should exit through the normal LÖVE callback")
    end)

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

    register("survivor energy baseline precedes recalculation and receives progression growth", function()
        for _, survivor in ipairs({{id = "sword", energy = 50}, {id = "guard", energy = 40}}) do
            local game = makeGame()
            assert(game:startStorySurvivor(survivor.id))
            local playerId = game:getPlayerId()
            local stats = assert(game.world:getComponent(playerId, "Stats"))
            assert(stats.max.energy == survivor.energy and stats.current.energy == survivor.energy,
                survivor.id .. " should start at the selected current/max energy")
            assert(stats._baseMaxEnergy == survivor.energy,
                survivor.id .. " baseline must be set before loadout/passive recalculation")

            assert(game.ruleEngine:recalculateStats(playerId))
            assert(stats.max.energy == survivor.energy,
                survivor.id .. " recalculation must preserve the selected energy baseline")

            local player = assert(game.world:getComponent(playerId, "Player"))
            assert(game.progression:awardExperience(playerId, player.nextLevelXP))
            assert(player.level == 2)
            assert(stats.max.energy == survivor.energy + 5,
                survivor.id .. " level-up should add exactly five max energy")
            assert(stats.current.energy == stats.max.energy,
                survivor.id .. " level-up recovery should respect the new maximum")
        end
    end)

    register("wolf pounce emits timed story action and cue then snaps tween to landing", function()
        local game, love = makeGame()
        assert(game:startStorySurvivor("sword"))
        local wolfId = arriveStoryForest(game)
        local world = game.world
        local map = assert(game:getSystem("MapRenderer"))
        local playerId = game:getPlayerId()

        local function walkable(x, y)
            local row = map.savedMapData[y]
            local tile = row and row:sub(x, x)
            return (tile == "." or tile == ",") and not map:isSolid(x, y)
        end
        local function clearOfOthers(x, y)
            for _, result in ipairs(world:query({"Position"})) do
                local pos, c = result.components.Position, result.components
                if result.id ~= wolfId and result.id ~= playerId
                    and pos.x == x and pos.y == y
                    and (c.Actor or c.Player or c.Solid) then
                    return false
                end
            end
            return true
        end
        local source, target
        for y = 2, map.height - 1 do
            for x = 2, map.width - 4 do
                local open = true
                for dx = 0, 3 do
                    if not walkable(x + dx, y) or not clearOfOthers(x + dx, y) then
                        open = false
                        break
                    end
                end
                if open then source, target = {x = x, y = y}, {x = x + 3, y = y}; break end
            end
            if source then break end
        end
        assert(source, "forest should contain a clear straight pounce lane")

        world:setComponent(wolfId, "Position", source)
        world:setComponent(playerId, "Position", target)
        local cues = {}
        game.storyAudio = {play = function(_, cue) cues[#cues + 1] = cue; return true end}
        local used = {}
        game.events:on("AbilityUsed", function(data)
            if data.entity == wolfId and data.abilityId == "wolf_pounce" then
                used[#used + 1] = data
            end
        end, 200)
        game.events:emit("AbilityUse", {
            entity = wolfId, abilityId = "wolf_pounce", targetX = target.x, targetY = target.y,
        })

        assert(#used == 1, "the real wolf pounce rule/event should resolve exactly once")
        local action = assert(game.storyAction)
        assert(action.action == "pounce" and action.entity == wolfId)
        assert(action.elapsed == 0 and action.duration == 0.82)
        assert(action.startX == source.x and action.startY == source.y)
        assert(action.landingX == target.x - 1 and action.landingY == target.y)
        assert(#cues == 1 and cues[1] == "pounce",
            "story action should send one pounce audio cue at cast completion")
        local landing = world:getComponent(wolfId, "Position")
        assert(landing.x == action.landingX and landing.y == action.landingY)
        local tween = assert(world:getComponent(wolfId, "PositionTween"))
        assert(tween.active and tween.visualX == source.x and tween.visualY == source.y,
            "the story action owns the in-flight pose while the world tween is paused")

        -- Hold the world simulation behind an inspect panel so this check only
        -- exercises completion of the real pounce event, not a following AI turn.
        game.story.panel = {kind = "inspect", selected = 1, choices = {}}
        love.update(action.duration)
        assert(game.storyAction == nil)
        assert(tween.active == false, "completion must retire the stale relocation tween")
        assert(tween.targetX == action.landingX and tween.targetY == action.landingY)
        assert(tween.visualX == action.landingX and tween.visualY == action.landingY,
            "the wolf must remain visibly at its logical pounce landing")
    end)

    register("player death and R restart return to the survivor choice", function()
        local game, love = makeGame()
        assert(game:startStorySurvivor("guard"))
        local playerId = game:getPlayerId()
        game.runLifecycle = require("src.core.run_lifecycle").createRunLifecycle(
            game, game.world, game.events, {
                playerId = playerId,
                initializeFreshRun = function(currentGame) return currentGame:initializeFreshRun() end,
            })

        game.events:emit("EntityDied", {entity = playerId})
        assert(game.gameState == "gameover")
        love.keypressed("r")
        assert(game.gameState == "playing")
        assert(game:getPlayerId() == nil, "restart should not carry the dead survivor into the fresh run")
        assert(game.story.panel and game.story.panel.kind == "intro")
        assert(game:chooseStory(1), "the fresh intro should remain actionable")
        assert(game.story.panel.kind == "selection")
        local choices = {}
        for _, option in ipairs(game.story.panel.choices) do choices[option.id] = true end
        assert(choices.sword and choices.guard and choices.confirm_survivor,
            "R should return to an actionable choice of either survivor")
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
        game.story.timber.jobStatus = "marked"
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
