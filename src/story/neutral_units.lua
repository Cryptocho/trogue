-- Neutral story NPCs: combat-capable only when attacked, with a one-turn
-- transition from neutral to hostile before they join the enemy phase.

local NeutralUnits = {}

local function baseStats(strength, agility, sensing, spirit, magic, tenacity)
    return {
        strength = strength, agility = agility, sensing = sensing,
        spirit = spirit, magic = magic, tenacity = tenacity,
    }
end

local PROFILES = {
    francis = {
        name = "“深红”弗诺西斯",
        hp = 96, energy = 40, defense = 2, fieldOfView = 6,
        base = baseStats(11, 9, 6, 5, 3, 1),
        weaponId = "iron_sword", critChance = 0.08,
    },
    town_guard = {
        name = "卫兵",
        hp = 44, energy = 30, defense = 1, fieldOfView = 5,
        base = baseStats(9, 6, 5, 3, 2, 1),
        weaponId = "spear", critChance = 0.05,
    },
    lord = {
        name = "领主",
        hp = 60, energy = 30, defense = 2, fieldOfView = 5,
        base = baseStats(10, 5, 5, 5, 3, 1),
        weaponId = "shortsword", critChance = 0.05,
    },
    omi = {
        name = "奥米乌斯",
        hp = 40, energy = 30, defense = 1, fieldOfView = 5,
        base = baseStats(8, 6, 5, 6, 4, 1),
        weaponId = "shortsword", critChance = 0.05,
    },
    elder = {
        name = "村长",
        hp = 28, energy = 20, defense = 0, fieldOfView = 4,
        base = baseStats(6, 3, 4, 5, 2, 0),
        weaponId = "fists", critChance = 0.04,
    },
    smith = {
        name = "铁匠",
        hp = 38, energy = 25, defense = 1, fieldOfView = 4,
        base = baseStats(9, 4, 4, 3, 2, 1),
        weaponId = "mace", critChance = 0.05,
    },
    hammer = {
        name = "木匠",
        hp = 34, energy = 25, defense = 0, fieldOfView = 4,
        base = baseStats(8, 5, 4, 3, 2, 0),
        weaponId = "fists", critChance = 0.05,
    },
    seated = {
        name = "木匠",
        hp = 34, energy = 25, defense = 0, fieldOfView = 4,
        base = baseStats(8, 5, 4, 3, 2, 0),
        weaponId = "fists", critChance = 0.05,
    },
}

for index = 1, 5 do
    PROFILES["refugee" .. index] = {
        name = "难民",
        hp = 26, energy = 20, defense = 0, fieldOfView = 4,
        base = baseStats(6, 4, 4, 3, 2, 0),
        weaponId = "fists", critChance = 0.04,
    }
end

NeutralUnits.profiles = PROFILES

local function profileForObject(object)
    if not object or object.solid ~= true or not object.id then return nil end
    return object.art and PROFILES[object.art] or nil
end

local function ensureState(story, id, profile)
    story.neutralUnits = story.neutralUnits or {}
    local state = story.neutralUnits[id]
    if not state then
        state = {dead = false, hostile = false, hp = profile.hp}
        story.neutralUnits[id] = state
    end
    if type(state.hp) ~= "number" then state.hp = profile.hp end
    if state.hp > profile.hp then state.hp = profile.hp end
    if state.dead then state.hp = 0 end
    return state
end

local function findSceneObject(game, id)
    for _, object in ipairs(game.storyScene and game.storyScene.objects or {}) do
        if object.id == id then return object end
    end
end

local function removeSceneObject(game, id)
    local objects = game.storyScene and game.storyScene.objects
    if not objects then return end
    for index = #objects, 1, -1 do
        if objects[index].id == id then
            table.remove(objects, index)
            return
        end
    end
end

