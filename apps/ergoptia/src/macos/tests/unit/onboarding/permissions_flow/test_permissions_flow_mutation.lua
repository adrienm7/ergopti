--- tests/unit/onboarding/permissions_flow/test_permissions_flow_mutation.lua

--- ==============================================================================
--- MODULE: Permissions Assistant Flow, Catalogue and Opening
--- DESCRIPTION:
--- Pins the catalogue, the construction guards and what opening the assistant
--- shows, reads and remembers.
--- ==============================================================================

local helpers = require("tests.helpers")
local Log = require("tests.support.onboarding.mutation_log")
local Fixture = require("tests.support.onboarding.permissions_flow_fixture")
local with_flow = Fixture.with_flow
local line = Fixture.line
local row = Fixture.row
local ALL_MISSING = Fixture.ALL_MISSING
local ALL_GRANTED = Fixture.ALL_GRANTED

--- One expected catalogue entry; an absent `drag` or `owned_runtime` stays absent.
local function declared(id, pane, required, prompt, restart, checkable, drag, owned_runtime)
	return { id = id, pane = pane, required = required, prompt = prompt, restart = restart,
		checkable = checkable, drag = drag, owned_runtime = owned_runtime }
end





-- ================================
-- ================================
-- ======= 1/ The catalogue =======
-- ================================
-- ================================

helpers.describe("permissions flow: catalogue and construction", function()
	helpers.it("declares the five grants exactly, in the order they are walked", function()
		with_flow(function(h)
			helpers.assert_eq(h.Flow.PERMISSIONS, {
				declared("accessibility", "accessibility", true, true, false, true, "app"),
				declared("input_monitoring", "input_monitoring", true, true, true, true, "app"),
				declared("screen_recording", "screen_recording", false, true, true, true, "app"),
				declared("driver_extension", "driver_extensions", true, false, false, true, nil, true),
				declared("remap_input_monitoring", "input_monitoring", false, false, false, false, "remap_core", true),
			})
			helpers.assert_eq(h.Flow.status, { granted = "granted", missing = "missing", failed = "failed",
				unknown = "unknown", checking = "checking" })
			helpers.assert_eq(h.Flow.phase_name,
				{ closed = "closed", guiding = "guiding", done = "done", restart = "restart" })
			helpers.assert_eq(h.Flow.definition("screen_recording"), h.Flow.PERMISSIONS[3])
		end)
	end)

	helpers.it("blames an unknown permission on the caller", function()
		with_flow(function(h)
			local err = Log.raised(function() h.Flow.definition("camera") end)
			helpers.assert_contains(err, ": onboarding.engine.permissions: unknown permission camera")
			helpers.assert_contains(err, "test_permissions_flow_mutation.lua:")
		end)
	end)

	helpers.it("refuses ports that are no table or miss one function", function()
		with_flow(function(h)
			local err = Log.raised(function() h.Flow.new("ports") end)
			helpers.assert_contains(err, ": onboarding.engine.permissions.new: ports must be a table")
			helpers.assert_contains(err, "test_permissions_flow_mutation.lua:")
			for _, name in ipairs({ "applicable", "read", "request", "open_pane", "show_window", "update_window",
				"raise_window", "close_window", "relaunch", "every", "after", "cancel" }) do
				local ports = {}
				for k, v in pairs(h.ports) do ports[k] = v end
				ports[name] = "not a function"
				local refusal = Log.raised(function() h.Flow.new(ports) end)
				helpers.assert_contains(refusal, ": onboarding.engine.permissions.new: missing port " .. name)
				helpers.assert_contains(refusal, "test_permissions_flow_mutation.lua:")
			end
		end)
	end)

	helpers.it("starts closed and does nothing until opened", function()
		with_flow(function(h)
			helpers.assert_eq(h.flow.phase(), "closed")
			helpers.assert_eq(h.flow.is_open(), false)
			helpers.assert_eq(h.flow.view(), { state = "closed", restart_needed = false, rows = {} })
			helpers.assert_nil(rawget(_G, "poll"), "the flow leaks no global")
			helpers.assert_eq(h.flow.grant("accessibility"), false)
			helpers.assert_eq(h.flow.retry("accessibility"), false)
			h.flow.poll()
			h.flow.on_status("accessibility", "granted")
			h.flow.close("nothing")
			helpers.assert_eq(h.events, {})
			helpers.assert_eq(h.lines, {})
		end)
	end)
end)





