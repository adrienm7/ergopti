--- _shared/metrics/engine/view/vault_commands.lua

--- ==============================================================================
--- MODULE: Metrics Vault Commands
--- DESCRIPTION:
--- What the vault rows of the metrics menu do, on macOS and Linux: show a new
--- recovery code, transfer the statistics to a new computer, import them there,
--- keep a copy in a chosen folder, and answer the notice that stays while the
--- code is not noted or the statistics are not sealed. The vault itself is
--- created without a question (vault_keeper.lua). The Windows mirror is
--- windows/metrics/ui/menu/vault.ahk.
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
--- 5. Closing the code asks whether it was noted. Until the answer is yes the
---    menu keeps its reminder: the code is never shown twice, a new one is.
--- ==============================================================================

local M = {}

local Data = require("metrics.engine.privacy.vault_data")
local Keyring = require("metrics.engine.privacy.vault_keyring")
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

--- A translated sentence with its {1} and {2} filled.
local function sentence_of(ports, name, first, second)
	local sentence = ports.text(DIALOG .. name)
	for slot, value in pairs({ ["{1}"] = first, ["{2}"] = second }) do
		local at = sentence:find(slot, 1, true)
		if at then sentence = sentence:sub(1, at - 1) .. tostring(value) .. sentence:sub(at + #slot) end
	end
	return sentence
end

--- What the commands say: the driver's ports with translated sentences.
--- @return table ui { text(name, first, second), title(), refuse(reason, fallback), inform(name, first, second) }
local function speaker(ports)
	local ui = {}
	function ui.text(...) return sentence_of(ports, ...) end
	function ui.title() return ui.text("vault_title") end
	function ui.inform(...) ports.inform(ui.title(), ui.text(...)) end

	--- Logs a refusal's code and shows its sentence.
	function ui.refuse(reason, fallback)
		ports.log("Metrics vault command refused: " .. tostring(reason) .. ".")
		ports.refuse(ui.title(), ui.text(REASON_KEYS[reason] or fallback))
		ports.changed()
	end

	--- The vault was just created or opened: seal the stored rows.
	function ui.opened()
		ports.opened()
		ports.changed()
	end
	return ui
end

--- The keyring in a state a command can use, or nil once the refusal is shown.
--- @return table|nil keyring, string|nil state "absent" or "unlocked"
local function usable(ports, ui)
	local keyring = ports.keyring()
	if not keyring then
		ui.refuse("no-keyring", "vault_unavailable")
		return nil
	end
	local state, reason = keyring.state()
	if state == "locked" then
		ui.refuse("locked: " .. tostring(reason), reason == Keyring.NEEDS_RECOVERY and "vault_needs_code" or "vault_unavailable")
		return nil
	end
	return keyring, state
end

--- Shows a code once, then asks whether it was noted.
local function reveal(ports, ui, code)
	ports.show_code(ui.title(), ui.text("vault_code", code), ui.text("vault_copy_code"),
		function() ports.copy(code) end,
		function()
			ports.confirm(ui.title(), ui.text("vault_ask_noted"), function(noted)
				if noted and ports.keeper.note() ~= true then ports.log("The noted recovery code could not be recorded.") end
				ports.changed()
			end)
		end)
end

--- Replaces the recovery code and shows the new one.
local function renew(ports, ui, keyring)
	local code, reason = keyring.renew_recovery()
	if not code then return ui.refuse(reason, "vault_unavailable") end
	reveal(ports, ui, code)
end

--- What becomes of the statistics while there is no open vault.
--- @return string "former" or "clear"
local function unsealed(ports) return ports.is_sealing() and "former" or "clear" end

--- Creates the vault now, for a command that needs one before the keeper made it,
--- and shows its code.
local function create(ports, ui, keyring)
	ports.keeper.create(function(ok, reason)
		if not ok then return ui.refuse(reason, "vault_" .. unsealed(ports)) end
		renew(ports, ui, keyring)
	end, true)
end

--- « Show a new recovery code… »
local function show_code(ports, ui)
	local keyring, state = usable(ports, ui)
	if not keyring then return end
	if state == "absent" then return create(ports, ui, keyring) end
	-- Nobody holds the current code yet: there is nothing to warn about
	if not ports.keeper.is_noted() then return renew(ports, ui, keyring) end
	ports.confirm(ui.title(), ui.text("vault_renew"), function(accepted)
		if accepted then renew(ports, ui, keyring) end
	end)
end

--- « Transfer my statistics to a new computer… »
local function transfer(ports, ui)
	local keyring, state = usable(ports, ui)
	if not keyring then return end
	-- Without a vault there is no code to open the file with: it is made first,
	-- and the rows it seals take a while, so the transfer is asked for again
	if state == "absent" then return create(ports, ui, keyring) end
	if not ports.is_sealed() then return ui.refuse("not-sealed", "vault_sealing") end
	local name = "statistics-" .. ports.today() .. "." .. Transfer.EXTENSION
	ports.choose_save(ui.text("transfer_file"), name, function(path)
		if not path then return end
		ports.jobs.export(path, function(count, reason)
			if not count then return ui.refuse(reason, "transfer_failed") end
			ui.inform("transfer_done", path)
		end)
	end)
end

--- Asks for a recovery code.
--- @param on_code function (code), not called when the question is closed.
local function ask_code(ports, ui, on_code)
	ports.ask(ui.title(), ui.text("vault_ask_code"), function(code)
		if code and code ~= "" then on_code(code) end
	end)
end

--- Opens the vault of a synced folder that this computer has no key for.
local function unlock(ports, ui)
	ask_code(ports, ui, function(code)
		ports.provision(function(ready, reason)
			if not ready then return ui.refuse(reason, "vault_unavailable") end
			local ok, unlock_reason = ports.keyring().unlock_with_recovery(code)
			if not ok then return ui.refuse(unlock_reason, "vault_unavailable") end
			-- Whoever typed the code has it
			ports.keeper.note()
			ui.opened()
			ui.inform("vault_opened")
		end, true)
	end)
end

--- Brings an opened transfer in.
local function import_opened(ports, ui, opened)
	ports.provision(function(ready, reason)
		if not ready then return ui.refuse(reason, "vault_unavailable") end
		ports.jobs.import(opened, function(result, import_reason)
			if not result then return ui.refuse(import_reason, "import_failed") end
			ui.opened()
			ui.inform("import_done", result.added, result.kept)
		end)
	end, true)
end

--- « Import… »
local function import(ports, ui)
	local keyring = ports.keyring()
	if not keyring then return ui.refuse("no-keyring", "vault_unavailable") end
	local state, reason = keyring.state()
	if state == "locked" and reason == Keyring.NEEDS_RECOVERY then return unlock(ports, ui) end
	if state == "locked" then return ui.refuse("locked: " .. tostring(reason), "vault_unavailable") end
	ports.choose_open(ui.text("transfer_file"), function(path)
		if not path then return end
		ask_code(ports, ui, function(code)
			local opened, open_reason = ports.jobs.open(path, code)
			if not opened then return ui.refuse(open_reason, "import_failed") end
			import_opened(ports, ui, opened)
		end)
	end)
end

--- « Keep a copy of my statistics in… »
local function backup(ports, ui)
	local keyring, state = usable(ports, ui)
	if not keyring then return end
	if state == "absent" then return create(ports, ui, keyring) end
	ports.choose_folder(ui.title(), function(path)
		if not path then return end
		if ports.backup.set_folder(path) ~= true then return ui.refuse("folder-not-saved", "backup_failed") end
		ports.backup.now(function(result)
			if result.ok then return ui.inform("backup_done", result.folder) end
			ui.refuse(result.reason, result.reason == Data.backup.not_sealed and "vault_sealing" or "backup_failed")
		end)
	end)
end

--- What a person still has to know or do about the vault.
--- @return string|nil notice "code" (still to be noted), "recovery" (another computer
---   sealed this folder), "clear" (statistics recorded in clear), "former" (under the
---   former key, for whoever may never be written in clear), or nil.
local function notice(ports)
	local keyring = ports.keyring()
	if not keyring then return unsealed(ports) end
	local state, reason = keyring.state()
	if state == "unlocked" then return not ports.keeper.is_noted() and "code" or nil end
	if reason == Keyring.PENDING then return nil end
	return reason == Keyring.NEEDS_RECOVERY and "recovery" or unsealed(ports)
end

--- Builds the commands.
--- @param ports table {
---   text = function(key) -> string: the translated string,
---   keyring = function() -> the open keyring or nil,
---   provision = function(on_done(ok, reason), asked): makes sure this device has its key,
---   opened = function(): the vault was just created or opened: seal the stored rows,
---   is_sealed = function() -> boolean: no stored row is left in clear,
---   keeper = { create, retry, note, is_noted } of vault_keeper.lua,
---   confirm = function(title, body, on_answer(boolean)): a yes or no question,
---   show_code = function(title, body, copy_label, on_copy, on_closed): on_copy runs when that button is
---     pressed, on_closed after any button,
---   copy = function(text): puts a text on the clipboard,
---   ask = function(title, question, on_answer(text|nil)),
---   inform = function(title, body), refuse = function(title, body),
---   choose_save = function(title, default_name, on_answer(path|nil)),
---   choose_open = function(title, on_answer(path|nil)),
---   choose_folder = function(title, on_answer(path|nil)),
---   jobs = { export, open, import } of transfer_job.lua, backup = { set_folder, now } of backup_job.lua,
---   today = function() -> "YYYY-MM-DD", changed = function(): the menu must be read again,
---   log = function(message): a refusal's code }
--- @return table commands { show_code, transfer, import, backup, notice, answer_notice }
function M.new(ports)
	for _, name in ipairs({ "text", "keyring", "provision", "opened", "is_sealed", "is_sealing", "confirm", "show_code", "copy", "ask",
		"inform", "refuse", "choose_save", "choose_open", "choose_folder", "today", "changed", "log" }) do
		assert(type(ports[name]) == "function", "the vault commands need the port " .. name)
	end
	assert(type(ports.jobs) == "table" and type(ports.backup) == "table" and type(ports.keeper) == "table",
		"the vault commands need their jobs and the vault keeper")
	local ui = speaker(ports)
	return {
		show_code = function() show_code(ports, ui) end,
		transfer = function() transfer(ports, ui) end,
		import = function() import(ports, ui) end,
		backup = function() backup(ports, ui) end,
		notice = function() return notice(ports) end,
		--- What the notice's own row does.
		answer_notice = function()
			local current = notice(ports)
			if current == "code" then return show_code(ports, ui) end
			if current == "recovery" then return unlock(ports, ui) end
			if current == nil then return end
			ui.inform("vault_" .. current)
			ports.keeper.retry()
		end,
	}
end

return M
