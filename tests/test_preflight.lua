local function assertEqual(actual, expected, message)
    if actual ~= expected then
        error((message or "values differ") .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual), 2)
    end
end

local function assertNotNil(value, message)
    if value == nil then error(message or "expected a non-nil value", 2) end
end

local function copyMethods(source)
    local copy = {}
    for key, value in pairs(source) do copy[key] = value end
    return copy
end

local function countKeys(values)
    local count = 0
    for _ in pairs(values) do count = count + 1 end
    return count
end

local function readFile(path)
    local file, err = io.open(path, "r")
    assert(file, err)
    local contents = file:read("*a")
    file:close()
    return contents
end

return function(register)
    register("WeaponSystem resolves absent, partial, and zero-valued components", function()
        local WeaponSystem = require("src.systems.weapon_system")
        local components = {Weapon = {}}
        local world = {
            getComponent = function(_, entityId, componentName)
                return components[componentName] and components[componentName][entityId]
            end,
        }
        local system = copyMethods(WeaponSystem)
        system:init(world)

        local unarmed = system:getResolvedStats(1)
        assertEqual(unarmed.weaponId, "fists")
        assertEqual(unarmed.weaponType, "melee")
        assertEqual(unarmed.damageType, "physical")
        assertEqual(unarmed.baseDamage, 2)
        assertEqual(unarmed.armorPenetration, 0)
        assertEqual(unarmed.critChance, 0)
        for _, field in ipairs({
            "physicalDamageBonus", "hitRate", "staggerRate", "stunRate",
            "knockbackRate", "immobilizeRate", "critDamageBonus", "blockChance",
            "blockPower", "bleedChance", "enchantDamage", "limbDamage",
            "magicDamage", "burnChance", "poisonChance", "slowRate",
            "chainChance", "magicPenetration",
        }) do
            assertNotNil(unarmed[field], "missing safe default for " .. field)
        end

        components.Weapon[2] = {
            weaponId = "greatsword",
            baseDamage = 0,
            armorPenetration = 0,
            physicalDamageBonus = 0,
            critChance = 0,
            hitRate = 0,
        }
        local overridden = system:getResolvedStats(2)
        assertEqual(overridden.baseDamage, 0, "zero component baseDamage must override the definition")
        assertEqual(overridden.armorPenetration, 0, "zero component armorPenetration must override the definition")
        assertEqual(overridden.physicalDamageBonus, 0, "zero component damage bonus must override the definition")
        assertEqual(overridden.critChance, 0, "zero component critChance must override the definition")
        assertEqual(overridden.hitRate, 0, "zero component hitRate must override the definition")
        assertEqual(overridden.bleedChance, 0.0, "unset component fields must use definition values")

        system.definitions.partial = {weaponType = "ranged", baseDamage = 7}
        components.Weapon[3] = {weaponId = "partial"}
        local partial = system:getResolvedStats(3)
        assertEqual(partial.baseDamage, 7)
        assertEqual(partial.weaponType, "ranged")
        assertEqual(partial.damageType, "physical", "missing definition fields must have defaults")
        assertEqual(partial.blockPower, 0, "missing numeric definition fields must have defaults")

        local beforeInit = copyMethods(WeaponSystem):getResolvedStats(4)
        assertEqual(beforeInit.weaponId, "fists", "resolution before init should use built-in fallback")
        assertEqual(beforeInit.baseDamage, 2)
    end)

    register("MapRenderer reads church metadata with LÖVE and safely handles missing filesystem support", function()
        local ChurchRenderer = require("src.systems.map_renderer.church")
        local metadata = readFile("src/assets/church/tileset/metadata.json")
        local originalLove = love

        local function loadQuads(loveStub)
            love = loveStub
            local renderer = {church = {floorQuads = {stale = true}}}
            local image = {getDimensions = function() return 64, 64 end}
            local ok, result = pcall(function()
                ChurchRenderer.loadFloorQuads(renderer, image)
                return renderer.church.floorQuads
            end)
            love = originalLove
            if not ok then error(result, 2) end
            return result
        end

        local function makeGraphics(calls)
            return {
                newQuad = function(x, y, width, height, imageWidth, imageHeight)
                    local quad = {
                        x = x, y = y, width = width, height = height,
                        imageWidth = imageWidth, imageHeight = imageHeight,
                    }
                    calls[#calls + 1] = quad
                    return quad
                end,
            }
        end

        local loveReadCalls = {}
        local loveQuads = {}
        local loveStats = loadQuads({
            graphics = makeGraphics(loveQuads),
            filesystem = {
                read = function(path)
                    loveReadCalls[#loveReadCalls + 1] = path
                    return metadata, #metadata
                end,
            },
        })
        assertEqual(loveReadCalls[1], "assets/church/tileset/metadata.json")
        assertEqual(countKeys(loveStats), 16, "valid metadata should retain all 16 Wang quads")
        assertEqual(loveStats[11].x, 0)
        assertEqual(loveStats[11].y, 0)
        assertEqual(loveStats[11].width, 16)
        assertEqual(loveStats[11].height, 16)
        assertEqual(loveStats[11].imageWidth, 64)
        assertEqual(loveStats[11].imageHeight, 64)

        local noLoveStats = loadQuads(nil)
        assertEqual(countKeys(noLoveStats), 0, "missing LÖVE should safely leave no quads")

        local noFilesystemStats = loadQuads({graphics = makeGraphics({})})
        assertEqual(countKeys(noFilesystemStats), 0, "missing LÖVE filesystem should safely leave no quads")

        local missingQuads = {}
        local missingStats = loadQuads({
            graphics = makeGraphics(missingQuads),
            filesystem = {read = function() error("metadata unavailable") end},
        })
        assertEqual(countKeys(missingStats), 0, "unavailable metadata should safely leave no quads")

    end)
end
