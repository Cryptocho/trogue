local Coordinates = require("src.core.coordinates")
local Terrain = require("src.core.terrain")
local Actions = require("src.systems.input.actions")
local ownerOf = require("src.core.occupancy").ownerOf

local Targeting = {}

function Targeting.initialize(input)
    input.aimMode = false
    input.pendingAbilityId = nil
end

function Targeting.handleAbility(input, abilityId)
    local players = input.world:query({"Player", "Position"})
    if #players == 0 then return end
    local playerId = players[1].id
    local playerPos = players[1].components.Position
    local abilityComp = Actions.getPlayerAbilityComponent(input, playerId)
    if abilityComp and abilityComp.abilities and not abilityComp.abilities[abilityId] then
        return
    end

    local engine = input.ruleEngine
    if engine then
        local canUse, reason = engine:canUse(playerId, abilityId)
        if not canUse then
            print("无法使用技能: " .. tostring(reason))
            return
        end
    end

    local ability = engine and engine:getAbilityDef(abilityId)
    if ability and ability.targetType == "self" then
        Actions.emitAbilityUse(input, playerId, abilityId, playerPos.x, playerPos.y)
        return
    end

    input.aimMode = true
    input.pendingAbilityId = abilityId
end

function Targeting.handleAimClick(input, x, y)
    if not input.aimMode or not input.pendingAbilityId then return end
    if not input.enabled then return end
    if input.turnSystem and not input.turnSystem:isInputAllowed() then return end

    local tileX, tileY = input:_screenToWorldTile(x, y)
    if not tileX then
        Targeting.cancel(input)
        return
    end
    local fog = input.world:getSystem("FogOfWar")
    if fog and not fog:isVisible(tileX, tileY) then return end
    local terrain = Terrain.get(input.world)
    if terrain and terrain:isSolid(tileX, tileY) then return end

    local players = input.world:query({"Player", "Position"})
    if #players == 0 then return end
    local playerId = players[1].id
    local playerPos = players[1].components.Position
    local engine = input.ruleEngine
    local abilityId = input.pendingAbilityId
    local ability = engine and engine:getAbilityDef(abilityId)
    if not ability or ability.targetType == "self" or not engine:canUse(playerId, abilityId) then
        Targeting.cancel(input)
        return
    end

    local hooks = engine.abilityHooks and engine.abilityHooks[abilityId]
    if hooks and hooks.validate then
        -- Custom targeting validates the clicked tile, even when its effect
        -- uses an empty landing tile or the previous tile of a shifted arc.
        local valid = hooks.validate(engine, {
            source = playerId,
            abilityId = abilityId,
            ability = ability,
            targetX = tileX,
            targetY = tileY,
        })
        if not valid then
            Targeting.cancel(input)
            return
        end
    else
        if not terrain or not Coordinates.hasLineOfSight(
            playerPos.x, playerPos.y, tileX, tileY,
            function(tx, ty) return terrain:isSolid(tx, ty) end
        ) then
            return
        end
        local function tiles(fn)
            return fn(playerPos.x, playerPos.y, tileX, tileY, terrain.width, terrain.height)
        end
        if ability.rangeFunc then
            local inRange = false
            for _, tile in ipairs(tiles(ability.rangeFunc)) do
                if tile.x == tileX and tile.y == tileY then inRange = true; break end
            end
            if not inRange then Targeting.cancel(input); return end
        end
        if not ability.allowEmptyTargets then
            local area = ability.effectAreaFunc and tiles(ability.effectAreaFunc)
                or {{x = tileX, y = tileY}}
            local hasTarget = false
            for _, tile in ipairs(area) do
                local entities = input.world:getSpatialHash():getAt(tile.x, tile.y)
                for _, entityId in ipairs(entities or {}) do
                    local owner = ownerOf(input.world, entityId)
                    if input.world:hasComponent(owner, "Stats")
                        and not input.world:hasComponent(owner, "ShouldDespawn") then
                        hasTarget = true
                        break
                    end
                end
                if hasTarget then break end
            end
            if not hasTarget then Targeting.cancel(input); return end
        end
    end

    Targeting.cancel(input)
    Actions.emitAbilityUse(input, playerId, abilityId, tileX, tileY)
end

function Targeting.cancel(input)
    input.aimMode = false
    input.pendingAbilityId = nil
end

function Targeting.getHoveredEntityAt(input, x, y)
    local entities = input.world:getSpatialHash():getAt(x, y) or {}
    local function find(predicate)
        local seen = {}
        for _, entityId in ipairs(entities) do
            local owner = ownerOf(input.world, entityId)
            if not seen[owner] then
                seen[owner] = true
                if not input.world:hasComponent(owner, "ShouldDespawn") and predicate(owner) then
                    return owner
                end
            end
        end
        return nil
    end

    return find(function(id)
        return input.world:hasComponent(id, "Actor") and not input.world:hasComponent(id, "Player")
    end) or find(function(id) return input.world:hasComponent(id, "Npc") end)
        or find(function(id) return input.world:hasComponent(id, "InventoryItem") end)
        or find(function(id) return input.world:hasComponent(id, "Player") end)
end

function Targeting.getHoveredTarget(input, screenX, screenY, fogOfWar)
    local tileX, tileY = input:_screenToWorldTile(screenX, screenY)
    fogOfWar = fogOfWar or input.world:getSystem("FogOfWar")
    if not tileX or (fogOfWar and not fogOfWar:isVisible(tileX, tileY)) then
        return nil, nil
    end
    return {x = tileX, y = tileY}, Targeting.getHoveredEntityAt(input, tileX, tileY)
end

return Targeting
