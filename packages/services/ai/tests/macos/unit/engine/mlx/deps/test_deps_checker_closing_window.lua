--- tests/unit/ai/engine/mlx/deps/test_deps_checker_closing_window.lua

--- ==============================================================================
--- MODULE: MLX Dependency Checker Closing Window
--- DESCRIPTION:
--- Ends a real sync through the real checker and states when its progress
--- window closes, when it must be left to another operation, and what a pause
--- between the two leaves for the resume.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.mlx_deps_world_fixture")

local waiter, finish_sync, assert_free = World.waiter, World.finish_sync, World.assert_free

-- constants.toml: tooltip.success_banner_autohide_ms.
local HIDE_SEC = 1.5

--- Ends a sync and returns the timer that closes its window.
--- @param world table
--- @param checker table
--- @param on_complete function|nil
--- @return table timer
local function closing(world, checker, on_complete)
	finish_sync(world, World.start(world, checker, on_complete))
	helpers.assert_eq(#world.running(HIDE_SEC), 1)
	world.clear()
	return world.running(HIDE_SEC)[1]
end

helpers.describe("The progress window after an MLX sync", function()
	helpers.it("closes after its delay and gives the window up", World.scoped(function(world, checker)
		local on_complete, verdicts = waiter()
		local timer = closing(world, checker, on_complete)
		helpers.assert_eq(verdicts, { true }, "the runtime is ready before its window closes")
		timer.fire()
		helpers.assert_eq(world.window.writes, { { "hide" } })
		world.clear()
		assert_free(world, checker)
		helpers.assert_eq(world.window.writes, {}, "a closed window belongs to nobody")
	end))

	helpers.it("stays when another operation took it over", World.scoped(function(world, checker)
		local timer = closing(world, checker)
		world.window.session = world.window.session + 1
		timer.fire()
		helpers.assert_eq(world.window.writes, {})
		helpers.assert_eq(world.logged("debug"),
			{ "Auto-hide skipped — the progress window now belongs to another operation." })
		world.window.session = world.window.session - 1
		assert_free(world, checker)
		helpers.assert_eq(world.window.writes, {}, "the claim ended with the takeover")
	end))

	helpers.it("closes even when its session cannot be read or its hide fails", World.scoped(function(world, checker)
		local timer = closing(world, checker)
		world.window.raises.session_id, world.window.raises.hide = true, true
		timer.fire()
		helpers.assert_eq(world.window.writes, { { "hide" } })
		assert_free(world, checker)
	end))

	helpers.it("closes a window whose session was unreadable when it opened", World.scoped(function(world, checker)
		local task = World.start(world, checker)
		world.window.raises.session_id = true
		task.emit("VENV_SYNC_RAN\n", "")
		world.window.raises.session_id = nil
		finish_sync(world, task)
		world.clear()
		world.running(HIDE_SEC)[1].fire()
		helpers.assert_eq(world.window.writes, { { "hide" } })
	end))

	helpers.it("names a superseded closing timer that will not stop", World.scoped(function(world, checker)
		local task = World.start(world, checker)
		task.emit("VENV_SYNC_RAN\n", "")
		world.window.on.set_progress = function(percent)
			if percent ~= 100 then return end
			world.timer_stop = false
			world.pause_after(1)
		end
		task.finish(0, "VENV_SYNC_RAN\n", "")
		helpers.assert_eq(#world.logged("error"), 1)
		helpers.assert_contains(world.logged("error")[1], "MLX bootstrap auto-hide rollback timer cancellation refused")
	end))

	helpers.it("closes without any query when the window names no session", World.scoped(
		function(world) world.no_session_support = true end,
		function(world, checker)
			closing(world, checker).fire()
			helpers.assert_eq(world.events, { "hide" })
		end))

end)

helpers.describe("A pause around the closing of the MLX window", function()
	for read, expected in ipairs({ { "session_id", rearmed = 1 }, { "hide", rearmed = 1 }, { "", rearmed = 0 } }) do
		helpers.it("closes in the resume when a pause lands after admission " .. read, World.scoped(function(world, checker)
			local timer = closing(world, checker)
			world.pause_after(read)
			timer.fire()
			helpers.assert_true(world.paused)
			helpers.assert_eq(world.since_pause(), expected[1])
			helpers.assert_true(world.resume())
			helpers.assert_eq(#world.running(HIDE_SEC), expected.rearmed)
		end))
	end

	helpers.it("closes nothing when the pause epoch moved before the timer fired", World.scoped(function(world, checker)
		local timer = closing(world, checker)
		world.epoch = world.epoch + 1
		timer.fire()
		helpers.assert_eq(world.events, {})
	end))

	for read = 1, 2 do
		helpers.it("closes in the next resume when a second pause follows admission " .. read,
			World.scoped(function(world, checker)
				closing(world, checker)
				world.pause()
				World.cut_resume(world, read)
				helpers.assert_eq(#world.running(HIDE_SEC), 0)
				world.resume()
				world.running(HIDE_SEC)[1].fire()
				helpers.assert_eq(world.window.writes, { { "hide" } })
				helpers.assert_eq(checker.get_state(), "ready")
			end))
	end

	helpers.it("arms no closing timer when a pause lands while it is admitted", World.scoped(function(world, checker)
		local task = World.start(world, checker)
		world.install_runtime()
		task.emit("VENV_SYNC_RAN\n", "")
		world.window.on.set_progress = function(percent)
			-- 100 % is the last write before the closing timer is armed.
			if percent == 100 then world.pause_after(1) end
		end
		task.finish(0, "VENV_SYNC_RAN\n", "")
		helpers.assert_true(world.paused)
		helpers.assert_eq(#world.running(HIDE_SEC), 0)
		helpers.assert_eq(checker.get_state(), "pending", "a superseded exit publishes no verdict")
	end))

	helpers.it("arms no closing timer after a pause that came first", World.scoped(function(world, checker)
		local task = World.start(world, checker)
		task.emit("VENV_SYNC_RAN\n", "")
		local armed = #world.timers
		world.window.on.set_progress = function(percent)
			if percent == 100 then world.pause() end
		end
		task.finish(0, "VENV_SYNC_RAN\n", "")
		helpers.assert_true(world.paused)
		helpers.assert_eq(#world.timers, armed, "not even a timer that is stopped at once")
	end))

	helpers.it("closes at once when its timer cannot start", World.scoped(function(world, checker)
		local task = World.start(world, checker)
		world.timer_start = false
		finish_sync(world, task)
		helpers.assert_contains(world.logged("error")[1], "MLX bootstrap auto-hide timer acquisition refused")
		helpers.assert_eq(world.window.writes[#world.window.writes], { "hide" })
		helpers.assert_eq(checker.get_state(), "ready")
		world.timer_start = nil
		assert_free(world, checker)
	end))

end)

helpers.describe("The waiters of an MLX sync a pause cut off", function()
	for _, takeover in ipairs({ false, true }) do
		helpers.it("delivers the waiters a pause cut off" .. (takeover and ", even under another operation" or ""),
			World.scoped(function(world, checker)
				local second, second_verdicts = waiter()
				local third, third_verdicts = waiter()
				local task = World.start(world, checker, function() world.pause() end)
				checker.check_and_install_deps(function(ok) second(ok); world.pause() end)
				checker.check_and_install_deps(third)
				finish_sync(world, task)
				helpers.assert_eq({ #second_verdicts, #third_verdicts }, { 0, 0 })
				if takeover then world.window.session = world.window.session + 1 end
				world.resume()
				world.running(HIDE_SEC)[1].fire()
				helpers.assert_eq(second_verdicts, { true })
				helpers.assert_eq(third_verdicts, {}, "the second pause cut the third waiter off again")
				world.resume()
				world.running(HIDE_SEC)[1].fire()
				helpers.assert_eq({ second_verdicts, third_verdicts }, { { true }, { true } })
				world.resume()
				helpers.assert_eq(#world.running(HIDE_SEC), 0)
				assert_free(world, checker)
			end))
	end
end)
