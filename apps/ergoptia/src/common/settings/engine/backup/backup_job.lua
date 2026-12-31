--- common/settings/engine/backup/backup_job.lua

--- ==============================================================================
--- MODULE: Backup Job (Shared)
--- DESCRIPTION:
--- Writes and reads the backup file (backup_file.lua) on macOS and Linux: the
--- settings, the learned words and, when asked, the statistics of every computer.
--- metrics/engine/transfer/transfer_steps.lua holds the steps that take long.
---
--- FEATURES & RATIONALE:
--- 1. Nothing changes here before the file proved whole and every part of it could
---    be read. The settings come last: the program starts again after them.
---    Code that is not here yet comes only when someone said so.
--- 2. The slow derivation of a password runs in a child too, so the keyboard keeps
---    answering. Its input is a digest in a private file, never an argument.
--- 3. The openssl of macOS before 13 has no PBKDF2: perl, which every macOS ships,
---    takes its place there, with the same result.
--- ==============================================================================

local M = {}

local Codec = require("metrics.engine.privacy.vault_codec")
local Data = require("settings.engine.backup.backup_data")
local File = require("settings.engine.backup.backup_file")
local Steps = require("metrics.engine.transfer.transfer_steps")
local TransferFile = require("metrics.engine.transfer.transfer_file")
local Wrap = require("metrics.engine.privacy.vault_wrap")

--- Every program the scripts name, for the driver to resolve.
M.TOOLS = Steps.TOOLS

--- Arguments: work folder, rounds, salt. Prints "key=<hex>" among other lines.
local DERIVE_SCRIPT = [[
@openssl@ enc -aes-256-cbc -pbkdf2 -iter "$2" -md sha256 -S "$3" -pass "file:$1/secret" -P </dev/null
]]

--- The same derivation for an openssl without it. Same arguments.
local PERL_DERIVE_SCRIPT = [[
@perl@ -MDigest::SHA=hmac_sha256 -e '
	open(my $file, "<", "$ARGV[0]/secret") or exit 1;
	chomp(my $secret = <$file>);
	my $block = hmac_sha256(pack("H*", $ARGV[2]) . pack("N", 1), $secret);
	my $key = $block;
	for (2 .. $ARGV[1]) { $block = hmac_sha256($block, $secret); $key ^= $block; }
	print "key=", unpack("H*", $key), "\n";
' "$1" "$2" "$3"
]]





-- ===============================
-- ===============================
-- ======= 1/ The File Key =======
-- ===============================
-- ===============================

--- Derives the key of a password.
--- @param on_done function (raw key) or (nil, reason).
local function derive(ports, work, password, salt, iterations, on_done)
	if not ports.write(work .. "/secret", File.password_secret(password, ports.cipher().digest) .. "\n") then
		return on_done(nil, "write-failed")
	end
	local args = { work, string.format("%d", iterations), salt }
	local function attempt(script, otherwise)
		Steps.run(ports, script, args, function(ok, stdout)
			local key = ok and tostring(stdout or ""):match("key=(%x+)")
			if key and #key == Codec.KEY_BYTES * 2 then return on_done(Codec.from_hex(key:lower())) end
			if otherwise then return attempt(otherwise) end
			on_done(nil, "derive-failed")
		end)
	end
	attempt(DERIVE_SCRIPT, ports.old_openssl and PERL_DERIVE_SCRIPT or nil)
end

--- Wraps a new file key under the password, when there is one.
--- @param on_done function (line|false) of the header, or (nil, reason).
local function wrap_password(ports, work, password, key, on_done)
	if not password then return on_done(false) end
	local salt = Wrap.random_bytes(ports.cipher(), File.PASSWORD_SALT_BYTES)
	if not salt then return on_done(nil, "random-failed") end
	local salt_hex, iterations = Codec.to_hex(salt), File.PASSWORD_ITERATIONS
	derive(ports, work, password, salt_hex, iterations, function(password_key, reason)
		if not password_key then return on_done(nil, reason) end
		local envelope, seal_reason = Wrap.seal_text(ports.cipher(), password_key, Codec.to_hex(key))
		if not envelope then return on_done(nil, seal_reason) end
		on_done({ salt = salt_hex, iterations = iterations, envelope = envelope })
	end)
