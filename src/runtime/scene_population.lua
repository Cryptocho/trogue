local StoryNeutralUnits = require("src.story.neutral_units")
local Thorsby = require("src.data.thorsby")
local Viewport = require("src.ui.viewport")

local ScenePopulation = {}

function ScenePopulation.spawnStoryObjects(world, objects)
    local turnSystem = world.getSystem and world:getSystem("TurnSystem")
    local turnCount = turnSystem and turnSystem.getTurnCount and turnSystem:getTurnCount() or 1
    for _, object in ipairs(objects or {}) do
        if object.x and object.y and object.solid then
            local components = {
                Position = {x = object.x, y = object.y},
                StoryObject = {id = object.id},
                Solid = {},
            }
            if object.neutral then
                local extra = StoryNeutralUnits.combatComponents(object, turnCount)
                for name, data in pairs(extra or {}) do components[name] = data end
            end
            local entityId = world:spawn(components)
            if object.neutral and entityId and world.ruleEngine and world.ruleEngine.recalculateStats then
                world.ruleEngine:recalculateStats(entityId)
            end
        end
    end
end

function ScenePopulation.spawnStoryActors(prototypes, spawns)
    local spawned = {}
    local soulIndex = 0
    local world = prototypes and prototypes.world
    for _, spawn in ipairs(spawns or {}) do
        local typeId = spawn.type or spawn.id
        if typeId and spawn.x and spawn.y then
            local entityId = prototypes:spawn(typeId, {Position = {x = spawn.x, y = spawn.y}})
            if not entityId then error("Unable to spawn story actor: " .. tostring(typeId)) end
            local actor = world and world:getComponent(entityId, "Actor")
            if typeId == "soul" then
                soulIndex = soulIndex + 1
                if actor then actor.soulVariant = (soulIndex - 1) % 3 + 1 end
            end
            local footprint = actor and actor.footprint
            if type(footprint) == "table" then
                local width = footprint.width or 1
                local height = footprint.height or 1
                local anchorX, anchorY = footprint.anchorX or 0, footprint.anchorY or 0
                for dy = 0, height - 1 do
                    for dx = 0, width - 1 do
                        local offsetX, offsetY = dx - anchorX, dy - anchorY
                        if offsetX ~= 0 or offsetY ~= 0 then
                            world:spawn({
                                Position = {x = spawn.x + offsetX, y = spawn.y + offsetY},
                                Solid = {},
                                FootprintBlocker = {owner = entityId},
                            })
                        end
                    end
                end
            end
            spawned[#spawned + 1] = entityId
        end
    end
    return spawned
end

function ScenePopulation.spawnStoryTraps(world, traps)
    for _, trap in ipairs(traps or {}) do
        world:spawn({
            Position = {x = trap.x, y = trap.y},
            Trap = {
                damage = trap.damage or 12,
                hidden = true,
                detected = false,
                art = trap.art,
            },
        })
    end
end

function ScenePopulation.spawnForestSnare(world, position)
    if position then world:spawn({Position = {x = position.x, y = position.y}, Trap = {damage = 8}}) end
end

function ScenePopulation.spawnGroundItems(world, itemSpawns)
    local count = 0
    for _, spawn in ipairs(itemSpawns or {}) do
        if spawn.itemId and spawn.x and spawn.y then
            world:spawn({
                Position = {x = spawn.x, y = spawn.y},
                InventoryItem = {itemId = spawn.itemId, quantity = spawn.quantity or 1},
                Renderable = {tileIndex = 9},
            })
            count = count + 1
        end
    end
    return count
end

function ScenePopulation.spawnVillageNpcs(world)
    local units = 3 / Viewport.WORLD_SCALE
    for _, npc in ipairs(Thorsby.npcs) do
        world:spawn({
            Position = {x = npc.x, y = npc.y},
            Solid = {},
            Renderable = {
                sprite = "assets/thorsby/npcs/" .. npc.sprite .. ".png",
                drawWidth = 32 * units,
                drawHeight = 32 * units,
                inkWidth = npc.inkW * units,
                inkHeight = npc.inkH * units,
            },
            Npc = {id = npc.id, name = npc.name, title = npc.title},
        })
    end
end

return ScenePopulation
