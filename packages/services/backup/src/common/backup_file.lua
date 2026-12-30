--- common/settings/engine/backup/backup_file.lua

--- ==============================================================================
--- MODULE: Backup File (Shared)
--- DESCRIPTION:
--- The format of the file « Sauvegarder… » writes and « Restaurer… » reads on
--- Windows, macOS and Linux. The three replay the vectors of
--- common/tests/corpus/backup/backup_vectors.json.
---
--- LAYOUT:
---   ergopti-backup-v1
---   password:<salt>:<rounds>:<envelope of the file key>   (absent from a daily copy)
---   vault:<envelope of the file key, under the folder key>  (absent without a vault)
---   <the vault file without its device lines>               (absent without a vault)
---   note:<envelope of the note, under the file key>
---   <empty line>
---   <openssl enc -aes-256-cbc -md sha256 -salt of a tar.gz>
---
--- FEATURES & RATIONALE:
--- 1. One random key per file, wrapped twice: under the password chosen for the
---    file, and under the vault's folder key, which the recovery code opens. Either
---    is enough, and neither can be guessed from the other.
--- 2. The note says what the file holds, so the window can show it before anything
---    is unpacked. It also carries the payload's password, size and SHA-256: its MAC
---    covers every byte of the file.
--- 3. The vault's folder key is in the note: the statistics are sealed under it,
---    and a file opened with its password must let them be read too.
--- 4. A password is hashed with a context before the slow derivation, so its
---    length and its characters never meet a limit of the program that derives.
--- ==============================================================================

local M = {}

local Codec = require("metrics.engine.privacy.vault_codec")
local Data = require("settings.engine.backup.backup_data")

--- Extension of a backup file.
M.EXTENSION = Data.file.extension

--- Fewest characters of a chosen password.
M.SHORTEST_PASSWORD = Data.password.shortest

--- Longest header a reader accepts. Read when asked: a window that only names
--- the extension must not need the registry.
--- @return integer bytes
function M.max_header_bytes()
	return require("core.timing.engine.timings").count("limits", "transfer_header_bytes")
end

--- PBKDF2 rounds of a new password (OWASP's floor for HMAC-SHA256).
M.PASSWORD_ITERATIONS = Data.password.iterations

--- Bytes of a password's salt: what every openssl takes.
M.PASSWORD_SALT_BYTES = Data.password.salt_bytes

local HEADER = Data.file.family .. Data.file.version

--- What the derivation receives in place of a password.
--- @param password string As typed.
--- @param digest function sha256 digest port.
--- @return string hex
function M.password_secret(password, digest)
	return Codec.to_hex(digest(Data.password.context .. password))
end

--- Whether a password is long enough to be chosen.
--- @return boolean
function M.is_long_enough(password)
	local _, characters = tostring(password or ""):gsub("[^\128-\191]", "")
	return characters >= Data.password.shortest
end

--- Builds the header.
--- @param parts table { password = { salt, iterations, envelope }|nil, vault = { envelope, text }|nil, note }
--- @return string
function M.build_header(parts)
	assert(parts.password or parts.vault, "a backup nobody can open is no backup")
	local lines = { HEADER }
	if parts.password then
		lines[2] = string.format("password:%s:%d:%s", parts.password.salt, parts.password.iterations, parts.password.envelope)
	end
	if parts.vault then
		lines[#lines + 1] = "vault:" .. parts.vault.envelope
		lines[#lines + 1] = (parts.vault.text:gsub("\n+$", ""))
	end
	lines[#lines + 1] = "note:" .. parts.note
	return table.concat(lines, "\n") .. "\n\n"
end

--- Reads the password line's value.
local function parse_password(value)
	local salt, iterations, envelope = value:match("^(%x+):(%d+):(.+)$")
	iterations = tonumber(iterations)
	if not salt or #salt ~= M.PASSWORD_SALT_BYTES * 2 or iterations < 1 or iterations > Data.password.max_iterations then return nil end
	return { salt = salt, iterations = iterations, envelope = envelope }
end

--- What each line of the header adds to its parts; false refuses the header.
local READERS = {
	password = function(parts, value)
		parts.password = parse_password(value)
		return parts.password ~= nil
	end,
	vault = function(parts, value) parts.vault = { envelope = value } end,
	note = function(parts, value) parts.note = value end,
}

--- Reads the lines between the first one and the empty one. A line of no kind of ours is
--- the vault file's.
--- @return table|nil parts, string vault_text
local function parse_lines(text)
	local parts, vault_lines = {}, {}
	for line in text:gmatch("([^\n]+)\n") do
		local kind, value = line:match("^(%l+):(.+)$")
		if not READERS[kind] or parts[kind] then
			vault_lines[#vault_lines + 1] = line .. "\n"
		elseif READERS[kind](parts, value) == false then
			return nil, ""
		end
	end
	return parts, table.concat(vault_lines)
end

--- Splits a file's first bytes into its parts.
--- @param head string At least the header, at most max_header_bytes() bytes.
--- @return table|nil parts As build_header() takes them, with `size`: bytes before the payload.
--- @return string|nil reason "not-a-backup", "newer" or "damaged"
function M.parse_header(head)
	if type(head) ~= "string" or head:sub(1, #Data.file.family) ~= Data.file.family then return nil, "not-a-backup" end
	local version = head:sub(#Data.file.family + 1):match("^(%d+)\n")
	if not version then return nil, "damaged" end
	if tonumber(version) > Data.file.version then return nil, "newer" end
	local close = head:find("\n\n", 1, true)
	if not close then return nil, "damaged" end
	local parts, vault_text = parse_lines(head:sub(#HEADER + 2, close))
	if not parts or not parts.note or not (parts.password or parts.vault) then return nil, "damaged" end
	if (vault_text ~= "") ~= (parts.vault ~= nil) then return nil, "damaged" end
	if parts.vault then parts.vault.text = vault_text end
	parts.size = close + 1
	return parts
end

--- Whether a decoded note is one this version can use.
--- @param note any
--- @return boolean
function M.is_note(note)
	local function hex(value, length) return type(value) == "string" and #value == length and value:find("^%x+$") ~= nil end
	return type(note) == "table" and hex(note.password, 64) and hex(note.sha256, 64)
		and type(note.bytes) == "number" and note.bytes > 0
		and type(note.system) == "string" and type(note.made_at) == "string" and type(note.computers) == "number"
		and (note.folder_key == nil or hex(note.folder_key, 64))
end

return M
