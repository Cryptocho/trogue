-- Headless test runner.
-- Every tests/test_*.lua module returns a function that accepts register(name, fn).
local function discoverTests()
    -- LuaJIT's pipe:close() does not report the subprocess exit status.
    local completeMarker = "__TEST_DISCOVERY_COMPLETE__"
    local command = "find tests -maxdepth 1 -type f -name 'test_*.lua' -print"
        .. " && printf '%s\\n' " .. completeMarker
    local pipe, openError = io.popen(command, "r")
    assert(pipe, "cannot discover tests: " .. tostring(openError))
    local paths = {}
    for path in pipe:lines() do paths[#paths + 1] = path end
    pipe:close()
    assert(paths[#paths] == completeMarker, "test discovery failed: find did not complete")
    paths[#paths] = nil
    table.sort(paths)
    assert(#paths > 0, "test discovery found no tests/test_*.lua modules")
    return paths
end

local modules = {}
for _, path in ipairs(discoverTests()) do
    local moduleName = path:match("^tests/(test_[^/]+)%.lua$")
    assert(moduleName, "unexpected test path: " .. path)
    modules[#modules + 1] = "tests." .. moduleName
end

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
