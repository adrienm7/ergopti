--- core/ui/ui/text_prompt.lua

--- ==============================================================================
--- MODULE: Text Prompt Dialog (Linux)
--- DESCRIPTION:
--- Asks the user for one line of text in Ergopti's own entry dialog. The tray's prompts and
--- the AI agent's command dialog (llm_agent_command) share it.
---
--- FEATURES & RATIONALE:
--- 1. Cancel is not an empty answer. LuaJIT's pipe close acknowledgement can
---    be true even when the native child exits one. The shell authority keeps
---    the actual child status independently, so cancellation returns nil and
---    a confirmed empty entry still returns "".
--- 2. M.ask runs through core/ui/ui/modal.lua: it blocks the daemon's event loop,
---    so the keyboard is handed to the desktop while it is open, and neither
---    the emulation nor the hotstrings type in it.
--- 3. M.ask_async never blocks: the loop watches the dialog's child and keeps
---    reading the grabbed keyboard, so the dialog is typed in like any other
---    window, with the emulation and the hotstrings (maintainer decision of
---    2026-11-25: Ergopti's own fields type like any other). The tray's prompts
---    use it.
--- 4. M.run and M.await let a sequence of prompts (the model selector page's
---    API entry: address, key, model) read like straight-line code without
---    blocking: M.await suspends the sequence's coroutine until its dialog
---    answers, while the loop keeps reading the keyboard.
--- 5. Every value reaches the dialog (core/ui/ui/native_dialog.lua) as one quoted
---    shell word, or as one argument of a child started without a shell.
--- ==============================================================================

local M = {}
local Errors = require("diagnostics.engine.adapter_errors")
local TextUtils = require("core.text.engine.utils_core")

local Logger = require("core.logger.engine.shim")
local Modal = require("core.ui.ui.modal")
local NativeDialog = require("core.ui.ui.native_dialog")
local Shell = require("core.process.adapters.shell_runner")
local WindowTitles = require("core.ui.engine.window_titles")

local LOG = "core.ui.ui.text_prompt"

-- How long an asynchronous prompt may stay open: a day, after which a dialog
-- the user left behind is closed and read as cancelled. The child needs a
-- deadline (core/process/adapters/shell_runner.lua run_async).
local ASYNC_PROMPT_TIMEOUT_MS = 24 * 60 * 60 * 1000

--- Quotes a value as one inert POSIX shell word.
--- @param value any
--- @return string
local function shell_quote(value)
	return TextUtils.shell_quote(value or "")
end

--- Asks the user for a line of text.
--- @param title string Window title.
--- @param prompt string The question (Pango markup: escape user data first).
--- @param initial string|nil Pre-filled value.
--- @param hidden boolean|nil Mask the typed text (an API key).
--- @param choices table|nil Values offered in the entry's drop-down list.
--- @return string|nil The entered text, or nil when the dialog was cancelled.
function M.ask(title, prompt, initial, hidden, choices)
	local command = NativeDialog.command() .. " --entry --title=" .. shell_quote(WindowTitles.compose(title))
		.. " --text=" .. shell_quote(prompt)
		.. " --entry-text=" .. shell_quote(initial or "")
		.. (hidden and " --hide-text" or "")
	command = command .. " --"
	for _, choice in ipairs(type(choices) == "table" and choices or {}) do
		command = command .. " " .. shell_quote(choice)
	end
	command = command .. " 2>/dev/null"
	local ok, value, message, reason, status = Modal.run(function() return Shell.exec_checked(command) end)
	if ok ~= true then
		if not (reason == Errors.COMMAND_EXITED_NONZERO and status == 1) then
			Logger.error(LOG, "The dialog could not prompt for '%s': %s.", tostring(title), tostring(message))
		end
		return nil
	end
	return (value:gsub("[\r\n]+$", ""))
end

--- Asks the user for a line of text without blocking the daemon's event loop.
--- @param title string Window title.
--- @param prompt string The question (Pango markup: escape user data first).
--- @param initial string|nil Pre-filled value.
--- @param hidden boolean|nil Mask the typed text (an API key).
--- @param choices table|nil Values offered in the entry's drop-down list.
--- @param on_answer function Called once with the entered text, or nil when the
---   dialog was cancelled or failed; never called when the dialog did not open.
--- @param accept string|nil An answer rule of the dialog host (core/ui/ui/dialog_host.lua
---   ACCEPT_RULES): OK stays disabled until the field satisfies it.
--- @return boolean opened False when the dialog could not start (logged).
function M.ask_async(title, prompt, initial, hidden, choices, on_answer, accept)
	assert(type(on_answer) == "function", "text_prompt.ask_async: on_answer must be a function")
	assert(accept == nil or type(accept) == "string", "text_prompt.ask_async: accept must name a rule")
	local interpreter, host = NativeDialog.argv()
	local args = { host, "--entry", "--title=" .. WindowTitles.compose(title), "--text=" .. tostring(prompt or ""),
		"--entry-text=" .. tostring(initial or "") }
	if hidden then args[#args + 1] = "--hide-text" end
	if accept then args[#args + 1] = "--accept=" .. accept end
	args[#args + 1] = "--"
	for _, choice in ipairs(type(choices) == "table" and choices or {}) do args[#args + 1] = tostring(choice) end
	local handle, refusal = Shell.run_async(interpreter, args, { timeout_ms = ASYNC_PROMPT_TIMEOUT_MS }, function(result)
		if result.ok == true then
			on_answer((tostring(result.stdout or ""):gsub("[\r\n]+$", "")))
			return
		end
		if result.code ~= NativeDialog.EXIT_CANCELLED then
			Logger.error(LOG, "The dialog could not prompt for '%s': %s.", tostring(title), tostring(result.error))
		end
		on_answer(nil)
	end)
	if not handle then
		Logger.error(LOG, "The dialog for '%s' could not open: %s.", tostring(title), tostring(refusal))
		return false
	end
	return true
end

--- Runs a function as a prompt sequence: each M.await inside it suspends the
--- sequence until its dialog answers, without blocking the daemon's loop.
--- @param fn function The sequence.
--- @return boolean ok False when the sequence raised (logged).
--- @return any result The sequence's result once it finished at once, or true
---   while it waits for an answer.
function M.run(fn)
	assert(type(fn) == "function", "text_prompt.run: fn must be a function")
	local co = coroutine.create(fn)
	local ok, result = coroutine.resume(co)
	if not ok then
		-- The detail is withheld: a sequence handles what the user typed (an API
		-- key, a provider URL), and its exception can carry it (model-selector-private-error).
		Logger.error(LOG, "A prompt sequence raised an error (detail withheld).")
		return false, result
	end
	if coroutine.status(co) == "dead" then return true, result end
	return true, true
end

--- Asks for a line of text inside M.run, suspending the sequence until the
--- dialog answers; the daemon's loop keeps running meanwhile.
--- @param title string Window title.
--- @param prompt string The question (Pango markup: escape user data first).
--- @param initial string|nil Pre-filled value.
--- @param hidden boolean|nil Mask the typed text (an API key).
--- @param choices table|nil Values offered in the entry's drop-down list.
--- @return string|nil The entered text, or nil when cancelled or not opened.
function M.await(title, prompt, initial, hidden, choices)
	local co, main = coroutine.running()
	assert(co ~= nil and main ~= true, "text_prompt.await: call it inside text_prompt.run")
	local answered, value, suspended = false, nil, false
	local opened = M.ask_async(title, prompt, initial, hidden, choices, function(answer)
		answered, value = true, answer
		if not suspended then return end
		local ok, err = coroutine.resume(co)
		if not ok then
			Logger.error(LOG, "A prompt sequence raised after '%s' (detail withheld): %s.", tostring(title), type(err))
		end
	end)
	if not opened then return nil end
	if not answered then
		suspended = true
		coroutine.yield()
	end
	return value
end

return M
