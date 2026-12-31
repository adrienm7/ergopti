--- common/metrics/engine/transfer/backup_job.lua

--- ==============================================================================
--- MODULE: Daily Copy Job (Shared)
--- DESCRIPTION:
--- Writes a backup file (settings/engine/backup/backup_job.lua) in the folder chosen in
--- « Garder une copie chaque jour dans un dossier… », once a day, on macOS and Linux.
--- The Windows mirror is windows/metrics/engine/transfer/backup.ahk. The menu, the
--- daily copy and the host action `metrics.backup_now` all run this one job.
---
--- RESULT:
---   { ok = boolean, folder = string|nil, reason = string|nil }
---   reason: "no-backup-folder", "vault-locked" or "copy-failed:<detail>".
---
--- AFTER A PURGE:
---   The copy still holds what was erased until it is written again. That refresh is
---   recorded before it is tried, so it survives a restart, and stays due while it fails.
---
--- FEATURES & RATIONALE:
--- 1. The folder is usually one a cloud service reads, so nothing leaves in clear, not
---    even a hotstring: the copy is one encrypted file, which the recovery code opens.
---    Without an open vault, or while stored rows still wait to be sealed, it is refused.
--- 2. The file is written beside its destination and moved over it, so a sync service
---    never uploads half a file and a failure keeps the previous copy.
--- 3. Each computer writes a file of its own name: two that share the folder never
---    replace each other's.
--- 4. The chosen folder is a path of this computer, so it is kept with the driver's local
---    state, never in config.toml, which computers share. A choice whose copy fails is
---    still kept: the folder may be a drive not plugged in.
--- ==============================================================================

local M = {}

local File = require("metrics.engine.transfer.transfer_file")
local Data = require("metrics.engine.privacy.vault_data").backup

local NO_FOLDER, VAULT_LOCKED, COPY_FAILED = Data.no_folder, Data.vault_locked, Data.copy_failed

--- Time between two automatic copies.
M.INTERVAL_SECONDS = Data.interval_seconds

--- Time before an automatic copy that failed is tried again.
M.RETRY_SECONDS = Data.retry_seconds

--- How long a refresh after a purge waits before it is tried again: short, so it
--- runs soon after the folder is back.
local PURGE_RETRY_SECONDS = Data.purge_retry_seconds

--- Whether an automatic copy is due.
--- @param last number|nil Time of the last complete copy, in seconds.
--- @param now number
--- @return boolean
function M.is_due(last, now)
	return type(last) ~= "number" or now < last or now - last >= M.INTERVAL_SECONDS
end

--- What a written state holds that can still be used.
local function admitted(value)
	local state = {}
	if type(value.name) == "string" and value.name ~= "" then state.name = value.name end
	-- Without its name the copy of this computer could not be told from another's
	if state.name and type(value.folder) == "string" and value.folder ~= "" then state.folder = value.folder end
	if type(value.copied_at) == "number" then state.copied_at = value.copied_at end
	if File.is_device_folder(value.purge_due) then state.purge_due = value.purge_due end
	state.purge_told = value.purge_told == true or nil
	state.offered = value.offered == true or nil
	return state
end

--- What is remembered of the copy, read once: { folder, name, copied_at, offered, purge_due,
--- purge_told }. purge_due names the device whose ledger the copy must drop.
--- A state the disk refuses to read is no empty one: nothing is known, so nothing
--- is written over it, and the next call reads it again.
--- @return table state, boolean known
local function remembered(ports, job)
	if job.state then return job.state, true end
	local text, failure = ports.read_state()
	if failure == "unreadable" then
		if not job.unread_told then ports.log("The remembered copy folder could not be read; it is read again later.") end
		job.unread_told = true
		return {}, false
	end
	local called, value = pcall(ports.json.decode, text or "{}")
	job.state = called and type(value) == "table" and admitted(value) or {}
	return job.state, true
end

--- Records the given fields, "none" clearing one.
--- @return boolean
local function remember(ports, job, changes)
	local state, former, known = {}, remembered(ports, job)
	if not known then return false end
	for key, value in pairs(former) do state[key] = value end
	for key, value in pairs(changes) do
		if value == "none" then state[key] = nil else state[key] = value end
	end
	if ports.write_state(ports.json.encode(state) .. "\n") ~= true then return false end
	job.state = state
	return true
end

--- This computer's file in the chosen folder.
local function copy_path(state) return (state.folder:gsub("/+$", "")) .. "/" .. state.name end

--- Why nothing may be copied now, or nil.
local function refusal(ports, job, folder)
	if not folder then return NO_FOLDER end
	if ports.vault_state() ~= "unlocked" then return VAULT_LOCKED end
	if not ports.is_sealed() then return Data.not_sealed end
	if job.running then return COPY_FAILED .. "already-running" end
	return nil
end

--- Writes the copy, one at a time.
--- @param on_done function Receives why it stopped, nil when it did not.
local function write_copy(ports, job, state, on_done)
	job.running = true
	ports.save_copy(copy_path(state), function(result, reason)
		job.running = false
		on_done(not result and COPY_FAILED .. tostring(reason) or nil)
	end)
end

--- Writes the copy now.
--- @param on_done function Receives the result once.
local function copy_now(ports, job, on_done)
	local state = remembered(ports, job)
	local folder = state.folder
	local function finish(reason)
		if reason then ports.log("Daily copy refused: " .. reason .. ".") end
		on_done({ ok = reason == nil, folder = folder, reason = reason })
	end
	local refused = refusal(ports, job, folder)
	if refused then return finish(refused) end
	write_copy(ports, job, state, function(reason)
		-- A folder chosen meanwhile has not received this copy
		if not reason and remembered(ports, job).folder == folder
			and not remember(ports, job, { copied_at = ports.clock() }) then reason = COPY_FAILED .. "state" end
		finish(reason)
	end)
