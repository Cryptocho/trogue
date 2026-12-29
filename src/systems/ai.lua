-- AI System
-- Turn-based AI with vision detection, state machine, and pathfinding
-- Gameplay Rule Pipeline Layer

local Coordinates = require("src.core.coordinates")
local Terrain = require("src.core.terrain")

local AIAbilities = require("src.core.ai_abilities")
local Occupancy = require("src.core.occupancy")
local ownerOf = Occupancy.ownerOf
local VISION_RANGE = 5  -- chebyshev distance (11x11 grid)
local ALERT_DELAY = 1   -- turns to wait after spotting player before chasing

local AISystem = {
    priority = 3,
    name = "AISystem",
}

function AISystem:init(world)
    self.world = world
    self.events = world.eventBus
    self.ruleEngine = nil
    if self.events then
        self.events:on("DamageDealt", function(data)
            local sourceIsPlayer = data.source and self.world.components.Player
                and self.world.components.Player[data.source]
            local targetAI = data.target and self.world.components.AIState
                and self.world.components.AIState[data.target]
            local sourcePos = data.source and self.world.components.Position
                and self.world.components.Position[data.source]
            local targetPos = data.target and self.world.components.Position
                and self.world.components.Position[data.target]
            if sourceIsPlayer and targetAI and sourcePos and targetPos
                and not self.world:hasComponent(data.target, "Neutral")
                and self:_canSeePlayer(
                    targetPos.x, targetPos.y, sourcePos.x, sourcePos.y, data.target
                ) then
                targetAI.state = "chasing"
                targetAI.targetX = sourcePos.x
                targetAI.targetY = sourcePos.y
            end
        end, 0)
    end
end

function AISystem:setRuleEngine(ruleEngine)
    self.ruleEngine = ruleEngine
end
function AISystem:_skipStunnedActor(entityId)
    local buffs = self.world:getComponent(entityId, "Buffs")
    local activeBuffs = buffs and buffs.activeBuffs
    if not activeBuffs or not activeBuffs.stunned then
        return false
    end
    if not self.ruleEngine or not self.ruleEngine.checkActionControl then
        return true
    end

    local allowed = self.ruleEngine:checkActionControl(
        entityId, "wait", {isPlayerTurn = false}
    )
    return not allowed
end


function AISystem:update(world, dt)
    local turnSystem = world:getSystem("TurnSystem")
    if not turnSystem or turnSystem:getPhase() ~= "enemy" then return end
    local turnCount = turnSystem:getTurnCount()

    local actors = world:query({"Actor", "Position", "AIState"})
    local players = world:query({"Player", "Position"})
    if #players == 0 then
        self:_endTurn()
        return
    end
    local playerPos = players[1].components.Position
    local terrain = Terrain.get(world)
    local limitIdleWander = terrain and terrain.mapType == "overworld"

    for _, result in ipairs(actors) do
        local entity = result.id
        if world.components.Player[entity] then
            goto continue
        end

        local pos = result.components.Position
        local aiState = result.components.AIState
        if not pos or not aiState then
            goto continue
        end
        local actor = result.components.Actor
        local immobile = actor and actor.immobile == true
        local stats = result.components.Stats
        if (stats and stats.current and (stats.current.hp or 0) <= 0)
            or self.world:hasComponent(entity, "ShouldDespawn") then
            goto continue
        end

        if self:_skipStunnedActor(entity) then
            goto continue
        end
        local canSee = self:_canSeePlayer(pos.x, pos.y, playerPos.x, playerPos.y, entity)
        -- State transitions
        if aiState.state == "idle" then
            if canSee then
                aiState.state = "alerted"
                aiState.alertedTurn = turnCount
                aiState.targetX = playerPos.x
                aiState.targetY = playerPos.y
            end
        elseif aiState.state == "alerted" then
            if turnCount - aiState.alertedTurn >= ALERT_DELAY then
                aiState.state = "chasing"
                if self.world:hasComponent(entity, "Neutral") then
                    self.world:removeComponent(entity, "Neutral")
                end
            end
            if canSee then
                aiState.targetX = playerPos.x
                aiState.targetY = playerPos.y
            end
        elseif aiState.state == "chasing" then
            if canSee then
                aiState.targetX = playerPos.x
                aiState.targetY = playerPos.y
            end
            -- If lost sight and reached last known position, go idle
            if not canSee and aiState.targetX ~= nil and aiState.targetY ~= nil
                and pos.x == aiState.targetX and pos.y == aiState.targetY then
                aiState.state = "idle"
                aiState.targetX = nil
                aiState.targetY = nil
                -- Reaching the remembered location completes this chase turn. Do
                -- not immediately replace it with an unrelated idle wander.
                goto continue
            end
        end

        -- Actions based on state
        if aiState.state == "idle" then
            if not immobile and (not limitIdleWander
                or Coordinates.chebyshevDistance(pos.x, pos.y, playerPos.x, playerPos.y) <= VISION_RANGE) then
                self:_randomMove(entity)
            end
        elseif aiState.state == "alerted" then
            -- Wait one turn (do nothing)
        elseif aiState.state == "chasing" then
            local targetX, targetY = aiState.targetX, aiState.targetY
            if targetX ~= nil and targetY ~= nil then
                local target = {x = targetX, y = targetY}
                local dist = Occupancy.distanceToEntity(self.world, entity, targetX, targetY)
                self:_chaseAndAttack(entity, pos, target, dist, canSee)
            end
        end

        ::continue::
    end

    self:_endTurn()
