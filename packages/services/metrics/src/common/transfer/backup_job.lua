--- common/metrics/engine/transfer/backup_job.lua

--- ==============================================================================
--- MODULE: Statistics Backup Job (Shared)
--- DESCRIPTION:
--- Copies the statistics and the personal hotstrings into the folder chosen in
--- « Garder une copie de mes statistiques dans… », on macOS and Linux. The
--- Windows mirror is windows/metrics/engine/transfer/backup.ahk. The menu, the
--- daily copy and the host action `metrics.backup_now` all run this one job.
---
--- RESULT:
---   { ok = boolean, folder = string|nil, copied = { relative path, … }, reason = string|nil }
---   reason: "no-backup-folder", "vault-locked" or "copy-failed:<detail>".
---
--- AFTER A PURGE:
---   The copy still holds what was erased until this computer's data.sql in it
---   is rewritten from the purged file. That refresh is recorded before it is
---   tried, so it survives a restart, and stays due while it fails.
--- FEATURES & RATIONALE:
--- 1. The folder is usually one a cloud service reads, so nothing leaves in
---    clear: without an open vault, or while stored rows still wait to be
---    sealed, the copy is refused.
--- 2. vault.key goes with the ledgers. The copy then opens on another computer
---    with the recovery code, and with nothing else.
--- 3. Each file is written beside its destination and moved over it, so a sync
---    service never uploads half a file and a failure keeps the previous copy.
---    Nothing is ever deleted from the folder.
--- 4. The hotstrings are the user's own files, copied as they are.
--- 5. The chosen folder is a path of this computer, so it is kept with the
---    driver's local state, never in config.toml, which computers share. A choice
---    whose copy fails is still kept: the folder may be a drive not plugged in.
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

--- Arguments: destination, "1" to replace existing copies only, then a source,
--- its path in the copy and its size, repeated; "-" copies the whole file.
--- Prints each path once it is in place.
local COPY_SCRIPT = [[
set -u
target=$1; replace=$2; shift 2
[ -d "$target" ] || { echo "!folder"; exit 1; }
while [ "$#" -ge 3 ]; do
	path=$target/$2
	# The configuration folder itself is no copy: the live ledger would be replaced
	if [ "$1" -ef "$path" ]; then echo "!same-folder"; exit 1; fi
	# A drive that is away can leave an empty folder at its place
	if [ "$replace" = 1 ] && [ ! -f "$path" ]; then echo "!folder"; exit 1; fi
	@mkdir@ -p "${path%/*}" || { echo "!$2"; exit 1; }
	# cp would write inside a folder of this name, and mv would then rename the folder
	[ ! -d "$path.part" ] || { echo "!$2"; exit 1; }
	if [ "$3" = - ]; then @cp@ "$1" "$path.part"; else @head@ -c "$3" "$1" >"$path.part"; fi || { @rm@ -f "$path.part"; echo "!$2"; exit 1; }
	# mv puts a file inside a folder of that name, and says it succeeded
	[ ! -d "$path" ] && @mv@ -f "$path.part" "$path" || { @rm@ -f "$path.part"; echo "!$2"; exit 1; }
	printf '%s\n' "$2"
	shift 3
done
]]

--- Every program the script names, for the driver to resolve.
M.TOOLS = { "cp", "head", "mkdir", "mv", "rm" }

--- Whether an automatic copy is due.
--- @param last number|nil Time of the last complete copy, in seconds.
--- @param now number
--- @return boolean
function M.is_due(last, now)
	return type(last) ~= "number" or now < last or now - last >= M.INTERVAL_SECONDS
end

