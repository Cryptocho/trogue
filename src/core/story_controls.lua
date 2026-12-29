-- Callback-driven story-panel selection, confirmation, and back controls.
local Controls = {}
local WorldMap = require("src.ui.world_map")
local RothenforstInteriors = require("src.story.rothenforst_interiors")

local function switchMap(story)
    local panel = story.panel
    if not panel or panel.kind ~= "map" or panel.destination then return false end
    if panel.worldSite then
        panel.selected = WorldMap.route(panel) or panel.selected
        panel.worldSite = nil
    else
        panel.worldSite = WorldMap.home(story.area)
    end
    return true
end

function Controls.attach(game)
    -- M opens the continent. A carpenter's mark, a cancelled journey or a
    -- failed arrival goes straight back to the local routes, as before.
    function game:openStoryMap()
        if self.currentMapType == "thorsby" then return false end
        if RothenforstInteriors.isInterior(self.currentMapType) then return false end
        if not self.story or not self.story.openMap then return false end
        self:cancelWorldInput()
        self.story:openMap()
        return switchMap(self.story)
    end

    function game:handleStoryPanelKey(key)
        local panel = self.story and self.story.panel
        if not panel then return false end
        if self.exitConfirmation then
            if key == "escape" or key == "backspace" then
                self.exitConfirmation = nil
            elseif key == "up" or key == "left" or key == "w" or key == "a" then
                self.exitConfirmation.selected = 1
            elseif key == "down" or key == "right" or key == "s" or key == "d" then
                self.exitConfirmation.selected = 2
            elseif key == "enter" or key == "return" or key == "space" then
                if self.exitConfirmation.selected == 2 then
                    self:confirmStoryExit()
                else
                    self.exitConfirmation = nil
                end
            end
            return true
        end
        if self.storyIntro and self.storyIntro.phase == "dispatch" then
            if key == "enter" or key == "return" or key == "space" then
                if self.skipStoryIntro then self:skipStoryIntro() end
            end
            return true
        end
        if panel.kind == "map" and not panel.destination then
            if key == "tab" then return switchMap(self.story) end
            if key == "m" then return self:backStoryPanel() end
            if panel.worldSite and key ~= "escape" and key ~= "backspace" then
                if (key == "enter" or key == "return" or key == "space") and WorldMap.route(panel) then
                    return switchMap(self.story)
                end
                panel.worldSite = WorldMap.move(panel.worldSite, key)
                return true
            end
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
            if key == "escape" and panel.kind == "selection" then
                self.exitConfirmation = {selected = 1}
            else
                self:backStoryPanel()
            end
        end
        return true
    end

    function game:storyPanelMouse(kind, index)
        if self.storyIntro and self.storyIntro.phase == "dispatch" then return false end
        if self.exitConfirmation then
            if kind == "exitCancel" then
                self.exitConfirmation = nil
                return true
            elseif kind == "exitConfirm" then
                self:confirmStoryExit()
                return true
            end
            return false
        end
        if kind == "switchMap" then return switchMap(self.story) end
        if kind == "site" then
            local panel = self.story.panel
            if not panel or not panel.worldSite or not WorldMap.sites[index] then return false end
            panel.worldSite = index
            return true
        end
        if kind == "choice" then
            local panel = self.story and self.story.panel
            if panel and panel.kind == "intro" and self.storyIntro
                and type(self.storyIntro.dialogueT) == "number"
                and self.storyIntro.dialogueT < 0.35 then
                return false
            end
            return self:chooseStory(index)
        end
        if kind == "back" then
            if self.story.panel and self.story.panel.kind == "selection" then
                self.exitConfirmation = {selected = 1}
                return true
            end
            return self:backStoryPanel()
        end
        if kind == "journal" then return self:openStoryJournal() end
        if kind == "map" then return self:openStoryMap() end
        if kind == "search" then return self:searchNearby() end
        if kind == "interact" then
            local focus = self.storyFocus
            return focus and self:interactStoryObject(focus.id) or false
        end
        return false
    end
end

return Controls
