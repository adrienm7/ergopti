--- tests/unit/gestures/engine/actions/small/test_user_command_results.lua

--- ==============================================================================
--- MODULE: Results of the User Command and Path Actions
--- DESCRIPTION:
--- What a user sees and a log reader finds after run_command and open_path: how
--- each is started, what each outcome of its process says, and where the output
--- of a command goes. The command and the path themselves never reach the log.
--- ==============================================================================

local helpers = require("tests.helpers")

local OWNED = {
	"gestures.engine.user_actions", "core.logger.engine.logger", "core.i18n.engine.i18n",
	"core.ui.engine.notifications", "core.timing.engine.timings", "gestures.engine.actions_aux_owner",
	"core.fs.adapters.file_system", "clipboard.adapters.clipboard", "platform.input.synthetic_input",
}
local TIMEOUT_SEC, MAX_BYTES = 12, 345
local LEVELS = { "debug", "trace", "done", "info", "start", "success", "warn", "error" }

--- @param world table
local function install(world)
	local logger = helpers.make_logger_stub()
	for _, level in ipairs(LEVELS) do
		logger[level] = function(tag, format, ...)
			world.logs[#world.logs + 1] = { level = level, tag = tag, text = string.format(format, ...) }
		end
	end
	package.loaded["core.logger.engine.logger"] = logger
	package.loaded["core.i18n.engine.i18n"] = { format = function(key, ...)
		return table.concat({ key, ... }, "|")
	end }
	package.loaded["core.ui.engine.notifications"] = { notify = function(text, _, kind)
		world.notices[#world.notices + 1] = text
		world.kind = kind
		return world.notice_shown, "the banner is off"
	end }
	package.loaded["core.timing.engine.timings"] = {
		sec = function(section, name) return section .. "." .. name == "gestures.run_command_timeout_ms" and TIMEOUT_SEC or nil end,
		count = function(section, name) return section .. "." .. name == "limits.user_action_output_bytes" and MAX_BYTES or nil end,
	}
	package.loaded["gestures.engine.actions_aux_owner"] = {
		run_private = function(executable, args, label, callback, parent, deadline, max_bytes)
			world.run = { executable = executable, args = args, label = label, parent = parent,
				deadline = deadline, max_bytes = max_bytes }
			world.finish = callback
			return world.started
		end,
	}
	package.loaded["core.fs.adapters.file_system"] = { path_status = function() return world.status, world.detail end }
	package.loaded["clipboard.adapters.clipboard"] = { write = function(text)
		world.copied = text
		return world.written
	end }
	package.loaded["platform.input.synthetic_input"] = { emit_key_strokes = function(text)
		if world.emitted == "raise" then error("the keyboard is locked") end
		world.typed = text
		return world.emitted
	end }
end

--- Declares one test over fresh user actions.
--- @param name string
--- @param body function fn(world); world.user is the module under test.
local function it(name, body)
	helpers.it(name, function()
		helpers.with_fresh_modules(OWNED, function()
			local world = { logs = {}, notices = {}, started = true, status = "present", written = true,
				emitted = true, notice_shown = true }
			--- @return boolean Whether one line of that level names every text.
			function world.logged(level, ...)
				for _, line in ipairs(world.logs) do
					local all = line.level == level and line.tag == "gestures.user_actions"
					for _, text in ipairs({ ... }) do all = all and line.text:find(text, 1, true) ~= nil end
					if all then return true end
				end
				return false
			end
			--- @return integer Lines of that level.
			function world.count(level)
				local count = 0
				for _, line in ipairs(world.logs) do if line.level == level then count = count + 1 end end
				return count
			end
			function world.clear() world.logs, world.notices = {}, {} end
			install(world)
			world.user = require("gestures.engine.user_actions")
			body(world)
		end)
	end)
end

local HIDDEN = { command = "date", mode = "hidden", output = "none" }
local TERMINAL = { command = "it's s3cr3t", mode = "terminal", output = "none" }

-- Each action: how it starts, and what a refused or failed run tells the user.
local ACTIONS = {
	{ name = "a hidden command", start = function(world) return world.user.run_command(HIDDEN, "gestures", 5) end,
		run = { executable = "/bin/sh", args = { "-c", "date" }, label = "run_command" } },
	{ name = "a Terminal command", start = function(world) return world.user.run_command(TERMINAL, "gestures", 5) end,
		run = { executable = "/usr/bin/osascript", label = "run_command terminal", args = {
			"-e", "on run argv", "-e", 'tell application "Terminal"', "-e", "activate",
			"-e", "do script (item 1 of argv)", "-e", "end tell", "-e", "end run",
			"/bin/sh -c 'it'\\''s s3cr3t'" } },
		refused = "user_actions.terminal_unavailable", codes = true },
	{ name = "a path", start = function(world) return world.user.open_path({ path = "/Users/me/s3cr3t" }, "gestures") end,
		run = { executable = "/usr/bin/open", args = { "/Users/me/s3cr3t" }, label = "open_path" },
		refused = "user_actions.path_open_failed|/Users/me/s3cr3t" },
}

helpers.describe("each action starts one bounded process of its parent", function()
	for _, action in ipairs(ACTIONS) do
		it(action.name .. " is announced and started", function(world)
			helpers.assert_eq(action.start(world), true)
			helpers.assert_eq(world.run, { executable = action.run.executable, args = action.run.args,
				label = action.run.label, parent = "gestures", deadline = TIMEOUT_SEC, max_bytes = MAX_BYTES })
			helpers.assert_eq(#world.logs, 1)
			helpers.assert_eq(world.count("start"), 1)
			helpers.assert_eq(world.notices, {})
		end)

		it(action.name .. " that cannot start answers so in the log", function(world)
			world.started = false
			helpers.assert_eq(action.start(world), false)
			helpers.assert_true(world.logged("error", "could not start"))
		end)

		it(action.name .. " that ends well says only that", function(world)
			action.start(world)
			world.clear()
			world.finish({ code = 0, stdout = "", stderr = "", overflow = false })
			helpers.assert_eq(world.count("success"), 1)
			helpers.assert_eq(#world.logs, 1)
			helpers.assert_eq(world.notices, {})
		end)
	end

	for index = 2, 3 do
		local action = ACTIONS[index]
		it(action.name .. " refused by the system is reported and noticed", function(world)
			for _, case in ipairs({ { false, "timeout" }, { nil, "timeout" }, { { code = 1 }, "code 1" },
				{ { code = -1 }, "code -1" }, { { code = 0, overflow = true }, "code 0" } }) do
				action.start(world)
				world.clear()
				world.finish(case[1])
				helpers.assert_eq(world.notices, { action.refused })
				helpers.assert_eq(world.kind, "error")
				helpers.assert_eq(world.count("success"), 0)
				helpers.assert_true(world.logged("error", "refused", action.codes and case[2] or "open_path"))
				helpers.assert_eq(world.logged("error", "s3cr3t"), false)
			end
		end)
	end
end)

helpers.describe("the end of a hidden command is told to the user", function()
	it("each failure by its own notice", function(world)
		for _, case in ipairs({
			{ result = false, notice = "user_actions.command_timeout|12", log = "12 seconds" },
			{ result = nil, notice = "user_actions.command_timeout|12", log = "12 seconds" },
			{ result = { code = 0, overflow = true }, notice = "user_actions.command_output_too_large|345", log = "345 bytes" },
			{ result = { code = 3, stderr = "no such host\nmore" },
				notice = "user_actions.command_failed_detail|3|no such host", log = "code 3" },
			{ result = { code = 1, stderr = "" }, notice = "user_actions.command_failed|1", log = "code 1" },
			{ result = { stderr = "" }, notice = "user_actions.command_not_started", log = "code nil" },
		}) do
			world.user.run_command({ command = "date", mode = "hidden", output = "copy" }, "gestures", 5)
			world.clear()
			world.finish(case.result)
			helpers.assert_eq(world.notices, { case.notice })
			helpers.assert_eq(#world.logs, 1)
			helpers.assert_true(world.logged("error", case.log), case.log)
			helpers.assert_eq(world.copied, nil, "a failed command delivers nothing")
		end
	end)

	it("a success delivers its output, named in the log when it cannot", function(world)
		world.user.run_command({ command = "date", mode = "hidden", output = "copy" }, "gestures", 5)
		world.finish({ code = 0, stdout = "\n" })
		helpers.assert_true(world.logged("success", "code 0"))
		helpers.assert_true(world.logged("warn", "The command of a run_command binding printed no text to copy"))
	end)
end)

helpers.describe("the output of a command goes where it was asked", function()
	it("nowhere, even without a text", function(world)
		helpers.assert_eq(world.user.deliver_output("text", "none", 5, "Label"), true)
		helpers.assert_eq(world.user.deliver_output(nil, "none", 5, "Label"), true)
		helpers.assert_eq({ world.copied, world.typed }, {})
		helpers.assert_eq(world.logs, {})
	end)

	it("to the clipboard or the keyboard, without its last line breaks", function(world)
		helpers.assert_eq(world.user.deliver_output("a\nb\r\n\n", "copy", 1, "Label"), true)
		helpers.assert_eq(world.copied, "a\nb", "the typing limit does not bind the clipboard")
		helpers.assert_eq(world.typed, nil)
		world.copied = nil
		helpers.assert_eq(world.user.deliver_output("abc\n", "type", 3, "Label"), true)
		helpers.assert_eq(world.typed, "abc")
		helpers.assert_eq(world.copied, nil)
		helpers.assert_eq(world.user.deliver_output(42, "type", 3, "Label"), true)
		helpers.assert_eq(world.typed, "42")
		helpers.assert_eq(world.logs, {})
		helpers.assert_eq(world.notices, {})
	end)

	it("nowhere when there is nothing to deliver", function(world)
		for _, text in ipairs({ "", "\n", "\r\n\r\n", false }) do
			world.clear()
			helpers.assert_eq(world.user.deliver_output(text, "type", 5, "Label"), false)
			helpers.assert_true(world.logged("warn", "Label", "no text", "type"))
		end
		helpers.assert_eq(world.user.deliver_output(nil, "copy", 5, "Label"), false)
		helpers.assert_eq({ world.copied, world.typed }, {})
		helpers.assert_eq(world.notices, {})
	end)

	it("nowhere when it is no text, or too long to type", function(world)
		helpers.assert_eq(world.user.deliver_output("ok\255", "copy", 5, "Label"), false)
		helpers.assert_true(world.logged("error", "Label", "not UTF-8", "copy"))
		helpers.assert_eq(world.notices, { "user_actions.output_not_text" })
		world.clear()
		helpers.assert_eq(world.user.deliver_output("abcd", "type", 3, "Label"), false)
		helpers.assert_true(world.logged("warn", "Label", "4 characters", "3 typed"))
		helpers.assert_eq(world.notices, { "user_actions.output_too_long_to_type|3" })
		helpers.assert_eq({ world.copied, world.typed }, {})
	end)

	it("and a refused delivery is reported", function(world)
		for _, answer in ipairs({ false, 1 }) do
			world.clear()
			world.written, world.emitted = answer, answer
			helpers.assert_eq(world.user.deliver_output("text", "copy", 5, "Label"), false)
			helpers.assert_true(world.logged("error", "Label", "could not be copied"))
			helpers.assert_eq(world.user.deliver_output("text", "type", 5, "Label"), false)
			helpers.assert_true(world.logged("error", "Label", "could not be typed", tostring(answer)))
			helpers.assert_eq(#world.logs, 2)
		end
		world.clear()
		world.emitted = "raise"
		helpers.assert_eq(world.user.deliver_output("text", "type", 5, "Label"), false)
		helpers.assert_true(world.logged("error", "Label", "the keyboard is locked"))
	end)
end)

helpers.describe("a notice and a path that cannot be used are reported", function()
	it("a notice the system refuses is a warning naming it", function(world)
		world.user.notify("user_actions.probe", "a", "b")
		helpers.assert_eq(world.notices, { "user_actions.probe|a|b" })
		helpers.assert_eq(world.logs, {})
		for _, answer in ipairs({ false, 1 }) do
			world.clear()
			world.notice_shown = answer
			world.user.notify("user_actions.probe")
			helpers.assert_true(world.logged("warn", "user_actions.probe", "the banner is off"))
		end
	end)

	it("a stored path that is gone or unreadable is refused by its reason", function(world)
		for _, case in ipairs({ { "absent", nil, "absent (missing)" }, { "absent", "ignored", "absent (missing)" },
			{ "error", "permission denied", "error (permission denied)" } }) do
			world.clear()
			world.status, world.detail = case[1], case[2]
			helpers.assert_eq(world.user.open_path({ path = "/Users/me/Docs" }, "gestures"), false)
			helpers.assert_eq(world.run, nil)
			helpers.assert_eq(#world.logs, 1)
			helpers.assert_true(world.logged("warn", "open_path", case[3]))
			helpers.assert_eq(world.notices, { "user_actions.path_missing|/Users/me/Docs" })
		end
	end)
end)
