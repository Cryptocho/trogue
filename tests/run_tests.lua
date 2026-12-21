-- Headless test runner.
-- Each tests/test_*.lua module returns a function that accepts register(name, fn).
-- Add future test modules to this list; tests need no external test framework.
local modules = {
    "tests.test_preflight",
    "tests.test_combat",
    "tests.test_controls",
    "tests.test_equipment",
    "tests.test_greatsword",
    "tests.test_weapon_skills",
    "tests.test_progression",
    "tests.test_run_lifecycle",
    "tests.test_boss_spawn",
    "tests.test_forest_generation",
    "tests.test_forest_visuals",
    "tests.test_wolf_abilities",
    "tests.test_combat_feedback",
    "tests.test_sprite_render",
    "tests.test_viewport_ui",
    "tests.test_inventory_view",
    "tests.test_hud_art",
    "tests.test_layout_2k",
    "tests.test_escape_exit",
    "tests.test_icon_registry",
    "tests.test_story_audio",
    "tests.test_story_areas",
    "tests.test_prologue",
    "tests.test_bandit_camp",
    "tests.test_oak_hollow",
    "tests.test_story_controls",
    "tests.test_story_runtime_callbacks",
    "tests.test_thorsby",
    "tests.test_intro_cutscene",
}

local registered = {}
local names = {}
local function register(name, run)
    assert(type(name) == "string" and name ~= "", "test name must be a non-empty string")
    assert(type(run) == "function", "test body must be a function")
    assert(not names[name], "duplicate test name: " .. name)
    names[name] = true
    registered[#registered + 1] = {name = name, run = run}
end

for _, moduleName in ipairs(modules) do
    local addTests = require(moduleName)
    assert(type(addTests) == "function", moduleName .. " must return a registration function")
    addTests(register)
end

local failures = 0
for _, test in ipairs(registered) do
    local ok, err = pcall(test.run)
    if ok then
        io.write("[PASS] ", test.name, "\n")
    else
        failures = failures + 1
        io.stderr:write("[FAIL] ", test.name, "\n", tostring(err), "\n")
    end
end

io.write(string.format("%d tests, %d failures\n", #registered, failures))
if failures > 0 then os.exit(1) end