end

--- Writes again the copy a purge made too old, and says once that it still holds the old
--- history when it cannot. A copy already running is no failure: the refresh follows it.
local function refresh(ports, job)
	local state = remembered(ports, job)
	if not state.folder or not state.purge_due or job.running then return end
	job.refresh_at = ports.clock() + PURGE_RETRY_SECONDS
	local purges = job.purges
	local function failed(reason)
		if remembered(ports, job).purge_told then return end
		ports.log("The daily copy still holds the history a purge erased: " .. reason .. ".")
		remember(ports, job, { purge_told = true })
		ports.tell_stale()
	end
	local refused = refusal(ports, job, state.folder)
	if refused then return failed(refused) end
	-- A drive that is away can leave an empty folder at its place
	if not ports.holds(copy_path(state)) then return failed(COPY_FAILED .. "folder") end
	write_copy(ports, job, state, function(reason)
		if reason then return failed(reason) end
		-- What was just copied may not hold a purge made meanwhile, or went elsewhere
		if job.purges ~= purges or remembered(ports, job).folder ~= state.folder then job.refresh_at = nil; return end
		remember(ports, job, { purge_due = "none", purge_told = "none" })
	end)
end

--- Tries again the refresh a purge owes, at its own pace. Cheap when none is due.
--- @return boolean tried
local function retry_refresh(ports, job)
	local now = ports.clock()
	if not remembered(ports, job).purge_due or job.running
		or (job.refresh_at and now < job.refresh_at and now >= job.refresh_at - PURGE_RETRY_SECONDS) then return false end
	refresh(ports, job)
	return true
end

--- Makes the day's copy when it is due. Cheap when it is not.
local function copy_daily(ports, job)
	if retry_refresh(ports, job) then return end
	local now, last = ports.clock(), remembered(ports, job)
	if not last.folder or job.running or not M.is_due(last.copied_at, now) then return end
	if job.retry_at and now < job.retry_at and now >= job.retry_at - M.RETRY_SECONDS then return end
	job.retry_at = now + M.RETRY_SECONDS
	copy_now(ports, job, function() end)
end

--- Builds one driver's backup job.
--- @param ports table {
---   read_state = function() -> string|nil, failure as core.fs.engine.file_head's read, write_state = function(text) -> boolean: a small file of this computer,
---   json = { decode, encode }, clock = function() -> number: the time in seconds,
---   vault_state = function() -> string, is_sealed = function() -> boolean: no stored row is left in clear,
---   save_copy = function(path, on_done(result) or (nil, reason)): writes the backup file,
---   holds = function(path) -> boolean: whether a file is there,
---   new_name = function() -> string|nil: a file name no other computer has,
---   log = function(message),
---   tell_stale = function(): tells the user the copy still holds the history a purge erased }
--- @return table job { folder, set_folder, stop, was_offered, set_offered, now, daily, purged, owes_refresh, retry_refresh }
function M.new(ports)
	for _, name in ipairs({ "read_state", "write_state", "clock", "vault_state", "is_sealed", "save_copy", "holds",
		"new_name", "log", "tell_stale" }) do
		assert(type(ports[name]) == "function", "a backup job needs the port " .. name)
	end
	local job = { running = false, retry_at = nil, refresh_at = nil, purges = 0, state = nil }
	return {
		--- The chosen folder, or nil.
		--- @return string|nil
		folder = function() return remembered(ports, job).folder end,
		--- Chooses the folder. The next copy into it is due at once.
		--- @param path string Absolute path.
		--- @return boolean
		set_folder = function(path)
			assert(type(path) == "string" and path:sub(1, 1) == "/", "a copy folder is an absolute path")
			local name = remembered(ports, job).name or ports.new_name()
			return name ~= nil and remember(ports, job, { folder = path, name = name, copied_at = "none" })
		end,
		--- Makes no copy any more. The last one stays where it is.
		--- @return boolean
		stop = function()
			return remember(ports, job, { folder = "none", copied_at = "none", purge_due = "none", purge_told = "none" })
		end,
		--- Whether the copy was already offered to this person on this computer.
		--- @return boolean
		was_offered = function()
			local state, known = remembered(ports, job)
			return not known or state.offered == true
		end,
		--- @return boolean recorded
		set_offered = function() return remember(ports, job, { offered = true }) end,
		now = function(on_done) copy_now(ports, job, on_done) end,
		daily = function() copy_daily(ports, job) end,
		--- To call once this computer's data.sql no longer holds what a purge erased.
		--- @param device_id string This computer's device folder.
		--- @return boolean recorded False when the refresh it owes could not be recorded.
		purged = function(device_id)
			assert(File.is_device_folder(device_id), "a purged ledger names its device folder")
			local state, known = remembered(ports, job)
			if not known then return false end
			if not state.folder then return true end
			job.purges, job.refresh_at = job.purges + 1, nil
			if not remember(ports, job, { purge_due = device_id, purge_told = "none" }) then return false end
			refresh(ports, job)
			return true
		end,
		--- Whether the copy still waits for the ledger a purge rewrote, or may: a
		--- state that could not be read says neither.
		--- @return boolean
		owes_refresh = function()
			local state, known = remembered(ports, job)
			return not known or state.folder ~= nil and state.purge_due ~= nil
		end,
		--- Tries that refresh again when its time came, and copies nothing else: for
		--- a driver whose metrics are off, where nothing calls daily().
		retry_refresh = function() retry_refresh(ports, job) end,
	}
end

return M
