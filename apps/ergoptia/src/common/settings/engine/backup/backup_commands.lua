--- common/settings/engine/backup/backup_commands.lua

--- ==============================================================================
--- MODULE: Backup Commands (Shared)
--- DESCRIPTION:
--- What the rows « Back up… », « Restore… » and « Keep a copy in a folder… » of the
--- Configuration menu do on macOS and Linux: the questions, their order and the
--- sentence of each refusal. The jobs are backup_job.lua's; the Windows mirror is
--- windows/settings/engine/backup/backup_commands.ahk.
---
--- FEATURES & RATIONALE:
--- 1. Every question is asked before anything is written, and every refusal says
---    whether something changed.
--- 2. The password is asked twice when it is chosen, once when it opens a file, and
---    it is never logged.
--- ==============================================================================

local M = {}

local Data = require("settings.engine.backup.backup_data")
local File = require("settings.engine.backup.backup_file")

local DIALOG = "dialog.backup."

local COPY_FAILED = "dialog.metrics.backup_failed"

--- Between the names of two systems, in every language.
local SYSTEM_SEPARATOR = " / "

local BYTES_PER_MB, BYTES_PER_GB = 1024 ^ 2, 1024 ^ 3

--- The sentence of each reason a person can act on; any other gets the action's own.
local REASON_KEYS = {
	["not-sealed"] = "dialog.metrics.vault_sealing", ["ledger-not-sealed"] = "dialog.metrics.vault_sealing",
	["vault-locked"] = "dialog.metrics.vault_unavailable",
	locked = "dialog.metrics.vault_unavailable",
}
for reason in Data.reasons.said:gmatch("%S+") do REASON_KEYS[reason] = reason:gsub("-", "_") end

--- A translated sentence with each {name} filled; a name with a dot is a whole key.
local function sentence(ports, name, values)
	return (ports.text(name:find(".", 1, true) and name or DIALOG .. name):gsub("{(%l+)}", values or {}))
end

--- A size as people read it: never « 0 MB » for something that is there.
local function size_text(ports, bytes)
	if bytes >= BYTES_PER_GB then
		return sentence(ports, "size_gb", { n = string.format("%.1f", bytes / BYTES_PER_GB) })
	end
	return sentence(ports, "size_mb", { n = string.format("%d", math.max(1, math.floor(bytes / BYTES_PER_MB + 0.5))) })
end

--- Logs a refusal's code and shows its sentence. The daily copy puts its own word before
--- the cause: « copy-failed:words-not-ready ».
local function refuse(ports, title, reason, fallback)
	ports.log("Backup command refused: " .. tostring(reason) .. ".")
	local name = REASON_KEYS[tostring(reason):match("[^:]*$")] or fallback
	ports.refuse(sentence(ports, title), sentence(ports, name, { n = File.SHORTEST_PASSWORD }))
end





-- =======================
-- =======================
-- ======= 1/ Save =======
-- =======================
-- =======================

--- Asks for a new password, twice.
--- @param on_password function (password), not called when a question is closed or refused.
local function choose_password(ports, on_password)
	local title = sentence(ports, "save_title")
	local warning = ports.vault_state() == "unlocked" and "save_warning_code" or "save_warning"
	local question = { sentence(ports, "save_intro"), sentence(ports, warning), sentence(ports, "password") }
	ports.ask_secret(title, table.concat(question, "\n\n"), function(password)
		if not password or password == "" then return end
		if not File.is_long_enough(password) then return refuse(ports, "save_title", "short-password", "save_failed") end
		ports.ask_secret(title, sentence(ports, "confirm_password"), function(again)
			if not again then return end
			if again ~= password then return refuse(ports, "save_title", "mismatch", "save_failed") end
			on_password(password)
		end)
	end)
end

--- Asks whether the statistics go in the file, when there are any.
--- @param on_choice function (boolean), not called when they are wanted and cannot go.
local function choose_statistics(ports, on_choice)
	local bytes = ports.statistics_bytes()
	if bytes == 0 then return on_choice(false) end
	ports.choose(sentence(ports, "save_title"), sentence(ports, "ask_statistics", { size = size_text(ports, bytes) }),
		sentence(ports, "with_statistics"), sentence(ports, "without_statistics"), function(wanted)
			if not wanted then return on_choice(false) end
			if ports.vault_state() ~= "unlocked" then return refuse(ports, "save_title", "vault-locked", "save_failed") end
			if not ports.is_sealed() then return refuse(ports, "save_title", "not-sealed", "save_failed") end
			on_choice(true)
		end)
