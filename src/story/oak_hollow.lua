-- Oak Hollow seal quest: story state, Amanda's offer, and the sealed-door callbacks.
local Common = require("src.story.common")

local OakHollow = {requiredDoorHits = 15}
local choice = Common.choice
local setPanel = Common.setPanel

function OakHollow.createState()
    return {
        discovered = false,
        hits = 0,
        opened = false,
        defeated = false,
        scrollGranted = false,
        scrollUsed = false,
    }
end

function OakHollow.state(story)
    story.oak = story.oak or OakHollow.createState()
    return story.oak
end

function OakHollow.objective(story)
    local oak = OakHollow.state(story)
    if oak.opened and oak.defeated then
        return "石室里的神造物已被击败，地宫深处安静了下来。"
    end
    if oak.opened then return "石门后的石室中盘踞着神造物。" end
    if oak.discovered then
        return "点击攻击石门将其凿开，或去三圣一教堂找阿曼达要破坏封印的卷轴。"
    end
end

function OakHollow.attach(game)
    if not game.story or not game.events then return end
    game.events:on("EntityDied", function(data)
        if type(data) ~= "table" or not data.entity then return end
        local actor = data.actor or game.world:getComponent(data.entity, "Actor")
        if not data.actor then data.actor = actor end
        if actor and actor.prototypeId == "oak_godwork" then
            OakHollow.state(game.story).defeated = true
        end
    end, 4000)
end

local function showAmandaResult(story, title, text, choices, context)
    setPanel(story, "inspect", title, "阿曼达", nil, text,
        choices or {choice("close", "离开")}, nil, context or "amanda_scroll_result")
    story.panel.inspectArt = {image = "church/amanda", scale = 5}
end

local function grantAmandaScroll(story, _, ctx)
    local oak = OakHollow.state(story)
    if oak.opened then
        local text = oak.defeated
            and "石门后的神造物已经被你击败了。地宫深处终于安静了下来。"
            or "石门已经打开了？那股沉重的封印气息消散了。地宫深处的神造物，恐怕不会轻易放你离开。"
        showAmandaResult(story, "封印已消散", text)
        return true
    end
    if oak.scrollGranted then
        showAmandaResult(story, "破坏封印的卷轴",
            "那张卷轴已经交给你了。到石门前展开它，封印便会碎裂。")
        return true
    end
    if not ctx or type(ctx.giveItems) ~= "function" then
        showAmandaResult(story, "破坏封印的卷轴",
            "你一时无法收好卷轴；阿曼达把它留在手边，腾出背包空间后再来。")
        return false
    end

    local ok, reason = ctx.giveItems({"oak_seal_scroll"})
    if not ok then
        local title, text
        if reason == "no_space" then
            title = "背包已满"
            text = "背包里没有空位放卷轴。腾出一格后再来找阿曼达。"
        elseif reason == "unknown_item" then
            title = "破坏封印的卷轴"
            text = "卷轴暂时无法收好；阿曼达仍把它留在手边。"
        else
            title = "破坏封印的卷轴"
            text = "你一时无法收好卷轴；阿曼达把它留在手边，稍后再来。"
        end
        showAmandaResult(story, title, text)
        return false
    end

    oak.scrollGranted = true
    Common.upsertJournal(story, "oak-seal-scroll",
        "阿曼达给了一张破坏封印的卷轴，可以让橡木洞的石门开启。")
    if ctx.playCue then ctx.playCue("loot") end
    showAmandaResult(story, "破坏封印的卷轴",
        "阿曼达把一张绘着古老纹路的卷轴放进你手里。到橡木洞的石门前展开它，可以破坏封印。")
    return true
end

function OakHollow.interactAmanda(story)
    local oak = OakHollow.state(story)
    if oak.opened then
        local text = oak.defeated
            and "石门后的神造物已经被你击败了。地宫深处终于安静了下来。"
            or "石门已经打开了？那股沉重的封印气息消散了。地宫深处的神造物，恐怕不会轻易放你离开。"
        setPanel(story, "dialogue", "阿曼达", "阿曼达", nil,
            text,
            {choice("close", "告辞")}, nil, "amanda_oak_done")
    elseif oak.scrollGranted then
        setPanel(story, "dialogue", "破坏封印的卷轴", "阿曼达", nil,
            "那张卷轴已经交给你了。到石门前展开它，封印便会碎裂。",
            {choice("close", "告辞")}, nil, "amanda_oak_scroll")
    else
        local text = oak.discovered
            and "你找到了那道被封印的石门？寻常刀剑只能一点点凿开它。把这张卷轴带去，站在石门前展开，封印便会碎裂。"
            or "橡木洞地宫深处若有被封印的石门，寻常办法打不开。把这张破坏封印的卷轴带去，发现石门后站在门前展开，封印便会碎裂。"
        setPanel(story, "dialogue", "破坏封印的卷轴", "阿曼达", nil, text,
            {choice("amanda_scroll", "收下卷轴", nil, {onChoose = grantAmandaScroll}),
                choice("close", "告辞")},
            nil, "amanda_oak_scroll")
    end
    story.panel.inspectArt = {image = "church/amanda", scale = 5}
