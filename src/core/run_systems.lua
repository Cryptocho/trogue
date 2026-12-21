local TurnSystem = require("src.systems.turn")
local MovementSystem = require("src.systems.movement")
local CombatSystem = require("src.systems.combat")
local AISystem = require("src.systems.ai")
local InputSystem = require("src.systems.input")
local FogOfWar = require("src.systems.fog_of_war")
local WeaponSystem = require("src.systems.weapon_system")
local InventorySystem = require("src.systems.inventory_system")
local TweenSystem = require("src.systems.tween_system")

local RunSystems = {}

local function fail(message)
    error("RunSystems: " .. message, 3)
end

local function validName(name)
    return type(name) == "string" and name:match("%S") ~= nil
end

local function pluginOrigin(catalog, plugin)
    local origins = catalog.origins and catalog.origins.plugins
    return origins and origins[plugin.id] or ("plugin '" .. tostring(plugin.id) .. "'")
end

local function validatePrototypeReferences(catalog, ruleEngine)
    local weaponDefinitions = require("src.data.definitions.weapon").builtin
    local prototypeIds = {}
    for id in pairs(catalog.prototypes) do prototypeIds[#prototypeIds + 1] = id end
    table.sort(prototypeIds)

    for _, prototypeId in ipairs(prototypeIds) do
        local prototype = catalog.prototypes[prototypeId]
        local origin = catalog.origins and catalog.origins.prototypes
            and catalog.origins.prototypes[prototypeId]
            or ("plugin prototype '" .. tostring(prototypeId) .. "'")
        local abilityComponent = prototype.Ability
        local abilities = abilityComponent and abilityComponent.abilities
        if abilities ~= nil then
            if type(abilities) ~= "table" then
                fail(origin .. ": prototype '" .. tostring(prototypeId)
                    .. "' Ability.abilities must be a table")
            end
            for abilityId in pairs(abilities) do
                if type(abilityId) ~= "string" or abilityId == "" then
                    fail(origin .. ": prototype '" .. tostring(prototypeId)
                        .. "' has an invalid ability reference " .. tostring(abilityId))
                end
                if not ruleEngine.abilities[abilityId] then
                    fail(origin .. ": prototype '" .. tostring(prototypeId)
                        .. "' references unknown ability '" .. abilityId .. "'")
                end
            end
        end

        local weapon = prototype.Weapon
        if weapon ~= nil and type(weapon) ~= "table" then
            fail(origin .. ": prototype '" .. tostring(prototypeId) .. "' Weapon must be a table")
        end
        local weaponId = weapon and weapon.weaponId
        if weaponId ~= nil and (type(weaponId) ~= "string" or weaponId == "") then
            fail(origin .. ": prototype '" .. tostring(prototypeId) .. "' has an invalid weapon reference")
        end
        if weaponId and not weaponDefinitions[weaponId] and not catalog.weapons[weaponId] then
            fail(origin .. ": prototype '" .. tostring(prototypeId)
                .. "' references unknown weapon '" .. weaponId .. "'")
        end
    end
end

function RunSystems.installContent(ruleEngine, catalog)
    catalog.install(ruleEngine)
    validatePrototypeReferences(catalog, ruleEngine)
end

local function systemTemplates(renderers)
    return {
        renderers.MapRenderer,
        TurnSystem,
        InventorySystem,
        TweenSystem,
        MovementSystem,
        CombatSystem,
        WeaponSystem,
        InputSystem,
        FogOfWar,
        AISystem,
        renderers.RenderSystem,
    }
end

local function collectSystems(catalog, renderers)
    local entries, names = {}, {}
    for _, template in ipairs(systemTemplates(renderers)) do
        local name = template.name
        if not validName(name) then fail("core default system name must be a non-empty string") end
        local origin = "core default systems (" .. name .. ")"
        if names[name] then
            fail("duplicate system name '" .. name .. "' from " .. names[name] .. " and " .. origin)
        end
        names[name] = origin
        entries[#entries + 1] = {template = template, origin = origin}
    end

    for _, plugin in ipairs(catalog.plugins) do
        local origin = pluginOrigin(catalog, plugin)
        for index, template in ipairs(plugin.systems or {}) do
            if type(template) ~= "table" or not validName(template.name) then
                fail(origin .. ": systems[" .. index .. "] name must be a non-empty string")
            end
            local name = template.name
            if names[name] then
                fail("duplicate system name '" .. name .. "' from " .. names[name] .. " and " .. origin)
            end
            names[name] = origin
            entries[#entries + 1] = {template = template, origin = origin}
        end
    end
    return entries
end

function RunSystems.installSystems(world, ruleEngine, catalog, renderers, copyTable)
    -- Validate all plugin names before addSystem invokes any init method.
    local entries = collectSystems(catalog, renderers)
    local systems = {}
    for _, entry in ipairs(entries) do
        local instance = copyTable(entry.template)
        world:addSystem(instance)
        systems[instance.name] = instance
    end

    systems.InputSystem:setTurnSystem(systems.TurnSystem)
    systems.InputSystem:setRuleEngine(ruleEngine)
    systems.MovementSystem:setRuleEngine(ruleEngine)
    systems.InventorySystem:setRuleEngine(ruleEngine)
    systems.AISystem:setRuleEngine(ruleEngine)

    return systems
end

return RunSystems
