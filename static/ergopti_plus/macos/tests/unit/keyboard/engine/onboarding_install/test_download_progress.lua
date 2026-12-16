--- tests/unit/keyboard/engine/onboarding_install/test_download_progress.lua

--- ==============================================================================
--- MODULE: Karabiner DMG Download Progress
--- DESCRIPTION:
--- The first-run Karabiner-Elements DMG (about 46 MB) showed one « downloading »
--- notification and nothing else until the install went on or failed: curl ran
--- without a progress port. The download now opens the shared page's
--- karabiner_install window, reads the partial file's size against the pinned
--- size while curl writes it, and settles the window with the outcome.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.onboarding.install_fixture")
local Scenario = require("tests.support.onboarding.install_scenarios")

--- Runs a scenario with a recording download window and a growing partial file.
local function with_window(run)
	local saved = { window = package.loaded["updater.ui.download_window"], timings = package.loaded["core.timing.engine.timings"] }
	local window = { events = {} }
	local function record(...) window.events[#window.events + 1] = table.concat({ ... }, " ") end
	package.loaded["updater.ui.download_window"] = {
		show = function(opts) record("show", opts.kind); return true end,
		session_id = function() return 1 end,
		transfer = function(done, total) record("bytes", done, total) end,
		set_step = function(text) record("step", text) end,
		set_progress = function(pct) record("progress", pct) end,
		complete = function(ok) record("complete", tostring(ok)) end,
		set_error = function(message) record("error", message) end,
		hide = function() record("hide") end,
	}
	package.loaded["core.timing.engine.timings"] = { sec = function() return 0.25 end }
	local ok, err = pcall(Fixture.with_fixture, { real_progress = true }, function(onboarding, calls)
		local size = 0
		hs.fs = hs.fs or {}
		-- The partial file as core/fs/adapters/file_system.lua lstats it.
		hs.fs.symlinkAttributes = function() return { mode = "file", size = size } end
		run(onboarding, calls, window, function(bytes) size = bytes end)
	end)
	package.loaded["updater.ui.download_window"] = saved.window
	package.loaded["core.timing.engine.timings"] = saved.timings
	if not ok then error(err, 0) end
end

--- Fires every repeating size poll once.
local function tick(calls)
	for _, timer in ipairs(calls.timers) do
		if timer.timer ~= nil and timer.cancelled ~= true and timer.delay == 0.25 then timer.callback() end
	end
end

helpers.describe("Karabiner DMG download progress (karabiner-download-progress)", function()
	helpers.it("the window follows the partial file against the pinned size", function()
		with_window(function(onboarding, calls, window, grow)
			local download = Scenario.advance_to_stage(onboarding, calls, "download")
			grow(1000); tick(calls)
			grow(4100); tick(calls)
			download:complete(0, "", "")
			helpers.assert_eq(window.events, { "show karabiner_install", "bytes 0 4000", "bytes 1000 4000",
				"bytes 4000 4000", "bytes 4000 4000", "step download_window.preparing" })
			local before = #window.events
			tick(calls)
			helpers.assert_eq(#window.events, before, "the size poll stops with the transfer")
		end)
	end)

	-- curl's English cause stays in the log: the window shows one sentence in
	-- the user's language (i18n-raw-reason-2026-12-16).
	helpers.it("a failed download reaches the window as a localized sentence, its cause in the log", function()
		with_window(function(onboarding, calls, window)
			local download = Scenario.advance_to_stage(onboarding, calls, "download")
			download:complete(22, "", "HTTP 404")
			helpers.assert_eq(window.events[#window.events], "error karabiner.download_window_failed",
				"the failure is shown, not a window left counting")
		end)
	end)
end)
