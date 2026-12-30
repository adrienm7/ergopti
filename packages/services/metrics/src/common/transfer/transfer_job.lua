--- common/metrics/engine/transfer/transfer_job.lua

--- ==============================================================================
--- MODULE: Statistics Transfer Job (Shared)
--- DESCRIPTION:
--- Writes and reads the statistics transfer file (transfer_file.lua) on macOS and
--- Linux: the ledgers of every device of the metrics folder are archived,
--- compressed and encrypted into one file, and brought back on another computer.
--- transfer_steps.lua holds the steps themselves.
---
--- FEATURES & RATIONALE:
--- 1. The import changes nothing before the file proved whole: the recovery code
---    opens the header, the sealed digest covers the payload, and only then is
---    it decrypted. A device folder that already exists is kept as it is.
--- ==============================================================================

local M = {}

local Codec = require("metrics.engine.privacy.vault_codec")
local File = require("metrics.engine.transfer.transfer_file")
local Steps = require("metrics.engine.transfer.transfer_steps")

--- Every program the steps name, for the driver to resolve.
M.TOOLS = Steps.TOOLS





-- =========================
-- =========================
-- ======= 1/ Export =======
-- =========================
-- =========================

--- Writes every device's statistics into one file.
local function export(ports, path, work, finish)
	local vault_text, vault_reason = ports.keyring().transfer_vault()
	if not vault_text then return finish(nil, vault_reason) end
	local args, count, listed = Steps.pack_arguments(ports, work)
	if not listed then return finish(nil, File.UNREADABLE_FOLDER) end
	if count == 0 then return finish(nil, "nothing-to-transfer") end
	local secret = ports.random(File.PASSWORD_HEX_LENGTH / 2)
	if not secret then return finish(nil, "random-failed") end
	local password = Codec.to_hex(secret)
	Steps.pack(ports, args, password, function(sha256, bytes)
		if not sha256 then return finish(nil, bytes) end
		local envelope, reason = ports.keyring().seal_text(File.note(password, sha256, bytes))
		if not envelope then return finish(nil, reason) end
		Steps.publish(ports, work, path, File.build_header(vault_text, envelope), function(published, publish_reason)
			if not published then return finish(nil, publish_reason) end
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

--- Brings the statistics of an opened transfer into this computer's folder.
local function import(ports, opened, work, finish)
	Steps.unpack(ports, work, opened.path, opened.size, opened.note, function(names, reason)
		if not names then return finish(nil, reason) end
		Steps.install(ports, work, names, opened.transfer, finish)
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
			Steps.with_work(ports, on_done, function(work, finish) export(ports, path, work, finish) end)
		end,
		--- @return table|nil opened For import().
		--- @return string|nil reason "not-a-transfer", "damaged", "malformed" or "check-mismatch" (the code as typed), "wrong-code", …
		open = function(path, code) return open(ports, path, code) end,
		--- @param opened table From open().
		--- @param on_done function ({ added, kept }) computers added and already there, or (nil, reason).
		import = function(opened, on_done)
			Steps.with_work(ports, on_done, function(work, finish) import(ports, opened, work, finish) end)
		end,
	}
end

return M