end

--- Wraps a new file key under the vault's folder key, when the vault is open.
--- @return table|false|nil part of the header, string|nil reason
local function wrap_vault(ports, key)
	local keyring = ports.keyring()
	if not keyring or keyring.state() ~= "unlocked" then return false end
	local text, reason = keyring.transfer_vault()
	if not text then return nil, reason end
	local envelope, seal_reason = keyring.seal_text(Codec.to_hex(key))
	if not envelope then return nil, seal_reason end
	return { text = text, envelope = envelope, folder_key = (keyring.active()) }
end

--- A file key read back from its envelope.
local function unwrapped(text)
	if type(text) ~= "string" or #text ~= Codec.KEY_BYTES * 2 or text:find("%X") then return nil end
	return Codec.from_hex(text)
end

--- Opens the file key with what the user typed: the recovery code when it is one, the
--- password otherwise.
--- @param on_done function (key) or (nil, reason).
local function open_key(ports, work, parts, secret, on_done)
	local keyring = ports.keyring()
	if parts.vault and keyring and Codec.parse_recovery_code(secret, ports.cipher().digest) then
		local transfer = keyring.open_transfer(parts.vault.text, secret)
		local key = transfer and unwrapped(transfer.open_text(parts.vault.envelope))
		if key then return on_done(key) end
	end
	if not parts.password then return on_done(nil, "wrong-secret") end
	derive(ports, work, secret, parts.password.salt, parts.password.iterations, function(password_key, reason)
		if not password_key then return on_done(nil, reason) end
		local key = unwrapped(Wrap.open_text(ports.cipher(), password_key, parts.password.envelope))
		if not key then return on_done(nil, "wrong-secret") end
		on_done(key)
	end)
end





-- =======================
-- =======================
-- ======= 2/ Save =======
-- =======================
-- =======================

--- Puts the settings and the words into the folder to archive.
--- @return integer|nil words Bytes of the learned words, string|nil reason
local function gather(ports, work)
	local files = work .. "/files"
	if not ports.make_folder(files) then return nil, "write-failed" end
	local saved, reason = ports.save_settings(files .. "/" .. Data.archive.settings)
	if not saved then return nil, reason or "settings-failed" end
	local words, words_reason = ports.words()
	if not words then return nil, words_reason or "words-not-ready" end
	if words ~= "" and not ports.write(files .. "/" .. Data.archive.words, words) then return nil, "write-failed" end
	return #words
end

--- The arguments that pack the statistics, or none of them.
--- @return table|nil args, integer|string computers or the reason
local function statistics(ports, work, wanted)
	if not wanted then return { work }, 0 end
	local args, count, listed = Steps.pack_arguments(ports, work)
	if not listed then return nil, TransferFile.UNREADABLE_FOLDER end
	return args, count
end

--- Seals the note of a packed payload, then puts the file in place.
local function seal(ports, work, request, key, header, note, finish)
	local envelope, reason = Wrap.seal_text(ports.cipher(), key, ports.json.encode(note))
	if not envelope then return finish(nil, reason) end
	header.note = envelope
	Steps.publish(ports, work, request.path, File.build_header(header), function(published, publish_reason)
		if not published then return finish(nil, publish_reason) end
		finish({ bytes = note.bytes, computers = note.computers, words_bytes = note.words_bytes })
	end)
end

