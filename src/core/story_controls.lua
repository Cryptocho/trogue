-- Callback-driven story-panel selection, confirmation, and back controls.
local Controls = {}

function Controls.attach(game)
    function game:handleStoryPanelKey(key)
        local panel = self.story and self.story.panel
        if not panel then return false end
        if self.storyIntro and self.storyIntro.phase == "dispatch" then
            if key == "enter" or key == "return" or key == "space" then
                if self.skipStoryIntro then self:skipStoryIntro() end
            end
            return true
        end
        local count = #(panel.choices or {})
        local horizontalSelection = panel.kind == "selection"
        if key == "up" or key == "w" then
            if count > 0 then
                panel.selected = ((panel.selected or 1) - 2 + count) % count + 1
            end
        elseif key == "down" or key == "s" then
            if count > 0 then
                panel.selected = (panel.selected or 1) % count + 1
            end
        elseif key == "left" or key == "a" then
            if count > 0 and horizontalSelection then
                if panel.selected == 3 then
                    panel.selected = self.story.selectedSurvivor == "guard" and 2 or 1
                else
                    panel.selected = panel.selected == 2 and 1 or 2
                end
            end
        elseif key == "right" or key == "d" then
            if count > 0 and horizontalSelection then
                if panel.selected == 3 then
                    panel.selected = self.story.selectedSurvivor == "guard" and 2 or 1
                else
                    panel.selected = panel.selected == 2 and 1 or 2
                end
            end
        elseif key == "enter" or key == "return" or key == "space" then
            if count > 0 then
                local introLock = panel.kind == "intro" and self.storyIntro
                    and type(self.storyIntro.dialogueT) == "number"
                    and self.storyIntro.dialogueT < 0.35
                if not introLock then self:chooseStory(panel.selected or 1) end
            end
        elseif key == "escape" or key == "backspace" then
            self:backStoryPanel()
        end
        return true
    end

    function game:storyPanelMouse(kind, index)
        if self.storyIntro and self.storyIntro.phase == "dispatch" then return false end
        if kind == "choice" then
            local panel = self.story and self.story.panel
            if panel and panel.kind == "intro" and self.storyIntro
                and type(self.storyIntro.dialogueT) == "number"
                and self.storyIntro.dialogueT < 0.35 then
                return false
            end
            return self:chooseStory(index)
        end
        if kind == "back" then return self:backStoryPanel() end
        if kind == "journal" then return self:openStoryJournal() end
        if kind == "map" then return self:openStoryMap() end
        if kind == "interact" then
            local focus = self.storyFocus
            return focus and self:interactStoryObject(focus.id) or false
        end
        return false
    end
end

return Controls