end

local function beginDoorOpening(object, context)
    if not context or type(context.startAction) ~= "function" then return false end
    local action = {
        action = "oak_door_open",
        elapsed = 0,
        duration = 0.9,
        doorId = object.id,
    }
    if not context.startAction(action) then return false end
    object.opening = true
    object.openingAction = {
        action = action.action,
        elapsed = action.elapsed,
        duration = action.duration,
        doorId = action.doorId,
    }
    return true
end

local function openDoor(story, object, context)
    local oak = OakHollow.state(story)
    if not object.opening or oak.opened then return false end
    object.opening = false
    object.openingAction = nil
    object.opened = true
    object.hidden = false
    object.discovered = true
    object.interactive = false
    oak.discovered = true
    oak.opened = true
    oak.hits = tonumber(oak.hits) or tonumber(object.hits) or 0
    object.hits = oak.hits

    local scene = context and context.scene
    local row = scene and scene.mapData and scene.mapData[object.y]
    if type(row) == "string" then
        scene.mapData[object.y] = row:sub(1, object.x - 1) .. "." .. row:sub(object.x + 1)
    end
    Common.upsertJournal(story, "oak-seal-open", "石门已经开启，门后的石室中盘踞着神造物。")
    if context and context.addLog then
        context.addLog("石门轰然开启，后方的石室露了出来。")
    end
    return true
end

function OakHollow.doorCallbacks()
    return {
        onReveal = function(story, object)
            local oak = OakHollow.state(story)
            oak.discovered = true
            oak.hits = tonumber(oak.hits) or tonumber(object.hits) or 0
            object.hits = oak.hits
        end,
        onAttack = function(story, object, context)
            local oak = OakHollow.state(story)
            if object.opened or object.opening or oak.opened then return false end
            local required = object.hitsRequired or OakHollow.requiredDoorHits
            local nextHit = math.min(required, (tonumber(oak.hits) or 0) + 1)
            if nextHit >= required then
                if not beginDoorOpening(object, context) then return false end
                object.interactive = false
            end
            object.hits = nextHit
            object.discovered = true
            oak.discovered = true
            oak.hits = nextHit
            if context and context.playCue then context.playCue("hammer") end
            if context and context.addLog then
                context.addLog(nextHit >= required
                    and "你挥动武器劈向石门，最后一道封印开始崩解。"
                    or "你挥动武器劈向石门，石屑簌簌落下。")
            end
            return true
        end,
        onUseItem = function(story, object, request, context)
            if request.itemId ~= "oak_seal_scroll" then return false end
            local result = request.result or {}
            request.result = result
            local function reject(reason)
                result.success = false
                result.reason = reason
                if context and context.addLog then context.addLog(reason) end
                return true
            end
            local oak = OakHollow.state(story)
            if not oak.discovered then
                return reject("这里没有需要破坏的封印。")
            end
            object.hidden = false
            object.discovered = true
            if object.opened or object.opening or oak.opened then
                return reject("石门已经打开了。")
            end
            if oak.scrollUsed then return reject("这张卷轴已经展开过了。") end
            if not context or not context.isAdjacent
                or not context.isAdjacent(request.entity, object) then
                return reject("需要站在石门前使用卷轴。")
            end
            if context.isActionLocked and context.isActionLocked() then
                return reject("现在无法使用卷轴。")
            end
            if not beginDoorOpening(object, context) then
                return reject("现在无法使用卷轴。")
            end
            oak.scrollUsed = true
            oak.discovered = true
            object.interactive = false
            result.success = true
            result.reason = nil
            if context.addLog then context.addLog("卷轴在石门前展开，封印开始崩解。") end
            return true
        end,
        onActionComplete = openDoor,
    }
end

return OakHollow
