-- LimbDamageComponent: accumulated damage and crippling state for body parts.
-- The component is created lazily by RuleEngine for combatants that can be hurt.
local parts = {"head", "leftArm", "rightArm", "leftLeg", "rightLeg"}

local function createLimbDamageComponent()
    local state = {parts = {}}
    for _, part in ipairs(parts) do
        state.parts[part] = {
            damage = 0, crippled = false,
            defense = part == "head" and 3 or 1,
        }
    end
    return state
end

return {
    parts = parts,
    threshold = 12,
    create = createLimbDamageComponent,
}