end

function AISystem:_canSeePlayer(ex, ey, px, py, entityId)
    local stats = entityId and self.world:getComponent(entityId, "Stats")
    local visionRange = stats and stats.computed and stats.computed.fieldOfView
    if type(visionRange) ~= "number" or visionRange < 0 then
        visionRange = VISION_RANGE
    end
    local terrain = Terrain.get(self.world)
    if not terrain then
        return false
    end
    local function isSolid(x, y)
        return terrain:isSolid(x, y)
    end
    local cells = entityId and Occupancy.occupiedCells(self.world, entityId) or {}
    if #cells == 0 then cells = {{x = ex, y = ey}} end
    for _, cell in ipairs(cells) do
        if Coordinates.chebyshevDistance(cell.x, cell.y, px, py) <= visionRange
            and Coordinates.hasLineOfSight(cell.x, cell.y, px, py, isSolid) then
            return true
        end
    end
    return false
end

function AISystem:_randomMove(entity)
    if math.random() < 0.7 then
        local dirs = {{dx=-1,dy=0},{dx=1,dy=0},{dx=0,dy=-1},{dx=0,dy=1}}
        local dir = dirs[math.random(#dirs)]
        if self.events then
            self.events:emit("MoveAttempt", {
                entity = entity,
                dx = dir.dx,
                dy = dir.dy,
                isPlayer = false
            })
        end
    end
end

function AISystem:_chaseAndAttack(entity, pos, targetPos, dist, canSeePlayer)
    -- Try prioritized, ranged abilities at any active range. Selection checks
    -- range, RuleEngine usability, and hook validation without spending a turn.
    if canSeePlayer and self.ruleEngine and self.events then
        local abilityId = AIAbilities.select(
            self.ruleEngine, entity, targetPos.x, targetPos.y
        )
        if abilityId then
            self.events:emit("AbilityUse", {
                entity = entity,
                abilityId = abilityId,
                targetX = targetPos.x,
                targetY = targetPos.y,
            })
            return
        end
    end

    -- Preserve legacy adjacent attacks (for example, the existing punch ability).
    if canSeePlayer and dist <= 1 and self:_tryAttack(entity, targetPos) then
        return
    end
    local actor = self.world:getComponent(entity, "Actor")
    if actor and actor.immobile == true then return end
    -- Follow the current visible position or the last position seen, never the
    -- player's current coordinates when they are out of sight.
    local terrain = Terrain.get(self.world)
    if not terrain then return end
    local movementSystem = self.world:getSystem("MovementSystem")

    local function isPassable(x, y)
        if not Coordinates.isInBounds(x, y, terrain.width, terrain.height) then
            return false
        end
        if movementSystem and type(movementSystem.isBlocked) == "function" then
            return not movementSystem:isBlocked(x, y, entity)
        end
        if terrain:isSolid(x, y) then return false end
        for _, blockingId in ipairs(self.world:getSpatialHash():getAt(x, y) or {}) do
            local owner = ownerOf(self.world, blockingId)
            if owner ~= entity and not self.world:hasComponent(owner, "ShouldDespawn")
                and self.world:hasComponent(blockingId, "Solid") then
                return false
            end
        end
        return true
    end

    local function getBlockingEntity(x, y)
        local entities = self.world:getSpatialHash():getAt(x, y)
        if entities then
            for _, eid in ipairs(entities) do
                local owner = ownerOf(self.world, eid)
                if owner ~= entity and not self.world:hasComponent(owner, "ShouldDespawn")
                    and self.world:hasComponent(eid, "Position") then
                    if self.world:hasComponent(eid, "Solid") or self.world:hasComponent(eid, "Actor") then
                        return owner
                    end
                end
            end
        end
        return nil
    end

    local path = Coordinates.findPath(pos.x, pos.y, targetPos.x, targetPos.y, isPassable, getBlockingEntity)
    if path and #path >= 2 then
        local nextTile = path[2]
        local dx = nextTile.x - pos.x
        local dy = nextTile.y - pos.y
        if self.events then
            self.events:emit("MoveAttempt", {
                entity = entity,
                dx = dx,
                dy = dy,
                isPlayer = false
            })
        end
    end
end

function AISystem:_tryAttack(entity, playerPos)
    if not self.ruleEngine or not self.events then return false end

    local abilityComp = self.world.components.Ability and self.world.components.Ability[entity]
    if not abilityComp or not abilityComp.abilities or not next(abilityComp.abilities) then
        return false
    end

    local abilitiesList = {}
    for abilityId, unlocked in pairs(abilityComp.abilities) do
        if unlocked then
            local abilityDef = self.ruleEngine:getAbilityDef(abilityId)
            if abilityDef and abilityDef.mode ~= "passive" and abilityDef.aiPriority == nil then
                local canUse = self.ruleEngine:canUse(entity, abilityId)
                if canUse then abilitiesList[#abilitiesList + 1] = abilityId end
            end
        end
    end
    if #abilitiesList == 0 then return false end

    local abilityId = abilitiesList[math.random(#abilitiesList)]
    self.events:emit("AbilityUse", {
        entity = entity,
        abilityId = abilityId,
        targetX = playerPos.x,
        targetY = playerPos.y,
    })
    return true
end

function AISystem:_endTurn()
    local turnSystem = self.world:getSystem("TurnSystem")
    if turnSystem then turnSystem:endEnemyTurn() end
end

return AISystem
