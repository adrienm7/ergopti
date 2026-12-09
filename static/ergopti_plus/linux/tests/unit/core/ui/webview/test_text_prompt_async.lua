--- tests/unit/core/ui/webview/test_text_prompt_async.lua

--- ==============================================================================
--- MODULE: Asynchronous Text Prompt
--- DESCRIPTION:
--- The tray's prompts must not block the daemon's event loop: a blocking dialog
--- hands the grabbed keyboard to the desktop, so neither the emulation nor the
--- hotstrings type in it (maintainer decision of 2026-11-25, Ergopti's own
--- fields type like any other). Drives text_prompt.ask_async through the shell
--- owner's asynchronous test seam: the dialog host is started without a shell
--- and without core/ui/ui/modal.lua, and its answer arrives later.
--- ==============================================================================

local helpers = require("tests.helpers")
local Shell, NativeDialog, Modal, TextPrompt

--- Runs one case with the dialog host and the asynchronous runner faked.
--- @param runner function The asynchronous runner (executable, args, options, callback).
--- @param body function The assertions; receives the modal call counter.
local function with_async_dialog(runner, body)
	-- The prompt is loaded fresh over the owners faked here, never over a copy
	-- another suite left in package.loaded.
	package.loaded["core.ui.ui.text_prompt"] = nil
	Shell = require("core.process.adapters.shell_runner")
	NativeDialog = require("core.ui.ui.native_dialog")
	Modal = require("core.ui.ui.modal")
	TextPrompt = require("core.ui.ui.text_prompt")
	local held_argv, held_run = NativeDialog.argv, Modal.run
	local modal = { calls = 0 }
	NativeDialog.argv = function() return "/usr/bin/luajit", "/driver/core/ui/ui/dialog_host.lua" end
	Modal.run = function(fn, ...) modal.calls = modal.calls + 1; return fn(...) end
	Shell._set_async_runner(runner)
	local ok, err = pcall(body, modal)
	Shell._reset_async_runner()
	NativeDialog.argv, Modal.run = held_argv, held_run
	if not ok then error(err, 0) end
end

helpers.describe("text prompt: asynchronous dialog (own-fields-recording)", function()
	helpers.it("opens the dialog without blocking and answers later (own-fields-recording)", function()
		local started
		with_async_dialog(function(executable, args, options, callback)
			started = { executable = executable, args = args, options = options, callback = callback }
			return { cancel = function() end, on_settled = function() end }
		end, function(modal)
			local answers = {}
			local opened = TextPrompt.ask_async("Magic key", "Which key?", "★", false, { "a", "b" },
				function(value) answers[#answers + 1] = value end)
			helpers.assert_eq(opened, true)
			helpers.assert_eq(modal.calls, 0, "the keyboard is never handed to the desktop")
			helpers.assert_eq(#answers, 0, "the loop goes on while the dialog is open")
			helpers.assert_eq(started.executable, "/usr/bin/luajit")
			helpers.assert_eq(started.args[1], "/driver/core/ui/ui/dialog_host.lua")
			helpers.assert_eq(started.args[2], "--entry")
			helpers.assert_eq(started.args[3], "--title=" .. require("core.ui.engine.window_titles").compose("Magic key"),
				"the dialog carries the composed Ergopti caption")
			helpers.assert_eq(started.args[4], "--text=Which key?")
			helpers.assert_eq(started.args[5], "--entry-text=★")
			helpers.assert_eq(table.concat(started.args, " ", 6), "-- a b")
			helpers.assert_true(type(started.options.timeout_ms) == "number" and started.options.timeout_ms > 0)
			started.callback({ ok = true, code = 0, stdout = "§\n" })
			helpers.assert_eq(answers[1], "§", "the answer is the entry without its newline")
		end)
	end)

	helpers.it("answers nil when the dialog is cancelled (own-fields-recording)", function()
		with_async_dialog(function(_, _, _, callback)
			callback({ ok = false, code = NativeDialog.EXIT_CANCELLED, error = "exit code 1" })
			return { cancel = function() end, on_settled = function() end }
		end, function()
			local answered, value = false, "unset"
			TextPrompt.ask_async("T", "P", "", false, nil, function(v) answered, value = true, v end)
			helpers.assert_true(answered)
			helpers.assert_nil(value)
		end)
	end)

	helpers.it("reports a dialog that cannot start and never answers (own-fields-recording)", function()
		with_async_dialog(function() return nil, "asynchronous execution needs libuv" end, function()
			local answered = false
			local opened
			local Logger = require("core.logger.engine.shim")
			local held, errors = Logger.error, 0
			Logger.error = function() errors = errors + 1 end
			local ok, err = pcall(function()
				opened = TextPrompt.ask_async("T", "P", "", false, nil, function() answered = true end)
			end)
			Logger.error = held
			if not ok then error(err, 0) end
			helpers.assert_eq(errors, 1, "the refusal is logged, never silent")
			helpers.assert_eq(opened, false)
			helpers.assert_eq(answered, false)
		end)
	end)
end)