function NeutralUnits.decorateScene(scene, story)
    if type(scene) ~= "table" or type(scene.objects) ~= "table" or type(story) ~= "table" then
        return scene
    end
    for index = #scene.objects, 1, -1 do
        local object = scene.objects[index]
        local profile = profileForObject(object)
        if profile then
            local state = ensureState(story, object.id, profile)
            if state.dead then
                table.remove(scene.objects, index)
            else
                object.neutral = true
                object.neutralProfile = object.art
                object.neutralHp = state.hp
                object.neutralHostile = state.hostile == true
                object.neutralProvokedTurn = state.provokedTurn
                object.hostile = state.hostile == true
                if state.hostile then object.interactive = false end
            end
        end
    end
    return scene
end

local function makeStats(profile, hp)
    local maxHp = profile.hp
    return {
        base = baseStats(
            profile.base.strength, profile.base.agility, profile.base.sensing,
            profile.base.spirit, profile.base.magic, profile.base.tenacity),
        current = {hp = math.max(1, math.min(maxHp, hp or maxHp)), energy = profile.energy},
        max = {hp = maxHp, energy = profile.energy},
        computed = {
            critChance = profile.critChance or 0.05,
            critMultiplier = 1.5,
            fieldOfView = profile.fieldOfView or 5,
            defense = profile.defense or 0,
            damageReduction = 0,
        },
        modifiers = {},
    }
end

function NeutralUnits.combatComponents(object, turnCount)
    local profile = PROFILES[object.neutralProfile]
    if not profile then return nil end
    turnCount = turnCount or 1
    local components = {
        Actor = {
            prototypeId = "neutral_" .. tostring(object.neutralProfile),
            displayName = object.label or profile.name or object.id,
            xpReward = 0,
        },
        Stats = makeStats(profile, object.neutralHp),
        Weapon = {weaponId = profile.weaponId or "fists"},
        Ability = {abilities = {basic_attack = true}, cooldowns = {}},
        Buffs = {activeBuffs = {}},
        -- The sprite itself is authored by StoryArt; this marker gives the
        -- combat feedback layer a feet anchor for alert/hurt overhead icons.
        Renderable = {
            tileIndex = 0,
            drawWidth = 19.2, drawHeight = 19.2,
            inkWidth = 18, inkHeight = 21,
        },
    }
    if object.neutralHostile then
        local provokedTurn = object.neutralProvokedTurn
        if provokedTurn == nil or turnCount - provokedTurn >= 1 then
            components.AIState = {
                state = "chasing", alertedTurn = 0, targetX = nil, targetY = nil,
            }
        else
            components.AIState = {
                state = "alerted", alertedTurn = provokedTurn,
                targetX = nil, targetY = nil, neutralProvoked = true,
            }
            components.Neutral = {id = object.id, pending = true}
        end
    else
        components.Neutral = {id = object.id}
    end
    return components
end

function NeutralUnits.isHostile(story, id)
    local state = story and story.neutralUnits and story.neutralUnits[id]
    return state ~= nil and (state.hostile == true or state.dead == true)
end

function NeutralUnits.sync(game)
    if not game or not game.world or not game.story or not game.storyScene then return end
    local objects = {}
    for _, object in ipairs(game.storyScene.objects or {}) do
        if object.neutral then objects[object.id] = object end
    end
    if next(objects) == nil then return end
    local states = game.story.neutralUnits or {}
    for _, result in ipairs(game.world:query({"StoryObject", "Position", "Stats"})) do
        local storyObject = result.components.StoryObject
        local object = storyObject and objects[storyObject.id]
        if object then
            local pos = result.components.Position
            local tween = result.components.PositionTween
            if pos then
                object.x, object.y = pos.x, pos.y
                if tween and tween.active then
                    object.visualX, object.visualY = tween.visualX, tween.visualY
                else
                    object.visualX, object.visualY = nil, nil
                end
            end
            local state = states[storyObject.id]
            if state and not state.dead then
                local stats = result.components.Stats
                if stats and stats.current then
                    state.hp = math.max(0, stats.current.hp or 0)
                    object.neutralHp = state.hp
                end
                if state.hostile then
                    object.hostile = true
                    object.neutralHostile = true
                    object.neutralProvokedTurn = state.provokedTurn
                    object.interactive = false
                end
            end
        end
    end
