--- _shared/metrics/engine/transfer/transfer_job.lua

--- ==============================================================================
--- MODULE: Statistics Transfer Job (Shared)
--- DESCRIPTION:
--- Writes and reads the statistics transfer file (transfer_file.lua) on macOS and
--- Linux: the ledgers of every device of the metrics folder are archived,
--- compressed and encrypted into one file, and brought back on another computer.
---
--- FEATURES & RATIONALE:
--- 1. The long work runs in child processes, one short shell script at a time:
---    the driver's thread serves the keyboard. Each step writes a file, so every
---    program's own exit status is read and no pipeline can hide a failure.
--- 2. No secret in an argument: the payload's password is written to a private
---    file openssl reads, and a script receives paths only.
--- 3. A ledger is copied up to the size it had when the job started. Appends are
---    whole batches made by this same thread, so that size ends a batch.
--- 4. The import changes nothing before the file proved whole: the recovery code
---    opens the header, the sealed digest covers the payload, and only then is
---    it decrypted. A device folder that already exists is kept as it is.
--- 5. An imported device.json no longer claims its host: after a reinstall the
---    same computer would otherwise find two folders that say they are it.
--- ==============================================================================

local M = {}

local Codec = require("metrics.engine.privacy.vault_codec")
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
@tar@ -C "$work/files" -cf "$work/files.tar" by_device || exit 1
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

--- Arguments: work folder, transfer file, position of the payload's first byte.
local SPLIT_SCRIPT = [[
set -u
payload=$1/payload
@tail@ -c "+$3" "$2" >"$payload" || exit 1
]] .. DESCRIBE

