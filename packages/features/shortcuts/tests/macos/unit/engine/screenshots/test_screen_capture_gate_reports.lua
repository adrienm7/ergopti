--- tests/unit/shortcuts/engine/screenshots/test_screen_capture_gate_reports.lua

--- ==============================================================================
--- MODULE: Screen Recording gate reports
--- DESCRIPTION:
--- What the Screen Recording gate shows and records at each step: the notices a
--- user sees, what a click on them opens, and the log line of every refusal and
--- of every native call that fails.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.shortcuts.engine.screenshots.screen_capture_flow_world")

local REQUIRED = "tr:shortcuts.screen_recording_required"

--- Refuses once on a runtime without the grant.
--- @param opts table Extra scripted answers.
--- @param scenario function Receives (flow, fixture).
local function refused(opts, scenario)
	opts.granted = false
	World.run(opts, function(flow, f)
		helpers.assert_eq(flow.ensure_permission("Gate case"), false)
		scenario(flow, f)
	end)
end

--- Asserts one notice is the Screen Recording refusal with the given body.
local function assert_notice(notice, body)
	helpers.assert_eq(notice.title, "tr:shortcuts.screen_recording_required_title")
	helpers.assert_eq(notice.body, body)
	helpers.assert_eq(notice.kind, "error")
end

helpers.describe("screen recording gate reports", function()
	helpers.it("logs the reset from start to success and says the old switch was removed", function()
		refused({}, function(_, f)
			helpers.assert_contains(f.log("warn"),
				"Gate case refused: Screen Recording is not granted to the ")
			helpers.assert_contains(f.log("start"), "Resetting the Screen Recording entry of fr.example.runtime")
			helpers.assert_eq(#f.notices, 0, "nothing is shown until tccutil answers")
			f.resets[1](true)
			helpers.assert_contains(f.log("success"), "Screen Recording entry of fr.example.runtime reset.")
			assert_notice(f.notices[1], "tr:shortcuts.screen_recording_reset")
			helpers.assert_eq(f.log("error"), "")
			for _, entry in ipairs(f.logs) do
				helpers.assert_eq(entry.tag, "shortcuts.actions.screen_capture")
			end
		end)
	end)

	helpers.it("logs why a failed or unstarted reset left the entry in place", function()
		refused({}, function(_, f)
			f.resets[1](false, "tccutil said no")
			helpers.assert_contains(f.log("warn"), "entry of fr.example.runtime not reset: tccutil said no.")
			assert_notice(f.notices[1], REQUIRED)
		end)
		refused({ reset_starts = false }, function(flow, f)
			helpers.assert_contains(f.log("warn"),
				"tccutil could not be started; prompting without resetting fr.example.runtime.")
			-- A reset that never started must not stay pending and refuse a granted runtime.
			f.opts.granted = true
			helpers.assert_eq(flow.ensure_permission("Gate case"), true)
		end)
		refused({ no_bundle = true }, function(_, f)
			helpers.assert_contains(f.log("warn"), "Stale Screen Recording entry not reset: no bundle here.")
		end)
	end)

	helpers.it("refuses while the reset is pending, even once the grant reads true", function()
		refused({}, function(flow, f)
			f.opts.granted = true
			helpers.assert_eq(flow.ensure_permission("Second entry"), false)
			helpers.assert_contains(f.log("warn"),
				"Second entry refused: the Screen Recording grant reset is still pending.")
			assert_notice(f.notices[1], REQUIRED)
			f.resets[1](true)
			helpers.assert_eq(flow.ensure_permission("Third entry"), true)
		end)
	end)

	helpers.it("logs a failed state query as an error and only explains afterwards", function()
		World.run({ query_detail = "tcc down" }, function(flow, f)
			helpers.assert_eq(flow.ensure_permission("Query case"), false)
			helpers.assert_contains(f.log("error"),
				"Query case refused: the Screen Recording state query failed: tcc down.")
			helpers.assert_eq(#f.resets, 0)
			assert_notice(f.notices[1], REQUIRED)
			helpers.assert_eq(f.log("warn"), "", "a failed query is not reported as a refused grant")
			local shown = #f.notices
			helpers.assert_eq(flow.ensure_permission("Query case"), false)
			helpers.assert_eq(#f.notices, shown + 1)
			assert_notice(f.notices[#f.notices], REQUIRED)
		end)
	end)

	helpers.it("opens the pane and the assistant when the notice is clicked", function()
		refused({ no_bundle = true }, function(_, f)
			local before = #f.events
			f.notices[1].click()
			helpers.assert_eq(f.events[before + 1], "settings")
			helpers.assert_eq(f.events[before + 2], "assistant:screen_recording:guide")
		end)
	end)
end)

helpers.describe("screen recording gate reports, part 2", function()
	helpers.it("logs a refused prompt and a pane that did not open", function()
		refused({ no_bundle = true, prompt_refused = true, settings_refused = true }, function(_, f)
			helpers.assert_contains(f.log("error"),
				"Screen Recording prompt could not be requested: prompt refused here.")
			helpers.assert_contains(f.log("error"),
				"Screen Recording settings could not be opened: open refused here.")
		end)
		refused({ no_bundle = true }, function(_, f)
			helpers.assert_eq(f.log("error"), "", "a prompt and a pane that worked log no error")
		end)
	end)

	helpers.it("logs an assistant that is missing, broken or closed, and stays quiet when it opens", function()
		refused({ no_bundle = true }, function(_, f)
			helpers.assert_true(not f.log("warn"):find("assistant", 1, true))
		end)
		for _, assistant in ipairs({ false, "not a table", {} }) do
			refused({ no_bundle = true, assistant = assistant }, function(_, f)
				helpers.assert_contains(f.log("warn"), "The permissions assistant is not loaded")
				helpers.assert_true(not f.log("warn"):find("did not open", 1, true))
			end)
		end
		local broken = {
			{ open = function() return false end, detail = "false" },
			{ open = function() return nil end, detail = "nil" },
			{ open = function() error("no window server") end, detail = "no window server" },
		}
		for _, case in ipairs(broken) do
			refused({ no_bundle = true, assistant = { open = case.open } }, function(_, f)
				helpers.assert_contains(f.log("warn"),
					"The permissions assistant did not open for Screen Recording: ")
				helpers.assert_contains(f.log("warn"), case.detail)
			end)
		end
	end)

	helpers.it("logs a notifier that raises and still opens the pane", function()
		refused({ no_bundle = true, notify_raises = true }, function(_, f)
			helpers.assert_contains(f.log("error"), "Screen capture notification failed: ")
			helpers.assert_contains(f.log("error"), "notifier down")
			helpers.assert_eq(f.events[#f.events], "assistant:screen_recording:guide")
		end)
	end)
end)
