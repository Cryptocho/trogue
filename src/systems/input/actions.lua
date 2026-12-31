local Actions = {}

function Actions.getPlayerAbilityComponent(input, playerId)
    if not playerId then
        local players = input.world:query({"Player"})
        if #players == 0 then return nil end
        playerId = players[1].id
    end
    return input.world:getComponent(playerId, "Ability")
end

function Actions.getHotbarAbility(input, slot)
    local abilityComp = Actions.getPlayerAbilityComponent(input)
    if not abilityComp or not abilityComp.hotbar then return nil end
    local abilityId = abilityComp.hotbar[slot]
    if not abilityId or not abilityComp.abilities or not abilityComp.abilities[abilityId] then
        return nil
    end
    return abilityId
end

function Actions.handleMove(input, movement)
    if input.turnSystem and not input.turnSystem:isInputAllowed() then
        input:flushKeyBuffer()
        return false
    end

    local players = input.world:query({"Player", "Position"})
    if #players == 0 then return false end
    local playerId = players[1].id

    if input.events then
        input.events:emit("MoveAttempt", {
            entity = playerId,
            dx = movement.dx,
            dy = movement.dy,
            isPlayer = true,
        })
    end
    return true
end

function Actions.checkWaitControl(input, playerId, actionType)
    if input.ruleEngine and playerId and input.ruleEngine.checkActionControl then
        local allowed, reason, result = input.ruleEngine:checkActionControl(
            playerId, actionType or "wait", {isPlayerTurn = true}
        )
        if not allowed then
            if result and result.consumesTurn and input.turnSystem then
                input.turnSystem:consumePlayerAction({
                    entity = playerId, action = "skip", reason = reason,
                })
            end
            return false
        end
    end
    return true
end

function Actions.handleWait(input)
    input:flushKeyBuffer()
    local players = input.world:query({"Player"})
    local playerId = #players > 0 and players[1].id or nil
    if not Actions.checkWaitControl(input, playerId) then return end
    if input.recovery and playerId then
        input.recovery:tryRest(playerId, input:hasEnemyInSight())
    end
    if input.turnSystem then
        input.turnSystem:consumePlayerAction({entity = playerId, action = "wait"})
    end
end

function Actions.emitAbilityUse(input, playerId, abilityId, targetX, targetY)
    if input.events then
        input.events:emit("AbilityUse", {
            entity = playerId,
            abilityId = abilityId,
            targetX = targetX,
            targetY = targetY,
        })
    end
end

function Actions.handlePickup(input)
    -- Keypress and polling share this path; neither acts during an enemy turn.
    if not input.enabled or input.showInventoryUI then return end
    if input.turnSystem and not input.turnSystem:isInputAllowed() then return end

    local players = input.world:query({"Player", "Position"})
    if #players == 0 then return end
    local playerId = players[1].id
    local playerPos = players[1].components.Position
    local entities = input.world:getSpatialHash():getAt(playerPos.x, playerPos.y)
    if not entities or #entities == 0 then return end

    local hasItem = false
    for _, entityId in ipairs(entities) do
        if input.world:getComponent(entityId, "InventoryItem") then
            hasItem = true
            break
        end
    end
    if not hasItem or not input.events then return end

    input:flushKeyBuffer()
    if input.autoMoveActive then input:stopAutoMove() end
    if not Actions.checkWaitControl(input, playerId, "pickup") then return end
    input.events:emit("PickupRequest", {
        entity = playerId,
        targetX = playerPos.x,
        targetY = playerPos.y,
    })
end

return Actions
