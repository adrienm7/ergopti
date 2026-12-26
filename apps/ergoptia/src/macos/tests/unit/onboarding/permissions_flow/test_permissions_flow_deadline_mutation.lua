--- tests/unit/onboarding/permissions_flow/test_permissions_flow_deadline_mutation.lua

--- ==============================================================================
--- MODULE: Permissions Assistant Flow, Deadline, Close and Start Check
--- DESCRIPTION:
--- Pins the check deadline, the retry, the relaunch, the close and the start-time
--- check of the required grants.
--- ==============================================================================

local helpers = require("tests.helpers")
local Log = require("tests.support.onboarding.mutation_log")
local Fixture = require("tests.support.onboarding.permissions_flow_fixture")
local with_flow = Fixture.with_flow
local line = Fixture.line





-- =====================================
-- =====================================
-- ======= 1/ Deadline and retry =======
-- =====================================
-- =====================================

--- The deadline and the retry.
local function deadline_cases()
	helpers.it("fails only the grants still unread, naming the deadline", function()
		with_flow(function(h)
			h.applies.remap_input_monitoring = true
			h.flow.open()
			h.answer({ accessibility = "missing" })
			h.clear()
			h.timer(17).fn()
			helpers.assert_eq(h.events, { "update" })
			helpers.assert_eq(h.lines, {
				line("error", "The input_monitoring permission gave no answer within 17 s; shown as not checkable for now."),
				line("error", "The screen_recording permission gave no answer within 17 s; shown as not checkable for now."),
			})
			helpers.assert_eq(h.row("input_monitoring").status, "failed")
			h.clear()
			h.flow.poll()
			helpers.assert_eq(h.events,
				{ "read:accessibility", "read:input_monitoring", "read:screen_recording" })
			h.clear()
			h.flow.close("user")
			helpers.assert_eq(h.count("cancel:after2"), 0, "a fired deadline is not cancelled")
		end)
	end)

	helpers.it("draws nothing when every grant answered in time", function()
		with_flow(function(h)
			h.flow.open()
			h.answer({ accessibility = "missing", input_monitoring = "missing", screen_recording = "missing" })
			h.clear()
			h.timer(17).fn()
			helpers.assert_eq(h.events, {})
			helpers.assert_eq(h.lines, {})
		end)
	end)

	helpers.it("ignores a deadline fired after closing or from an earlier session", function()
		with_flow(function(h)
			h.flow.open()
			local stale = h.timer(17).fn
			h.flow.close("user")
			h.clear()
			stale()
			helpers.assert_eq(h.lines, {})
			h.flow.open()
			h.clear()
			stale()
			helpers.assert_eq(h.lines, {})
			helpers.assert_eq(h.events, {})
		end)
	end)

	helpers.it("retries one grant: unread, drawn, read again with a new deadline", function()
		with_flow(function(h)
			h.flow.open()
			h.answer({ accessibility = "failed" })
			h.clear()
			helpers.assert_eq(h.flow.retry("accessibility"), true)
			helpers.assert_eq(h.events, { "update", "read:accessibility", "cancel:after2", "after:17" })
			helpers.assert_eq(h.lines, { line("info", "Checking the accessibility permission again.") })
			helpers.assert_eq(h.row("accessibility").status, "checking")
			h.clear()
			helpers.assert_eq(h.flow.retry("accessibility"), true)
			helpers.assert_eq(h.count("read:accessibility"), 1, "a retry reads even while a read is pending")
		end)
	end)

	helpers.it("refuses to retry what does not apply or cannot be read", function()
		with_flow(function(h)
			h.applies.remap_input_monitoring = true
			h.flow.open()
			h.clear()
			helpers.assert_eq(h.flow.retry("driver_extension"), false)
			helpers.assert_eq(h.flow.retry("remap_input_monitoring"), false)
			helpers.assert_eq(h.events, {})
			helpers.assert_eq(h.lines, {})
		end)
	end)
end

