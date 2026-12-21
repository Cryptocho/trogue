local gear = require("src.content.weapons.dagger.gear")
local tree = require("src.content.weapons.dagger.tree")

return {
    id = "dagger",
    requires = {"greatsword"},
    tree = tree,
    weapons = {dagger = gear.weapon},
    items = {weapon_dagger = gear.item},
    install = function(engine)
        return require("src.core.dagger").register(engine)
    end,
}