end

--- « Back up… »
local function save(ports)
	if not ports.words_ready() then return refuse(ports, "save_title", "words-not-ready", "save_failed") end
	choose_password(ports, function(password)
		choose_statistics(ports, function(statistics)
			local name = ports.app_name:lower() .. "-" .. ports.today() .. "." .. File.EXTENSION
			ports.choose_save(sentence(ports, "save_title"), name, function(path)
				if not path then return end
				ports.busy(sentence(ports, "save_title"), sentence(ports, "saving"))
				ports.jobs.save({ path = path, password = password, statistics = statistics }, function(result, reason)
					if not result then return refuse(ports, "save_title", reason, "save_failed") end
					ports.inform(sentence(ports, "save_title"),
						sentence(ports, "saved", { file = path, size = size_text(ports, result.bytes) }))
				end)
			end)
		end)
	end)
end





-- ==========================
-- ==========================
-- ======= 2/ Restore =======
-- ==========================
-- ==========================

--- What a file holds, and what becomes of what is here.
local function contents(ports, note)
	local lines = { sentence(ports, "made", { date = note.made_at:sub(1, 10), system = Data.systems[note.system] or note.system }) }
	local function add(name) lines[#lines + 1] = "• " .. sentence(ports, name) end
	add("has_settings")
	if (note.words_bytes or 0) > 0 then add("has_words") end
	if (note.computers or 0) > 0 then add("has_statistics") end
	return table.concat(lines, "\n") .. "\n\n" .. sentence(ports, "replaces")
end

local bring

--- What the file would run, here or on another system: the first sentence asks, the others add.
--- @param found table { code = boolean, elsewhere = { system }, launchers = number of keys that start a program }
local function code_question(ports, found)
	local names, said = {}, {}
	for index, system in ipairs(found.elsewhere) do names[index] = Data.systems[system] end
	local function add(is_there, first, more, values)
		if is_there then said[#said + 1] = sentence(ports, #said == 0 and first or more, values) end
	end
	add(found.code, "asks_code")
	add(#names > 0, "asks_code_elsewhere", "also_code_elsewhere", { systems = table.concat(names, SYSTEM_SEPARATOR) })
	add(found.launchers > 0, "asks_launchers", "also_launchers", { n = found.launchers })
	return table.concat(said, "\n\n")
end

--- Asks whether the personal code of the file may come in. It stays out by default.
local function ask_code(ports, opened, found)
	ports.choose_among(sentence(ports, "restore_title"), code_question(ports, found),
		{ sentence(ports, "without_code"), sentence(ports, "with_code") }, ports.text("common.cancel"), function(choice)
			if choice then bring(ports, opened, choice == 2) end
		end)
end

--- Brings an opened file in, then starts the program again with its settings.
--- @param with_code boolean|nil The answer about its code, nil while nobody was asked.
bring = function(ports, opened, with_code)
	ports.busy(sentence(ports, "restore_title"), sentence(ports, "restoring"))
	ports.jobs.restore(opened, function(result, reason)
		if not result then return refuse(ports, "restore_title", reason, "restore_failed") end
		if result.asks_code then return ask_code(ports, opened, result.asks_code) end
		if (opened.note.computers or 0) > 0 then ports.opened() end
		local said = sentence(ports, "restored", { words = result.words.added or 0 })
		if result.replaced then said = said .. "\n\n" .. sentence(ports, "kept_in", { folder = result.replaced }) end
		ports.restart(sentence(ports, "restore_title"), said, function()
			refuse(ports, "restore_title", "restart-refused", "restart_failed")
		end)
	end, with_code)
end

--- « Restore… »
local function restore(ports)
	if not ports.words_ready() then return refuse(ports, "restore_title", "words-not-ready", "restore_failed") end
	ports.choose_open(sentence(ports, "restore_title"), function(path)
		if not path then return end
		ports.ask_secret(sentence(ports, "restore_title"), sentence(ports, "ask_secret"), function(secret)
			if not secret or secret == "" then return end
			-- The vault of this computer seals what comes in. Without one, a file without
			-- statistics still opens with its password.
			ports.provision(function(ready)
				ports.jobs.open(path, secret, function(opened, reason)
					if not opened then return refuse(ports, "restore_title", reason, "restore_failed") end
					if (opened.note.computers or 0) > 0 and not ready then
						return refuse(ports, "restore_title", "vault-locked", "restore_failed")
					end
					ports.choose(sentence(ports, "restore_title"), contents(ports, opened.note), sentence(ports, "restore_title"),
						ports.text("common.cancel"), function(accepted) if accepted then bring(ports, opened) end end)
				end)
			end, true)
		end)
	end)
end





-- ==================================
-- ==================================
-- ======= 3/ A Copy Each Day =======
-- ==================================
-- ==================================

--- Chooses the folder and writes the first copy. It opens with the recovery code alone, so
--- there is one, noted or shown now, before the folder is asked for.
local function start_copy(ports)
	ports.with_code(function()
		ports.choose_folder(sentence(ports, "copy_title"), function(path)
			if not path then return end
			if ports.copy_job.set_folder(path) ~= true then return refuse(ports, "copy_title", "folder-not-saved", COPY_FAILED) end
			ports.copy_job.now(function(result)
				if not result.ok then return refuse(ports, "copy_title", result.reason, COPY_FAILED) end
				ports.changed()
				ports.inform(sentence(ports, "copy_title"), sentence(ports, "copied", { folder = result.folder }))
			end)
		end)
	end)
end

--- « Keep a copy each day in a folder… », ticked while there is one.
local function keep_copy(ports)
	local folder = ports.copy_job.folder()
	if not folder then return start_copy(ports) end
	ports.choose(sentence(ports, "copy_title"), sentence(ports, "copy_stop", { folder = folder }), sentence(ports, "stop"),
		ports.text("common.cancel"), function(accepted)
			if not accepted then return end
			if ports.copy_job.stop() ~= true then return refuse(ports, "copy_title", "state-not-saved", COPY_FAILED) end
			ports.changed()
		end)
end

--- Offers that copy, once per computer: the answer is remembered before it is acted on.
local function offer_copy(ports)
	if ports.copy_job.folder() or ports.copy_job.was_offered() then return false end
	if ports.copy_job.set_offered() ~= true then return false end
	ports.choose(sentence(ports, "copy_title"), sentence(ports, "copy_offer"), sentence(ports, "choose_folder"),
		sentence(ports, "no_thanks"), function(accepted) if accepted then start_copy(ports) end end)
	return true
end

--- Builds the commands.
--- @param ports table {
---   text = function(key) -> string, app_name = string,
---   ask_secret = function(title, question, on_answer(text|nil)): a masked entry,
---   choose = function(title, body, yes, no, on_answer(boolean)): closing it answers no,
---   choose_among = function(title, body, { first, second }, cancel, on_answer(1|2|nil)): the first is
---     the default,
---   choose_save = function(title, name, on_answer(path|nil)), choose_open and choose_folder without the name,
---   inform, refuse, busy = function(title, body): busy waits for no one,
---   restart = function(title, body, on_refused): says so, then starts the program again,
---   words_ready = function() -> boolean, statistics_bytes = function() -> number,
---   vault_state = function() -> string, is_sealed = function() -> boolean,
---   provision = function(on_done(ok, reason), asked): makes sure this computer has its key,
---   opened = function(): statistics came in: seal and read them,
---   with_code = function(on_ready): makes sure someone holds a recovery code,
---   jobs = { save, open, restore } of backup_job.lua,
---   copy_job = { folder, set_folder, stop, now, was_offered, set_offered } of metrics/engine/transfer/backup_job.lua,
---   today = function() -> "YYYY-MM-DD", changed = function(): the menu must be read again, log = function(message) }
--- @return table commands { save, restore, keep_copy, keeps_copy, offer_copy }
function M.new(ports)
	for _, name in ipairs({ "text", "ask_secret", "choose", "choose_among", "choose_save", "choose_open", "choose_folder", "inform", "refuse",
		"busy", "restart", "words_ready", "statistics_bytes", "vault_state", "is_sealed", "provision", "opened", "with_code",
		"today", "changed", "log" }) do
		assert(type(ports[name]) == "function", "the backup commands need the port " .. name)
	end
	assert(type(ports.jobs) == "table" and type(ports.copy_job) == "table", "the backup commands need their jobs")
	assert(type(ports.app_name) == "string", "a backup is named after the program")
	return {
		save = function() save(ports) end,
		restore = function() restore(ports) end,
		keep_copy = function() keep_copy(ports) end,
		offer_copy = function() return offer_copy(ports) end,
		--- Whether a copy is made each day: the tick of its row.
		keeps_copy = function() return ports.copy_job.folder() ~= nil end,
	}
end

return M
