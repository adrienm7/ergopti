--- tests/unit/gestures/engine/actions/test_user_actions_settlement.lua

--- ==============================================================================
--- MODULE: Pausing, stopping and settling user commands (Linux)
--- DESCRIPTION:
--- Who is told when the running commands settle, what stopping leaves behind,
--- and what an output of "none" or a placeholder at the start of a notice does.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.gestures.engine.actions.user_actions_world")

local with_world, logged = World.with, World.logged

local HIDDEN = { command = "true", mode = "hidden", output = "none" }

helpers.describe("user commands: settlement waiters", function()
	helpers.it("logs nothing for a listener that succeeds", function()
		with_world(function(User, world)
			User.when_settled(function() end)
			User.run_command(HIDDEN, 5)
			User.when_settled(function() end)
			world.async[1].callback({ ok = true })
			helpers.assert_true(not logged(world, "settlement listener failed"))
		end)
	end)

	helpers.it("tells the waiters when a refused command's cleanup settles", function()
		with_world(function(User)
			local settle
			package.loaded["core.process.adapters.shell_runner"].run_async = function()
				return nil, "refused", { cancel = function() return false end,
					on_settled = function(listener) settle = listener; return true end }
			end
			User.run_command(HIDDEN, 5)
			local calls = 0
			User.when_settled(function() calls = calls + 1 end)
			settle()
			helpers.assert_eq(calls, 1)
		end)
	end)

	helpers.it("tells the waiters when stopping ends the last command", function()
		with_world(function(User)
			User.run_command(HIDDEN, 5)
			local calls = 0
			User.when_settled(function() calls = calls + 1 end)
			helpers.assert_eq(User.stop(), true)
			helpers.assert_eq(calls, 1)
		end)
	end)

	helpers.it("answers not settled when a waiter starts another command", function()
		with_world(function(User)
			User.run_command(HIDDEN, 5)
			User.when_settled(function() User.run_command(HIDDEN, 5) end)
			helpers.assert_eq(User.stop(), false)
			helpers.assert_eq(User.busy(), true)
		end)
	end)

	helpers.it("answers not settled when a cancel is refused, even for a child gone meanwhile", function()
		with_world(function(User, world)
			User.run_command(HIDDEN, 5)
			local handle = world.async[1]
			handle.cancel = function() handle.settle(); return false end
			helpers.assert_eq(User.stop(), false)
			helpers.assert_eq(User.busy(), false)
		end)
	end)

	helpers.it("keeps the running commands when actions are not paused", function()
		with_world(function(User, world)
			User.run_command(HIDDEN, 5)
			helpers.assert_eq(User.set_paused(false), true)
			helpers.assert_eq(User.busy(), true)
			helpers.assert_true(not world.async[1].cancelled)
		end)
	end)
end)

helpers.describe("user commands: outputs and notices", function()
	helpers.it("needs no text destination for an output it does not type", function()
		with_world(function(User, world)
			world.destination = nil
			helpers.assert_eq(User.run_command(HIDDEN, 5), true)
			world.async[1].callback({ ok = true, code = 0, stdout = "text" })
			helpers.assert_eq(#world.typed + #world.clipboard, 0)
			helpers.assert_eq(User.deliver_output("x", "none", 5), true)
			helpers.assert_eq(#world.typed, 0)
		end)
	end)

	helpers.it("fills a placeholder at the very start of a text", function()
		with_world(function(User, world)
			package.loaded["core.i18n.engine.i18n"].get = function() return "{1} failed" end
			User.notify("k", "cp")
			helpers.assert_eq(world.notices, { "cp failed" })
		end)
	end)

	helpers.it("tells the timeout it runs with, in seconds", function()
		with_world(function(User, world)
			User.COMMAND_TIMEOUT_MS = 5000000
			User.run_command(HIDDEN, 5)
			world.async[1].callback({ timed_out = true })
			helpers.assert_eq(world.notices, { "user_actions.command_timeout|5000|{2}" })
		end)
	end)

	helpers.it("logs under the module's own tag", function()
		with_world(function(User)
			local tag
			package.loaded["core.logger.engine.shim"].warn = function(name) tag = name end
			User.set_paused(true)
			User.run_command(HIDDEN, 5)
			helpers.assert_eq(tag, "gestures.engine.user_actions")
		end)
	end)
end)
