-- LÖVE Configuration
-- Trogue ECS Demo

-- Install before LÖVE creates the window or requires main.lua. The default
-- error screen may open a fallback window and wait forever for a keypress.
local function hasSmokeFlag(arguments)
    if type(arguments) ~= "table" then return false end
    for _, value in pairs(arguments) do
        if value == "--smoke" then return true end
    end
    return false
end

function love.conf(t)
    -- Install before LÖVE creates the window or requires main.lua, but only
    -- for the private noninteractive smoke process.
    if hasSmokeFlag(arg) then
        function love.errorhandler(message)
            io.stderr:write(debug.traceback("Trogue: " .. tostring(message), 2), "\n")
            return function() return 1 end
        end
    end

    t.console = true
    t.window.title = "Trogue Demo"
    t.window.width = 2560
    t.window.height = 1440
    t.window.resizable = false
    t.window.fullscreen = true
    t.window.fullscreentype = "desktop"
    t.window.display = 1
    t.window.highdpi = false
    t.window.usedpiscale = false
    t.modules.audio = false
end
