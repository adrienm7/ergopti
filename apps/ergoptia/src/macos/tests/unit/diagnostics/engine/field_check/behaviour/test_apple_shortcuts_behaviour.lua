--- tests/unit/diagnostics/engine/field_check/behaviour/test_apple_shortcuts_behaviour.lua

--- ==============================================================================
--- MODULE: Field Check, Apple Shortcuts Action Behaviour
--- DESCRIPTION:
--- Drives the check through a recording fake of the action owner: the exact
--- request the run sends, one step per outcome, the single finish when a port
--- calls back twice, and no shortcut name in the report.
--- ==============================================================================

local helpers = require("tests.helpers")
local Report = require("diagnostics.engine.field_check.report")
local Check = require("diagnostics.engine.field_check.apple_shortcuts")

--- Runs the check over a fake action owner built by `script`.
local function run(script)
	local report, world = Report.new_report("apple_shortcuts"), { finished = 0, runs = {} }
	local action = {
		list = function(callback) return script.list(callback) end,
		run = function(request, parent, delay, callback)
			world.runs[#world.runs + 1] = { request = request, parent = parent, delay = delay }
			return script.run(callback)
		end,
	}
	Check.apple_shortcuts({ apple_shortcut_action = function() return action end }, report,
		function() world.finished = world.finished + 1 end)
	world.steps = report.result().steps
	return world
end

local function step(id, state, value) return { id = id, state = state, value = value } end

local TEST_ROW = { id = "uuid-2", name = Check.TEST_SHORTCUT }
local OTHER_ROW = { id = "uuid-1", name = "Private name" }

--- A listing that answers `rows, reason` and is accepted.
local function listing(rows, reason)
	return function(callback)
		callback(rows, reason)
		return true
	end
end

helpers.describe("field check apple shortcuts: the listing", function()
	helpers.it("names the test shortcut after the application", function()
		local app = require("core.text._generated.identifiers").product_names.app
		helpers.assert_eq(Check.TEST_SHORTCUT, app .. " Field Test")
		helpers.assert_eq(Check.PARENT, "gestures")
	end)

	helpers.it("fails a listing that answered no rows, with its reason or « refused »", function()
		for _, case in ipairs({ { "timeout", "timeout" }, { nil, "refused" } }) do
			local world = run({ list = listing(nil, case[1]) })
			helpers.assert_eq(world.steps, {
				step("shortcuts_listed", "fail", case[2]),
				step("field_test_shortcut", "skip", "no_listing"),
			})
			helpers.assert_eq(world.finished, 1)
		end
	end)

	helpers.it("fails a listing refused without a callback, with its reason or « refused »", function()
		for _, case in ipairs({ { "busy", "busy" }, { nil, "refused" } }) do
			local world = run({ list = function() return false, case[1] end })
			helpers.assert_eq(world.steps, {
				step("shortcuts_listed", "fail", case[2]),
				step("field_test_shortcut", "skip", "no_listing"),
			})
			helpers.assert_eq(world.finished, 1)
		end
	end)

	helpers.it("waits for an accepted listing and ignores a second answer", function()
		local answer
		local world = run({ list = function(callback) answer = callback; return true end })
		helpers.assert_eq(world.finished, 0)
		helpers.assert_eq(#world.steps, 0)
		local report, finished = Report.new_report("apple_shortcuts"), 0
		Check.apple_shortcuts({ apple_shortcut_action = function()
			return { list = function(callback) answer = callback; return true end }
		end }, report, function() finished = finished + 1 end)
		answer({}, nil)
		answer(nil, "late")
		helpers.assert_eq(finished, 1)
		helpers.assert_eq(report.result().steps, {
			step("shortcuts_listed", "pass", "0"),
			step("field_test_shortcut", "skip", "absent"),
		})
	end)

	helpers.it("counts the rows and skips a library without the test shortcut", function()
		local world = run({ list = listing({ OTHER_ROW, { id = "x", name = "Another" } }) })
		helpers.assert_eq(world.steps, {
			step("shortcuts_listed", "pass", "2"),
			step("field_test_shortcut", "skip", "absent"),
		})
		helpers.assert_eq(#world.runs, 0)
		helpers.assert_eq(world.finished, 1)
	end)
end)

helpers.describe("field check apple shortcuts: the run", function()
	local function ran(outcome)
		return run({ list = listing({ OTHER_ROW, TEST_ROW }), run = outcome })
	end

	helpers.it("runs the found row with no input or output, owned by gestures", function()
		local world = ran(function(callback) callback(true, "ok"); return true end)
		helpers.assert_eq(world.runs, { {
			request = { id = "uuid-2", name = Check.TEST_SHORTCUT, input = "none", output = "none" },
			parent = "gestures", delay = 0,
		} })
		helpers.assert_eq(world.steps, {
			step("shortcuts_listed", "pass", "2"),
			step("field_test_shortcut", "info", "present"),
			step("field_test_run", "pass", "ok"),
		})
		helpers.assert_eq(world.finished, 1)
	end)

	helpers.it("fails a run that answered failure, with its category", function()
		local world = ran(function(callback) callback(false, "exit_status"); return true end)
		helpers.assert_eq(world.steps[3], step("field_test_run", "fail", "exit_status"))
		helpers.assert_eq(world.finished, 1)
	end)

	helpers.it("fails a run that did not start", function()
		local world = ran(function() return false end)
		helpers.assert_eq(world.steps[3], step("field_test_run", "fail", "not_started"))
		helpers.assert_eq(world.finished, 1)
	end)

	helpers.it("keeps the answered verdict when start also reports failure", function()
		local world = ran(function(callback) callback(true, "ok"); return false end)
		helpers.assert_eq(world.steps[3], step("field_test_run", "pass", "ok"))
		helpers.assert_eq(#world.steps, 3)
	end)

	helpers.it("waits for a started run and records only its first answer", function()
		local answer
		local report, finished = Report.new_report("apple_shortcuts"), 0
		Check.apple_shortcuts({ apple_shortcut_action = function()
			return {
				list = listing({ TEST_ROW }),
				run = function(_, _, _, callback) answer = callback; return true end,
			}
		end }, report, function() finished = finished + 1 end)
		helpers.assert_eq(finished, 0)
		answer(true, "ok")
		answer(false, "late")
		helpers.assert_eq(finished, 1)
		helpers.assert_eq(report.result().steps[3], step("field_test_run", "pass", "ok"))
		helpers.assert_eq(#report.result().steps, 3)
	end)
end)
