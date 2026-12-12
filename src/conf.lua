-- LÖVE Configuration
-- Trogue ECS Demo

-- Install before LÖVE creates the window or requires main.lua. The default
-- error screen may open a fallback window and wait forever for a keypress.
function love.errorhandler(message)
    io.stderr:write(debug.traceback("Trogue: " .. tostring(message), 2), "\n")
    return function() return 1 end
end

function love.conf(t)
    t.console = true
    t.window.title = "Trogue Demo"
    t.window.width = 2560
    t.window.height = 1440
    t.window.resizable = false
    t.window.fullscreen = true
    t.window.fullscreentype = "exclusive"
    t.window.display = 1
    t.window.highdpi = false
    t.window.usedpiscale = false
    t.modules.audio = false
end
