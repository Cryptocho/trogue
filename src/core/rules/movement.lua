local EffectDef = require("src.data.definitions.effect")
local Terrain = require("src.core.terrain")
local Occupancy = require("src.core.occupancy")
local tileHasBlocker = Occupancy.tileHasBlocker

local function create(deps)
    local _ruleEngineProcessKnockback, _ruleEngineRelocateEntity

    _ruleEngineRelocateEntity = function(self, entityId, x, y, options)
        options = options or {}
        local position = self.world.components.Position and self.world.components.Position[entityId]
        if not position then return false, "Entity has no Position component" end
        local actor = self.world:getComponent(entityId, "Actor")
        if actor and actor.immobile == true then return false, "Target is immobile" end
        if x < 1 or y < 1 then return false, "Target out of bounds" end
        local terrain = Terrain.get(self.world)
        if terrain then
            if terrain.width and x > terrain.width then return false, "Target out of bounds" end
            if terrain.height and y > terrain.height then return false, "Target out of bounds" end
            if terrain:isSolid(x, y) then return false, "Target is blocked" end
        end
        if tileHasBlocker(self.world, entityId, x, y) then return false, "Target is occupied" end
        local oldX, oldY = position.x, position.y
        self.world:setComponent(entityId, "Position", {x = x, y = y})
        local tweenSystem = deps.getTweenSystem(self)
        if tweenSystem then tweenSystem:startTween(entityId, oldX, oldY) end
        if self.events then
            self.events:emit("EntityRelocated", {
                entity = entityId, fromX = oldX, fromY = oldY, toX = x, toY = y,
                skipOpportunityAttack = options.skipOpportunityAttack == true,
            })
        end
        return true
    end

    _ruleEngineProcessKnockback = function(self, data)
        data.result = data.result or {}
        local targetId = data.target
        local targetStats = deps.getStatsComponent(self, targetId)
        if not targetId or (targetStats and targetStats.current.hp <= 0) then return end
        local targetPos = self.world.components.Position and self.world.components.Position[targetId]
        local sourcePos = self.world.components.Position and self.world.components.Position[data.source]
        if not targetPos or not sourcePos then return end
        local actor = self.world:getComponent(targetId, "Actor")
        if actor and actor.immobile == true then
            data.result.success, data.result.reason = false, "immobile"
            return
        end

        local resistance = targetStats and targetStats.computed.controlResistance or 0
        local chance = (data.chance == nil and 1 or data.chance)
            * (1 - math.max(0, math.min(1, resistance)))
        if math.random() >= chance then
            data.result.success, data.result.reason = false, "resisted"
            if self.events then
                self.events:emit("KnockbackResisted", {
                    source = data.source, target = targetId, chance = chance,
                })
            end
            return
        end

        local dx = targetPos.x > sourcePos.x and 1 or (targetPos.x < sourcePos.x and -1 or 0)
        local dy = targetPos.y > sourcePos.y and 1 or (targetPos.y < sourcePos.y and -1 or 0)
        if dx == 0 and dy == 0 then return end
        local terrain = Terrain.get(self.world)
        local mapW, mapH = terrain and terrain.width or 0, terrain and terrain.height or 0
        local currentX, currentY = targetPos.x, targetPos.y
        local collision
        for _ = 1, math.max(1, data.distance or 1) do
            local nextX, nextY = currentX + dx, currentY + dy
            if nextX < 1 or nextY < 1 or (mapW > 0 and nextX > mapW) or (mapH > 0 and nextY > mapH) then
                collision = {x = nextX, y = nextY, kind = "bounds"}
                break
            end
            if terrain and terrain:isSolid(nextX, nextY) then
                collision = {x = nextX, y = nextY, kind = "wall"}
                break
            end
            if tileHasBlocker(self.world, targetId, nextX, nextY) then
                collision = {x = nextX, y = nextY, kind = "entity"}
                break
            end
            currentX, currentY = nextX, nextY
        end

        local moved = currentX ~= targetPos.x or currentY ~= targetPos.y
        if moved then
            _ruleEngineRelocateEntity(self, targetId, currentX, currentY, {skipOpportunityAttack = true})
            if self.events then
                self.events:emit("KnockbackApplied", {
                    source = data.source, target = targetId,
                    fromX = targetPos.x, fromY = targetPos.y, toX = currentX, toY = currentY,
                    abilityId = data.abilityId, attackId = data.attackId, castId = data.castId,
                })
            end
        end
        data.result.success = moved

        if collision then
            local attackerStats = deps.getStatsComponent(self, data.source)
            local strength = attackerStats and attackerStats.base.strength or 10
            local agility = attackerStats and attackerStats.base.agility or 10
            local attackDamage = data.attackDamage or 0
            local collisionDamage = math.max(1, math.floor(attackDamage * 0.25
                * (1 + (strength - 10) * 0.02 + (agility - 10) * 0.01)))
            data.result.collision = collision
            data.result.collisionDamage = collisionDamage
            if self.events then
                self.events:emit("KnockbackCollision", {
                    source = data.source, target = targetId,
                    x = collision.x, y = collision.y, collisionType = collision.kind,
                    collisionDamage = collisionDamage,
                    abilityId = data.abilityId, attackId = data.attackId, castId = data.castId,
                })
                self.events:emit("DamageRequest", {
                    source = data.source, target = targetId,
                    baseValue = collisionDamage, damageType = EffectDef.DamageType.PHYSICAL,
                    abilityId = data.abilityId, attackId = data.attackId, castId = data.castId,
                    attackWeaponId = data.attackWeaponId,
                    cannotMiss = true, isCollision = true, result = {},
                })
            else
                deps.processDamage(self, {
                    source = data.source, target = targetId,
                    baseValue = collisionDamage, damageType = EffectDef.DamageType.PHYSICAL,
                    abilityId = data.abilityId, attackId = data.attackId, castId = data.castId,
                    attackWeaponId = data.attackWeaponId,
                    cannotMiss = true, isCollision = true, result = {},
                })
            end
            if collision.kind == "wall" then
                local stunRequest = {
                    source = data.source, target = targetId, buffId = "stunned", duration = 1, chance = 0.5,
                }
                if self.events then self.events:emit("BuffApplyRequest", stunRequest)
                else deps.processBuffApply(self, stunRequest) end
            end
        end
    end


    return {
        relocateEntity = _ruleEngineRelocateEntity,
        processKnockback = _ruleEngineProcessKnockback
    }
end

return {create = create}
