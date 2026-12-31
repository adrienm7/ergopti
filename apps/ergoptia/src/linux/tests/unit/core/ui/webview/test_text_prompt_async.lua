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

	helpers.it("(own-fields-async-prompts) a prompt sequence waits for each answer without blocking", function()
		local pending = {}
		with_async_dialog(function(_, args, _, callback)
			pending[#pending + 1] = { text = args[4], callback = callback }
			return { cancel = function() end, on_settled = function() end }
		end, function(modal)
			local seen
			local ok, result = TextPrompt.run(function()
				local first = TextPrompt.await("T", "First", "")
				local second = TextPrompt.await("T", "Second", "")
				seen = { first, second }
				return "done"
			end)
			helpers.assert_eq(ok, true)
			helpers.assert_eq(result, true, "a waiting sequence reports that it waits")
			helpers.assert_eq(#pending, 1, "only the first dialog is open")
			helpers.assert_eq(modal.calls, 0, "the keyboard is never handed to the desktop")
			pending[1].callback({ ok = true, code = 0, stdout = "one\n" })
			helpers.assert_eq(#pending, 2, "the second dialog opens once the first answered")
			helpers.assert_eq(pending[2].text, "--text=Second")
			pending[2].callback({ ok = false, code = NativeDialog.EXIT_CANCELLED, error = "exit code 1" })
			helpers.assert_eq(seen, { "one", nil }, "each answer reaches its await, a cancel as nil")
		end)
	end)

	helpers.it("(own-fields-async-prompts) a sequence answered at once finishes in the call", function()
		with_async_dialog(function(_, _, _, callback)
			callback({ ok = true, code = 0, stdout = "now\n" })
			return { cancel = function() end, on_settled = function() end }
		end, function()
			local ok, result = TextPrompt.run(function() return TextPrompt.await("T", "P", "") end)
			helpers.assert_eq(ok, true)
			helpers.assert_eq(result, "now", "the result of a sequence that never waited")
		end)
	end)

	helpers.it("(own-fields-async-prompts) await outside a sequence fails fast", function()
		with_async_dialog(function() error("no dialog may open") end, function()
			local ok = pcall(TextPrompt.await, "T", "P", "")
			helpers.assert_eq(ok, false)
		end)
	end)

	-- LuaJIT built with the Lua 5.2 rules, as some distributions ship it, answers
	-- the main thread and true where the others answer nil: the prompt then opened
	-- and suspended the daemon itself.
	helpers.it("(own-fields-async-prompts) await refuses the main thread that LuaJIT names", function()
		local running, main = coroutine.running, coroutine.create(function() end)
		with_async_dialog(function() error("no dialog may open") end, function()
			coroutine.running = function() return main, true end
			local ok, refusal = pcall(TextPrompt.await, "T", "P", "")
			coroutine.running = running
			helpers.assert_eq(ok, false)
			helpers.assert_eq(tostring(refusal):find("call it inside text_prompt.run", 1, true) ~= nil, true)
		end)
	end)

	-- A blocking prompt (a dialog run through core/ui/ui/modal.lua) hands the
	-- keyboard to the desktop, so the emulation and the hotstrings do not type in
	-- it. The prompt has no blocking entry left, and nothing may bring one back.
	helpers.it("(own-fields-async-prompts) no text prompt blocks the daemon's loop", function()
		helpers.assert_nil(require("core.ui.ui.text_prompt").ask, "the prompt has no blocking entry")
		local Directory = require("core.fs.engine.native_directory")
		local root = require("tests.runner_root")
		local offenders = {}
		Directory.walk(root, nil, function(path, kind)
			if kind ~= "file" or not path:match("%.lua$") then return end
			local relative = path:sub(#root + 2)
			if relative:match("^tests/") then return end
			local file = assert(io.open(path, "rb"))
			local source = file:read("*a")
			file:close()
			for line in source:gmatch("[^\n]+") do
				if not line:match("^%s*%-%-") and (line:find("TextPrompt.ask(", 1, true)
					or line:find('text_prompt").ask(', 1, true) or line:find("prompt_text(", 1, true)) then
					offenders[#offenders + 1] = relative .. ": " .. line:gsub("^%s+", "")
				end
			end
		end, function(path, message) error(path .. ": " .. tostring(message), 0) end)
		helpers.assert_eq(offenders, {}, "every text prompt is asynchronous")
	end)
end)

helpers.describe("text prompt: answer rule (wrap-symbol-two-chars-2026-12-20)", function()
	helpers.it("hands the dialog host its answer rule, so OK follows the field", function()
		local started
		with_async_dialog(function(_, args)
			started = args
			return { cancel = function() end, on_settled = function() end }
		end, function()
			helpers.assert_true(TextPrompt.ask_async("Add a symbol", "One character:", "", false, nil,
				function() end, "symbol"))
			helpers.assert_eq(started[#started - 1], "--accept=symbol")
			helpers.assert_eq(started[#started], "--")
			helpers.assert_eq(pcall(TextPrompt.ask_async, "T", "P", "", false, nil, function() end, true), false,
				"a rule is named, never a flag")
		end)
	end)
end)

helpers.describe("text prompt: a sequence that goes on after an answer", function()
	--- Runs a sequence of one prompt, answers it later and gives the errors logged.
	--- @param after function What the sequence does with the answer.
	--- @return table errors One { tag, text } per logged error.
	local function errors_after(after)
		local Logger = require("core.logger.engine.shim")
		local held, errors, answer = Logger.error, {}, nil
		Logger.error = function(tag, format, ...) errors[#errors + 1] = { tag, string.format(format, ...) } end
		local ok, detail = pcall(with_async_dialog, function(_, _, _, callback)
			answer = callback
			return { cancel = function() end, on_settled = function() end }
		end, function()
			helpers.assert_eq({ TextPrompt.run(function() after(TextPrompt.await("API key", "Key?")) end) }, { true, true })
			answer({ ok = true, code = 0, stdout = "secret\n" })
		end)
		Logger.error = held
		if not ok then error(detail, 0) end
		return errors
	end

	helpers.it("logs nothing when it ends well", function()
		local value
		helpers.assert_eq(errors_after(function(answer) value = answer end), {})
		helpers.assert_eq(value, "secret")
	end)

	helpers.it("logs under the prompt's own name when it raises, without what was typed", function()
		helpers.assert_eq(errors_after(function(answer) error(answer) end), { { "core.ui.ui.text_prompt",
			"A prompt sequence raised after 'API key' (detail withheld): string." } })
	end)
end)
