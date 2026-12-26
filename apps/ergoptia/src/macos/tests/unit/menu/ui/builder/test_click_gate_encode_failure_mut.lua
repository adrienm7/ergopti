--- tests/unit/menu/ui/builder/test_click_gate_encode_failure_mut.lua

--- ==============================================================================
--- MODULE: Menubar Click Gate Unwritable Hand-off
--- DESCRIPTION:
--- A hand-off whose record cannot be encoded: the store is not written and the
--- error names the encoder's own reason.
--- ==============================================================================

local helpers = require("tests.helpers")
local Recorder = require("tests.support.menu.builder_recorder_mut")

local real_json = require("core.text.engine.json")

helpers.describe("click gate: a hand-off that cannot be encoded", function()
	helpers.it("reports the encoder's reason and writes nothing", function()
		local recorder = Recorder.new("menu.click_gate")
		local unwritable = { decode = real_json.decode, encode = function() error("depth limit reached", 0) end }
		Recorder.with_modules({ "menu.ui.builder.click_gate" },
			{ ["core.logger.engine.logger"] = recorder.logger, ["core.text.engine.json"] = unwritable }, function()
			local writes = 0
			local gate = require("menu.ui.builder.click_gate").new({
				terminal_pending = function() return true end,
				is_reloading = function() return true end,
				stale = function() return false end,
				refresh = function() end,
				current_items = function() return {} end,
				store = {
					get = function() return nil end,
					set = function() writes = writes + 1; return true end,
					delete = function() end,
				},
				schedule = function() return true end,
				notify_lost = function() recorder.note("notify_lost") end,
				now = function() return 1000 end,
				around_click = function(_, run) return run() end,
			})
			local items = gate.wrap({ { title = "A", fn = function() end } })
			items[1].fn()
			recorder.take()
			gate.handoff()
			helpers.assert_eq(recorder.take(), {
				"error menu.click_gate: 1 held menu click(s) could not be handed to the reloaded menu: depth limit reached.",
				"warn menu.click_gate: Menu click(s) on A could not be applied.",
				"notify_lost",
			})
			helpers.assert_eq(writes, 0)
		end)
	end)
end)
