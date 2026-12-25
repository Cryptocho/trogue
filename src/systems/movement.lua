-- Movement System
-- Handles entity movement and collision detection

local Coordinates = require("src.core.coordinates")
local Terrain = require("src.core.terrain")
local Hostility = require("src.core.hostility")

local MovementSystem = {
    priority = 1,
    name = "MovementSystem",
}

function MovementSystem:init(world)
    self.world = world
    self.events = world.eventBus
    self.ruleEngine = nil

    if self.events then
        self.events:on("MoveAttempt", function(data)
            self:onMoveAttempt(data)
        end, 0)
    end

    -- Cache TweenSystem reference immediately after systems are registered
    self.tweenSystem = world:getSystem("TweenSystem")

    if self.events then
        self.events:on("MoveSucceeded", function(data)
            if data.isPlayer then
                self:_checkOpportunityAttack(data.entity, data.x - data.dx, data.y - data.dy, data.x, data.y)
            end
        end, 0)

        self.events:on("KnockbackApplied", function(data)
            if data.target then
                local playerComp = self.world.components.Player and self.world.components.Player[data.target]
                if playerComp then
                    self:_checkOpportunityAttack(data.target, data.fromX, data.fromY, data.toX, data.toY)
                end
            end
        end, 0)
    end
end

function MovementSystem:update(world, dt)
    -- Movement handled by event callbacks
end

function MovementSystem:setRuleEngine(ruleEngine)
    self.ruleEngine = ruleEngine
end

function MovementSystem:onMoveAttempt(data)
    if data.isPlayer then
        local turnSystem = self.world:getSystem("TurnSystem")
        if turnSystem and turnSystem:getPhase() ~= "player" then return false end
    end

    local entity = data.entity
    local dx = data.dx or 0
    local dy = data.dy or 0
    local pos = self.world:getComponent(entity, "Position")
    if not pos then return end

    local newX = pos.x + dx
    local newY = pos.y + dy
    local targetEntity = self:getEntityAt(newX, newY)

    -- A hostile actor bump becomes a basic attack, not a collision or movement.
    if data.isPlayer and targetEntity
        and self.world:hasComponent(targetEntity, "Actor")
        and not self.world:hasComponent(targetEntity, "Player") then
        local inputSystem = self.world:getSystem("InputSystem")
        if inputSystem then inputSystem:stopAutoMove() end
        if self.events then
            self.events:emit("AbilityUse", {
                entity = entity,
                abilityId = "basic_attack",
                targetX = newX,
                targetY = newY,
                actionToken = data.actionToken,
            })
        end
        return
    end

    if not data.controlResolved and self.ruleEngine and self.ruleEngine.checkActionControl then
        local allowed, _, result = self.ruleEngine:checkActionControl(entity, "move", {
            isPlayerTurn = data.isPlayer == true,
            actionToken = data.actionToken,
            canMoveTo = function(x, y)
                if self:isBlocked(x, y) or self:checkCollision(entity, x, y) then
                    return false
                end
                local occupant = self:getEntityAt(x, y)
                return not occupant or occupant == entity
            end,
        })
        if result and result.outcome == "stumble"
            and result.stumbleX and result.stumbleY then
            newX = result.stumbleX
            newY = result.stumbleY
            dx = newX - pos.x
            dy = newY - pos.y
        elseif not allowed then
            if data.isPlayer and result and result.consumesTurn then
                local turnSystem = self.world:getSystem("TurnSystem")
                if turnSystem then turnSystem:endPlayerTurn({entity = entity, action = "skip"}) end
            end
            return
        end
    end

    -- Diagonal movement cannot cut through two blocked orthogonal tiles.
    if dx ~= 0 and dy ~= 0 then
        local canMove = Coordinates.canDiagonalMove(pos.x, pos.y, dx, dy, function(tx, ty)
            return self:isBlocked(tx, ty)
        end)
        if not canMove then
            if self.events then
                self.events:emit("CollisionDetected", {
                    entity = entity,
                    target = -1,
                    x = newX,
                    y = newY,
                    isPlayer = data.isPlayer
                })
            end
            return
        end
    end

    local collision = self:checkCollision(entity, newX, newY)
    if collision then
        if self.events then
            self.events:emit("CollisionDetected", {
                entity = entity,
                target = collision,
                x = newX,
                y = newY,
                isPlayer = data.isPlayer
            })
        end
        return
    end

    local blockingEntity = self:getEntityAt(newX, newY)
    if blockingEntity and blockingEntity ~= entity then
        if self.events then
            self.events:emit("CollisionDetected", {
                entity = entity,
                target = blockingEntity,
                x = newX,
                y = newY,
                isPlayer = data.isPlayer
            })
        end
        return
    end

    local oldX, oldY = pos.x, pos.y
    self.world:setComponent(entity, "Position", {x = newX, y = newY})
    if self.tweenSystem then
        self.tweenSystem:startTween(entity, oldX, oldY)
    end
    if self.events then
        self.events:emit("MoveSucceeded", {
            entity = entity,
            x = newX,
            y = newY,
            dx = dx,
            dy = dy,
            isPlayer = data.isPlayer
        })
        if data.isPlayer then self:triggerTrap(entity, newX, newY) end
    end
