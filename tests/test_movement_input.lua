local function equal(actual, expected, message)
    if actual ~= expected then
        error((message or "values differ") .. ": expected " .. tostring(expected)
            .. ", got " .. tostring(actual), 2)
    end
end

local function truthy(value, message)
    if not value then error(message or "expected true", 2) end
end

local function copy(source)
    local result = {}
    for key, value in pairs(source) do result[key] = value end
    return result
end

local function createFixture(options)
    options = options or {}
    local ECS = require("src.core.ecs")
    local Events = require("src.core.events")
    local Terrain = require("src.core.terrain")
    local world = ECS.createWorld()
    world.eventBus = Events.createEventBus()
    local width, height = options.width or 8, options.height or 8
    local rows = {}
    for y = 1, height do rows[y] = string.rep(".", width) end
    local walls = options.walls or (options.wall and {options.wall}) or {}
    for _, wall in ipairs(walls) do
        local row = rows[wall.y]
        rows[wall.y] = row:sub(1, wall.x - 1) .. "#" .. row:sub(wall.x + 1)
    end
    Terrain.set(world, Terrain.create(rows, "forest"))
    local playerId = world:spawn({
        Player = {},
        Position = {x = options.playerX or 2, y = options.playerY or 2},
        Stats = {current = {hp = 20}},
    })
    if options.enemy then
        local components = {
            Actor = {},
            Position = {x = options.enemy.x, y = options.enemy.y},
        }
        if options.enemy.neutral then
            components.Neutral = {}
            components.AIState = {state = "idle"}
        end
        world:spawn(components)
    end

    local systems = {}
    local function add(template)
        local system = copy(template)
        world:addSystem(system)
        systems[system.name] = system
        return system
    end
    local turnSystem = add(require("src.systems.turn"))
    local tweenSystem = add(require("src.systems.tween_system"))
    add(require("src.systems.movement"))
    local inputSystem = add(require("src.systems.input"))
    inputSystem:setTurnSystem(turnSystem)
    if options.fogRange then
        local fog = add(require("src.systems.fog_of_war"))
        fog:loadMap(width, height)
        fog.viewRange = options.fogRange
        fog:update(world, 0)
    end

    local overlay = {openState = false}
    function overlay:isOpen() return self.openState end
    function overlay:open() self.openState = true end
    function overlay:close() self.openState = false end
    local game = {
        gameState = "playing",
        world = world,
        inputSystem = inputSystem,
        turnSystem = turnSystem,
        inventoryVisible = false,
        devOverlay = overlay,
    }
    local love = {
        graphics = {getDimensions = function() return 2560, 1440 end},
        keyboard = {isDown = function() return false end},
        event = {quit = function() end},
    }
    require("src.runtime.input").install(game, love)

    local attempts, moves, abilityUses = {}, 0, 0
    world.eventBus:on("MoveAttempt", function(data)
        if data.isPlayer then attempts[#attempts + 1] = {dx = data.dx, dy = data.dy} end
    end)
    world.eventBus:on("MoveSucceeded", function(data)
        if data.isPlayer then moves = moves + 1 end
    end)
    world.eventBus:on("AbilityUse", function(data)
        if data.abilityId == "basic_attack" then
            abilityUses = abilityUses + 1
            world.eventBus:emit("AbilityUsed", {
                entity = data.entity, abilityId = data.abilityId,
            })
        end
    end)

    return {
        world = world,
        playerId = playerId,
        turn = turnSystem,
        tween = tweenSystem,
        input = inputSystem,
        game = game,
        love = love,
        attempts = attempts,
        getMoves = function() return moves end,
        getAbilityUses = function() return abilityUses end,
    }
end

local function position(fixture)
    return fixture.world:getComponent(fixture.playerId, "Position")
end

local function endEnemyTurn(fixture)
    truthy(fixture.turn:endEnemyTurn(), "enemy turn should be active")
end

return function(register)
    register("real keyboard callbacks retain short taps and recognize only overlapping chords", function()
        local f = createFixture()
        f.love.keypressed("right", "right", false)
        equal(position(f).x, 2, "a cardinal waits briefly for a possible chord")
        f.love.keyreleased("right")
        equal(position(f).x, 3, "releasing a short tap commits it immediately")

        local chord = createFixture()
        chord.love.keypressed("right", "right", false)
        chord.love.keypressed("up", "up", false)
        equal(position(chord).x, 3)
        equal(position(chord).y, 1, "overlapping orthogonal presses make one diagonal")
        equal(#chord.attempts, 1)
        equal(chord.attempts[1].dx, 1)
        equal(chord.attempts[1].dy, -1)

        local explicit = createFixture()
        explicit.love.keypressed("q", "q", false)
        equal(position(explicit).x, 1, "explicit diagonal keys stay immediate")
        equal(position(explicit).y, 1)
    end)

    register("keyboard cadence ignores OS repeat and stops after key release", function()
        local f = createFixture()
        f.love.keypressed("right", "right", false)
        f.world:update(0.059)
        equal(position(f).x, 2, "the chord window remains short")
        f.love.keypressed("right", "right", true)
        f.world:update(0.002)
        equal(position(f).x, 3, "the first step survives as a tap")
        equal(#f.attempts, 1, "OS repeat does not become another press")

        f.love.keyreleased("right")
        endEnemyTurn(f)
        f.world:update(0.5)
        equal(position(f).x, 3, "release prevents a stale follow-up step")
        equal(#f.attempts, 1)
    end)

    register("held exploration movement waits for turn and animation, then releases cleanly", function()
        local f = createFixture()
        f.love.keypressed("right", "right", false)
        f.world:update(0.06)
        equal(position(f).x, 3)
        truthy(f.input.pressedMovementKeys.right, "the active key owns the repeat direction")
        equal(f.input.repeatBlocked, false)

        f.world:update(0.151)
        equal(position(f).x, 3, "the locked turn cannot spend an extra step")
        endEnemyTurn(f)
        f.world:update(0)
        equal(position(f).x, 4, "one held repeat runs after both gates open")
        equal(#f.attempts, 2)

        f.love.keyreleased("right")
        endEnemyTurn(f)
        f.world:update(1)
        equal(position(f).x, 4, "no catch-up steps happen after release")
        equal(#f.attempts, 2)
    end)

    register("a held cardinal direction can be steered diagonally by a later key", function()
        local f = createFixture()
        f.love.keypressed("right", "right", false)
        f.world:update(0.06)
        equal(position(f).x, 3)

        f.love.keypressed("up", "up", false)
        truthy(f.input.queuedMovement, "the new key supplies one bounded exploration step")
        f.love.keyreleased("up")
        endEnemyTurn(f)
        f.world:update(0.15)
        equal(position(f).x, 4)
        equal(position(f).y, 1, "the held direction and fresh key form a diagonal")
        equal(f.attempts[2].dx, 1)
        equal(f.attempts[2].dy, -1)
        f.love.keyreleased("right")
    end)

    register("story callbacks preserve quick taps and taps during active walking tweens", function()
        local walkDuration = require("src.config").WALK_DURATION
        local locked = createFixture()
        locked.game.story = {phase = "village"}
        locked.love.keypressed("right", "right", false)
        locked.love.keyreleased("right")
        locked.love.keypressed("left", "left", false)
        locked.love.keyreleased("left")
        truthy(locked.input.queuedMovement, "story mode reaches the bounded turn-lock buffer")
        endEnemyTurn(locked)
        locked.world:update(walkDuration)
        equal(position(locked).x, 2, "same-frame opposite taps remain two player actions")
        equal(#locked.attempts, 2)

        local tweening = createFixture()
        tweening.game.story = {phase = "village"}
        tweening.love.keypressed("right", "right", false)
        tweening.world:update(0.06)
        endEnemyTurn(tweening)
        local tween = tweening.world:getComponent(tweening.playerId, "PositionTween")
        truthy(tween.active, "the player animation is still in progress after turn unlock")
        tweening.love.keypressed("up", "up", false)
        tweening.love.keyreleased("up")
        equal(tweening.input.queuedMovement, nil,
            "an open-turn command dispatches directly instead of joining the continuation queue")
        equal(#tweening.attempts, 2)
        equal(position(tweening).x, 4)
        equal(position(tweening).y, 1)
        tweening.world:update(walkDuration)
        equal(position(tweening).x, 4)
        equal(position(tweening).y, 1)
        equal(tweening.attempts[2].dx, 1)
        equal(tweening.attempts[2].dy, -1)
    end)

    register("open-turn combat commands dispatch explicit diagonal input immediately", function()
        local cardinal = createFixture({enemy = {x = 7, y = 7}})
        cardinal.love.keypressed("right", "right", false)
        cardinal.love.keyreleased("right")
        endEnemyTurn(cardinal)
        cardinal.love.keypressed("left", "left", false)
        cardinal.love.keyreleased("left")
        equal(position(cardinal).x, 2, "a short cardinal command remains deliberate in combat")
        equal(#cardinal.attempts, 2)

        local q = createFixture({enemy = {x = 7, y = 7}})
        q.love.keypressed("right", "right", false)
        q.love.keyreleased("right")
        equal(position(q).x, 3)
        endEnemyTurn(q)
        q.love.keypressed("q", "q", false)
        q.love.keyreleased("q")
        equal(position(q).x, 2, "the deliberate Q press is not discarded as a continuation")
        equal(position(q).y, 1)
        equal(#q.attempts, 2)

        local chord = createFixture({enemy = {x = 7, y = 7}})
        chord.love.keypressed("right", "right", false)
        chord.love.keyreleased("right")
        endEnemyTurn(chord)
        chord.love.keypressed("up", "up", false)
        chord.love.keypressed("right", "right", false)
        equal(position(chord).x, 4)
        equal(position(chord).y, 1, "an overlapping combat chord is a new player command")
        equal(chord.input.queuedMovement, nil)
        equal(#chord.attempts, 2)
    end)

    register("one turn-locked tap can still become a full overlapping chord", function()
        local f = createFixture()
        f.game.story = {phase = "village"}
        f.love.keypressed("right", "right", false)
        f.love.keyreleased("right")
        f.love.keypressed("up", "up", false)
        truthy(f.input.queuedMovement, "one exploration tap is queued")
        f.love.keypressed("right", "right", false)
        equal(f.input.queuedMovement.dx, 1)
        equal(f.input.queuedMovement.dy, -1)
        f.love.keyreleased("up")
        f.love.keyreleased("right")
        endEnemyTurn(f)
        f.world:update(require("src.config").WALK_DURATION)
        equal(position(f).x, 4)
        equal(position(f).y, 1)
        equal(#f.attempts, 2)
    end)

    register("explicit diagonal keys retain their vector beside a held cardinal", function()
        local f = createFixture()
        f.love.keypressed("right", "right", false)
        f.world:update(0.06)
        f.love.keypressed("q", "q", false)
        f.love.keyreleased("q")
        truthy(f.input.queuedMovement)
        endEnemyTurn(f)
        f.world:update(require("src.config").WALK_DURATION)
        equal(position(f).x, 2)
        equal(position(f).y, 1)
        equal(f.attempts[2].dx, -1)
        equal(f.attempts[2].dy, -1)
    end)

    register("rapid separate same and opposite taps remain separate from overlapping chords", function()
        local same = createFixture()
        same.love.keypressed("right", "right", false)
        same.love.keyreleased("right")
        same.love.keypressed("right", "right", false)
        same.love.keyreleased("right")
        truthy(same.input.queuedMovement, "one quick exploration tap survives the turn lock")
        endEnemyTurn(same)
        same.world:update(0.15)
        equal(position(same).x, 4)
        equal(position(same).y, 2)
        equal(#same.attempts, 2)

        local opposite = createFixture()
        opposite.love.keypressed("right", "right", false)
        opposite.love.keyreleased("right")
        opposite.love.keypressed("left", "left", false)
        opposite.love.keyreleased("left")
        truthy(opposite.input.queuedMovement, "an opposite tap is not merged with the first step")
        endEnemyTurn(opposite)
        opposite.world:update(0.15)
        equal(position(opposite).x, 2)
        equal(position(opposite).y, 2, "opposite taps do not cancel into a false chord")
        equal(#opposite.attempts, 2)

        local overlap = createFixture()
        overlap.love.keypressed("left", "left", false)
        overlap.love.keypressed("right", "right", false)
        equal(position(overlap).x, 1, "opposite overlapping keys resolve one deliberate direction")
        equal(position(overlap).y, 2)
        equal(#overlap.attempts, 1)
        truthy(overlap.input.queuedMovement, "the second overlapping tap remains a separate step")
    end)

    register("visible enemies limit held movement to one deliberate step and one bump", function()
        local f = createFixture({enemy = {x = 3, y = 2}})
        f.love.keypressed("right", "right", false)
        f.world:update(0.06)
        equal(position(f).x, 2, "an enemy bump does not move through the actor")
        equal(f:getAbilityUses(), 1, "the deliberate bump requests one basic attack")
        endEnemyTurn(f)
        f.world:update(1)
        equal(f:getAbilityUses(), 1, "holding the key does not auto-bump again")
        equal(#f.attempts, 1)
    end)

    register("a diagonal hold cannot re-arm after sighting combat", function()
        local f = createFixture()
        f.love.keypressed("right", "right", false)
        f.love.keypressed("up", "up", false)
        f.world:update(0.06)
        equal(#f.attempts, 1)
        local enemy = f.world:spawn({Actor = {}, Position = {x = 4, y = 1}})
        f.love.keyreleased("up")
        endEnemyTurn(f)
        f.world:update(0.2)
        equal(#f.attempts, 1, "a newly visible enemy blocks the held repeat")
        equal(f.input.repeatBlocked, true)

        f.world:despawn(enemy, "test_enemy_removed")
        f.world:processDespawns()
        f.world:update(1)
        equal(#f.attempts, 1, "the held direction stays blocked after the threat leaves")
        f.love.keypressed("left", "left", false)
        equal(#f.attempts, 2, "a new open-turn key is still a deliberate command")
        equal(f.attempts[2].dx, -1)
        equal(f.attempts[2].dy, 0)
        f.love.keyreleased("left")
        f.love.keyreleased("right")
        f.love.keypressed("left", "left", false)
        f.love.keyreleased("left")
        equal(#f.attempts, 2, "a fresh press after full release is deliberate")
    end)

    register("diagonal release grace and obstruction stop stray held steps", function()
        local diagonal = createFixture()
        diagonal.love.keypressed("right", "right", false)
        diagonal.love.keypressed("up", "up", false)
        diagonal.love.keyreleased("up")
        diagonal.world:update(0.039)
        equal(#diagonal.attempts, 1, "a released diagonal does not leak a cardinal step")
        endEnemyTurn(diagonal)
        diagonal.world:update(0.001)
        equal(#diagonal.attempts, 1, "the remaining key waits through the release grace")
        diagonal.love.keyreleased("right")
        diagonal.world:update(1)
        equal(#diagonal.attempts, 1, "releasing the remaining key stops the route")

        local blocked = createFixture({wall = {x = 3, y = 2}})
        blocked.love.keypressed("right", "right", false)
        blocked.world:update(0.06)
        equal(position(blocked).x, 2)
        equal(next(blocked.input.pressedMovementKeys), nil, "collision cancels held movement")
        blocked.world:update(1)
        equal(#blocked.attempts, 1, "an obstruction does not spend repeated turns")
    end)

    register("staggered release resumes the remaining direction and accepts fresh taps during grace", function()
        local f = createFixture()
        f.love.keypressed("right", "right", false)
        f.love.keypressed("up", "up", false)
        f.world:update(0.06)
        f.love.keyreleased("up")
        f.world:update(0.04)
        endEnemyTurn(f)
        f.world:update(0.111)
        equal(position(f).x, 4)
        equal(position(f).y, 1, "the remaining held key resumes after the grace")
        equal(f.attempts[2].dx, 1)
        equal(f.attempts[2].dy, 0)
        f.love.keyreleased("right")

        local fresh = createFixture()
        fresh.love.keypressed("right", "right", false)
        fresh.love.keypressed("up", "up", false)
        fresh.world:update(0.06)
        fresh.love.keyreleased("up")
        fresh.love.keypressed("left", "left", false)
        truthy(fresh.input.queuedMovement, "a deliberate cardinal tap is not eaten by grace")
        fresh.love.keyreleased("left")
    end)

    register("traps and knockback cancel held movement", function()
        local trapped = createFixture()
        trapped.world:spawn({Position = {x = 3, y = 2}, Trap = {damage = 1}})
        trapped.love.keypressed("right", "right", false)
        trapped.world:update(0.06)
        equal(position(trapped).x, 3)
        equal(next(trapped.input.pressedMovementKeys), nil, "the trap stops the held route")
        endEnemyTurn(trapped)
        trapped.world:update(1)
        equal(position(trapped).x, 3)
        equal(#trapped.attempts, 1)

        local displaced = createFixture()
        displaced.love.keypressed("right", "right", false)
        displaced.world:update(0.06)
        displaced.world.eventBus:emit("KnockbackApplied", {
            target = displaced.playerId,
            fromX = 3, fromY = 2, toX = 2, toY = 2,
        })
        equal(next(displaced.input.pressedMovementKeys), nil, "knockback clears held input")
        endEnemyTurn(displaced)
        displaced.world:update(1)
        equal(position(displaced).x, 3)
        equal(#displaced.attempts, 1)
    end)

    register("pointer route takeover clears pending keyboard movement", function()
        local f = createFixture()
        f.input:setRenderedCamera(2, 2, 5, 2560, 1440)
        f.love.keypressed("right", "right", false)
        local Coordinates = require("src.core.coordinates")
        local screenX, screenY = Coordinates.tileToScreen(5, 2, 2, 2, 2560, 1440, 5)
        screenX, screenY = screenX * 5, screenY * 5
        f.love.mousepressed(screenX, screenY, 1)
        equal(f.input.pendingKey, nil)
        equal(next(f.input.pressedMovementKeys), nil)
        truthy(f.input.autoMoveActive, "click path takes over from the key")
        equal(position(f).x, 3, "only the click route's first step is committed")
        f.game.story = {phase = "village"}
        f.love.keypressed("up", "up", false)
        f.love.keyreleased("up")
        equal(f.input.autoMoveActive, false, "the real story keyboard callback can take over")
        truthy(f.input.queuedMovement, "the takeover tap survives the click's turn lock")
        endEnemyTurn(f)
        f.world:update(require("src.config").WALK_DURATION)
        equal(position(f).x, 3)
        equal(position(f).y, 1)
    end)

    register("focus loss and F1 cancel held and routed movement", function()
        local focus = createFixture()
        focus.love.keypressed("right", "right", false)
        focus.love.focus(false)
        focus.world:update(0.1)
        equal(position(focus).x, 2, "focus loss discards the uncommitted key")
        equal(focus.input.pendingKey, nil)

        local overlay = createFixture()
        overlay.input:startAutoMove({
            {x = 2, y = 2}, {x = 3, y = 2}, {x = 4, y = 2},
        }, overlay.playerId)
        equal(position(overlay).x, 3)
        overlay.love.keypressed("f1", "f1", false)
        equal(overlay.game.devOverlay:isOpen(), true)
        equal(overlay.input.autoMoveActive, false)
        endEnemyTurn(overlay)
        overlay.world:update(1)
        equal(position(overlay).x, 3, "the paused route cannot resume behind F1")
    end)

    register("opening a story panel cancels pending movement before key release", function()
        local f = createFixture()
        f.game.story = {phase = "village"}
        function f.game:updateStoryFocus()
            self.storyFocus = {id = "francis"}
        end
        function f.game:interactStoryObject()
            self.story.panel = {kind = "dialogue"}
            return true
        end
        f.love.keypressed("down", "down", false)
        f.love.keypressed("f", "f", false)
        truthy(f.game.story.panel, "the interaction opens through the real callback")
        equal(f.input.pendingKey, nil)
        f.love.keyreleased("down")
        equal(position(f).y, 2, "releasing behind the panel cannot move the player")
        equal(#f.attempts, 0)
    end)

    register("story dispatch blocks the keyboard exception for turn-locked movement", function()
        local f = createFixture()
        f.game.story = {phase = "village"}
        f.game.storyIntro = {phase = "dispatch"}
        f.love.keypressed("right", "right", false)
        f.love.keyreleased("right")
        equal(f.input.pendingKey, nil)
        equal(position(f).x, 2, "cutscene input cannot enqueue a world step")
        equal(#f.attempts, 0)
    end)

    register("held and queued steps stop before neutral or unseen actors", function()
        local cases = {
            {enemy = {x = 4, y = 2, neutral = true}, fogRange = 1},
            {enemy = {x = 4, y = 2}, fogRange = 0},
        }
        for _, options in ipairs(cases) do
            local held = createFixture(options)
            held.love.keypressed("right", "right", false)
            held.world:update(0.06)
            equal(position(held).x, 3)
            endEnemyTurn(held)
            held.world:update(require("src.config").WALK_DURATION)
            equal(position(held).x, 3, "a held repeat never bumps an actor")
            equal(held:getAbilityUses(), 0)
            equal(#held.attempts, 1)

            local queued = createFixture(options)
            queued.love.keypressed("right", "right", false)
            queued.love.keyreleased("right")
            queued.love.keypressed("right", "right", false)
            queued.love.keyreleased("right")
            truthy(queued.input.queuedMovement)
            endEnemyTurn(queued)
            queued.world:update(require("src.config").WALK_DURATION)
            equal(position(queued).x, 3, "a queued tap never bumps an actor")
            equal(queued:getAbilityUses(), 0)
            equal(#queued.attempts, 1)
        end
    end)

    register("unbound world mouse buttons do not cancel an active route", function()
        local f = createFixture()
        f.input:setRenderedCamera(2, 2, 5, 2560, 1440)
        f.input:startAutoMove({
            {x = 2, y = 2}, {x = 3, y = 2}, {x = 4, y = 2},
        }, f.playerId)
        local Coordinates = require("src.core.coordinates")
        local screenX, screenY = Coordinates.tileToScreen(6, 2, 2, 2, 2560, 1440, 5)
        f.love.mousepressed(screenX * 5, screenY * 5, 2)
        equal(f.input.autoMoveActive, true)
        equal(#f.attempts, 1)
    end)

    register("player paths prefer fewer turns, then fewer unnecessary diagonals", function()
        local f = createFixture()
        local path = f.input:findPath(2, 2, 6, 4, f.playerId)
        truthy(path, "the open-grid route should exist")
        equal(#path - 1, 4, "route keeps the shortest number of turns")
        local turns, diagonals = 0, 0
        local previousDx, previousDy
        for i = 2, #path do
            local dx, dy = path[i].x - path[i - 1].x, path[i].y - path[i - 1].y
            if dx ~= 0 and dy ~= 0 then diagonals = diagonals + 1 end
            if previousDx and (dx ~= previousDx or dy ~= previousDy) then turns = turns + 1 end
            previousDx, previousDy = dx, dy
        end
        equal(turns, 1, "the selected shortest route changes direction once")
        equal(diagonals, 2, "only the necessary diagonal steps are used")
    end)

    register("long offset routes remain reachable around a wall", function()
        local walls = {}
        for y = 1, 28 do walls[#walls + 1] = {x = 22, y = y} end
        local f = createFixture({width = 60, height = 40, walls = walls})
        local path = f.input:findPath(2, 2, 42, 22, f.playerId)
        truthy(path, "the 40-by-20 offset has a route through the wall's southern opening")
        equal(path[#path].x, 42)
        equal(path[#path].y, 22)

        local Coordinates = require("src.core.coordinates")
        local baseline = Coordinates.findPath(2, 2, 42, 22, function(x, y)
            return x >= 1 and x <= 60 and y >= 1 and y <= 40
                and not (x == 22 and y <= 28)
        end)
        truthy(baseline, "baseline player-independent A* remains available")
        equal(#path, #baseline, "turn preference never adds a movement step")
    end)

    register("ordinary player walking interpolates linearly while forced motion retains easing", function()
        local Config = require("src.config")
        local walking = createFixture()
        walking.love.keypressed("q", "q", false)
        walking.world:update(Config.WALK_DURATION / 2)
        local walkTween = walking.world:getComponent(walking.playerId, "PositionTween")
        equal(walkTween.visualX, 1.5)
        equal(walkTween.visualY, 1.5)

        local forced = createFixture()
        forced.world:setComponent(forced.playerId, "Position", {x = 3, y = 2})
        forced.tween:startTween(forced.playerId, 2, 2)
        forced.tween:update(forced.world, Config.MOVE_DURATION / 2)
        local forcedTween = forced.world:getComponent(forced.playerId, "PositionTween")
        equal(forcedTween.visualX, 2.75, "default relocation keeps outQuad easing")
    end)
end