-- ==========================
-- ==========================
-- ======= 2/ Opening =======
-- ==========================
-- ==========================

--- What opening shows, and what it refuses.
local function window_cases()
	helpers.it("shows the checking rows, then polls, reads and arms the deadline", function()
		with_flow(function(h)
			helpers.assert_eq(h.flow.open(), true)
			helpers.assert_eq(h.views[1], { state = "guiding", restart_needed = false, rows = {
				row("accessibility", "checking", true), row("input_monitoring", "checking", true),
				row("screen_recording", "checking", false) } })
			helpers.assert_eq(h.floating, { false })
			helpers.assert_eq(h.events, { "window", "every:2", "read:accessibility", "read:input_monitoring",
				"read:screen_recording", "after:17", "update" })
			helpers.assert_eq(h.lines, { line("info", "The permissions assistant is open.") })
			helpers.assert_eq(h.flow.is_open(), true)
			helpers.assert_eq(h.flow.phase(), "guiding")
		end)
	end)

	helpers.it("floats only for floating == true", function()
		for _, case in ipairs({ { true, true }, { "yes", false }, { false, false } }) do
			with_flow(function(h)
				h.flow.open({ floating = case[1] })
				helpers.assert_eq(h.floating, { case[2] })
			end)
		end
	end)

	helpers.it("applies a grant only on a proven true answer", function()
		with_flow(function(h)
			h.applies = { accessibility = true, input_monitoring = "yes", screen_recording = true }
			h.applicable_raises = "screen_recording"
			h.flow.open()
			helpers.assert_eq(h.view().rows, { row("accessibility", "checking", true) })
			helpers.assert_contains(Log.level(h.lines, "error")[1], "|The applicable port raised: ")
			helpers.assert_contains(Log.level(h.lines, "error")[1], "no runtime")
		end)
	end)

	helpers.it("stays closed when the window refuses, raises or answers a truthy value", function()
		for _, setup in ipairs({ { window_result = false }, { window_result = "shown" }, { window_raises = true } }) do
			with_flow(function(h)
				for k, v in pairs(setup) do h[k] = v end
				helpers.assert_eq(h.flow.open(), false)
				helpers.assert_eq(h.flow.phase(), "closed")
				helpers.assert_eq(h.events, { "window" })
				helpers.assert_eq(h.lines[#h.lines], line("error", "The permissions assistant window could not open."))
			end)
		end
	end)

	helpers.it("refuses an unknown focus or start before showing anything", function()
		with_flow(function(h)
			local err = Log.raised(function() h.flow.open({ focus = "camera" }) end)
			helpers.assert_contains(err, "unknown permission camera")
			local start = Log.raised(function() h.flow.open({ start = "later" }) end)
			helpers.assert_contains(start, ": onboarding.engine.permissions.open: unknown start later")
			helpers.assert_contains(start, "test_permissions_flow_mutation.lua:")
			helpers.assert_eq(h.events, {})
		end)
	end)

	helpers.it("accepts every declared start", function()
		for _, start in ipairs({ "show", "guide", "grant" }) do
			with_flow(function(h) helpers.assert_eq(h.flow.open({ start = start }), true) end)
		end
	end)
end

--- A focused grant.
local function focus_and_session_cases()
	helpers.it("raises an open window instead of showing and reading again", function()
		with_flow(function(h)
			h.flow.open()
			h.clear()
			helpers.assert_eq(h.flow.open(), true)
			helpers.assert_eq(h.events, { "raise", "update" })
		end)
	end)

	helpers.it("ignores a focus that does not apply here", function()
		with_flow(function(h)
			h.flow.open({ focus = "driver_extension", start = "grant" })
			helpers.assert_nil(h.view().focus)
			helpers.assert_eq(h.count("pane:driver_extension"), 0)
			h.flow.open({ focus = "driver_extension", start = "guide" })
			helpers.assert_nil(h.view().focus)
			h.flow.open({ focus = "driver_extension" })
			helpers.assert_nil(h.view().focus)
			h.answer(ALL_GRANTED)
			helpers.assert_eq(h.flow.phase(), "done")
		end)
	end)

	helpers.it("only shows the focus for start show, without engaging the walk", function()
		with_flow(function(h)
			h.flow.open({ focus = "accessibility" })
			h.answer(ALL_MISSING)
			helpers.assert_eq(h.view().focus, "accessibility")
			helpers.assert_eq(h.row("accessibility"), row("accessibility", "missing", true, true, false))
			h.clear()
			h.answer({})
			h.flow.on_status("accessibility", "granted")
			helpers.assert_eq(h.view().focus, "input_monitoring")
			helpers.assert_eq(h.row("input_monitoring").drag, false)
			helpers.assert_eq(h.count("request:input_monitoring"), 0)
		end)
	end)

	helpers.it("offers the icon at once for start guide and walks on afterwards", function()
		with_flow(function(h)
			h.flow.open({ focus = "accessibility", start = "guide" })
			helpers.assert_eq(h.row("accessibility"), row("accessibility", "checking", true, true, true))
			helpers.assert_eq(h.count("request:accessibility"), 0)
			h.answer(ALL_MISSING)
			h.flow.on_status("accessibility", "granted")
			helpers.assert_eq(h.count("request:input_monitoring"), 1)
		end)
	end)

	helpers.it("keeps the assistant open for a focused optional grant", function()
		with_flow(function(h)
			h.flow.open({ focus = "screen_recording" })
			h.answer({ accessibility = "granted", input_monitoring = "granted", screen_recording = "missing" })
			helpers.assert_eq(h.flow.phase(), "guiding")
		end)
	end)

end

--- What a second session keeps of the first.
local function reopening_cases()
	helpers.it("forgets the whole previous session on reopening", function()
		with_flow(function(h)
			h.flow.open({ focus = "screen_recording", start = "grant" })
			h.requests.screen_recording(true)
			h.answer({ accessibility = "missing", screen_recording = "missing" })
			h.flow.on_status("screen_recording", "granted")
			h.flow.close("user")
			h.clear()
			h.flow.open()
			helpers.assert_eq(h.views[#h.views - 1].restart_needed, false)
			helpers.assert_nil(h.view().focus)
			helpers.assert_eq(h.view().rows[3], row("screen_recording", "checking", false))
			helpers.assert_eq(h.count("read:input_monitoring"), 1, "a read left pending is issued again")
			h.answer({ accessibility = "granted", input_monitoring = "granted", screen_recording = "missing" })
			helpers.assert_eq(h.flow.phase(), "done", "the optional grant is no longer wanted")
			helpers.assert_eq(h.count("after:3"), 0, "nothing arrived in this session")
		end)
	end)

	helpers.it("does not carry the walk or the offered icon into the next session", function()
		with_flow(function(h)
			h.flow.open({ focus = "accessibility", start = "guide" })
			h.flow.close("user")
			h.flow.open({ focus = "accessibility" })
			helpers.assert_eq(h.row("accessibility").drag, false)
			h.answer(ALL_MISSING)
			h.flow.on_status("accessibility", "granted")
			helpers.assert_eq(h.count("request:input_monitoring"), 0)
		end)
	end)
end

helpers.describe("permissions flow: opening", function()
	window_cases()
	focus_and_session_cases()
	reopening_cases()
end)
