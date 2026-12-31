local Content = require("src.core.content")
local WeaponDef = require("src.data.definitions.weapon")
local ItemDef = require("src.data.definitions.item")
local GreatswordGear = require("src.content.weapons.greatsword.gear")
local DaggerGear = require("src.content.weapons.dagger.gear")
local GreatswordPlugin = require("src.content.weapons.greatsword.plugin")
local DaggerPlugin = require("src.content.weapons.dagger.plugin")

local function equal(actual, expected, message)
    if actual ~= expected then
        error((message or "values differ") .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual), 2)
    end
end

local function truthy(value, message)
    if not value then error(message or "expected a truthy value", 2) end
end

local function matchesRawFields(raw, normalized, label)
    for key, value in pairs(raw) do
        if type(value) == "table" then
            matchesRawFields(value, normalized[key], label .. "." .. key)
        else
            equal(normalized[key], value, label .. "." .. key)
        end
    end
end

local function expectDefinitionError(content, moduleName, fragment)
    local contentModule = package.loaded["src.core.content"]
    local weaponModule = package.loaded["src.data.definitions.weapon"]
    local itemModule = package.loaded["src.data.definitions.item"]

    package.loaded["src.core.content"] = {get = function() return content end}
    package.loaded["src.data.definitions.weapon"] = nil
    package.loaded["src.data.definitions.item"] = nil
    local ok, err = pcall(require, moduleName)

    package.loaded["src.core.content"] = contentModule
    package.loaded["src.data.definitions.weapon"] = weaponModule
    package.loaded["src.data.definitions.item"] = itemModule

    truthy(not ok, "expected definition load to fail")
    truthy(string.find(tostring(err), fragment, 1, true),
        "expected error containing " .. fragment .. ", got " .. tostring(err))
end

return function(register)
    register("plugin weapon and item registration preserves gear and rejects invalid references", function()
        local content = Content.get()
        equal(GreatswordGear.weapon.id, "greatsword")
        equal(GreatswordGear.item.id, "weapon_greatsword")
        equal(DaggerGear.weapon.id, "dagger")
        equal(DaggerGear.item.id, "weapon_dagger")

        matchesRawFields(GreatswordGear.weapon, WeaponDef.builtin.greatsword, "greatsword weapon")
        matchesRawFields(DaggerGear.weapon, WeaponDef.builtin.dagger, "dagger weapon")
        matchesRawFields(GreatswordGear.item, ItemDef.builtin.weapon_greatsword, "greatsword item")
        matchesRawFields(DaggerGear.item, ItemDef.builtin.weapon_dagger, "dagger item")
        truthy(content.weapons.greatsword, "greatsword gear must be exposed by the plugin catalog")
        truthy(content.weapons.dagger, "dagger gear must be exposed by the plugin catalog")
        truthy(content.items.weapon_greatsword, "greatsword item must be exposed by the plugin catalog")
        truthy(content.items.weapon_dagger, "dagger item must be exposed by the plugin catalog")
        truthy(GreatswordPlugin.presentation and GreatswordPlugin.presentation.itemNames.weapon_greatsword,
            "greatsword presentation belongs to its plugin")
        truthy(DaggerPlugin.presentation and DaggerPlugin.presentation.itemNames.weapon_dagger,
            "dagger presentation belongs to its plugin")

        expectDefinitionError({
            weapons = {shortsword = {id = "shortsword"}},
            items = {},
            origins = {weapons = {shortsword = "src/content/weapons/test/plugin.lua"}},
        }, "src.data.definitions.weapon", "src/content/weapons/test/plugin.lua: weapon id 'shortsword'")
        expectDefinitionError({
            weapons = {plugin_key = {id = "different_id"}},
            items = {},
            origins = {weapons = {plugin_key = "src/content/weapons/test/plugin.lua"}},
        }, "src.data.definitions.weapon",
            "src/content/weapons/test/plugin.lua: weapon catalog key/id mismatch")
        expectDefinitionError({
            weapons = {},
            items = {weapon_shortsword = {id = "weapon_shortsword"}},
            origins = {items = {weapon_shortsword = "src/content/weapons/test/plugin.lua"}},
        }, "src.data.definitions.item", "src/content/weapons/test/plugin.lua: item id 'weapon_shortsword'")
        expectDefinitionError({
            weapons = {},
            items = {unknown_weapon_item = {
                id = "unknown_weapon_item",
                type = "weapon",
                weaponId = "not_registered",
            }},
            origins = {items = {unknown_weapon_item = "src/content/weapons/test/plugin.lua"}},
        }, "src.data.definitions.item",
            "src/content/weapons/test/plugin.lua: item 'unknown_weapon_item' references unknown weapon: not_registered")
    end)
end
