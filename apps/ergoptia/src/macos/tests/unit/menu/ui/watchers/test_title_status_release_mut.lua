--- tests/unit/menu/ui/watchers/test_title_status_release_mut.lua

--- ==============================================================================
--- MODULE: Title Status Watch Release
--- DESCRIPTION:
--- A stopped repaint watch keeps neither the status reader nor the repaint it
--- was armed with, so both can be collected.
--- ==============================================================================

local helpers = require("tests.helpers")

--- Arms a watch with fresh callbacks and keeps only weak references to them.
--- @param watch table The watch under test.
--- @return table weak { read, repaint }
local function arm(watch)
	local calls = 0
	local read = function() calls = calls + 1 return "ready" end
	local repaint = function() calls = calls + 1 end
	watch.watch("ready", read, repaint)
	return setmetatable({ read = read, repaint = repaint }, { __mode = "v" })
end

helpers.describe("title status watch release", function()
	helpers.it("drops its callbacks when stopped", function()
		helpers.with_fresh_modules({ "menu.ui.title_status", "core.events.timer_scheduler" }, function()
			package.loaded["core.events.timer_scheduler"] = {
				every = function() return {}, true end,
				cancel = function() return true end,
			}
			local watch = require("menu.ui.title_status").new_watch("Test", 1)
			local weak = arm(watch)
			collectgarbage("collect")
			helpers.assert_true(weak.read ~= nil and weak.repaint ~= nil, "an armed watch holds its callbacks")
			watch.stop()
			collectgarbage("collect")
			collectgarbage("collect")
			helpers.assert_eq({ weak.read, weak.repaint }, {})
		end)
	end)
end)

return true
