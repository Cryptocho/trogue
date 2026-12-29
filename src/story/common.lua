-- Small shared helpers for story panels and journal entries.
local Common = {}

function Common.choice(id, label, detail, extra)
    local result = {id = id, label = label}
    if detail then result.detail = detail end
    if extra then
        for key, value in pairs(extra) do result[key] = value end
    end
    return result
end

function Common.setPanel(story, kind, title, speaker, portrait, text, choices, sourceQuote, context)
    story.panel = {
        kind = kind,
        title = title,
        speaker = speaker,
        portrait = portrait,
        text = text,
        choices = choices or {},
        selected = 1,
        sourceQuote = sourceQuote,
        context = context,
    }
end

function Common.appendJournal(story, id, text)
    for _, entry in ipairs(story.journalEntries) do
        if entry.id == id then return false end
    end
    story.journalEntries[#story.journalEntries + 1] = {id = id, text = text}
    return true
end

function Common.upsertJournal(story, id, text)
    for _, entry in ipairs(story.journalEntries) do
        if entry.id == id then
            entry.text = text
            return false
        end
    end
    story.journalEntries[#story.journalEntries + 1] = {id = id, text = text}
    return true
end

return Common
