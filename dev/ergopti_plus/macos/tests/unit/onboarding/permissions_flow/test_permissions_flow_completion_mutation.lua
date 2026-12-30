--- tests/unit/onboarding/permissions_flow/test_permissions_flow_completion_mutation.lua

--- ==============================================================================
--- MODULE: Permissions Assistant Flow, Reads and End
--- DESCRIPTION:
--- Pins what each read changes, how the walk goes on, the completion, the restart
--- offer and the poll.
--- ==============================================================================

local helpers = require("tests.helpers")
local Log = require("tests.support.onboarding.mutation_log")
local Fixture = require("tests.support.onboarding.permissions_flow_fixture")
local with_flow = Fixture.with_flow
local line = Fixture.line
local row = Fixture.row
local ALL_MISSING = Fixture.ALL_MISSING





-- ================================
-- ================================
-- ======= 1/ Reads and end =======
-- ================================
-- ================================

--- Changed answers and the walk.
local function walk_cases()
	helpers.it("logs and draws only a changed answer", function()
		with_flow(function(h)
			h.flow.open()
			h.answer({ accessibility = "missing" })
			h.clear()
			h.flow.on_status("accessibility", "missing")
			helpers.assert_eq(h.events, {})
			helpers.assert_eq(h.lines, {})
			h.flow.on_status("accessibility", nil)
			helpers.assert_eq(h.lines, { line("info", "The accessibility permission reads failed.") })
			helpers.assert_eq(h.events, { "update" })
		end)
	end)

	helpers.it("counts only a missing to granted change as arrived", function()
		with_flow(function(h)
			h.flow.open()
			h.answer({ accessibility = "failed", input_monitoring = "failed" })
			h.clear()
			h.flow.on_status("accessibility", "granted")
			h.flow.on_status("input_monitoring", "granted")
			helpers.assert_eq(h.flow.phase(), "done", "a failed read proves no new grant: no restart")
			helpers.assert_eq(h.count("after:3"), 0)
		end)
	end)

	helpers.it("walks to the next grant after a granted one asked from its row", function()
		with_flow(function(h)
			h.flow.open()
			h.request_sync = true
			h.answer(ALL_MISSING)
			h.flow.grant("accessibility")
			h.clear()
			h.flow.on_status("accessibility", "granted")
			helpers.assert_eq(h.events,
				{ "request:input_monitoring", "pane:input_monitoring", "update", "update" })
		end)
	end)

	helpers.it("moves on only when the guided grant itself is granted", function()
		with_flow(function(h)
			h.flow.open()
			h.request_sync = true
			h.answer({ accessibility = "failed", input_monitoring = "failed", screen_recording = "missing" })
			h.flow.grant("accessibility")
			h.clear()
			h.flow.on_status("screen_recording", "granted")
			h.flow.on_status("accessibility", "missing")
			helpers.assert_eq(h.events, { "update", "update" })
			helpers.assert_eq(h.view().focus, "accessibility")
		end)
	end)

	helpers.it("waits for an optional grant asked from its row", function()
		with_flow(function(h)
			h.flow.open()
			h.answer(ALL_MISSING)
			h.flow.grant("screen_recording")
			h.flow.on_status("accessibility", "granted")
			h.flow.on_status("input_monitoring", "granted")
			helpers.assert_eq(h.flow.phase(), "guiding")
		end)
	end)
end

