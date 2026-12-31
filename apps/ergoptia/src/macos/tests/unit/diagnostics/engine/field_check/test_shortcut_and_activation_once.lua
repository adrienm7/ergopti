--- tests/unit/diagnostics/engine/field_check/test_shortcut_and_activation_once.lua

--- ==============================================================================
--- MODULE: Apple Shortcuts And Owned Activation Answers
--- DESCRIPTION:
--- A listing or a run that answers late or twice finishes its check once, each
--- running state of the owned runtime is waited out and every step carries its
--- own value.
--- ==============================================================================

local helpers = require("tests.helpers")
local Report = require("diagnostics.engine.field_check.report")
local Shortcuts = require("diagnostics.engine.field_check.apple_shortcuts")
local Activation = require("diagnostics.engine.field_check.owned_activation")

local function recorded(check, ports)
	local report, finished = Report.new_report("check"), 0
	check(ports, report, function() finished = finished + 1 end)
	return function()
		local steps = {}
		for _, step in ipairs(report.result().steps) do steps[#steps + 1] = step.id .. "=" .. tostring(step.value) end
		return steps, finished
	end
end

local ROWS = { { id = "t", name = Shortcuts.TEST_SHORTCUT } }

local function shortcuts(action)
	return recorded(Shortcuts.apple_shortcuts, { apple_shortcut_action = function() return action end })
end

helpers.describe("Apple Shortcuts check: late and repeated answers", function()
	helpers.it("ignores a listing that answers after it was refused", function()
		local answer
		local read = shortcuts({ list = function(callback) answer = callback; return false, "busy" end })
		answer(ROWS)
		local steps, finished = read()
		helpers.assert_eq(steps, { "shortcuts_listed=busy", "field_test_shortcut=no_listing" })
		helpers.assert_eq(finished, 1)
	end)

	helpers.it("runs the test shortcut once when the listing answers twice", function()
		local runs = 0
		local read = shortcuts({
			list = function(callback) callback(ROWS); callback(ROWS); return true end,
			run = function(_, _, _, done) runs = runs + 1; done(true, "ran"); done(false, "again"); return true end,
		})
		local steps, finished = read()
		helpers.assert_eq(runs, 1)
		helpers.assert_eq(finished, 1)
		helpers.assert_eq(steps[#steps], "field_test_run=ran")
		helpers.assert_eq(#steps, 3)
	end)

	helpers.it("ignores the result of a run it reported as not started", function()
		local late
		local read = shortcuts({
			list = function(callback) callback(ROWS); return true end,
			run = function(_, _, _, done) late = done; return false end,
		})
		late(true, "ran")
		local steps, finished = read()
		helpers.assert_eq(steps[#steps], "field_test_run=not_started")
		helpers.assert_eq(#steps, 3)
		helpers.assert_eq(finished, 1)
	end)
end)

--- The steps a check records when recording the value `at` lets a late answer in.
local function overlapped(action, at, late)
	local steps, finished = {}, 0
	local report = { step = function(id, _, value)
		steps[#steps + 1] = id .. "=" .. tostring(value)
		if value == at then late() end
	end }
	Shortcuts.apple_shortcuts({ apple_shortcut_action = function() return action end }, report,
		function() finished = finished + 1 end)
	return steps, finished
end

helpers.describe("Apple Shortcuts check: an answer during the report of a refusal", function()
	helpers.it("ignores a result that arrives while the run is reported as not started", function()
		local answer
		local steps, finished = overlapped({
			list = function(callback) callback(ROWS); return true end,
			run = function(_, _, _, done) answer = done; return false end,
		}, "not_started", function() answer(true, "ran") end)
		helpers.assert_eq(steps, { "shortcuts_listed=1", "field_test_shortcut=present", "field_test_run=not_started" })
		helpers.assert_eq(finished, 1)
	end)

	helpers.it("runs no shortcut for a listing that arrives while it is reported as refused", function()
		local answer
		local runs = 0
		local steps, finished = overlapped({
			list = function(callback) answer = callback; return false, "busy" end,
			run = function() runs = runs + 1; return true end,
		}, "busy", function() answer(ROWS) end)
		helpers.assert_eq(steps, { "shortcuts_listed=busy", "field_test_shortcut=no_listing" })
		helpers.assert_eq({ runs, finished }, { 0, 1 })
	end)
end)

--- A selected owned runtime; `changes` replaces its answers.
local function port(changes)
	local answers = {
		selected = function() return true end,
		paused = function() return false end,
		owner_state = function() return "ready" end,
		owner_reason = function() return "why" end,
		fetch = function(callback) callback(true) end,
		other_active = function(callback) callback(0) end,
		marker = function() return false end,
		pause = function() end,
		resume = function() end,
		install_reasons = function() return { absent = true } end,
		install = function(callback) callback(true) end,
		driver_active = function(callback) callback(true) end,
		open_driver_pane = function() end,
	}
	for name, value in pairs(changes or {}) do answers[name] = value end
	return answers
end

local function activation(check, changes)
	local delays = {}
	local read = recorded(check, { owned_activation = port(changes),
		after = function(seconds, callback) delays[#delays + 1] = seconds; callback() end,
		after_run = function() return true end })
	local steps = read()
	return table.concat(steps, " "), delays
end

helpers.describe("owned activation: values", function()
	helpers.it("waits out every running state before judging a pause", function()
		for _, state in ipairs({ "starting", "admitted", "peers_starting", "ready", "stopping" }) do
			local paused = false
			local text, delays = activation(Activation.pause, {
				pause = function() paused = true end,
				paused = function() return paused end,
				owner_state = function() return state end,
			})
			helpers.assert_eq(#delays, 90, state)
			helpers.assert_contains(text, "paused=paused runtime_stopped=" .. state)
		end
	end)

	helpers.it("names each skip of a start on a paused app", function()
		local text = activation(Activation.start, { paused = function() return true end })
		helpers.assert_eq(text, "artifact=verified runtime_ready=paused user_karabiner_closed=paused")
	end)

	helpers.it("names why nothing is installed, and what an install did", function()
		helpers.assert_eq(activation(Activation.install),
			"install_needed=no:ready:why installed=not_needed driver_active=active")
		helpers.assert_eq(activation(Activation.install, { owner_reason = function() return "absent" end }),
			"install_needed=yes:absent installed=installed driver_active=active")
	end)
end)
