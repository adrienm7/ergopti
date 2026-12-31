--- common/metrics/engine/transfer/transfer_steps.lua

--- ==============================================================================
--- MODULE: Sealed Archive Steps (Shared)
--- DESCRIPTION:
--- The long steps of the backup file (settings/engine/backup/backup_job.lua) on macOS
--- and Linux: a folder becomes one compressed and encrypted payload, comes back whole or
--- not at all, and the statistics of other computers join this one's.
---
--- FEATURES & RATIONALE:
--- 1. The long work runs in child processes, one short shell script at a time:
---    the driver's thread serves the keyboard. Each step writes a file, so every
---    program's own exit status is read and no pipeline can hide a failure.
--- 2. No secret in an argument: the payload's password is written to a private
---    file openssl reads, and a script receives paths only.
--- 3. A ledger is copied up to the size it had when the job started. Appends are
---    whole batches made by this same thread, so that size ends a batch.
--- 4. An imported device.json no longer claims its host: after a reinstall the
---    same computer would otherwise find two folders that say they are it.
--- ==============================================================================

local M = {}

local File = require("metrics.engine.transfer.transfer_file")

local OPENSSL_ENC = "@openssl@ enc -aes-256-cbc -md sha256"

-- Prints "<sha256> <bytes>" of the file "$payload".
local DESCRIBE = [[
digest=$(@openssl@ dgst -sha256 "$payload") || exit 1
bytes=$(@wc@ -c <"$payload") || exit 1
printf '%s %s\n' "${digest##* }" "$((bytes + 0))"
]]

--- Arguments: work folder, then a device id, its folder and its ledger size, repeated.
local PACK_SCRIPT = [[
set -u
work=$1; shift
while [ "$#" -ge 3 ]; do
	@mkdir@ -p "$work/files/by_device/$1" || exit 1
	@cp@ "$2/device.json" "$work/files/by_device/$1/device.json" || exit 1
	@head@ -c "$3" "$2/data.sql" >"$work/files/by_device/$1/data.sql" || exit 1
	shift 3
done
for entry in "$work/files"/*; do set -- "$@" "${entry##*/}"; done
@tar@ -C "$work/files" -cf "$work/files.tar" "$@" || exit 1
@rm@ -rf "$work/files"
@gzip@ -f "$work/files.tar" || exit 1
payload=$work/payload
]] .. OPENSSL_ENC .. [[ -salt -pass "file:$work/password" -in "$work/files.tar.gz" -out "$payload" || exit 1
]] .. DESCRIBE

--- Arguments: work folder, destination.
local PUBLISH_SCRIPT = [[
set -u
@cat@ "$1/header" "$1/payload" >"$2.part" || { @rm@ -f "$2.part"; exit 1; }
# mv puts a file inside a folder of that name, and says it succeeded
[ ! -d "$2" ] && @mv@ -f "$2.part" "$2" || { @rm@ -f "$2.part"; exit 1; }
]]

--- Arguments: work folder, backup file, position of the payload's first byte.
local SPLIT_SCRIPT = [[
set -u
payload=$1/payload
@tail@ -c "+$3" "$2" >"$payload" || exit 1
]] .. DESCRIBE

-- Before anything is unpacked: names that stay in the folder, files and folders only.
-- tar writes a line break inside a name as an escape, so a line is an entry.
local INSPECT = [[
LC_ALL=C @tar@ -tf "$1/files.tar" >"$1/names" || exit 1
LC_ALL=C @tar@ -tvf "$1/files.tar" >"$1/kinds" || exit 1
while IFS= read -r name; do
	case "/$name/" in //*|*/../*) echo "an entry leaves the folder" >&2; exit 1 ;; esac
done <"$1/names"
while IFS= read -r kind; do
	case "$kind" in -*|d*) ;; *) echo "an entry is neither a file nor a folder" >&2; exit 1 ;; esac
done <"$1/kinds"
]]