--- Completion, its scheduled close and the restart offer.
local function completion_cases()
	helpers.it("completes with a success line, a stopped poll and a scheduled close", function()
		with_flow(function(h)
			h.flow.open()
			h.answer({ accessibility = "missing", input_monitoring = "granted", screen_recording = "missing" })
			h.flow.on_status("screen_recording", "missing")
			h.clear()
			h.flow.on_status("accessibility", "granted")
			helpers.assert_eq(h.events, { "cancel:every1", "update", "after:3", "update" })
			helpers.assert_eq(h.lines, { line("info", "The accessibility permission reads granted."),
				line("success", "Every wanted permission is granted.") })
			helpers.assert_eq(h.view().state, "done")
			h.clear()
			h.flow.on_status("screen_recording", "failed")
			helpers.assert_eq(h.events, { "update" }, "a later change completes nothing again")
			local close = h.timer(3)
			h.clear()
			close.fn()
			helpers.assert_eq(h.events, { "cancel:after2", "close_window" })
			helpers.assert_eq(h.lines, { line("info", "The permissions assistant closed (done).") })
		end)
	end)

	helpers.it("keeps a regranted session open when the old close fires, and cancels it once", function()
		with_flow(function(h)
			h.flow.open()
			h.answer({ accessibility = "missing", input_monitoring = "granted", screen_recording = "missing" })
			h.flow.on_status("accessibility", "granted")
			local close = h.timer(3)
			h.clear()
			h.flow.grant("screen_recording")
			helpers.assert_eq(h.events[1], "cancel:" .. close.handle)
			helpers.assert_eq(h.events[2], "every:2", "guiding again polls again")
			close.fn()
			helpers.assert_eq(h.flow.phase(), "guiding")
			h.clear()
			h.flow.close("user")
			helpers.assert_eq(h.count("cancel:" .. close.handle), 0)
		end)
	end)

	helpers.it("warns when the close cannot be scheduled and stays open", function()
		for _, setup in ipairs({ { after_refused = 3 }, { after_raises = 3 } }) do
			with_flow(function(h)
				h.flow.open()
				for k, v in pairs(setup) do h[k] = v end
				h.answer({ accessibility = "missing", input_monitoring = "granted", screen_recording = "missing" })
				h.flow.on_status("accessibility", "granted")
				helpers.assert_eq(Log.level(h.lines, "warn"),
					{ line("warn", "The assistant could not schedule its own close; it stays open.") })
				helpers.assert_eq(h.flow.is_open(), true)
				h.clear()
				h.flow.close("user")
				helpers.assert_eq(h.events, { "cancel:after2", "close_window" }, "a refused close handle is not owned")
			end)
		end
	end)

	helpers.it("offers a restart when a launch-time grant arrived", function()
		with_flow(function(h)
			h.flow.open()
			h.answer({ accessibility = "granted", input_monitoring = "missing", screen_recording = "missing" })
			h.clear()
			h.flow.on_status("input_monitoring", "granted")
			helpers.assert_eq(h.events, { "cancel:every1", "update", "update" })
			helpers.assert_eq(h.lines[2], line("info",
				"Every wanted permission is granted; macOS applies some only after a restart."))
			helpers.assert_eq(#h.lines, 2)
			helpers.assert_eq(h.view().state, "restart")
			helpers.assert_eq(h.view().restart_needed, true)
			h.clear()
			h.flow.grant("screen_recording")
			helpers.assert_eq(h.flow.phase(), "guiding")
			helpers.assert_eq(h.count("every:2"), 1)
		end)
	end)
end

--- The focus and the drag icon.
local function focus_and_poll_cases()
	helpers.it("clears the focus on completion, even of a grant nothing reads", function()
		with_flow(function(h)
			h.applies = { accessibility = true, remap_input_monitoring = true }
			h.flow.open({ focus = "remap_input_monitoring" })
			helpers.assert_eq(h.view().focus, "remap_input_monitoring")
			h.answer({ accessibility = "granted" })
			helpers.assert_eq(h.flow.phase(), "done")
			helpers.assert_nil(h.view().focus)
		end)
	end)

	helpers.it("never draws the icon on a grant that takes none", function()
		with_flow(function(h)
			h.applies = { driver_extension = true, remap_input_monitoring = true }
			h.flow.open({ focus = "driver_extension", start = "guide" })
			helpers.assert_eq(h.view().rows, { row("driver_extension", "checking", true, true, false),
				row("remap_input_monitoring", "unknown", false) })
			h.flow.open({ focus = "remap_input_monitoring", start = "guide" })
			helpers.assert_eq(h.row("remap_input_monitoring"),
				row("remap_input_monitoring", "unknown", false, true, true))
		end)
	end)

	helpers.it("hides the icon once the guided grant is granted", function()
		with_flow(function(h)
			h.flow.open()
			h.answer({ accessibility = "granted", input_monitoring = "missing" })
			h.flow.open({ focus = "accessibility", start = "guide" })
			helpers.assert_eq(h.row("accessibility"), row("accessibility", "granted", true, true, false))
		end)
	end)

	helpers.it("only moves the focus when the walk cannot go on because it is not guiding", function()
		with_flow(function(h)
			h.flow.open()
			h.request_sync = true
			h.answer({ accessibility = "missing", input_monitoring = "granted", screen_recording = "missing" })
			h.flow.grant("accessibility")
			h.flow.on_status("accessibility", "granted")
			helpers.assert_eq(h.flow.phase(), "done")
			h.flow.on_status("accessibility", "missing")
			h.flow.open({ focus = "screen_recording" })
			h.clear()
			h.flow.on_status("screen_recording", "granted")
			helpers.assert_eq(h.count("request:accessibility"), 0)
			helpers.assert_eq(h.view().focus, "accessibility")
		end)
	end)

end

--- The poll of the free grants.
local function poll_cases()
	helpers.it("reads every free grant at each poll, and again after a raising read", function()
		with_flow(function(h)
			h.applies.driver_extension = true
			h.applies.remap_input_monitoring = true
			h.read_raises = "accessibility"
			h.flow.open()
			helpers.assert_contains(Log.level(h.lines, "error")[1], "|The read port raised: ")
			h.read_raises = nil
			h.clear()
			h.timer(2).fn()
			helpers.assert_eq(h.events, { "read:accessibility" })
			h.answer({ input_monitoring = "missing" })
			h.clear()
			h.flow.poll()
			helpers.assert_eq(h.events, { "read:input_monitoring" })
		end)
	end)

	helpers.it("logs a poll that could not be armed and arms it again on the next walk", function()
		for _, setup in ipairs({ { every_committed = false }, { every_raises = true } }) do
			with_flow(function(h)
				for k, v in pairs(setup) do h[k] = v end
				h.flow.open()
				helpers.assert_eq(Log.level(h.lines, "error")[#Log.level(h.lines, "error")],
					line("error", "The permissions poll could not be armed; statuses stay as last read."))
				h.clear()
				h.flow.close("user")
				helpers.assert_eq(h.count("cancel:every1"), 0, "an unarmed poll is not owned")
			end)
		end
	end)
end

helpers.describe("permissions flow: reads, completion and restart", function()
	walk_cases()
	completion_cases()
	focus_and_poll_cases()
	poll_cases()
end)
