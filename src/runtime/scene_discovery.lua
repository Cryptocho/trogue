local SceneDiscovery = {}

function SceneDiscovery.preserveSearchReveals(scene, previous)
    if not scene or not previous then return end
    local discovered = {}
    for _, object in ipairs(previous.objects or {}) do
        if object.id and object.searchReveal and object.hidden == false then
            discovered[object.id] = true
        end
    end
    for _, object in ipairs(scene.objects or {}) do
        if object.id and object.searchReveal and discovered[object.id] then
            object.hidden = false
            object.discovered = true
        end
    end
end

return SceneDiscovery
