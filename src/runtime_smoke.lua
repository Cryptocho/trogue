-- Technical startup smoke only; never simulates input or modifies the story.
local Layout = require("src.ui.layout_2k")

local RuntimeSmoke = {}

local function check(condition, message)
    if not condition then error(message, 2) end
end

local function captureDirectory(args)
    args = type(args) == "table" and args or arg
    if type(args) ~= "table" then return nil end
    local prefix = "--smoke-captures="
    for _, value in pairs(args) do
        if type(value) == "string" and value:sub(1, #prefix) == prefix then
            local path = value:sub(#prefix + 1)
            if path ~= "" then return path end
        end
    end
    return nil
end

local function assertAuthoredIntro(game)
    local story, scene = game.story, game.storyScene
    check(type(story) == "table" and story.area == "village" and story.phase == "intro"
        and story.panel and story.panel.kind == "intro",
        "smoke did not start in the authored Thorsby intro")
    check(game.currentMapType == "village" and type(scene) == "table"
        and type(scene.mapData) == "table" and #scene.mapData > 0
        and type(scene.objects) == "table" and #scene.objects > 0,
        "the authored Thorsby scene was not loaded")
    check(type(game.storyIntro) == "table" and game.storyIntro.phase == "dispatch",
        "the authored prologue intro did not start")
    check(game.storyAudio and game.storyAudio.ready == true,
        "authored prologue audio is not initialized")
end

local function assertNativePresentation(game)
    local width, height, flags = love.window.getMode()
    check(width == Layout.W and height == Layout.H and type(flags) == "table"
        and flags.fullscreen == true and flags.fullscreentype == "desktop"
        and flags.resizable == false,
        "expected a native, non-resizable desktop-fullscreen window")
    local drawableWidth, drawableHeight = love.graphics.getDimensions()
    local expectedScale = Layout.WORLD_SCALE
    if game.storyIntro and game.storyIntro.phase == "dispatch" then
        expectedScale = expectedScale * require("src.story.intro_cutscene").ZOOM
    end
    check(drawableWidth == Layout.W and drawableHeight == Layout.H
        and game.lastWorldWidth == Layout.W and game.lastWorldHeight == Layout.H
        and game.lastWorldScale == expectedScale,
        "the authored intro was not presented at the native viewport size")
end

local function writeCapture(smoke, imageData, name)
    check(imageData and type(imageData.getWidth) == "function"
        and imageData:getWidth() == Layout.W and imageData:getHeight() == Layout.H,
        "captured intro frame has unexpected dimensions")
    local encoded = imageData:encode("png")
    check(encoded and type(encoded.getString) == "function", "could not encode intro frame")
    local separator = smoke.captureDir:sub(-1) == "/" and "" or "/"
    local path = smoke.captureDir .. separator .. name .. ".png"
    local file, reason = io.open(path, "wb")
    check(file, "cannot create intro frame capture: " .. tostring(reason))
    local written, writeError = file:write(encoded:getString())
    local closeOk, closeError = file:close()
    check(written, "cannot write intro frame capture: " .. tostring(writeError))
    check(closeOk, "cannot close intro frame capture: " .. tostring(closeError))
end

local function requestCapture(game, smoke, name)
    if not smoke.captureDir or smoke.capturePending or smoke.captured[name] then return end
    check(type(love.graphics.captureScreenshot) == "function",
        "this LÖVE build cannot capture intro frames")
    smoke.capturePending = name
    local ok, reason = pcall(love.graphics.captureScreenshot, function(imageData)
        local saved, message = pcall(writeCapture, smoke, imageData, name)
        smoke.capturePending = nil
        if not saved then
            game:failRuntimeSmoke("intro frame capture failed: " .. tostring(message))
        else
            smoke.captured[name] = true
        end
    end)
    if not ok then
        smoke.capturePending = nil
        error("could not request intro frame capture: " .. tostring(reason), 2)
    end
end

local function finish(game, smoke)
    if smoke.completed then return end
    smoke.completed = true
    if game.storyAudio and type(game.storyAudio.stop) == "function" then
        pcall(game.storyAudio.stop, game.storyAudio)
    end
    print("Runtime smoke passed: Thorsby intro ready at native 2560x1440")
    love.event.quit(0)
end

local function maybeFinish(game, smoke)
    if smoke.completed or not smoke.nativeFramePresented or not smoke.readyFramePresented
        or smoke.capturePending then return end
    if smoke.captureDir and
        (not smoke.captured.prologue_intro or not smoke.captured.prologue_intro_ready) then
        return
    end
    finish(game, smoke)
end

function RuntimeSmoke.start(game)
    assertAuthoredIntro(game)
    game.runtimeSmoke = {
        captureDir = captureDirectory(arg),
        captured = {},
        capturePending = nil,
        initialCaptureRequested = false,
        readyCaptureRequested = false,
        nativeFramePresented = false,
        ready = false,
        readyFramePresented = false,
        completed = false,
    }
end

function RuntimeSmoke.afterUpdate(game)
    local smoke = game.runtimeSmoke
    if not smoke or smoke.completed or game.runtimeSmokeFailed then return end
    if game.storyIntro and game.storyIntro.phase == "ready"
        and (game.storyIntro.dialogueT or 0) >= 1.2 then smoke.ready = true end
end

function RuntimeSmoke.afterDraw(game)
    local smoke = game.runtimeSmoke
    if not smoke or smoke.completed or game.runtimeSmokeFailed then return end
    local ok, message = pcall(function()
        if not smoke.nativeFramePresented then
            assertNativePresentation(game)
            smoke.nativeFramePresented = true
        end
        if smoke.captureDir and not smoke.initialCaptureRequested
            and not smoke.capturePending and game.storyIntro
            and (game.storyIntro.elapsed or 0) >= 1.4 then
            smoke.initialCaptureRequested = true
            requestCapture(game, smoke, "prologue_intro")
        end
        if smoke.ready then
            smoke.readyFramePresented = true
            if smoke.captureDir and not smoke.readyCaptureRequested
                and not smoke.capturePending then
                smoke.readyCaptureRequested = true
                requestCapture(game, smoke, "prologue_intro_ready")
            end
        end
        maybeFinish(game, smoke)
    end)
    if not ok then game:failRuntimeSmoke(message) end
end

return RuntimeSmoke
