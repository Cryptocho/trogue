local gear = require("src.content.weapons.greatsword.gear")
local tree = require("src.content.weapons.greatsword.tree")
local definitions = require("src.content.weapons.greatsword.definitions")
local cloneDefinition = require("src.core.definition_copy").clone

return {
    id = "greatsword",
    tree = tree,
    weapons = {greatsword = gear.weapon},
    items = {weapon_greatsword = gear.item},
    presentation = require("src.content.weapons.greatsword.presentation"),
    install = function(engine)
        for id, definition in pairs(definitions.abilities) do engine.abilities[id] = cloneDefinition(definition) end
        for id, definition in pairs(definitions.effects) do engine.effects[id] = cloneDefinition(definition) end
        for id, definition in pairs(definitions.buffs) do engine.buffs[id] = cloneDefinition(definition) end
        return require("src.content.weapons.greatsword.rules").register(engine)
    end,
}
