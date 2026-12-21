local EventBus = require("src.core.events")

local function assertOrder(actual, expected)
    assert(#actual == #expected, "unexpected number of event listeners")
    for i, value in ipairs(expected) do
        assert(actual[i] == value, string.format("listener %d: expected %s, got %s", i, value, tostring(actual[i])))
    end
end

return function(register)
    register("equal-priority listeners retain subscription order after removal and re-registration", function()
        local bus = EventBus.createEventBus()
        local called = {}
        local unsubscribe = {}

        for i = 1, 16 do
            local listenerId = i
            unsubscribe[i] = bus:on("ordered", function()
                called[#called + 1] = listenerId
            end, 3)
        end
        bus:emit("ordered")
        assertOrder(called, {1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16})

        called = {}
        unsubscribe[4]()
        bus:off("ordered", 8)
        bus:on("ordered", function() called[#called + 1] = 17 end, 3)
        bus:emit("ordered")
        assertOrder(called, {1, 2, 3, 5, 6, 7, 8, 10, 11, 12, 13, 14, 15, 16, 17})
    end)

    register("target filters preserve ties and child emission keeps child-before-parent semantics", function()
        local parent = EventBus.createEventBus()
        local child = parent:child()
        local called = {}

        parent:on("targeted", function() called[#called + 1] = "parent-a" end, 9)
        parent:on("targeted", function() called[#called + 1] = "parent-b" end, 9)
        child:on("targeted", function() called[#called + 1] = "child-global" end, 9)
        child:on("targeted", function() called[#called + 1] = "child-other" end, 9, "other")
        child:on("targeted", function() called[#called + 1] = "child-target" end, 9, "target")

        child:emitTo("target", "targeted")
        assertOrder(called, {"child-global", "child-target"})

        called = {}
        child:emitToMany({"target"}, "targeted")
        assertOrder(called, {"child-global", "child-target"})

        called = {}
        child:emit("targeted")
        assertOrder(called, {
            "child-global", "child-other", "child-target",
            "parent-a", "parent-b",
        })
    end)
end
