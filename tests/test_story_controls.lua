local Controls = require("src.core.story_controls")

return function(register)
    register("keyboard can select and confirm either survivor without a mouse", function()
        local game = {
            storyIntro = {phase = "ready"},
            story = {
                selectedSurvivor = nil,
                panel = {
                    kind = "selection",
                    selected = 1,
                    choices = {{id = "sword"}, {id = "guard"}, {id = "confirm_survivor"}},
                },
            },
        }
        function game:chooseStory(index)
            local choice = self.story.panel.choices[index]
            self.choices = self.choices or {}
            self.choices[#self.choices + 1] = choice.id
            if choice.id == "sword" or choice.id == "guard" then
                self.story.selectedSurvivor = choice.id
                self.story.panel.selected = index
            end
        end
        function game:backStoryPanel() self.backCount = (self.backCount or 0) + 1 end
        Controls.attach(game)

        game:handleStoryPanelKey("d")
        assert(game.story.panel.selected == 2, "D selects the second survivor card")
        game:handleStoryPanelKey("enter")
        assert(game.story.selectedSurvivor == "guard")
        game:handleStoryPanelKey("s")
        assert(game.story.panel.selected == 3, "S navigates to the explicit confirm choice")
        game:handleStoryPanelKey("enter")
        assert(game.choices[2] == "confirm_survivor")

        game.story.panel.selected = 3
        game:handleStoryPanelKey("a")
        assert(game.story.panel.selected == 2, "A returns from confirm to the selected guard card")
        game:handleStoryPanelKey("w")
        assert(game.story.panel.selected == 1, "W also navigates choices vertically")
    end)
end