local function save(ports, request, work, finish)
	local key, password = Wrap.random_bytes(ports.cipher(), Codec.KEY_BYTES), Wrap.random_bytes(ports.cipher(), Codec.KEY_BYTES)
	if not key or not password then return finish(nil, "random-failed") end
	local vault, vault_reason = wrap_vault(ports, key)
	if vault == nil then return finish(nil, vault_reason) end
	-- Their rows are sealed under the vault's key: without it they would never be read again
	if not vault and (request.statistics or not request.password) then return finish(nil, "vault-locked") end
	local words_bytes, gather_reason = gather(ports, work)
	if not words_bytes then return finish(nil, gather_reason) end
	local args, computers = statistics(ports, work, request.statistics)
	if not args then return finish(nil, computers) end
	wrap_password(ports, work, request.password, key, function(line, reason)
		if line == nil then return finish(nil, reason) end
		Steps.pack(ports, args, Codec.to_hex(password), function(sha256, bytes)
			if not sha256 then return finish(nil, bytes) end
			seal(ports, work, request, key, { password = line or nil, vault = vault or nil }, {
				password = Codec.to_hex(password), sha256 = sha256, bytes = bytes, system = ports.system,
				made_at = ports.now(), app_version = ports.app_version(), computers = computers, words_bytes = words_bytes,
				folder_key = vault and vault.folder_key or nil,
			}, finish)
		end)
	end)
end





-- ==========================
-- ==========================
-- ======= 3/ Restore =======
-- ==========================
-- ==========================

local function open(ports, path, secret, work, finish)
	local head = ports.read(path, File.max_header_bytes())
	if not head then return finish(nil, "unreadable") end
	local parts, reason = File.parse_header(head)
	if not parts then return finish(nil, reason) end
	open_key(ports, work, parts, secret, function(key, key_reason)
		if not key then return finish(nil, key_reason) end
		local text = Wrap.open_text(ports.cipher(), key, parts.note)
		local called, note = pcall(ports.json.decode, text or "")
		if not text or not called or not File.is_note(note) then return finish(nil, "damaged") end
		finish({ path = path, size = parts.size, note = note, vault_text = parts.vault and parts.vault.text })
	end)
end

--- Joins the learned words of the file to this computer's.
--- @return table|nil brought, string|nil reason
local function restore_words(ports, opened, work)
	if (opened.note.words_bytes or 0) == 0 then return {} end
	-- One byte more than the most accepted tells a file that is too long
	local text = ports.read(work .. "/files/" .. Data.archive.words, Data.archive.max_words_bytes + 1)
	if not text or #text > Data.archive.max_words_bytes then return nil, "damaged" end
	return ports.bring_words(text)
end

--- Brings the statistics of the file, then goes on.
local function restore_statistics(ports, opened, work, names, on_done)
	if names == "" then return on_done({ added = 0, kept = 0 }) end
	local folder_key = opened.note.folder_key
	if not opened.vault_text or not folder_key then return on_done(nil, "damaged") end
	local transfer, reason = ports.keyring().open_transfer(opened.vault_text, nil, Codec.from_hex(folder_key))
	if not transfer then return on_done(nil, reason) end
	Steps.install(ports, work, names, transfer, on_done)
end

--- Whether someone must first say if code that is not here yet may come in.
--- @param with_code boolean|nil Their answer.
--- @return table|boolean|nil asks { code, elsewhere, launchers } of what it holds, false for no question,
---   string|nil reason
local function asks_code(ports, settings, with_code)
	if with_code ~= nil then return false end
	return ports.holds_code(settings)
end

--- @param with_code boolean|nil Whether personal code comes too; nil when nobody was asked.
local function restore(ports, opened, with_code, work, finish)
	if not ports.words_ready() then return finish(nil, "words-not-ready") end
	Steps.unpack(ports, work, opened.path, opened.size, opened.note, function(names, reason)
		if not names then return finish(nil, reason) end
		local settings_folder = work .. "/files/" .. Data.archive.settings
		local asks, asks_reason = asks_code(ports, settings_folder, with_code)
		if asks == nil then return finish(nil, asks_reason or "settings-failed") end
		-- The question waits outside: nothing stays unpacked while someone thinks
		if asks then return finish({ asks_code = asks }) end
		restore_statistics(ports, opened, work, names, function(computers, statistics_reason)
			if not computers then return finish(nil, statistics_reason) end
			local words, words_reason = restore_words(ports, opened, work)
			if not words then return finish(nil, words_reason) end
			local settings, settings_reason, replaced = ports.restore_settings(settings_folder, opened.note.system, with_code)
			if not settings then return finish(nil, settings_reason or "settings-failed") end
			finish({ computers = computers, words = words, replaced = replaced and replaced.path })
		end)
	end)
