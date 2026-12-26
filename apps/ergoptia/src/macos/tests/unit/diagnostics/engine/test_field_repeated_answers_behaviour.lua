--- tests/unit/diagnostics/engine/test_field_repeated_answers_behaviour.lua

--- ==============================================================================
--- MODULE: Field Run Repeated Answers Behavior
--- DESCRIPTION:
--- A port that answers twice changes nothing: a second shortcut listing runs
--- no second test shortcut, and a check answering after a guided step settled
--- arms no further poll. Lease failure kinds are named in one stable order.
--- ==============================================================================

local helpers = require("tests.helpers")
local Report = require("diagnostics.engine.field_check.report")
local Shortcuts = require("diagnostics.engine.field_check.apple_shortcuts")

helpers.describe("field run repeated answers", function()
	helpers.it("runs the test shortcut once when the listing answers twice", function()
		local report, runs = Report.new_report("apple_shortcuts"), 0
		local row = { id = "uuid-1", name = Shortcuts.TEST_SHORTCUT }
		local action = {
			list = function(callback)
				callback({ row })
				callback({ row })
				return true
			end,
			run = function() runs = runs + 1; return true end,
		}
		Shortcuts.apple_shortcuts({ apple_shortcut_action = function() return action end }, report, function() end)
		helpers.assert_eq(runs, 1)
		helpers.assert_eq(#report.result().steps, 2)
	end)

	helpers.it("names many lease failure kinds in their own order", function()
		package.loaded["diagnostics.engine.field_check.checks"] = nil
		local Checks = require("diagnostics.engine.field_check.checks")
		local kinds, expected = {}, {}
		for index = 1, 26 do
			local name = "kind_" .. string.char(string.byte("a") + index - 1)
			kinds[name] = index
			expected[index] = name .. ":" .. index
		end
		helpers.assert_eq(Checks.format_lease_kinds(kinds), table.concat(expected, "+"))
	end)

	helpers.it("arms no poll for a check that answers again after the step settled", function()
		helpers.with_stub_scope({ "core.logger.engine.logger", "diagnostics.engine.field_run.guided" }, function()
			package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
			package.loaded["diagnostics.engine.field_run.guided"] = nil
			local Guided = require("diagnostics.engine.field_run.guided")
			local timers, finished, answer = {}, 0, nil
			local function counts(value) return { steps = { { id = "presses", state = "info", value = value } } } end
			Guided.run({ id = "chord", mode = "observe", gesture = "g", gesture_seconds = 30, check = "c",
				["until"] = { condition = "rises", steps = { "presses" } } }, {
				prompt_path = "/p", answer_path = "/a", request_id = "r", schema = 1, poll_seconds = 1,
				active = function() return true end,
				ports = {
					write = function() return true end,
					read = function() return nil, "absent" end,
					remove = function() return true end,
					after = function(_, fn) timers[#timers + 1] = fn; return #timers end,
					cancel = function() return true end,
					now_ms = function() return 0 end,
				},
				run_check = function(_, callback)
					if #timers == 0 then return callback("pass", {}, counts(0)) end
					answer = callback
					callback("pass", {}, counts(1))
				end,
			}, function() finished = finished + 1 end)
			timers[1]()
			helpers.assert_eq(finished, 1)
			local armed = #timers
			answer("pass", {}, counts(0))
			helpers.assert_eq(finished, 1)
			helpers.assert_eq(#timers, armed)
		end)
	end)
end)
