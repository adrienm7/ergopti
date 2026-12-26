--- tests/unit/menu/ui/builder/test_click_handoff_refusal_reason.lua

--- ==============================================================================
--- MODULE: Readable Reason For A Refused Click Hand-off
--- DESCRIPTION:
--- When the settings store refused the clicks held for the next menu, the error
--- line printed the whole JSON record, menu row titles included, where it
--- announces a reason.
--- ==============================================================================

local helpers = require("tests.helpers")

--- Holds one click, refuses its hand-off and returns the error lines.
--- @param answer any What the store answers to the write.
--- @return table errors
local function refused_handoff(answer)
	local errors = {}
	local logger = helpers.make_logger_stub()
	logger.error = function(_, format, ...) errors[#errors + 1] = string.format(format, ...) end
	helpers.with_fresh_modules({ "core.logger.engine.logger", "menu.ui.builder.click_gate" }, function()
		package.loaded["core.logger.engine.logger"] = logger
		local items
		local gate = require("menu.ui.builder.click_gate").new({
			terminal_pending = function() return true end,
			is_reloading = function() return true end,
			stale = function() return false end,
			refresh = function() return items end,
			current_items = function() return items end,
			store = {
				get = function(_, default) return default end,
				set = function() return answer end,
				delete = function() return true end,
			},
			schedule = function() return true end,
			notify_lost = function() return true end,
			now = function() return 1000 end,
			around_click = function(_, run) return run() end,
		})
		items = gate.wrap({ { title = "Private row", fn = function() end } })
		items[1].fn({}, {})
		gate.handoff()
	end)
	return errors
end

helpers.describe("click gate: a hand-off the store refuses", function()
	for _, case in ipairs({ { name = "false", answer = false }, { name = "nothing", answer = nil } }) do
		helpers.it("(click-handoff-refusal-reason) says so when the store answers " .. case.name, function()
			local errors = refused_handoff(case.answer)
			helpers.assert_eq(errors[1],
				"1 held menu click(s) could not be handed to the reloaded menu: the store refused the write.")
		end)
	end
end)