--- Arguments: work folder. Prints one device folder name a line.
local UNPACK_SCRIPT = [[
set -u
]] .. OPENSSL_ENC .. [[ -d -pass "file:$1/password" -in "$1/payload" -out "$1/files.tar.gz" || exit 1
@gzip@ -df "$1/files.tar.gz" || exit 1
]] .. INSPECT .. [[
@mkdir@ "$1/files" || exit 1
@tar@ -C "$1/files" -xf "$1/files.tar" || exit 1
@rm@ -f "$1/files.tar" "$1/payload"
[ -z "$(@find@ "$1/files" -type l)" ] || exit 1
for folder in "$1"/files/by_device/*/; do
	folder=${folder%/}
	if [ -f "$folder/data.sql" ] && [ -f "$folder/device.json" ]; then printf '%s\n' "${folder##*/}"; fi
done
]]

--- Arguments: work folder, by_device folder, then device ids. Prints "added" or "kept" a line.
local INSTALL_SCRIPT = [[
set -u
work=$1; target=$2; shift 2
@mkdir@ -p "$target" || exit 1
for id in "$@"; do
	if [ -e "$target/$id" ]; then echo kept; continue; fi
	# Beside by_device, never in it: a half-made folder there refuses the next start
	stage=${target%/by_device}/.$id.importing
	@rm@ -rf "$stage"
	# A full disk needs its room back
	@mkdir@ "$stage" \
		&& @cp@ "$work/files/by_device/$id/device.json" "$work/files/by_device/$id/data.sql" "$stage/" \
		&& @mv@ "$stage" "$target/$id" || { @rm@ -rf "$stage"; exit 1; }
	echo added
done
]]

--- Every program the scripts name, for the driver to resolve.
M.TOOLS = { "cat", "cp", "find", "gzip", "head", "mkdir", "mv", "openssl", "rm", "tail", "tar", "wc" }





-- ========================
-- ========================
-- ======= 1/ Steps =======
-- ========================
-- ========================

--- Reads the "<sha256> <bytes>" line of a script.
local function described(stdout)
	local sha256, bytes = tostring(stdout or ""):match("^(%x+) (%d+)%s*$")
	if not sha256 or #sha256 ~= 64 then return nil end
	return sha256:lower(), tonumber(bytes)
end

--- Runs one of the scripts above in a child.
--- @param on_done function (ok, stdout) once.
function M.run(ports, template, args, on_done)
	ports.run((template:gsub("@(%l+)@", function(name) return ports.tool(name) end)), args, on_done)
end

--- Runs steps over one work folder and always removes it.
--- @param on_done function (result) or (nil, reason).
--- @param body function (work, finish)
function M.with_work(ports, on_done, body)
	local work = ports.work_folder()
	if not work then return on_done(nil, "no-work-folder") end
	local finished = false
	local function finish(result, reason)
		if finished then return end
		finished = true
		ports.remove_work(work)
		if result == nil then ports.log("Backup refused: " .. tostring(reason) .. ".") end
		on_done(result, reason)
	end
	body(work, finish)
end

