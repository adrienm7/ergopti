--- _shared/metrics/engine/view/vault_commands.lua

--- ==============================================================================
--- MODULE: Metrics Vault Commands
--- DESCRIPTION:
--- What the vault rows of the metrics menu do, on macOS and Linux: show a new
--- recovery code (creating the vault the first time), transfer the statistics to
--- a new computer, import them there, and keep a copy in a chosen folder. The
--- Windows mirror is windows/metrics/ui/menu/vault.ahk.
---
--- FEATURES & RATIONALE:
--- 1. The recovery code goes from the keyring to one dialog. It is never logged,
---    and it reaches the clipboard only when its « Copy the code » button is
---    pressed.
--- 2. Every question is asynchronous: the Linux dialogs answer later and the
---    macOS Keychain too, so the flow is written once with callbacks.
--- 3. A refusal is shown as a translated sentence and its reason logged: the
---    reasons are codes, and an English code is no message.
--- 4. « Import… » first opens the vault of a synced folder when this computer
---    cannot: the same code, and no file to choose.
--- ==============================================================================

local M = {}

local Transfer = require("metrics.engine.transfer.transfer_file")

local DIALOG = "dialog.metrics."

--- The sentence of each reason a person can act on; any other gets the action's own.
local REASON_KEYS = {
	malformed = "vault_code_typo",
	["check-mismatch"] = "vault_code_typo",
	["wrong-code"] = "vault_code_wrong",
	["not-a-transfer"] = "import_not_transfer",
	damaged = "import_damaged",
	["nothing-to-transfer"] = "transfer_empty",
}