--- What is remembered of the copy, read once: { folder, copied_at, purge_due,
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
	local called, value = pcall(ports.json.decode, text)
	job.state = {}
	if called and type(value) == "table" then
		if type(value.folder) == "string" and value.folder ~= "" then job.state.folder = value.folder end
		if type(value.copied_at) == "number" then job.state.copied_at = value.copied_at end
		if File.is_device_folder(value.purge_due) then job.state.purge_due = value.purge_due end
		job.state.purge_told = value.purge_told == true or nil
	end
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

--- A folder as COPY_SCRIPT takes it.
local function destination(folder) return (folder:gsub("(.)/+$", "%1")) end

--- Adds one device's ledger to COPY_SCRIPT's arguments.
local function add_ledger(args, device)
	args[#args + 1] = device.folder .. "/data.sql"
	args[#args + 1] = "metrics/by_device/" .. device.id .. "/data.sql"
	-- The size of now ends a batch: this thread is the one that appends
	args[#args + 1] = string.format("%.0f", device.bytes)
end

--- The arguments of COPY_SCRIPT.
--- @return table args, boolean whole False when the disk refused to list a folder.
local function copy_arguments(ports, folder)
	-- The key first: a ledger copied without it could be opened by nobody
	local args = { destination(folder), "0", ports.vault_path(), "metrics/vault.key", "-" }
	local devices, devices_listed = ports.devices()
	for _, device in ipairs(devices) do
		if File.is_device_folder(device.id) then add_ledger(args, device) end
	end
	local hotstrings, hotstrings_listed = ports.hotstrings()
	for _, file in ipairs(hotstrings) do
		args[#args + 1] = file.path
		args[#args + 1] = "hotstrings/" .. file.name
		args[#args + 1] = "-"
	end
	return args, devices_listed ~= false and hotstrings_listed ~= false
end

--- Why nothing may be copied now, or nil.
local function refusal(ports, job, folder)
	if not folder then return NO_FOLDER end
	if ports.vault_state() ~= "unlocked" then return VAULT_LOCKED end
	if not ports.is_sealed() then return Data.not_sealed end
	if job.running then return COPY_FAILED .. "already-running" end
	return nil
end

--- Reads what COPY_SCRIPT printed: the paths in place, and the one it stopped on.
--- @return table copied, string|nil refused
local function outcome(stdout)
	local copied, refused = {}, nil
	for line in tostring(stdout or ""):gmatch("[^\n]+") do
		if line:sub(1, 1) == "!" then refused = line:sub(2) else copied[#copied + 1] = line end
	end
	return copied, refused
end

--- Runs COPY_SCRIPT, one at a time.
--- @param on_done function Receives the paths in place and why it stopped, nil when it did not.
local function run_copy(ports, job, args, on_done)
	job.running = true
	local script = COPY_SCRIPT:gsub("@(%l+)@", function(name) return ports.tool(name) end)
	ports.run(script, args, function(ok, stdout)
		job.running = false
		local copied, stopped_on = outcome(stdout)
		on_done(copied, not ok and COPY_FAILED .. (stopped_on or "interrupted") or nil)
	end)
end

--- Copies everything now.
--- @param on_done function Receives the result once.
local function copy_now(ports, job, on_done)
	local folder = remembered(ports, job).folder
	local function finish(copied, reason)
		if reason then ports.log("Statistics copy refused: " .. reason .. ".") end
		on_done({ ok = reason == nil, folder = folder, copied = copied, reason = reason })
	end
	local refused = refusal(ports, job, folder)
	if refused then return finish({}, refused) end
	local args, whole = copy_arguments(ports, folder)
	run_copy(ports, job, args, function(copied, reason)
		-- What could not be listed is missing from the copy, which is then still due
		if not reason and not whole then reason = COPY_FAILED .. File.UNREADABLE_FOLDER end
		-- A folder chosen meanwhile has not received this copy
		if not reason and remembered(ports, job).folder == folder
			and not remember(ports, job, { copied_at = ports.clock() }) then reason = COPY_FAILED .. "state" end
		finish(copied, reason)
	end)
end

--- Rewrites in the copy the ledger a purge rewrote here, and says once that the
--- copy still holds the old history when it cannot. A copy already running is
--- no failure: the refresh follows it.
local function refresh(ports, job)
	local state = remembered(ports, job)
	if not state.folder or job.running then return end
	job.refresh_at = ports.clock() + PURGE_RETRY_SECONDS
	local purge, device_id = job.purge, state.purge_due
	local function failed(reason)
		if remembered(ports, job).purge_told then return end
		ports.log("Statistics copy still holds the history a purge erased: " .. reason .. ".")
		remember(ports, job, { purge_told = true })
		ports.tell_stale()
	end
	local refused = refusal(ports, job, state.folder)
	if refused then return failed(refused) end
	local args = { destination(state.folder), "1" }
	for _, device in ipairs(ports.devices()) do
		if device.id == device_id then add_ledger(args, device) end
	end
	if #args == 2 then return failed(COPY_FAILED .. "no-ledger") end
	run_copy(ports, job, args, function(_, reason)
		if reason then return failed(reason) end
		-- What was just copied may not hold a purge made meanwhile, or went elsewhere
		if job.purge ~= purge or remembered(ports, job).folder ~= state.folder then job.refresh_at = nil; return end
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
---   vault_path = function() -> string, devices = as transfer_job.lua's,
---   hotstrings = function() -> { { name, path } }, listed: the *.toml files of <config>/hotstrings, listed as devices,
---   tell_stale = function(): tells the user the copy still holds the history a purge erased,
---   tool, run, log = as transfer_job.lua's }
--- @return table job { folder, set_folder, now, daily, purged, owes_refresh, retry_refresh }
function M.new(ports)
	for _, name in ipairs({ "read_state", "write_state", "clock", "vault_state", "is_sealed", "vault_path", "devices",
		"hotstrings", "tool", "run", "log", "tell_stale" }) do
		assert(type(ports[name]) == "function", "a backup job needs the port " .. name)
	end
	local job = { running = false, retry_at = nil, refresh_at = nil, purge = nil, state = nil }
	return {
		--- The chosen folder, or nil.
		--- @return string|nil
		folder = function() return remembered(ports, job).folder end,
		--- Chooses the folder. The next copy into it is due at once.
		--- @param path string Absolute path.
		--- @return boolean
		set_folder = function(path)
			assert(type(path) == "string" and path:sub(1, 1) == "/", "a copy folder is an absolute path")
			return remember(ports, job, { folder = path, copied_at = "none" })
		end,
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
			-- A table of its own tells this purge from one a running refresh already knows
			job.purge, job.refresh_at = {}, nil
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