--- The arguments of PACK_SCRIPT.
--- @return table args, integer count The number of computers, boolean listed
---   False when the disk refused to list them all.
function M.pack_arguments(ports, work)
	local args, count = { work }, 0
	local devices, listed = ports.devices()
	for _, device in ipairs(devices) do
		if File.is_device_folder(device.id) then
			for _, value in ipairs({ device.id, device.folder, string.format("%.0f", device.bytes) }) do args[#args + 1] = value end
			count = count + 1
		end
	end
	return args, count, listed ~= false
end

--- Archives, compresses and encrypts "<work>/files" and the ledgers of the arguments.
--- @param args table From pack_arguments().
--- @param password string The payload's password, hex.
--- @param on_done function (sha256, bytes) of the payload, or (nil, reason).
function M.pack(ports, args, password, on_done)
	if not ports.write(args[1] .. "/password", password .. "\n") then return on_done(nil, "write-failed") end
	M.run(ports, PACK_SCRIPT, args, function(ok, stdout)
		local sha256, bytes = described(stdout)
		if not ok or not sha256 then return on_done(nil, "pack-failed") end
		on_done(sha256, bytes)
	end)
end

--- Puts a header and the packed payload in place as one file.
--- @param on_done function (published, reason)
function M.publish(ports, work, path, header, on_done)
	if not ports.write(work .. "/header", header) then return on_done(false, "write-failed") end
	M.run(ports, PUBLISH_SCRIPT, { work, path }, function(published) on_done(published, "publish-failed") end)
end

--- Proves a file's payload whole, then decrypts it into "<work>/files".
--- @param size integer Bytes before the payload.
--- @param note table { password, sha256, bytes } of the payload.
--- @param on_done function (names) the device folders in it, one a line, or (nil, reason).
function M.unpack(ports, work, path, size, note, on_done)
	M.run(ports, SPLIT_SCRIPT, { work, path, string.format("%.0f", size + 1) }, function(ok, stdout)
		local sha256, bytes = described(stdout)
		if not ok or not sha256 then return on_done(nil, "split-failed") end
		if sha256 ~= note.sha256 or bytes ~= note.bytes then return on_done(nil, "damaged") end
		if not ports.write(work .. "/password", note.password .. "\n") then return on_done(nil, "write-failed") end
		M.run(ports, UNPACK_SCRIPT, { work }, function(unpacked, names)
			if not unpacked then return on_done(nil, "unpack-failed") end
			on_done(names)
		end)
	end)
end





-- ==============================
-- ==============================
-- ======= 2/ Statistics ========
-- ==============================
-- ==============================

--- Drops the claim of an imported device.json on this computer.
local function detach(ports, path)
	local text = ports.read(path, File.max_device_bytes())
	local called, device = pcall(ports.json.decode, text or "")
	if not called or type(device) ~= "table" then return false end
	local host = type(device.host_signature) == "string" and device.host_signature or ""
	-- Never left empty: Windows refuses a folder that names no host
	if host:sub(1, 12) ~= "transferred:" then device.host_signature = "transferred:" .. host end
	return ports.write(path, ports.json.encode(device) .. "\n")
end

--- The arguments of INSTALL_SCRIPT for the unpacked device folders.
--- @param names string What UNPACK_SCRIPT printed.
--- @return table|nil args, string|nil reason
local function install_arguments(ports, work, names)
	local args = { work, (ports.metrics_dir():gsub("/+$", "")) .. "/by_device" }
	for id in tostring(names or ""):gmatch("[^\n]+") do
		if not File.is_device_folder(id) then return nil, "damaged" end
		if not detach(ports, work .. "/files/by_device/" .. id .. "/device.json") then return nil, "damaged" end
		args[#args + 1] = id
	end
	if #args == 2 then return nil, "nothing-to-transfer" end
	return args
end

--- Moves the unpacked device folders into this computer's.
--- @param names string From unpack().
--- @param transfer table From the keyring's open_transfer(): makes the rows readable here.
--- @param on_done function ({ added, kept }) computers added and already there, or (nil, reason).
function M.install(ports, work, names, transfer, on_done)
	local args, reason = install_arguments(ports, work, names)
	if not args then return on_done(nil, reason) end
	-- The key first: a stop after this point leaves nothing unreadable
	local adopted, adopt_reason = transfer.adopt()
	if not adopted then return on_done(nil, adopt_reason) end
	M.run(ports, INSTALL_SCRIPT, args, function(installed, outcome)
		if not installed then return on_done(nil, "install-failed") end
		local _, added = outcome:gsub("added\n", "")
		local _, kept = outcome:gsub("kept\n", "")
		on_done({ added = added, kept = kept })
	end)
end

return M