end





-- =======================
-- =======================
-- ======= 4/ Jobs =======
-- =======================
-- =======================

--- Builds one driver's backup jobs.
--- @param ports table {
---   keyring = function() -> the open vault_keyring instance or nil,
---   tool = function(name) -> string: a program of TOOLS as a shell word,
---   run = function(script, args, on_done(ok, stdout)): a /bin/sh child, its arguments apart,
---   work_folder = function() -> string|nil: a new folder no one else can read,
---   remove_work = function(path), write = function(path, text) -> boolean: a private file,
---   read = function(path, count) -> string|nil: its first bytes,
---   metrics_dir = function() -> string, json = { decode, encode }, log = function(message),
---   devices = function() -> { { id, folder, bytes } }, listed: false when the disk refused to list some,
---   cipher = function() -> { digest, random, aes_encrypt, aes_decrypt }: the ports of vault_keyring.lua,
---   old_openssl = boolean: whether this system may have an openssl without PBKDF2,
---   system = string, app_version = function() -> string, now = function() -> string: UTC, ISO 8601,
---   make_folder = function(path) -> boolean,
---   save_settings = function(folder) -> boolean, reason: copies them into a new folder,
---   holds_code = function(folder) -> { code = boolean, elsewhere = { system }, launchers = count }|false|nil, reason: the code
---     and the keys that start a program they bring and that are not here,
---   restore_settings = function(folder, system, with_code) -> boolean, reason, { path }: from the system that
---     made them, and where what they replaced is kept,
---   words_ready = function() -> boolean, words = function() -> string|nil, reason: "" when none,
---   bring_words = function(text) -> table|nil, reason }
--- @return table jobs { save, open, restore }
function M.new(ports)
	for _, name in ipairs({ "keyring", "tool", "run", "work_folder", "remove_work", "write", "read", "metrics_dir",
		"devices", "log", "now", "make_folder", "save_settings", "holds_code", "restore_settings", "words_ready", "words",
		"bring_words", "cipher", "app_version" }) do
		assert(type(ports[name]) == "function", "a backup job needs the port " .. name)
	end
	assert(type(ports.json) == "table", "a backup job needs a JSON codec")
	assert(type(ports.system) == "string", "a backup says where it comes from")
	return {
		--- @param request table { path, password = string|nil, statistics = boolean }. Without a
		---   password the file opens with the recovery code alone.
		--- @param on_done function ({ bytes, computers, words_bytes }) or (nil, reason).
		save = function(request, on_done)
			if request.password and not File.is_long_enough(request.password) then return on_done(nil, "short-password") end
			Steps.with_work(ports, on_done, function(work, finish) save(ports, request, work, finish) end)
		end,
		--- @param secret string The password or the recovery code, as typed.
		--- @param on_done function (opened) for restore(), its `note` saying what is in the
		---   file, or (nil, reason): "not-a-backup", "newer", "damaged", "wrong-secret", …
		open = function(path, secret, on_done)
			Steps.with_work(ports, on_done, function(work, finish) open(ports, path, secret, work, finish) end)
		end,
		--- @param opened table From open().
		--- @param on_done function ({ computers = { added, kept }, words, replaced = the folder of what was replaced }), ({ asks_code = { code, elsewhere, launchers } })
		---   when nothing changed because someone must answer about its code, or (nil, reason).
		--- @param with_code boolean|nil That answer: whether personal code comes too.
		restore = function(opened, on_done, with_code)
			Steps.with_work(ports, on_done, function(work, finish) restore(ports, opened, with_code, work, finish) end)
		end,
	}
end

return M
