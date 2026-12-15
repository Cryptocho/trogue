local RuntimeSmokeExtended = require("src.runtime_smoke_extended")
local RuntimeSmokeStory = require("src.runtime_smoke_story")
local Viewport = require("src.ui.viewport")

local RuntimeSmoke = {}

local function check(condition, message)
    if not condition then error(message, 2) end
end

function RuntimeSmoke.start(game)
    if io and io.stdout and type(io.stdout.setvbuf) == "function" then
        pcall(io.stdout.setvbuf, io.stdout, "line")
    end
    if io and io.stderr and type(io.stderr.setvbuf) == "function" then
        pcall(io.stderr.setvbuf, io.stderr, "line")
    end
    check(game.story and game.story.area == "village" and game.story.phase == "intro" and
        game.story.panel and game.story.panel.kind == "intro",
        "runtime smoke must begin from the authored Thorsby prologue, not a forest fixture")
    check(type(love.keypressed) == "function" and type(love.mousepressed) == "function",
        "normal LÖVE gameplay callbacks are unavailable")
    local smoke = {phase = "story", initialFrameChecked = false}
    RuntimeSmokeStory.start(game, smoke)
    game.runtimeSmoke = smoke
    print("Runtime smoke: started Thorsby prologue")
end

function RuntimeSmoke.afterDraw(game)
    local smoke = game.runtimeSmoke
    if not smoke then return end

    local ok, message = pcall(function()
        if not smoke.initialFrameChecked then
            RuntimeSmokeExtended.assertNativeFullscreen("first live prologue frame")
            RuntimeSmokeExtended.assertPresentedViewport(game, "first live prologue frame")
            smoke.initialFrameChecked = true
        end
        if smoke.phase == "post_aim_click" then
            local input = game.inputSystem
            local rendered = input and input.renderedCamera
            local tween = game.world:getComponent(smoke.playerId, "PositionTween")
            local logical = game.world:getComponent(smoke.playerId, "Position")
            check(tween and tween.active and rendered and logical,
                "smoke did not present the re-armed live player tween")
            local cameraX, cameraY = Viewport.cameraPosition(logical, tween)
            check(rendered.x == cameraX and rendered.y == cameraY and
                math.abs(cameraX - logical.x) > 0.000001 and cameraY == logical.y and
                tween.visualX ~= logical.x and tween.visualY == logical.y,
                "horizontal tween frame lost its real shared-camera delta")
            smoke.aimClickPresentedFrame = {
                tweenActive = tween.active == true,
                cameraX = rendered.x,
                cameraY = rendered.y,
                expectedCameraX = cameraX,
                expectedCameraY = cameraY,
                scale = rendered.scale,
                width = rendered.screenWidth,
                height = rendered.screenHeight,
                tweenX = tween.visualX,
                tweenY = tween.visualY,
                logicalX = logical.x,
                logicalY = logical.y,
            }
            if smoke.captureDir then
                local hovered = game.hoveredEntity
                local hoveredId = type(hovered) == "table" and hovered.id or hovered
                check(hoveredId == smoke.targetId,
                    "aim-in-motion frame did not preview the actual Orc target")
                RuntimeSmokeExtended.requestCapture(smoke, "aim_in_motion")
            end
        end
        RuntimeSmokeStory.afterDraw(game, smoke)
        RuntimeSmokeExtended.finishHoverFrame(game, smoke)
        RuntimeSmokeExtended.afterDraw(game, smoke)
    end)
    if not ok then game:failRuntimeSmoke(message) end
end

function RuntimeSmoke.afterUpdate(game)
    local smoke = game.runtimeSmoke
    if not smoke then return end

    local ok, message = pcall(function()
        if smoke.lastLoggedPhase ~= smoke.phase then
            print("Runtime smoke phase: " .. tostring(smoke.phase))
            smoke.lastLoggedPhase = smoke.phase
        end
        if smoke.phase == "story" then
            RuntimeSmokeStory.afterUpdate(game, smoke)
        elseif smoke.phase == "story_resume" then
            RuntimeSmokeStory.resume(game, smoke)
        elseif smoke.phase == "escape_exit_requested" then
            error("authored quit choice returned to update without exiting")
        else
            RuntimeSmokeExtended.afterUpdate(game, smoke)
        end
    end)
    if not ok then game:failRuntimeSmoke(message) end
end

return RuntimeSmoke