--- Closing and relaunching.
local function close_cases()
	helpers.it("logs a deadline that could not be armed and does not own it", function()
		for _, setup in ipairs({ { after_refused = 17 }, { after_raises = 17 } }) do
			with_flow(function(h)
				h.flow.open()
				for k, v in pairs(setup) do h[k] = v end
				h.clear()
				h.flow.retry("accessibility")
				helpers.assert_eq(h.count("cancel:after2"), 1)
				local errors = Log.level(h.lines, "error")
				helpers.assert_eq(errors[#errors], line("error", "The permissions check deadline could not be armed."))
				h.clear()
				h.flow.close("user")
				helpers.assert_eq(h.events, { "cancel:every1", "close_window" })
			end)
		end
	end)

	helpers.it("closes: poll and deadline cancelled once, window closed, focus dropped", function()
		with_flow(function(h)
			h.flow.open({ focus = "accessibility" })
			h.clear()
			h.flow.close("escape")
			helpers.assert_eq(h.events, { "cancel:every1", "cancel:after2", "close_window" })
			helpers.assert_eq(h.lines, { line("info", "The permissions assistant closed (escape).") })
			helpers.assert_eq(h.flow.phase(), "closed")
			helpers.assert_nil(h.flow.view().focus)
			h.clear()
			h.flow.close("again")
			helpers.assert_eq(h.events, {})
			h.flow.open()
			helpers.assert_eq(h.count("cancel:every1"), 0)
			helpers.assert_eq(h.count("cancel:after2"), 0)
		end)
	end)

	helpers.it("cancels a scheduled close when the user closes first", function()
		with_flow(function(h)
			h.flow.open()
			h.answer({ accessibility = "missing", input_monitoring = "granted", screen_recording = "missing" })
			h.flow.on_status("accessibility", "granted")
			h.clear()
			h.flow.close("user")
			helpers.assert_eq(h.events, { "cancel:" .. h.timer(3).handle, "cancel:after2", "close_window" })
			helpers.assert_eq(Log.level(h.lines, "error"), {})
		end)
	end)

	helpers.it("leaves a window the user closed alone, only for window_gone == true", function()
		for _, case in ipairs({ { true, 0 }, { "yes", 1 } }) do
			with_flow(function(h)
				h.flow.open()
				h.flow.close("user", case[1])
				helpers.assert_eq(h.count("close_window"), case[2])
			end)
		end
	end)

	helpers.it("relaunches only on a proven acceptance", function()
		for _, case in ipairs({ { true, true }, { false, false }, { "yes", false }, { "raise", false } }) do
			with_flow(function(h)
				if case[1] == "raise" then h.relaunch_raises = true else h.relaunch_result = case[1] end
				helpers.assert_eq(h.flow.relaunch(), case[2])
				helpers.assert_eq(h.events, { "relaunch" })
				helpers.assert_eq(h.lines[1],
					line("info", "Restarting the app for the permissions macOS applies at launch."))
				if case[2] then
					helpers.assert_eq(#h.lines, 1)
				else
					helpers.assert_eq(h.lines[#h.lines], line("error", "The restart was refused."))
				end
			end)
		end
	end)
end

helpers.describe("permissions flow: deadline, retry, relaunch and close", function()
	deadline_cases()
	close_cases()
end)





-- ==================================
-- ==================================
-- ======= 2/ The start check =======
-- ==================================
-- ==================================

helpers.describe("permissions flow: start check", function()
	helpers.it("answers once for reads that answer synchronously", function()
		with_flow(function(h)
			local reports, read = {}, {}
			h.Flow.check_required({
				applicable = function() return true end,
				read = function(id, done) read[#read + 1] = id; done("missing") end,
			}, function(missing) reports[#reports + 1] = missing end)
			helpers.assert_eq(read, { "accessibility", "input_monitoring", "driver_extension" })
			helpers.assert_eq(reports, { { "accessibility", "input_monitoring", "driver_extension" } })
		end)
	end)

	helpers.it("answers at once with nothing to check", function()
		with_flow(function(h)
			local reports = {}
			h.Flow.check_required({
				applicable = function() return false end,
				read = function() error("read") end,
			}, function(missing) reports[#reports + 1] = missing end)
			helpers.assert_eq(reports, { {} })
		end)
	end)

	helpers.it("keeps the first answer of a grant and skips a truthy applicability", function()
		with_flow(function(h)
			local reports, done_by_id = {}, {}
			h.Flow.check_required({
				applicable = function(id) if id == "input_monitoring" then return "yes" end return true end,
				read = function(id, done) done_by_id[id] = done end,
			}, function(missing) reports[#reports + 1] = missing end)
			helpers.assert_nil(done_by_id.input_monitoring)
			done_by_id.accessibility("granted")
			done_by_id.accessibility("missing")
			helpers.assert_eq(#reports, 0, "a repeated answer does not stand for another grant")
			done_by_id.driver_extension("missing")
			done_by_id.driver_extension("missing")
			helpers.assert_eq(reports, { { "driver_extension" } })
		end)
	end)
end)
