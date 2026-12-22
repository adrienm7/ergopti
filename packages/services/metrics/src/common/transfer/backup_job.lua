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

M.NO_FOLDER = "no-backup-folder"
M.VAULT_LOCKED = "vault-locked"
M.COPY_FAILED = "copy-failed:"

--- Time between two automatic copies.
M.INTERVAL_SECONDS = 24 * 60 * 60

--- Time before an automatic copy that failed is tried again.
M.RETRY_SECONDS = 60 * 60

--- Arguments: destination, then a source, its path in the copy and its size,
--- repeated; "-" copies the whole file. Prints each path once it is in place.
M.COPY_SCRIPT = [[
set -u
target=$1; shift
[ -d "$target" ] || { echo "!folder"; exit 1; }
while [ "$#" -ge 3 ]; do
	path=$target/$2
	# The configuration folder itself is no copy: the live ledger would be replaced
	if [ "$1" -ef "$path" ]; then echo "!same-folder"; exit 1; fi
	@mkdir@ -p "${path%/*}" || { echo "!$2"; exit 1; }
	if [ "$3" = - ]; then @cp@ "$1" "$path.part"; else @head@ -c "$3" "$1" >"$path.part"; fi || { @rm@ -f "$path.part"; echo "!$2"; exit 1; }
	@mv@ -f "$path.part" "$path" || { @rm@ -f "$path.part"; echo "!$2"; exit 1; }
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
	local job, running, retry_at = {}, false, nil
	local state = nil

	--- The remembered { folder, copied_at }, read once.
	local function remembered()
		if state then return state end
		local called, value = pcall(ports.json.decode, ports.read_state() or "{}")
		state = {}
		if called and type(value) == "table" then
			if type(value.folder) == "string" and value.folder ~= "" then state.folder = value.folder end
			if type(value.copied_at) == "number" then state.copied_at = value.copied_at end
		end
		return state
	end

	local function remember(folder, copied_at)
		if ports.write_state(ports.json.encode({ folder = folder, copied_at = copied_at }) .. "\n") ~= true then return false end
		state = { folder = folder, copied_at = copied_at }
		return true
	end

	--- The chosen folder, or nil.
	--- @return string|nil
	function job.folder() return remembered().folder end

	--- Chooses the folder. The next copy into it is due at once.
	--- @param path string Absolute path.
	--- @return boolean
	function job.set_folder(path)
		assert(type(path) == "string" and path:sub(1, 1) == "/", "a copy folder is an absolute path")
		return remember(path, nil)
	end

	--- Copies everything now.
	--- @param on_done function Receives the result once.
	function job.now(on_done)
		local folder = job.folder()
		local function finish(copied, reason)
			running = false
			if not reason and not remember(folder, ports.clock()) then reason = M.COPY_FAILED .. "state" end
			if reason then ports.log("Statistics copy refused: " .. reason .. ".") end
			on_done({ ok = reason == nil, folder = folder, copied = copied, reason = reason })
		end
		if not folder then return finish({}, M.NO_FOLDER) end
		if ports.vault_state() ~= "unlocked" then return finish({}, M.VAULT_LOCKED) end
		if not ports.is_sealed() then return finish({}, M.COPY_FAILED .. "ledger-not-sealed") end
		if running then
			return on_done({ ok = false, folder = folder, copied = {}, reason = M.COPY_FAILED .. "already-running" })
		end
		running = true
		local args = { (folder:gsub("(.)/+$", "%1")) }
		local function add(source, path, size)
			for _, value in ipairs({ source, path, size }) do args[#args + 1] = value end
		end
		-- The key first: a ledger copied without it could be opened by nobody
		add(ports.vault_path(), "metrics/vault.key", "-")
		for _, device in ipairs(ports.devices()) do
			if File.is_device_folder(device.id) then
				-- The size of now ends a batch: this thread is the one that appends
				add(device.folder .. "/data.sql", "metrics/by_device/" .. device.id .. "/data.sql",
					string.format("%.0f", device.bytes))
			end
		end
		for _, file in ipairs(ports.hotstrings()) do add(file.path, "hotstrings/" .. file.name, "-") end
		ports.run((M.COPY_SCRIPT:gsub("@(%l+)@", function(name) return ports.tool(name) end)), args, function(ok, stdout)
			local copied, refused = {}, nil
			for line in tostring(stdout or ""):gmatch("[^\n]+") do
				if line:sub(1, 1) == "!" then refused = line:sub(2) else copied[#copied + 1] = line end
			end
			finish(copied, not ok and M.COPY_FAILED .. (refused or "interrupted") or nil)
		end)
	end

	--- Makes the day's copy when it is due. Cheap when it is not.
	function job.daily()
		local now = ports.clock()
		local last = remembered()
		if not last.folder or running or not M.is_due(last.copied_at, now) then return end
		if retry_at and now < retry_at and now >= retry_at - M.RETRY_SECONDS then return end
		retry_at = now + M.RETRY_SECONDS
		job.now(function() end)
	end

	return job
end

return M
