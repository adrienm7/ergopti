--- tests/unit/platform/system/adapters/test_screen_recording_grant.lua

--- ==============================================================================
--- MODULE: Screen Recording Grant Tests
--- DESCRIPTION:
--- The permission reads and requests of the screen capture adapter: which
--- native piece is missing is always said, a failed query is never a refusal,
--- and the settings pane and the reset name the right permission.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.platform.focus_world")

local MODULE = "platform.system.screen_capture"
local SETTINGS = "onboarding.adapters.privacy_settings"
local GRANT = "onboarding.adapters.tcc_grant"
local RUNNER = "core.process.adapters.shell_runner"

--- Runs body while the global `hs` is exactly this value.
local function with_native(native, body, modules)
	World.with_adapter(MODULE, { modules = modules }, function(capture)
		_G.hs = native
		body(capture)
	end)
end

helpers.describe("screen capture: the Screen Recording query", function()
	helpers.it("names what is missing instead of answering", function()
		local cases = {
			{ false, "hs is unavailable" }, { {}, "hs.screenRecordingState is unavailable" },
			{ { screenRecordingState = true }, "hs.screenRecordingState is unavailable" },
		}
		for _, case in ipairs(cases) do
			with_native(case[1], function(capture)
				local granted, query_detail = capture.permission_state()
				helpers.assert_nil(granted, "an unreadable permission is unknown")
				helpers.assert_eq(query_detail, case[2], "the query's reason")
				local requested, request_detail = capture.request_permission()
				helpers.assert_eq(requested, false, "nothing was requested")
				helpers.assert_eq(request_detail, case[2], "the request's reason")
			end)
		end
	end)

	helpers.it("grants only on an explicit yes", function()
		for _, state in ipairs({ "granted", 1 }) do
			with_native({ screenRecordingState = function() return state end }, function(capture)
				helpers.assert_eq(capture.permission_state(), false, tostring(state) .. " is no grant")
			end)
		end
	end)

	helpers.it("reports a request the system refuses", function()
		with_native({ screenRecordingState = World.raises }, function(capture)
			local requested, detail = capture.request_permission()
			helpers.assert_eq(requested, false, "the prompt was not shown")
			helpers.assert_eq(detail, "native refusal", "the system's own reason")
		end)
	end)
end)

helpers.describe("screen capture: the permission's settings and entry", function()
	helpers.it("opens the pane of this permission and forwards the exit", function()
		for _, started in ipairs({ true, false }) do
			local opened, on_done = nil, function() end
			with_native({}, function(capture)
				helpers.assert_eq(capture.settings_url(), "pane:screen_recording", "the pane's address")
				local ok, detail = capture.open_permission_settings(on_done)
				helpers.assert_eq(ok, started, "whether it was started")
				helpers.assert_eq(detail ~= nil, not started, "a reason only for a failure")
				helpers.assert_eq(opened[1], "pane:screen_recording", "the pane that opens")
				helpers.assert_true(rawequal(opened[2], on_done), "the caller hears of the exit")
			end, { [SETTINGS] = { url = function(pane) return "pane:" .. pane end },
				[RUNNER] = { open = function(...) opened = { ... }; return started end } })
		end
	end)

	helpers.it("resets this permission's entry only, and answers the owner's result", function()
		local asked, on_done = nil, function() end
		with_native({}, function(capture)
			helpers.assert_eq(capture.bundle_id(), "com.example.app", "the entry's owner")
			helpers.assert_eq(capture.reset_permission("com.example.app", on_done), true, "started")
			helpers.assert_eq({ asked[1], asked[2] }, { "ScreenCapture", "com.example.app" }, "one service, one application")
			helpers.assert_true(rawequal(asked[3], on_done), "the caller hears of the end")
		end, { [GRANT] = { bundle_id = function() return "com.example.app" end,
			reset = function(...) asked = { ... }; return true end } })
	end)
end)
