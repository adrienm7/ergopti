--- tests/unit/keyboard/engine/onboarding_steps/test_onboarding_download_window.lua

--- ==============================================================================
--- MODULE: Karabiner Download Window
--- DESCRIPTION:
--- Pins what keyboard/engine/runtime/onboarding.lua writes to the shared
--- download window while curl fills the partial file, how it ends, and that a
--- window another download took is left alone.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.keyboard.engine.onboarding_steps.karabiner_onboarding_world")

local PARTIAL = World.CACHE_PATH .. ".ID-1.part"

--- Runs a scenario with the real download window port over a recording window.
--- @param show function|nil Replaces the window's show().
--- @param run function fn(world, window), where window.tick() is one poll.
local function with_window(show, run)
	World.run({ real_progress = true }, function(world)
		local window = { events = {}, session = 1, status = "absent" }
		local function record(name)
			return function(...)
				local parts = { name }
				for _, value in ipairs({ ... }) do parts[#parts + 1] = tostring(value) end
				window.events[#window.events + 1] = table.concat(parts, " ")
			end
		end
		package.loaded["updater.ui.download_window"] = {
			show = show or function(options) record("show")(options.kind); return true end,
			session_id = function() return window.session end,
			transfer = record("transfer"),
			set_step = record("step"),
			set_progress = record("progress"),
			complete = record("complete"),
			set_error = record("error"),
			hide = record("hide"),
		}
		package.loaded["core.timing.engine.timings"] = {
			sec = function(section, key) return section == "ui" and key == "download_progress_frame_ms" and 0.25 or nil end,
		}
		require("core.fs.adapters.file_system").path_status = function(path)
			window.asked = path
			return window.status, window.attributes
		end
		local scheduler = require("core.events.timer_scheduler")
		local cancel = scheduler.cancel
		window.cancels = 0
		scheduler.cancel = function(handle)
			window.cancels = window.cancels + 1
			return cancel(handle)
		end
		window.tick = function() world.calls.timers[1].callback() end
		run(world, window)
	end)
end

--- The events after the window opened on an empty transfer.
--- @param window table Recording window.
--- @return table events
local function after_opening(window)
	helpers.assert_eq({ window.events[1], window.events[2] }, { "show karabiner_install", "transfer 0 4000" })
	return table.move(window.events, 3, #window.events, 1, {})
end

helpers.describe("karabiner download window: progress", function()
	helpers.it("follows the size of the partial file curl writes", function()
		with_window(nil, function(world, window)
			World.advance(world, "download")
			helpers.assert_eq(world.calls.timers[1].delay, 0.25)
			for _, case in ipairs({ { "absent", { size = 5 } }, { "present", nil }, { "present", { size = "5" } } }) do
				window.status, window.attributes = case[1], case[2]
				window.tick()
			end
			helpers.assert_eq(window.asked, PARTIAL)
			helpers.assert_eq(after_opening(window), {}, "a size it cannot read shows no count")
			window.status, window.attributes = "present", { size = 1500 }
			window.tick()
			window.attributes = { size = 9000 }
			window.tick()
			helpers.assert_eq(after_opening(window), { "transfer 1500 4000", "transfer 4000 4000" })
		end)
	end)

	helpers.it("fills the bar and names the preparation, then the success", function()
		with_window(nil, function(world, window)
			World.advance(world, "download")
			World.succeed(world, "download")
			helpers.assert_eq(after_opening(window), { "transfer 4000 4000", "step download_window.preparing" })
			helpers.assert_eq(window.cancels, 1, "the poll stops with the download")
			World.succeed(world, "checksum")
			helpers.assert_eq(after_opening(window), { "transfer 4000 4000", "step download_window.preparing",
				"progress 100", "step download_window.done_success", "complete true" })
			helpers.assert_eq(window.cancels, 1, "a stopped poll is not stopped again")
			helpers.assert_eq(World.level(world.lines, "error"), {})
		end)
	end)

	helpers.it("shows a localized failure and keeps its cause in the log", function()
		with_window(nil, function(world, window)
			World.advance(world, "download"):complete(22, "", "HTTP 404")
			helpers.assert_eq(after_opening(window), { "error karabiner.download_window_failed" })
			World.assert_logged(world, "error", "Karabiner-Elements download window failure: "
				.. "Download failed: curl rc=22 stderr=HTTP 404.")
			helpers.assert_eq(window.cancels, 1)
		end)
	end)
end)

helpers.describe("karabiner download window: ownership", function()
	helpers.it("downloads without a window that cannot open", function()
		for reason, show in pairs({
			["no screen"] = function() error("no screen", 0) end,
			["false"] = function() return false end,
		}) do
			with_window(show, function(world, window)
				World.advance(world, "mount")
				helpers.assert_eq(window.events, {})
				helpers.assert_eq(world.calls.timers, {})
				helpers.assert_eq(World.level(world.lines, "error"),
					{ "error|" .. World.TAG .. "|The Karabiner download window did not open: " .. reason .. "." })
			end)
		end
	end)

	helpers.it("leaves a window another download took", function()
		with_window(nil, function(world, window)
			World.advance(world, "download")
			window.session, window.status, window.attributes = 2, "present", { size = 100 }
			window.tick()
			World.succeed(world, "download")
			World.succeed(world, "checksum")
			helpers.assert_eq(after_opening(window), {})
			helpers.assert_eq(window.cancels, 1, "the poll still stops")
		end)
	end)

	helpers.it("closes its window when the install is stopped", function()
		with_window(nil, function(world, window)
			World.advance(world, "download")
			window.status, window.attributes = "present", { size = 100 }
			world.onboarding.stop()
			window.tick()
			helpers.assert_eq(after_opening(window), { "hide" })
			helpers.assert_eq(world.calls.timers[1].cancelled, true, "the poll stops with it")
		end)
	end)

	helpers.it("does not close another download's window when the install is stopped", function()
		with_window(nil, function(world, window)
			World.advance(world, "download")
			world.onboarding.stop()
			window.session = 2
			window.tick()
			helpers.assert_eq(after_opening(window), {})
			helpers.assert_eq(world.calls.timers[1].cancelled, true)
		end)
	end)

	helpers.it("logs a completion that raised instead of losing it", function()
		World.run({}, function(world)
			world.onboarding.open_download_progress = function()
				return { downloaded = function() error("window gone", 0) end, finished = function() end }
			end
			World.advance(world, "download")
			World.succeed(world, "download")
			World.assert_logged(world, "error", "download completion failed for installer epoch 1: window gone")
		end)
	end)
end)
