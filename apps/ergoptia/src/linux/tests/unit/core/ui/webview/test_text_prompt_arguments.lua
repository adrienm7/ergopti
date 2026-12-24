--- tests/unit/core/ui/webview/test_text_prompt_arguments.lua

--- ==============================================================================
--- MODULE: Text Prompt Arguments And Sequences
--- DESCRIPTION:
--- The whole command line of the blocking and the asynchronous entry dialog,
--- what is reported as a failure and how a prompt sequence ends. No dialog
--- starts.
--- ==============================================================================

local h = require("tests.helpers")
local Prompt = h.load_module("core.ui.ui.text_prompt")
local Shell = require("core.process.adapters.shell_runner")
local Modal = require("core.ui.ui.modal")
local NativeDialog = require("core.ui.ui.native_dialog")
local Logger = require("core.logger.engine.shim")
local Errors = require("diagnostics.engine.adapter_errors")
local WindowTitles = require("core.ui.engine.window_titles")

--- Runs a case with every dialog seam recorded.
--- @param script table { exec = checked shell answer, child = async result, refuse = boolean }
--- @param body function Receives the world.
local function with_dialog(script, body)
	local world = { commands = {}, started = {}, errors = 0 }
	local held = { Shell.exec_checked, Modal.run, NativeDialog.command, NativeDialog.argv, Logger.error }
	Shell.exec_checked = function(command)
		world.commands[#world.commands + 1] = command
		local answer = script.exec
		return answer[1], answer[2], answer[3], answer[4], answer[5]
	end
	Modal.run = function(fn)
		world.releases = (world.releases or 0) + 1
		return fn()
	end
	NativeDialog.command = function() return "HOST" end
	NativeDialog.argv = function() return "/lua", "/host" end
	Logger.error = function() world.errors = world.errors + 1 end
	Shell._set_async_runner(function(executable, args, options, callback)
		world.started[#world.started + 1] = { executable = executable, args = args, options = options,
			callback = callback }
		if script.refuse then return nil, "refused" end
		if script.child then callback(script.child) end
		return {}
	end)
	local ok, failure = pcall(body, world)
	Shell._reset_async_runner()
	Shell.exec_checked, Modal.run, NativeDialog.command, NativeDialog.argv, Logger.error =
		held[1], held[2], held[3], held[4], held[5]
	if not ok then error(failure, 0) end
end

local function title(text) return Shell.quote(WindowTitles.compose(text)) end

h.describe("blocking text prompt", function()
	h.it("quotes every value into the host's command", function()
		with_dialog({ exec = { true, "typed\n" } }, function(world)
			h.assert_eq(Prompt.ask("It's", "Key?", "a b", true, { "x y", "z" }), "typed")
			h.assert_eq(Prompt.ask("T", nil, nil, false, nil), "typed")
			h.assert_eq(Prompt.ask("T", "p", nil, nil, "not a list"), "typed")
			h.assert_eq(world.commands, {
				"HOST --entry --title=" .. title("It's") .. " --text='Key?' --entry-text='a b' --hide-text -- 'x y' 'z' 2>/dev/null",
				"HOST --entry --title=" .. title("T") .. " --text='' --entry-text='' -- 2>/dev/null",
				"HOST --entry --title=" .. title("T") .. " --text='p' --entry-text='' -- 2>/dev/null",
			})
		end)
	end)

	h.it("returns one value and reports only a failure that is no cancellation", function()
		with_dialog({ exec = { true, "a\r\n" } }, function(world)
			h.assert_eq({ n = select("#", Prompt.ask("T", "p")) }, { n = 1 }, "no substitution count")
			h.assert_eq(Prompt.ask("T", "p"), "a")
			h.assert_eq(world.releases, 2, "the keyboard is released for each blocking dialog")
		end)
		local cases = {
			{ { false, "", "cancel", Errors.COMMAND_EXITED_NONZERO, 1 }, 0 },
			{ { false, "", "two", Errors.COMMAND_EXITED_NONZERO, 2 }, 1 },
			{ { false, "", "other", "other_reason", 1 }, 1 },
		}
		for _, case in ipairs(cases) do
			with_dialog({ exec = case[1] }, function(world)
				h.assert_nil(Prompt.ask("T", "p"))
				h.assert_eq(world.errors, case[2], case[1][3])
			end)
		end
	end)
end)

h.describe("asynchronous text prompt arguments", function()
	h.it("passes each value as one argument, and the secret flag when asked", function()
		with_dialog({}, function(world)
			h.assert_eq(Prompt.ask_async("Caption", nil, nil, true, { 1, "two words" }, function() end), true)
			local child = world.started[1]
			h.assert_eq(child.executable, "/lua")
			h.assert_eq(child.args, { "/host", "--entry", "--title=" .. WindowTitles.compose("Caption"), "--text=",
				"--entry-text=", "--hide-text", "--", "1", "two words" })
			h.assert_eq(child.options, { timeout_ms = NativeDialog.UNATTENDED_DIALOG_TIMEOUT_MS })
			Prompt.ask_async("Caption", "q", 5, false, "not a list", function() end)
			h.assert_eq(world.started[2].args, { "/host", "--entry", "--title=" .. WindowTitles.compose("Caption"),
				"--text=q", "--entry-text=5", "--" })
		end)
	end)

	h.it("names the answer rule of the host, and refuses one that is no name", function()
		with_dialog({}, function(world)
			h.assert_eq(Prompt.ask_async("T", "p", "", false, nil, function() end, "symbol"), true)
			h.assert_eq(world.started[1].args[6], "--accept=symbol")
			local ok, failure = pcall(Prompt.ask_async, "T", "p", "", false, nil, function() end, 4)
			h.assert_eq(ok, false)
			h.assert_contains(tostring(failure), "accept must name a rule")
			h.assert_eq(#world.started, 1)
		end)
	end)

	h.it("needs a callback before anything opens", function()
		with_dialog({}, function(world)
			local ok, failure = pcall(Prompt.ask_async, "T", "p", "", false, nil, "no")
			h.assert_eq(ok, false)
			h.assert_contains(tostring(failure), "on_answer must be a function")
			h.assert_eq(#world.started, 0)
		end)
	end)

	h.it("answers the trimmed text, or nil, and reports only a real failure", function()
		local cases = {
			{ { ok = true, code = 0, stdout = " v \r\n" }, " v ", 0 },
			{ { ok = true, code = 0 }, "", 0 },
			{ { ok = false, code = 1, stdout = "x" }, nil, 0 },
			{ { ok = false, code = 69, stdout = "x" }, nil, 1 },
		}
		for index, case in ipairs(cases) do
			with_dialog({ child = case[1] }, function(world)
				local calls = {}
				Prompt.ask_async("T", "p", "", false, nil, function(...) calls[#calls + 1] = { select("#", ...), ... } end)
				h.assert_eq(calls, { { 1, case[2] } }, "case " .. index)
				h.assert_eq(world.errors, case[3], "case " .. index)
			end)
		end
	end)
end)

h.describe("prompt sequences", function()
	h.it("returns a finished sequence's result", function()
		h.assert_eq({ Prompt.run(function() return "done" end) }, { true, "done" })
		h.assert_eq({ Prompt.run(function() end) }, { true })
	end)

	h.it("reports a sequence that raises", function()
		with_dialog({}, function(world)
			local ok, failure = Prompt.run(function() error("broken", 0) end)
			h.assert_eq(ok, false)
			h.assert_eq(failure, "broken")
			h.assert_eq(world.errors, 1)
		end)
	end)

	h.it("needs a function and, to await, a sequence", function()
		with_dialog({}, function(world)
			local ok, failure = pcall(Prompt.run, "x")
			h.assert_eq(ok, false)
			h.assert_contains(tostring(failure), "fn must be a function")
			ok, failure = pcall(Prompt.await, "T", "p")
			h.assert_eq(ok, false)
			h.assert_contains(tostring(failure), "inside text_prompt.run")
			h.assert_eq(#world.started, 0)
		end)
	end)

	h.it("hands every value of an await to its dialog", function()
		with_dialog({}, function(world)
			Prompt.run(function() Prompt.await("Caption", "q", "i", true, { "c" }) end)
			h.assert_eq(world.started[1].args, { "/host", "--entry", "--title=" .. WindowTitles.compose("Caption"),
				"--text=q", "--entry-text=i", "--hide-text", "--", "c" })
		end)
	end)

	h.it("says that a sequence waits for its dialog", function()
		with_dialog({}, function()
			h.assert_eq({ Prompt.run(function() return Prompt.await("T", "p") end) }, { true, true })
		end)
	end)

	h.it("answers in the same call a dialog that answered at once", function()
		with_dialog({ child = { ok = true, code = 0, stdout = "now\n" } }, function(world)
			h.assert_eq({ Prompt.run(function() return Prompt.await("T", "p") end) }, { true, "now" })
			h.assert_eq(world.errors, 0)
		end)
	end)

	h.it("goes on with nil when a dialog could not open", function()
		with_dialog({ refuse = true }, function(world)
			h.assert_eq({ Prompt.run(function()
				h.assert_nil(Prompt.await("T", "p"))
				return "went on"
			end) }, { true, "went on" })
			h.assert_eq(world.errors, 1)
		end)
	end)

	h.it("reports a sequence that raises after its answer", function()
		with_dialog({}, function(world)
			local seen
			Prompt.run(function()
				seen = Prompt.await("T", "p")
				error("late")
			end)
			h.assert_eq(world.errors, 0)
			world.started[1].callback({ ok = true, code = 0, stdout = "v\n" })
			h.assert_eq(seen, "v")
			h.assert_eq(world.errors, 1)
		end)
	end)
end)
