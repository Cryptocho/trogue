local KeyBuffer = {}

KeyBuffer.KEY_MOVEMENTS = {
    left = {dx = -1, dy = 0},
    right = {dx = 1, dy = 0},
    up = {dx = 0, dy = -1},
    down = {dx = 0, dy = 1},
    a = {dx = -1, dy = 0},
    d = {dx = 1, dy = 0},
    w = {dx = 0, dy = -1},
    s = {dx = 0, dy = 1},
    q = {dx = -1, dy = -1},
    e = {dx = 1, dy = -1},
    z = {dx = -1, dy = 1},
    c = {dx = 1, dy = 1},
}

KeyBuffer.KEY_ABILITIES = {
    ["1"] = 1,
    ["2"] = 2,
    ["3"] = 3,
    ["4"] = 4,
    ["5"] = 5,
    ["6"] = 6,
    ["7"] = 7,
    ["8"] = 8,
    ["9"] = 9,
}

function KeyBuffer.initialize(input)
    input.keyBuffer = {}
    input.keyBufferTimer = 0
end

function KeyBuffer.flush(input)
    input.keyBuffer = {}
    input.keyBufferTimer = 0
end

local function clampDiagonal(dx, dy)
    return math.max(-1, math.min(1, dx)), math.max(-1, math.min(1, dy))
end

function KeyBuffer.process(input)
    if #input.keyBuffer == 0 then return end
    if input.turnSystem and not input.turnSystem:isInputAllowed() then
        KeyBuffer.flush(input)
        return
    end

    local first, second = input.keyBuffer[1], input.keyBuffer[2]
    KeyBuffer.flush(input)
    if first and second then
        local dx, dy = clampDiagonal(first.dx + second.dx, first.dy + second.dy)
        if dx ~= 0 or dy ~= 0 then
            input:handleMove({dx = dx, dy = dy})
        else
            input:handleMove(first)
        end
    elseif first then
        input:handleMove(first)
    end
end

function KeyBuffer.add(input, movement)
    local diagonal = movement.dx ~= 0 and movement.dy ~= 0
    if diagonal then
        KeyBuffer.flush(input)
        input:handleMove(movement)
        return
    end

    input.keyBuffer[#input.keyBuffer + 1] = movement
    input.keyBufferTimer = input.keyBufferWindow
    if #input.keyBuffer >= 2 then KeyBuffer.process(input) end
end

return KeyBuffer
