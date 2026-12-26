--- tests/unit/gestures/engine/actions/test_user_actions_limits.lua

--- ==============================================================================
--- MODULE: run_command and open_path, refusals and limits (Linux)
--- DESCRIPTION:
--- What a user action tells the user and the log when its output cannot be
--- delivered, its command fails or cannot start, its terminal or opener is
--- missing, and how pausing and settlement treat commands still running.
--- ==============================================================================

local helpers = require("tests.helpers")

-- The modules each fixture loads fresh, and the owners it replaces.
local OWNED = {
	"gestures.engine.user_actions", "core.logger.engine.shim", "core.i18n.engine.i18n",
	"core.process.adapters.shell_runner", "platform.focus.application_notifier",
	"clipboard.adapters.clipboard", "core.fs.adapters.file_system", "shortcuts.engine.manager",
}

--- @param world table
--- @return table shell A recording shell runner.
local function fake_shell(world)
	return {
		quote = require("core.text.engine.utils_core").shell_quote,
		has_command = function(binary) return world.installed[binary] == true end,
		run = function(line) world.shell[#world.shell + 1] = line; return world.shell_ok end,
		run_async = function(executable, args, options, callback)
			local handle = { executable = executable, args = args, callback = callback, listeners = {} }
			function handle.on_settled(listener) handle.listeners[#handle.listeners + 1] = listener; return true end
			function handle.settle() for _, listener in ipairs(handle.listeners) do listener() end end
			function handle.cancel() handle.cancelled = true; return true end
			world.async[#world.async + 1] = handle
			return handle
		end,
	}
end

--- Runs body with every owner of the user actions recorded.
--- @param body function fn(User, world)
local function with_world(body)
	local saved, getenv = {}, os.getenv
	for index, name in ipairs(OWNED) do saved[index] = package.loaded[name] end
	local ok, err = pcall(function()
		local world = { logs = {}, notices = {}, async = {}, shell = {}, clipboard = {}, typed = {},
			installed = {}, present = {}, shell_ok = true, shown = true, copied = true, inserted = true,
			current = true, template = "|{1}|{2}" }
		local logger = helpers.make_logger_stub()
		for _, level in ipairs({ "warn", "error", "info" }) do
			logger[level] = function(_, fmt, ...)
				world.logs[#world.logs + 1] = level .. " " .. string.format(tostring(fmt), ...)
			end
		end
		package.loaded["core.logger.engine.shim"] = logger
		package.loaded["core.i18n.engine.i18n"] = { get = function(key) return key .. world.template end }
		package.loaded["platform.focus.application_notifier"] = { send = function(text, options)
			world.notices[#world.notices + 1] = text
			world.options = options
			return world.shown
		end }
		package.loaded["clipboard.adapters.clipboard"] = { write = function(text)
			world.clipboard[#world.clipboard + 1] = text
			return world.copied
		end }
		world.destination = { current = function() return world.current end }
		package.loaded["shortcuts.engine.manager"] = {
			capture_text_destination = function() return world.destination end,
			insert_text = function(text) world.typed[#world.typed + 1] = text; return world.inserted end,
		}
		package.loaded["core.fs.adapters.file_system"] = { exists = function(path) return world.present[path] == true end }
		package.loaded["core.process.adapters.shell_runner"] = fake_shell(world)
		package.loaded["gestures.engine.user_actions"] = nil
		os.getenv = function(name)
			if name == "TERMINAL" then return world.terminal end
			return getenv(name)
		end
		body(require("gestures.engine.user_actions"), world)
	end)
	os.getenv = getenv
	for index, name in ipairs(OWNED) do package.loaded[name] = saved[index] end
	if not ok then error(err, 0) end
end

--- @param output string|nil
--- @return table fields
local function hidden(output)
	return { command = "true", mode = "hidden", output = output or "none" }
end

--- @param world table
--- @param text string
--- @return boolean
local function logged(world, text)
	return table.concat(world.logs, "\n"):find(text, 1, true) ~= nil
end

helpers.describe("user action notices", function()
	helpers.it("fills the placeholders in order, keeping a percent sign as typed", function()
		with_world(function(User, world)
			world.template = " a {1} b {2} c"
			User.notify("k", "50%s", 7)
			helpers.assert_eq(world.notices, { "k a 50%s b 7 c" })
			helpers.assert_eq(world.options, { level = "error", private = true })
			world.template = " no placeholder"
			User.notify("k", "x")
			helpers.assert_eq(world.notices[2], "k no placeholder")
			helpers.assert_eq(world.logs, {})
		end)
	end)

	helpers.it("logs a notice that could not be shown", function()
		with_world(function(User, world)
			world.shown = false
			User.notify("k.one")
			helpers.assert_true(logged(world, "warn Notice 'k.one' could not be shown."))
			package.loaded["platform.focus.application_notifier"] = {}
			User.notify("k.two")
			helpers.assert_true(logged(world, "k.two"))
		end)
	end)
end)

helpers.describe("run_command output delivery", function()
	helpers.it("does nothing for no output, and keeps inner line breaks", function()
		with_world(function(User, world)
			helpers.assert_eq(User.deliver_output("x", "none", 5), true)
			helpers.assert_eq(User.deliver_output("a\r\nb\r\n\n", "copy", 5), true)
			helpers.assert_eq(world.clipboard, { "a\r\nb" })
		end)
	end)

	helpers.it("says when there is nothing to deliver or it is not text", function()
		with_world(function(User, world)
			helpers.assert_eq(User.deliver_output("\r\n", "copy", 5), false)
			helpers.assert_eq(User.deliver_output(nil, "type", 5), false)
			helpers.assert_true(logged(world, "warn The command of a run_command binding printed no text to copy."))
			helpers.assert_eq(User.deliver_output("\255", "copy", 5), false)
			helpers.assert_eq(world.notices, { "user_actions.output_not_text|{1}|{2}" })
			helpers.assert_true(logged(world, "not UTF-8"))
			helpers.assert_eq(#world.clipboard + #world.typed, 0)
		end)
	end)

	helpers.it("reports a clipboard or a typing that refused", function()
		with_world(function(User, world)
			helpers.assert_eq(User.deliver_output("a", "copy", 5), true)
			helpers.assert_eq(User.deliver_output("a", "type", 5), true)
			helpers.assert_eq(world.logs, {})
			world.copied, world.inserted = false, false
			helpers.assert_eq(User.deliver_output("a", "copy", 5), false)
			helpers.assert_true(logged(world, "could not be copied"))
			helpers.assert_eq(User.deliver_output("a", "type", 5), false)
			helpers.assert_true(logged(world, "could not be typed"))
		end)
	end)

	helpers.it("types only while the original destination is current", function()
		with_world(function(User, world)
			local destination = { current = function() return true end }
			helpers.assert_eq(User.deliver_output("a", "type", 5, destination), true)
			destination.current = function() return false end
			helpers.assert_eq(User.deliver_output("b", "type", 5, destination), false)
			destination.current = function() error("gone") end
			helpers.assert_eq(User.deliver_output("c", "type", 5, destination), false)
			helpers.assert_eq(world.typed, { "a" })
			helpers.assert_true(logged(world, "original destination changed"))
		end)
	end)

	helpers.it("counts characters, not bytes, against the typed limit", function()
		with_world(function(User, world)
			helpers.assert_eq(User.deliver_output("\195\169\195\169", "type", 2), true)
			helpers.assert_eq(User.deliver_output("abc", "type", 2), false)
			helpers.assert_true(logged(world, "warn A run_command output of 3 characters is more than the 2 typed."))
			helpers.assert_eq(world.notices, { "user_actions.output_too_long_to_type|2|{2}" })
		end)
	end)
end)

helpers.describe("run_command failures", function()
	helpers.it("tells the timeout in seconds, the overflow and the exit code", function()
		with_world(function(User, world)
			local Timings = require("core.timing.engine.timings")
			for index, answer in ipairs({
				{ timed_out = true },
				{ overflow = true },
				{ ok = false, code = 3, stderr = "boom\n" },
			}) do
				User.run_command(hidden("copy"), 5)
				world.async[index].callback(answer)
			end
			local seconds = string.format("%.0f", Timings.ms("gestures", "run_command_timeout_ms") / 1000)
			local bytes = tostring(Timings.count("limits", "user_action_output_bytes"))
			helpers.assert_eq(world.notices, {
				"user_actions.command_timeout|" .. seconds .. "|{2}",
				"user_actions.command_output_too_large|" .. bytes .. "|{2}",
				"user_actions.command_failed_detail|3|boom",
			})
			helpers.assert_true(logged(world, "was stopped after " .. Timings.ms("gestures", "run_command_timeout_ms")))
			helpers.assert_true(logged(world, "failed (3)"))
			helpers.assert_eq(#world.clipboard, 0)
		end)
	end)

	helpers.it("logs success and the error of a command without exit code", function()
		with_world(function(User, world)
			User.run_command(hidden(), 5)
			world.async[1].callback({ ok = true, code = 0, stdout = "" })
			helpers.assert_true(logged(world, "info The command of a run_command binding exited with code 0."))
			helpers.assert_true(logged(world, "info Started the command of a run_command binding."))
			User.run_command(hidden(), 5)
			world.async[2].callback({ ok = false, error = "feed_failed" })
			helpers.assert_true(logged(world, "failed (feed_failed)"))
		end)
	end)

	helpers.it("logs the reason a command could not start", function()
		with_world(function(User, world)
			package.loaded["core.process.adapters.shell_runner"].run_async = function() return nil, "no pipe" end
			helpers.assert_eq(User.run_command(hidden(), 5), false)
			helpers.assert_true(logged(world, "error The command of a run_command binding could not start: no pipe."))
			helpers.assert_eq(User.busy(), false)
		end)
	end)

	helpers.it("refuses to type when paused while retaining the destination, or without one", function()
		with_world(function(User, world)
			package.loaded["shortcuts.engine.manager"].capture_text_destination = function()
				User.set_paused(true)
				return world.destination
			end
			helpers.assert_eq(User.run_command(hidden("type"), 5), false)
			User.set_paused(false)
			package.loaded["shortcuts.engine.manager"].capture_text_destination = function() return nil end
			helpers.assert_eq(User.run_command(hidden("type"), 5), false)
			helpers.assert_eq(#world.async, 0)
			helpers.assert_true(logged(world, "no retained text destination"))
		end)
	end)

	helpers.it("refuses a command while paused and admits it again after", function()
		with_world(function(User, world)
			helpers.assert_eq(User.set_paused(true), true)
			helpers.assert_eq(User.run_command({ command = "x", mode = "terminal", output = "none" }, 5), false)
			helpers.assert_true(logged(world, "the actions are paused"))
			helpers.assert_eq(User.set_paused("yes"), true)
			helpers.assert_eq(User.run_command(hidden(), 5), true)
			helpers.assert_eq(User.set_paused(false), true)
		end)
	end)

	helpers.it("types the output into the destination kept at the start", function()
		with_world(function(User, world)
			User.run_command(hidden("type"), 5)
			world.current = false
			world.async[1].callback({ ok = true, code = 0, stdout = "a" })
			helpers.assert_eq(#world.typed, 0)
		end)
	end)
end)

helpers.describe("commands still running", function()
	helpers.it("notifies each waiter once, when the last command settles", function()
		with_world(function(User, world)
			local calls = 0
			helpers.assert_eq(User.when_settled("no"), false)
			helpers.assert_eq(User.when_settled(function() calls = calls + 1 end), true)
			helpers.assert_eq(calls, 1)
			User.run_command(hidden(), 5)
			User.run_command(hidden(), 5)
			helpers.assert_eq(User.when_settled(function() calls = calls + 1 end), true)
			helpers.assert_eq(User.when_settled(function() error("x") end), true)
			world.async[1].callback({ ok = true })
			helpers.assert_eq(calls, 1)
			world.async[2].callback({ ok = true })
			helpers.assert_eq(calls, 2)
			helpers.assert_true(logged(world, "error User command settlement listener failed."))
			User.run_command(hidden(), 5)
			world.async[3].callback({ ok = true })
			helpers.assert_eq(calls, 2)
		end)
	end)

	helpers.it("logs a failing listener when nothing runs", function()
		with_world(function(User, world)
			User.when_settled(function() error("x") end)
			helpers.assert_true(logged(world, "settlement listener failed"))
		end)
	end)

	helpers.it("releases a command that settles by itself", function()
		with_world(function(User, world)
			User.run_command(hidden(), 5)
			local calls = 0
			User.when_settled(function() calls = calls + 1 end)
			world.async[1].settle()
			helpers.assert_eq(User.busy(), false)
			helpers.assert_eq(calls, 1)
		end)
	end)

	helpers.it("keeps no owner for a command that finished while starting", function()
		with_world(function(User)
			package.loaded["core.process.adapters.shell_runner"].run_async = function(_, _, _, callback)
				callback({ ok = true, code = 0, stdout = "" })
				return { cancel = function() return false end }
			end
			helpers.assert_eq(User.run_command(hidden(), 5), true)
			helpers.assert_eq(User.busy(), false)
		end)
	end)

	helpers.it("stays busy on a cancel that fails or raises", function()
		with_world(function(User, world)
			User.run_command(hidden(), 5)
			world.async[1].cancel = function() error("x") end
			helpers.assert_eq(User.stop(), false)
			helpers.assert_eq(User.busy(), true)
			world.async[1].cancel = function() return "yes" end
			helpers.assert_eq(User.stop(), false)
			world.async[1].cancel = function() return true end
			helpers.assert_eq(User.stop(), true)
			helpers.assert_eq(User.busy(), false)
		end)
	end)
end)