end

local function beginHostility(game, entityId, sourceId)
    local world = game.world
    local storyObject = world:getComponent(entityId, "StoryObject")
    local id = storyObject and storyObject.id
    local turnSystem = game.turnSystem or (world.getSystem and world:getSystem("TurnSystem"))
    local turnCount = turnSystem and turnSystem.getTurnCount and turnSystem:getTurnCount() or 1
    local ownPos = world:getComponent(entityId, "Position")
    local sourcePos = world:getComponent(sourceId, "Position") or ownPos
    local stats = world:getComponent(entityId, "Stats")
    world:addComponent(entityId, "AIState", {
        state = "alerted",
        alertedTurn = turnCount,
        targetX = sourcePos and sourcePos.x or nil,
        targetY = sourcePos and sourcePos.y or nil,
        neutralProvoked = true,
    })
    local neutral = world:getComponent(entityId, "Neutral")
    if neutral then neutral.provoked = true end

    local object = id and findSceneObject(game, id)
    local profile = object and profileForObject(object)
    if not id or not profile then return end
    local state = ensureState(game.story, id, profile)
    if state then
        state.hostile = true
        state.provokedTurn = turnCount
        if stats and stats.current then
            state.hp = math.max(0, stats.current.hp or state.hp or 0)
        end
    end
    if object then
        object.hostile = true
        object.neutralHostile = true
        object.neutralProvokedTurn = turnCount
        if state then object.neutralHp = state.hp end
        object.interactive = false
    end
end

function NeutralUnits.attach(game)
    if not game or not game.events then return end
    local events = game.events

    -- Mark the unit as hostile before the damage roll resolves. The first
    -- attack lands on a neutral target; AISystem's alerted delay skips the
    -- enemy phase of that same turn, so the target only fights next turn.
    events:on("DamageRequest", function(data)
        if type(data) ~= "table" or not data.source or not data.target then return end
        local world = game.world
        if not world or not game.story then return end
        if not world:hasComponent(data.source, "Player") then return end
        if not world:hasComponent(data.target, "Neutral") then return end
        if world:hasComponent(data.target, "AIState") then return end
        local stats = world:getComponent(data.target, "Stats")
        if not stats or not stats.current or (stats.current.hp or 0) <= 0 then return end
        beginHostility(game, data.target, data.source)
    end, -100)

    events:on("DamageDealt", function(data)
        if type(data) ~= "table" or not data.target or not game.world or not game.story then return end
        local storyObject = game.world:getComponent(data.target, "StoryObject")
        local state = storyObject and game.story.neutralUnits
            and game.story.neutralUnits[storyObject.id]
        if not state or state.dead then return end
        local stats = game.world:getComponent(data.target, "Stats")
        local hp = stats and stats.current and stats.current.hp or data.newHealth
        if type(hp) == "number" then
            state.hp = math.max(0, hp)
            local object = findSceneObject(game, storyObject.id)
            if object then object.neutralHp = state.hp end
        end
    end, 1000)

    events:on("EntityDied", function(data)
        if type(data) ~= "table" or not data.entity or not game.world or not game.story then return end
        local storyObject = game.world:getComponent(data.entity, "StoryObject")
        if not storyObject then return end
        local state = game.story.neutralUnits and game.story.neutralUnits[storyObject.id]
        if not state then return end
        state.dead = true
        state.hostile = true
        state.hp = 0
        removeSceneObject(game, storyObject.id)
        if game.storyFocus and game.storyFocus.id == storyObject.id then game.storyFocus = nil end
    end, 4000)
end

return NeutralUnits