--- Builds the four commands.
--- @param ports table {
---   text = function(key) -> string: the translated string,
---   keyring = function() -> the open keyring or nil,
---   provision = function(on_done(ok, reason)): makes sure this device has its key,
---   opened = function(): the vault was just created or opened: seal the stored rows,
---   is_sealed = function() -> boolean: no stored row is left in clear,
---   confirm = function(title, body, on_answer(boolean)),
---   show_code = function(title, body, copy_label, on_copy): on_copy runs when that button is pressed,
---   copy = function(text): puts a text on the clipboard,
---   ask = function(title, question, on_answer(text|nil)),
---   inform = function(title, body), refuse = function(title, body),
---   choose_save = function(title, default_name, on_answer(path|nil)),
---   choose_open = function(title, on_answer(path|nil)),
---   choose_folder = function(title, on_answer(path|nil)),
---   jobs = { export, open, import } of transfer_job.lua, backup = { set_folder, now } of backup_job.lua,
---   today = function() -> "YYYY-MM-DD", changed = function(): the menu must be read again,
---   log = function(message): a refusal's code }
--- @return table commands { show_code, transfer, import, backup }
function M.new(ports)
	for _, name in ipairs({ "text", "keyring", "provision", "opened", "is_sealed", "confirm", "show_code", "copy", "ask",
		"inform", "refuse", "choose_save", "choose_open", "choose_folder", "today", "changed", "log" }) do
		assert(type(ports[name]) == "function", "the vault commands need the port " .. name)
	end
	assert(type(ports.jobs) == "table" and type(ports.backup) == "table", "the vault commands need their jobs")
	local commands = {}

	--- A translated sentence with its {1} and {2} filled.
	local function text(name, first, second)
		local sentence = ports.text(DIALOG .. name)
		for slot, value in pairs({ ["{1}"] = first, ["{2}"] = second }) do
			local at = sentence:find(slot, 1, true)
			if at then sentence = sentence:sub(1, at - 1) .. tostring(value) .. sentence:sub(at + #slot) end
		end
		return sentence
	end

	local function title() return text("vault_title") end

	--- Logs a refusal's code and shows its sentence.
	local function refuse(reason, fallback)
		ports.log("Metrics vault command refused: " .. tostring(reason) .. ".")
		ports.refuse(title(), text(REASON_KEYS[reason] or fallback))
		ports.changed()
	end

	--- The keyring in a state a command can use, or nil once the refusal is shown.
	--- @return table|nil keyring, string|nil state "absent" or "unlocked"
	local function usable()
		local keyring = ports.keyring()
		if not keyring then
			refuse("no-keyring", "vault_unavailable")
			return nil
		end
		local state, reason = keyring.state()
		if state == "locked" then
			refuse("locked: " .. tostring(reason), reason == "needs-recovery" and "vault_needs_code" or "vault_unavailable")
			return nil
		end
		return keyring, state
	end

	--- Shows a code once.
	local function reveal(code)
		ports.show_code(title(), text("vault_code", code), text("vault_copy_code"), function() ports.copy(code) end)
	end

	--- Creates the vault after its question and shows its code.
	local function create()
		ports.confirm(title(), text("vault_create"), function(accepted)
			if not accepted then return end
			ports.provision(function(ok, reason)
				if not ok then return refuse(reason, "vault_unavailable") end
				local code, create_reason = ports.keyring().create()
				if not code then return refuse(create_reason, "vault_unavailable") end
				ports.opened()
				ports.changed()
				reveal(code)
			end)
		end)
	end

	--- « Show a new recovery code… »
	function commands.show_code()
		local keyring, state = usable()
		if not keyring then return end
		if state == "absent" then return create() end
		ports.confirm(title(), text("vault_renew"), function(accepted)
			if not accepted then return end
			local code, reason = keyring.renew_recovery()
			if not code then return refuse(reason, "vault_unavailable") end
			reveal(code)
		end)
	end

	--- « Transfer my statistics to a new computer… »
	function commands.transfer()
		local keyring, state = usable()
		if not keyring then return end
		-- Without a vault there is no code to open the file with: it is made first,
		-- and the rows it seals take a while, so the transfer is asked for again
		if state == "absent" then return create() end
		if not ports.is_sealed() then return refuse("not-sealed", "vault_sealing") end
		local name = "statistics-" .. ports.today() .. "." .. Transfer.EXTENSION
		ports.choose_save(text("transfer_file"), name, function(path)
			if not path then return end
			ports.jobs.export(path, function(count, reason)
				if not count then return refuse(reason, "transfer_failed") end
				ports.inform(title(), text("transfer_done", path))
			end)
		end)
	end

	--- Opens the vault of a synced folder that this computer has no key for.
	local function unlock()
		ports.ask(title(), text("vault_ask_code"), function(code)
			if not code or code == "" then return end
			ports.provision(function(ready, reason)
				if not ready then return refuse(reason, "vault_unavailable") end
				local ok, unlock_reason = ports.keyring().unlock_with_recovery(code)
				if not ok then return refuse(unlock_reason, "vault_unavailable") end
				ports.opened()
				ports.changed()
				ports.inform(title(), text("vault_opened"))
			end)
		end)
	end

	--- « Import… »
	function commands.import()
		local keyring = ports.keyring()
		if not keyring then return refuse("no-keyring", "vault_unavailable") end
		local state, reason = keyring.state()
		if state == "locked" and reason == "needs-recovery" then return unlock() end
		if state == "locked" then return refuse("locked: " .. tostring(reason), "vault_unavailable") end
		ports.choose_open(text("transfer_file"), function(path)
			if not path then return end
			ports.ask(title(), text("vault_ask_code"), function(code)
				if not code or code == "" then return end
				local opened, open_reason = ports.jobs.open(path, code)
				if not opened then return refuse(open_reason, "import_failed") end
				ports.provision(function(ready, provision_reason)
					if not ready then return refuse(provision_reason, "vault_unavailable") end
					ports.jobs.import(opened, function(result, import_reason)
						if not result then return refuse(import_reason, "import_failed") end
						ports.opened()
						ports.changed()
						ports.inform(title(), text("import_done", result.added, result.kept))
					end)
				end)
			end)
		end)
	end

	--- « Keep a copy of my statistics in… »
	function commands.backup()
		local keyring, state = usable()
		if not keyring then return end
		if state == "absent" then return create() end
		ports.choose_folder(text("vault_title"), function(path)
			if not path then return end
			if ports.backup.set_folder(path) ~= true then return refuse("folder-not-saved", "backup_failed") end
			ports.backup.now(function(result)
				if result.ok then return ports.inform(title(), text("backup_done", result.folder)) end
				refuse(result.reason, result.reason == "copy-failed:ledger-not-sealed" and "vault_sealing" or "backup_failed")
			end)
		end)
	end

	return commands
end

return M