--- Arguments: work folder. Prints one device folder name a line.
local UNPACK_SCRIPT = [[
set -u
]] .. OPENSSL_ENC .. [[ -d -pass "file:$1/password" -in "$1/payload" -out "$1/files.tar.gz" || exit 1
@gzip@ -df "$1/files.tar.gz" || exit 1
@mkdir@ "$1/files" || exit 1
@tar@ -C "$1/files" -xf "$1/files.tar" || exit 1
@rm@ -f "$1/files.tar" "$1/payload"
for folder in "$1"/files/by_device/*/; do
	folder=${folder%/}
	if [ -L "$folder" ] || [ -L "$folder/data.sql" ] || [ -L "$folder/device.json" ]; then exit 1; fi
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
	@mkdir@ "$stage" || exit 1
	@cp@ "$work/files/by_device/$id/device.json" "$work/files/by_device/$id/data.sql" "$stage/" || exit 1
	@mv@ "$stage" "$target/$id" || exit 1
	echo added
done
]]

--- Every program the scripts name, for the driver to resolve.
M.TOOLS = { "cat", "cp", "gzip", "head", "mkdir", "mv", "openssl", "rm", "tail", "tar", "wc" }

--- Reads the "<sha256> <bytes>" line of a script.
local function described(stdout)
	local sha256, bytes = tostring(stdout or ""):match("^(%x+) (%d+)%s*$")
	if not sha256 or #sha256 ~= 64 then return nil end
	return sha256:lower(), tonumber(bytes)
end

--- Runs one of the scripts above in a child.
--- @param on_done function (ok, stdout) once.
local function run(ports, template, args, on_done)
	ports.run((template:gsub("@(%l+)@", function(name) return ports.tool(name) end)), args, on_done)
end

--- Runs steps over one work folder and always removes it.
--- @param on_done function (result) or (nil, reason).
--- @param body function (work, finish)
local function with_work(ports, on_done, body)
	local work = ports.work_folder()
	if not work then return on_done(nil, "no-work-folder") end
	local finished = false
	local function finish(result, reason)
		if finished then return end
		finished = true
		ports.remove_work(work)
		if result == nil then ports.log("Statistics transfer refused: " .. tostring(reason) .. ".") end
		on_done(result, reason)
	end
	body(work, finish)
end





-- =========================
-- =========================
-- ======= 1/ Export =======
-- =========================
-- =========================

--- The arguments of PACK_SCRIPT.
--- @return table args, integer count The number of computers, boolean listed
---   False when the disk refused to list them all.
local function pack_arguments(ports, work)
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

--- Seals the payload's description and puts header and payload in place.
local function publish(ports, work, path, vault_text, note, on_done)
	local envelope, reason = ports.keyring().seal_text(note)
	if not envelope then return on_done(false, reason) end
	if not ports.write(work .. "/header", File.build_header(vault_text, envelope)) then return on_done(false, "write-failed") end
	run(ports, PUBLISH_SCRIPT, { work, path }, function(published) on_done(published, "publish-failed") end)
end

--- Writes every device's statistics into one file.
local function export(ports, path, work, finish)
	local vault_text, vault_reason = ports.keyring().transfer_vault()
	if not vault_text then return finish(nil, vault_reason) end
	local args, count, listed = pack_arguments(ports, work)
	if not listed then return finish(nil, File.UNREADABLE_FOLDER) end
	if count == 0 then return finish(nil, "nothing-to-transfer") end
	local secret = ports.random(File.PASSWORD_HEX_LENGTH / 2)
	if not secret then return finish(nil, "random-failed") end
	local password = Codec.to_hex(secret)
	if not ports.write(work .. "/password", password .. "\n") then return finish(nil, "write-failed") end
	run(ports, PACK_SCRIPT, args, function(ok, stdout)
		local sha256, bytes = described(stdout)
		if not ok or not sha256 then return finish(nil, "pack-failed") end
		publish(ports, work, path, vault_text, File.note(password, sha256, bytes), function(published, reason)
			if not published then return finish(nil, reason) end
			finish(count)
		end)
	end)
end





-- =========================
-- =========================
-- ======= 2/ Import =======
-- =========================
-- =========================

--- Opens a transfer file with its recovery code. Nothing is written yet.
local function open(ports, path, code)
	local head = ports.read(path, File.MAX_HEADER_BYTES)
	if not head then return nil, "unreadable" end
	local parts, reason = File.parse_header(head)
	if not parts then return nil, reason end
	local transfer, open_reason = ports.keyring().open_transfer(parts.vault_text, code)
	if not transfer then return nil, open_reason end
	local note = File.parse_note(transfer.open_text(parts.envelope))
	if not note then return nil, "damaged" end
	return { path = path, size = parts.size, note = note, transfer = transfer }
end

--- Drops the claim of an imported device.json on this computer.
local function detach(ports, path)
	local text = ports.read(path, File.MAX_HEADER_BYTES)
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
local function install(ports, opened, work, names, finish)
	local args, reason = install_arguments(ports, work, names)
	if not args then return finish(nil, reason) end
	-- The key first: a stop after this point leaves nothing unreadable
	local adopted, adopt_reason = opened.transfer.adopt()
	if not adopted then return finish(nil, adopt_reason) end
	run(ports, INSTALL_SCRIPT, args, function(installed, outcome)
		if not installed then return finish(nil, "install-failed") end
		local _, added = outcome:gsub("added\n", "")
		local _, kept = outcome:gsub("kept\n", "")
		finish({ added = added, kept = kept })
	end)
end

--- Brings the statistics of an opened transfer into this computer's folder.
local function import(ports, opened, work, finish)
	run(ports, SPLIT_SCRIPT, { work, opened.path, string.format("%.0f", opened.size + 1) }, function(ok, stdout)
		local sha256, bytes = described(stdout)
		if not ok or not sha256 then return finish(nil, "split-failed") end
		if sha256 ~= opened.note.sha256 or bytes ~= opened.note.bytes then return finish(nil, "damaged") end
		if not ports.write(work .. "/password", opened.note.password .. "\n") then return finish(nil, "write-failed") end
		run(ports, UNPACK_SCRIPT, { work }, function(unpacked, names)
			if not unpacked then return finish(nil, "unpack-failed") end
			install(ports, opened, work, names, finish)
		end)
	end)
end





-- =======================
-- =======================
-- ======= 3/ Jobs =======
-- =======================
-- =======================

--- Builds one driver's transfer jobs.
--- @param ports table {
---   keyring = function() -> the open keyring,
---   tool = function(name) -> string: a program of M.TOOLS as a shell word, by absolute path,
---   run = function(script, args, on_done): runs a script in a child; on_done(ok, stdout) once,
---   work_folder = function() -> string|nil: a new private folder, on a disk with room,
---   remove_work = function(path): removes that folder and what it holds,
---   write = function(path, text) -> boolean, readable by the user alone,
---   read = function(path, count) -> string|nil: the first bytes of a file,
---   random = function(count) -> string|nil,
---   metrics_dir = function() -> string,
---   devices = function() -> table, listed: { id, folder, bytes } of every by_device folder with a ledger,
---   listed false when the disk refused to list them,
---   json = { decode, encode }, log = function(message): a failure's detail }
--- @return table jobs { export, open, import }
function M.new(ports)
	for _, name in ipairs({ "keyring", "tool", "run", "work_folder", "remove_work", "write", "read", "random",
		"metrics_dir", "devices", "log" }) do
		assert(type(ports[name]) == "function", "a transfer job needs the port " .. name)
	end
	return {
		--- @param path string Destination, replaced when it exists.
		--- @param on_done function (devices) the number of computers in it, or (nil, reason).
		export = function(path, on_done)
			with_work(ports, on_done, function(work, finish) export(ports, path, work, finish) end)
		end,
		--- @return table|nil opened For import().
		--- @return string|nil reason "not-a-transfer", "damaged", "malformed" or "check-mismatch" (the code as typed), "wrong-code", …
		open = function(path, code) return open(ports, path, code) end,
		--- @param opened table From open().
		--- @param on_done function ({ added, kept }) computers added and already there, or (nil, reason).
		import = function(opened, on_done)
			with_work(ports, on_done, function(work, finish) import(ports, opened, work, finish) end)
		end,
	}
end

return M
