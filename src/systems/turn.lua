-- Turn System
-- Manages turn-based game state
-- Gameplay Rule Pipeline Layer

local TurnSystem = {
    priority = 0,
    name = "TurnSystem",
}

function TurnSystem:init(world)
    self.world = world
    self.events = world.eventBus
    self.currentPhase = "player"  -- player / enemy / processing
    self.turnCount = 1
    self.inputAllowed = true

    if self.events then
        -- Player movement begins a committed action before MovementSystem runs.
        self.events:on("MoveAttempt", function(data)
            if data.isPlayer and self.currentPhase == "player" then
                self:startTurn()
                self.inputAllowed = false
            end
        end, -100)

        self.events:on("MoveSucceeded", function(data)
            if data.isPlayer then
                self:endPlayerTurn(data)
            end
        end, 0)

        self.events:on("CollisionDetected", function(data)
            if data.isPlayer and self.currentPhase == "player" then
                self.inputAllowed = true
                -- 碰撞时停止自动移动
                local inputSystem = self.world:getSystem("InputSystem")
                if inputSystem then
                    inputSystem:stopAutoMove()
                end
            end
        end, 0)

        -- Ability control runs only after target validation, so aiming and
        -- rejected targets do not emit a player-turn start.
        self.events:on("ActionControlResolved", function(data)
            if data and data.isPlayerTurn and data.abilityId and self.inputAllowed then
                self:startTurn()
            end
        end, 0)

        self.events:on("AbilityUsed", function(data)
            if data and data.entity and not data.isReaction
                and self.world:hasComponent(data.entity, "Player") then
                self:endPlayerTurn(data)
            end
        end, 0)

        self.events:on("AbilityUseFailed", function(data)
            if data and data.entity and self.world:hasComponent(data.entity, "Player") then
                if data.consumesTurn then
                    self:endPlayerTurn(data)
                else
                    self:cancelPlayerAction()
                end
            end
        end, 0)
    end
end

function TurnSystem:update(world, dt)
    -- Turn logic primarily event-driven
end

-- Start player turn
function TurnSystem:startTurn()
    if self.currentPhase ~= "player" then return false end
    self.currentPhase = "player"
    self.inputAllowed = true

    if self.events then
        self.events:emit("PlayerTurnStart", {})
    end
    return true
end

-- End player turn
function TurnSystem:endPlayerTurn(data)
    if self.currentPhase ~= "player" then return false end

    self.currentPhase = "enemy"
    self.inputAllowed = false

    if self.events then
        self.events:emit("PlayerTurnEnd", data or {})
    end
    return true
end

-- Complete a committed non-movement player action.
function TurnSystem:consumePlayerAction(data)
    if self.currentPhase ~= "player" then return false end
    self:startTurn()
    return self:endPlayerTurn(data)
end

-- A committed attempt can fail before it consumes the turn (for example, a
-- bump whose ability target became invalid). Release the lock without ending.
function TurnSystem:cancelPlayerAction()
    if self.currentPhase ~= "player" then return false end
    self.inputAllowed = true
    return true
end

-- Called by AISystem once it has finished the enemy phase.
function TurnSystem:endEnemyTurn()
    if self.currentPhase ~= "enemy" then return false end
    self.currentPhase = "processing"
    if self.events then
        self.events:emit("TurnEnd", {})
    end
    self.currentPhase = "player"
    self.inputAllowed = true
    self.turnCount = self.turnCount + 1
    return true
end

-- Check if input is allowed
function TurnSystem:isInputAllowed()
    return self.inputAllowed
end

-- Get turn count
function TurnSystem:getTurnCount()
    return self.turnCount
end

-- Get current phase
function TurnSystem:getPhase()
    return self.currentPhase
end

return TurnSystem