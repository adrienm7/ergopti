--- _shared/metrics/engine/transfer/backup_job.lua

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

--- Arguments: destination, then a source, its path in the copy and its size,
--- repeated; "-" copies the whole file. Prints each path once it is in place.
local COPY_SCRIPT = [[
set -u
target=$1; shift
[ -d "$target" ] || { echo "!folder"; exit 1; }
while [ "$#" -ge 3 ]; do
	path=$target/$2
	# The configuration folder itself is no copy: the live ledger would be replaced
	if [ "$1" -ef "$path" ]; then echo "!same-folder"; exit 1; fi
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

--- The remembered { folder, copied_at }, read once.
local function remembered(ports, job)
	if job.state then return job.state end
	local called, value = pcall(ports.json.decode, ports.read_state() or "{}")
	job.state = {}
	if called and type(value) == "table" then
		if type(value.folder) == "string" and value.folder ~= "" then job.state.folder = value.folder end
		if type(value.copied_at) == "number" then job.state.copied_at = value.copied_at end
	end
	return job.state
end

local function remember(ports, job, folder, copied_at)
	if ports.write_state(ports.json.encode({ folder = folder, copied_at = copied_at }) .. "\n") ~= true then return false end
	job.state = { folder = folder, copied_at = copied_at }
	return true
end

--- The arguments of COPY_SCRIPT.
local function copy_arguments(ports, folder)
	-- The key first: a ledger copied without it could be opened by nobody
	local args = { (folder:gsub("(.)/+$", "%1")), ports.vault_path(), "metrics/vault.key", "-" }
	local function add(...)
		for _, value in ipairs({ ... }) do args[#args + 1] = value end
	end
	for _, device in ipairs(ports.devices()) do
		if File.is_device_folder(device.id) then
			-- The size of now ends a batch: this thread is the one that appends
			add(device.folder .. "/data.sql", "metrics/by_device/" .. device.id .. "/data.sql",
				string.format("%.0f", device.bytes))
		end
	end
	for _, file in ipairs(ports.hotstrings()) do add(file.path, "hotstrings/" .. file.name, "-") end
	return args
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
	job.running = true
	local script = COPY_SCRIPT:gsub("@(%l+)@", function(name) return ports.tool(name) end)
	ports.run(script, copy_arguments(ports, folder), function(ok, stdout)
		job.running = false
		local copied, stopped_on = outcome(stdout)
		if not ok then return finish(copied, COPY_FAILED .. (stopped_on or "interrupted")) end
		finish(copied, not remember(ports, job, folder, ports.clock()) and COPY_FAILED .. "state" or nil)
	end)
end

--- Makes the day's copy when it is due. Cheap when it is not.
local function copy_daily(ports, job)
	local now, last = ports.clock(), remembered(ports, job)
	if not last.folder or job.running or not M.is_due(last.copied_at, now) then return end
	if job.retry_at and now < job.retry_at and now >= job.retry_at - M.RETRY_SECONDS then return end
	job.retry_at = now + M.RETRY_SECONDS
	copy_now(ports, job, function() end)
end

--- Builds one driver's backup job.
--- @param ports table {
---   read_state = function() -> string|nil, write_state = function(text) -> boolean: a small file of this computer,
---   json = { decode, encode }, clock = function() -> number: the time in seconds,
---   vault_state = function() -> string, is_sealed = function() -> boolean: no stored row is left in clear,
---   vault_path = function() -> string, devices = function() -> { id, folder, bytes } as transfer_job.lua's,
---   hotstrings = function() -> { { name, path } }: the *.toml files of <config>/hotstrings,
---   tool, run, log = as transfer_job.lua's }
--- @return table job { folder, set_folder, now, daily }
function M.new(ports)
	for _, name in ipairs({ "read_state", "write_state", "clock", "vault_state", "is_sealed", "vault_path", "devices",
		"hotstrings", "tool", "run", "log" }) do
		assert(type(ports[name]) == "function", "a backup job needs the port " .. name)
	end
	local job = { running = false, retry_at = nil, state = nil }
	return {
		--- The chosen folder, or nil.
		--- @return string|nil
		folder = function() return remembered(ports, job).folder end,
		--- Chooses the folder. The next copy into it is due at once.
		--- @param path string Absolute path.
		--- @return boolean
		set_folder = function(path)
			assert(type(path) == "string" and path:sub(1, 1) == "/", "a copy folder is an absolute path")
			return remember(ports, job, path, nil)
		end,
		now = function(on_done) copy_now(ports, job, on_done) end,
		daily = function() copy_daily(ports, job) end,
	}
end

return M
