local gear = require("src.content.weapons.dagger.gear")
local tree = require("src.content.weapons.dagger.tree")
local definitions = require("src.content.weapons.dagger.definitions")
local cloneDefinition = require("src.core.definition_copy").clone

return {
    id = "dagger",
    requires = {"greatsword"},
    tree = tree,
    weapons = {dagger = gear.weapon},
    items = {weapon_dagger = gear.item},
    presentation = require("src.content.weapons.dagger.presentation"),
    install = function(engine)
        for id, definition in pairs(definitions.abilities) do engine.abilities[id] = cloneDefinition(definition) end
        for id, definition in pairs(definitions.effects) do engine.effects[id] = cloneDefinition(definition) end
        for id, definition in pairs(definitions.buffs) do engine.buffs[id] = cloneDefinition(definition) end
        return require("src.content.weapons.dagger.rules").register(engine)
    end,
}