end

function MovementSystem:triggerTrap(entity, x, y)
    local stats = self.world:getComponent(entity, "Stats")
    if not stats or stats.current.hp <= 0 then return end
    for _, id in ipairs(self.world:getSpatialHash():getAt(x, y) or {}) do
        local trap = self.world:getComponent(id, "Trap")
        if trap and not self.world:hasComponent(id, "ShouldDespawn") then
            local input = self.world:getSystem("InputSystem")
            if input then input:stopAutoMove() end
            self.world:despawn(id, "trap_spent")
            local trigger = {entity = entity, trap = id, x = x, y = y}
            self.events:emit("TrapTriggered", trigger)
            if not trigger.escaped then
                local hit = {target = entity, effectId = "forest_snare", baseValue = trap.damage or 8,
                    cannotMiss = true, result = {}}
                self.events:emit("DamageRequest", hit)
                trigger.damage = hit.result.actualDamage
            end
            self.events:emit("TrapResolved", trigger)
            return
        end
    end
end

function MovementSystem:checkCollision(entity, x, y)
    -- Check collision with map tiles first
    local terrain = Terrain.get(self.world)

    if terrain and terrain:isSolid(x, y) then
        return -1  -- Use -1 to indicate map tile collision
    end

    -- Also check for solid entities (if any exist)
    local solids = self.world:query({"Solid", "Position"})

    for _, result in ipairs(solids) do
        if result.id ~= entity then
            local solidPos = result.components.Position
            if solidPos and solidPos.x == x and solidPos.y == y then
                return result.id
            end
        end
    end

    return nil
end

function MovementSystem:getEntityAt(x, y)
    -- Find any entity with Position at coordinates (excluding tiles)
    local entities = self.world:query({"Position"})

    for _, result in ipairs(entities) do
        local pos = result.components.Position
        if pos and pos.x == x and pos.y == y then
            -- Skip tile entities (no Player, Actor, etc.)
            if not result.components.Player and not result.components.Actor then
                -- This is a tile
            elseif result.components.Player or result.components.Actor then
                return result.id
            end
        end
    end

    return nil
end

function MovementSystem:isBlocked(x, y)
    local terrain = Terrain.get(self.world)
    if terrain and not Coordinates.isInBounds(x, y, terrain.width, terrain.height) then
        return true
    end
    if terrain and terrain:isSolid(x, y) then
        return true
    end
    local entities = self.world:getSpatialHash():getAt(x, y)
    if entities then
        for _, eid in ipairs(entities) do
            if self.world:hasComponent(eid, "Solid") then
                return true
            end
        end
    end
    return false
end

function MovementSystem:_getAdjacentActors(x, y, excludeEntity)
    local actors = {}
    local directions = {{dx = -1, dy = 0}, {dx = 1, dy = 0}, {dx = 0, dy = -1}, {dx = 0, dy = 1}}
    local terrain = Terrain.get(self.world)
    for _, dir in ipairs(directions) do
        local nx, ny = x + dir.dx, y + dir.dy
        if terrain and Coordinates.isInBounds(nx, ny, terrain.width, terrain.height) then
            local entities = self.world:getSpatialHash():getAt(nx, ny)
            if entities then
                for _, eid in ipairs(entities) do
                    if eid ~= excludeEntity and Hostility.isHostileActor(self.world, eid) then
                        table.insert(actors, eid)
                    end
                end
            end
        end
    end
    return actors
end

function MovementSystem:_checkOpportunityAttack(entity, oldX, oldY, newX, newY)
    local adjacentActors = self:_getAdjacentActors(oldX, oldY, entity)
    for _, actor in ipairs(adjacentActors) do
        local oldDist = Coordinates.manhattanDistance(oldX, oldY,
            self.world.components.Position[actor].x, self.world.components.Position[actor].y)
        local newDist = Coordinates.manhattanDistance(newX, newY,
            self.world.components.Position[actor].x, self.world.components.Position[actor].y)
        if oldDist <= 1 and newDist > 1 then
            if self.events then
                self.events:emit("OpportunityAttack", {
                    attacker = actor,
                    target = entity,
                    fromX = oldX,
                    fromY = oldY,
                    toX = newX,
                    toY = newY,
                })
            end
        end
    end
end

return MovementSystem