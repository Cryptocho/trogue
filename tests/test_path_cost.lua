local Coordinates = require("src.core.coordinates")

local function assertEqual(actual, expected, message)
    if actual ~= expected then
        error((message or "values differ") .. ": expected " .. tostring(expected)
            .. ", got " .. tostring(actual), 2)
    end
end

return function(register)
    register("path cost is one turn for every movement direction", function()
        local directions = {
            {0, -1}, {0, 1}, {-1, 0}, {1, 0},
            {-1, -1}, {1, -1}, {-1, 1}, {1, 1},
        }

        for _, direction in ipairs(directions) do
            assertEqual(Coordinates.diagonalCost(direction[1], direction[2]), 1,
                "each of the eight movement directions costs one turn")
        end
    end)

    register("pathfinding returns a shortest-turn route around obstacles", function()
        local rows = {
            ".....#",
            ".###..",
            ".##.#.",
            ".###..",
            ".#...#",
            "......",
        }
        local width, height = #rows[1], #rows

        local function isPassable(x, y)
            return Coordinates.isInBounds(x, y, width, height)
                and rows[y]:sub(x, x) ~= "#"
        end

        local path = Coordinates.findPath(1, 1, 6, 6, isPassable)
        assertEqual(path and #path - 1, 8,
            "the shortest legal route through this obstacle layout takes eight turns")

        for index = 2, #path do
            local previous, current = path[index - 1], path[index]
            local dx, dy = current.x - previous.x, current.y - previous.y
            assertEqual(math.max(math.abs(dx), math.abs(dy)), 1,
                "each path edge must be one adjacent move")
            assertEqual(isPassable(current.x, current.y), true,
                "the path must not enter a blocked tile")
            if dx ~= 0 and dy ~= 0 then
                assertEqual(isPassable(previous.x + dx, previous.y)
                    or isPassable(previous.x, previous.y + dy), true,
                    "diagonal movement must not squeeze between two obstacles")
            end
        end
    end)
end
