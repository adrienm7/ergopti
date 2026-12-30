--- clipboard/adapters/history_key.lua

--- ==============================================================================
--- MODULE: Clipboard History Key (Linux)
--- DESCRIPTION:
--- Keeps the key of the history of copies in the desktop's Secret Service (GNOME
--- Keyring, KWallet, KeePassXC), through `secret-tool`, as the API keys are kept
--- (ai/engine/settings/api_token_store.lua). Nothing here holds the loop that
--- reads the keyboard, and nothing asks the user anything.
---
--- FEATURES & RATIONALE:
--- 1. The key goes to `secret-tool` through its standard input: an argument or an
---    environment variable is readable by every program of the user.
--- 2. The keyring is asked first whether it is open. Reading a locked one would
---    open a password prompt nobody asked for, at each start of the session: the
---    history then stays in memory, and is asked again when its window opens.
--- 3. A session that never made a keyring is not offered one: storing would ask
---    for a new password.
--- 4. « Absent » is only said when the store proved it: any other answer would
---    make a new key, and the history already written could never be read again.
--- ==============================================================================

local M = {}

local Aes = require("core.network.engine.openssl_cipher")
local Identifiers = require("core.text.engine.identifiers")
local TokenStore = require("ai.engine.settings.api_token_store")
local Timings = require("core.timing.engine.timings")

-- What names the key in the store, beside the application's own attribute, which
-- the uninstaller erases everything by.
local ATTRIBUTES = { TokenStore.APPLICATION_ATTRIBUTES[1], TokenStore.APPLICATION_ATTRIBUTES[2],
	Identifiers.clipboard_history.store, "key" }
local PROBE_TIMEOUT_MS = Timings.ms("adapters", "clipboard_history_keyring_probe_timeout_ms")
-- A password prompt may be open meanwhile, on a store that asks by itself.
local KEY_STORE_TIMEOUT_MS = Timings.ms("adapters", "clipboard_history_keyring_timeout_ms")

local _calls = 0

--- The standard input of one run: a pipe that carries one text, then ends.
--- @param text string
--- @return table input An owned_process stdin owner, with `send()`.
local function one_text(text)
	local uv = require("luv")
	local input = { handle = uv.new_pipe(false) }
	local pending, ended, failed, listeners = false, false, false, {}
	local function settle()
		if not ended or pending then return end
		local waiting = listeners
		listeners = {}
		for _, listener in ipairs(waiting) do listener() end
	end
	--- Sends the text and closes the input, once the child runs.
	function input.send()
		pending = true
		uv.write(input.handle, text, function(write_error)
			failed = failed or write_error ~= nil
			local request = uv.shutdown(input.handle, function()
				pending, ended = false, true
				settle()
			end)
			if not request then
				pending, ended = false, true
				settle()
			end
		end)
	end
	function input.is_settled() return ended and not pending end
	function input.can_close() return ended and not pending end
	function input.result() return { ok = not failed } end
	function input.on_settled(_, listener)
		if ended and not pending then listener() else listeners[#listeners + 1] = listener end
		return true
	end
	function input.cancel()
		failed, ended = true, true
		settle()
		return not pending
	end
	return input
end

--- The arguments of one command.
local function arguments(...)
	local list = { ... }
	for _, attribute in ipairs(ATTRIBUTES) do list[#list + 1] = attribute end
	return list
end

--- Opens the key's port of the history (clipboard/engine/service.lua `keys`).
--- @param ports table|nil { start_process, has_command, probe } for tests.
--- @return table keys { get, set, forget }
function M.new(ports)
	ports = ports or {}
	local start = ports.start_process or require("core.process.adapters.owned_process").start
	local has_command = ports.has_command or require("core.process.adapters.shell_runner").has_command
	local probe = ports.probe or TokenStore.probe_lock_async

	--- Runs secret-tool; done(status|nil, stdout, stderr).
	local function run(args, input, done)
		_calls = _calls + 1
		local operation = start(TokenStore.TOOL, args, { owner = "clipboard-history-key:" .. _calls, timeout_ms = KEY_STORE_TIMEOUT_MS,
			stdin_owner = input }, function(result)
			done(result.exit_code, result.stdout or "", result.stderr or "")
		end)
		if type(operation) ~= "table" or operation.started ~= true then return done(nil, "", "") end
		if input then input.send() end
	end

	local keys = {}

	--- Reads the key.
	--- @param done function Receives its raw bytes, or nil and why.
	function keys.get(done)
		if not require("clipboard.adapters.history_cipher").available() then return done(nil, "no OpenSSL library") end
		if not has_command(TokenStore.TOOL) then return done(nil, TokenStore.TOOL_MISSING) end
		probe(PROBE_TIMEOUT_MS, function(state)
			if state == "locked" then return done(nil, "the keyring is locked") end
			if state == "none" then return done(nil, TokenStore.NO_KEYRING) end
			run(arguments("lookup"), nil, function(status, output, complaint)
				if status == 0 then
					local key = Aes.decode_base64((output:gsub("%s+$", "")))
					return done(key, not key and "the stored key is unreadable" or nil)
				end
				if status ~= 1 or complaint ~= "" then return done(nil, "the key store refused") end
				-- Silent: no such key, or a keyring that will not say it is locked.
				run(arguments("search"), nil, function(searched, found)
					if searched ~= 0 then return done(nil, "the key store refused") end
					if ("\n" .. found):find("\n[/", 1, true) then return done(nil, "the keyring is locked") end
					done(nil, "absent")
				end)
			end)
		end)
	end

	--- Stores the key.
	--- @param key string Raw bytes.
	--- @param done function Receives whether the store holds it.
	function keys.set(key, done)
		run(arguments("store", "--label=" .. Identifiers.app.name .. " clipboard history"),
			one_text(assert(Aes.encode_base64(key))), function(status) done(status == 0) end)
	end

	--- Removes the key, which nothing encrypted with it survives.
	--- @param done function Receives whether the store no longer holds it.
	function keys.forget(done)
		if not has_command(TokenStore.TOOL) then return done(true) end
		run(arguments("clear"), nil, function(status, _, complaint)
			if status == 0 then return done(true) end
			if status ~= 1 or complaint ~= "" then return done(false) end
			run(arguments("search"), nil, function(searched, found)
				done(searched == 0 and not ("\n" .. found):find("\n[/", 1, true))
			end)
		end)
	end

	return keys
end

return M
