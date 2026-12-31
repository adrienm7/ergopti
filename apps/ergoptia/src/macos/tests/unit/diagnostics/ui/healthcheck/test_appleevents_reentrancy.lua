--- tests/unit/diagnostics/ui/healthcheck/test_appleevents_reentrancy.lua

--- ==============================================================================
--- MODULE: AppleEvent Diagnostic Reentrancy (macOS)
--- DESCRIPTION:
--- Nothing is answered while the probe is still being built, a deadline that
--- fires while armed starts no process, a reply delivered during the spawn is
--- kept and one that arrives at the deadline is a timeout.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.diagnostics.appleevents_world")

local case, OK_LINE = World.case, World.OK_LINE

helpers.describe("healthcheck AppleEvent diagnostic: reentrancy", function()
	case("answers a cancel made during registration only once built", {}, function(probe, world)
		local asked
		probe.body({ timeout_ms = 10000 })(function(result) world.replies[#world.replies + 1] = result end,
			function(cancel)
				asked = { cancel(), #world.replies }
			end, 0)
		helpers.assert_eq(asked, { "pending", 0 })
		helpers.assert_eq(world.replies[1].state, "cancelled")
		helpers.assert_eq(world.replies[1].cleanup, "settled")
	end)

	case("starts no process when the deadline fires while it is armed",
		{ after_hook = function(world) world.timers[#world.timers].callback() end }, function(_, world)
		world.start()
		helpers.assert_eq(#world.tasks, 0)
		helpers.assert_eq(world.replies[1].state, "timeout")
	end)

	case("keeps a reply delivered while the process is spawned", {}, function(_, world)
		local runner = package.loaded["core.process.adapters.shell_runner"]
		local spawn = runner.spawn
		runner.spawn = function(executable, args, completed)
			local task = spawn(executable, args, completed)
			world.tasks[1].settled = true
			completed(0, OK_LINE, "")
			return task
		end
		world.start()
		helpers.assert_eq({ world.replies[1].state, world.replies[1].detail }, { "ok", "nonce_acknowledged" })
	end)

	case("counts a refusal that arrives at the deadline as a timeout", {}, function(_, world)
		world.start()
		world.now = 10000
		world.complete(0, "ERR:-1743\n", "")
		helpers.assert_eq({ world.replies[1].state, world.replies[1].detail }, { "timeout", "deadline_expired" })
	end)

	case("retires an expired probe whose late reply is its only notice", {}, function(probe, world)
		world.start()
		world.now = 10000
		world.timers[1].callback()
		helpers.assert_eq({ world.replies[1].state, world.replies[1].cleanup }, { "timeout", "pending" })
		helpers.assert_eq(probe.active_count(), 1)
		local task = world.tasks[1]
		task.settled = true
		task.completed(0, OK_LINE, "")
		helpers.assert_eq({ world.replies[1].state, world.replies[1].cleanup }, { "timeout", "settled" })
		helpers.assert_eq(probe.active_count(), 0, "the next probe is not refused as busy")
	end)

	case("retires a reply whose settlement notice never comes", {}, function(_, world)
		world.start()
		local task = world.tasks[1]
		task.settled = true
		task.completed(0, OK_LINE, "")
		helpers.assert_eq(world.replies[1].cleanup, "settled")
	end)
end)
