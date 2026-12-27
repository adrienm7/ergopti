--- _shared/metrics/engine/transfer/transfer_file.lua

--- ==============================================================================
--- MODULE: Statistics Transfer File (Shared)
--- DESCRIPTION:
--- The format of the file « Transférer mes statistiques vers un nouvel
--- ordinateur… » writes and « Importer… » reads. The Windows mirror is
--- windows/metrics/engine/transfer/transfer.ahk; the three replay the vector
--- `transfer` of _shared/tests/corpus/keystats/vault_vectors.json.
---
--- LAYOUT:
---   ergopti-transfer-v1
---   <the vault file without its device lines, see vault_keyring.lua>
---   payload:<vault envelope of "<password>:<sha256>:<bytes>">
---   <empty line>
---   <openssl enc -aes-256-cbc -md sha256 -salt of a tar.gz>
---
--- FEATURES & RATIONALE:
--- 1. The recovery code is the one secret to carry: the header holds the folder
---    key wrapped under it, exactly as the vault file does.
--- 2. The payload is compressed, then encrypted: sealed bytes do not compress.
--- 3. The payload's password is random, 256 bits, used once. It lives in the
---    envelope with the size and SHA-256 of the encrypted payload, so the
---    envelope's MAC covers every byte of the file and a changed or cut file is
---    refused before anything is decrypted.
--- 4. openssl reads the password from a private file and streams, so gigabytes
---    pass without a key in an argument or a copy in memory. Its key is the one
---    -md sha256 derives (SHA-256 of the password and the salt): a random 256-bit
---    password needs no slow derivation, and the openssl of macOS before 13 knows
---    no -pbkdf2.
--- ==============================================================================

local M = {}

local Data = require("metrics.engine.privacy.vault_data").transfer

M.HEADER = Data.header

--- Extension of a transfer file.
M.EXTENSION = Data.extension

--- Longest header a reader accepts: device lines stay out, so it is a few lines.
M.MAX_HEADER_BYTES = require("core.timing.engine.timings").count("limits", "transfer_header_bytes")

--- Hex characters of the payload's password.
M.PASSWORD_HEX_LENGTH = Data.password_hex_length

--- Why a copy or a transfer that misses what the disk refused to list is refused.
M.UNREADABLE_FOLDER = Data.unreadable_folder

--- Whether a folder name is one device's: a UUID, or an id Linux gave before the
--- ledger existed. Nothing that could leave the folder passes.
--- @param name any
--- @return boolean
function M.is_device_folder(name)
	return type(name) == "string" and #name <= 128 and name:find("^[%w][%w%._%-]*$") ~= nil and not name:find("..", 1, true)
end

--- The note sealed in the header.
--- @return string
function M.note(password_hex, sha256_hex, bytes)
	assert(type(password_hex) == "string" and #password_hex == M.PASSWORD_HEX_LENGTH and password_hex:find("^%x+$"),
		"a transfer password is 64 hex characters")
	assert(type(sha256_hex) == "string" and #sha256_hex == 64 and sha256_hex:find("^%x+$"), "a transfer digest is 64 hex characters")
	return string.format("%s:%s:%.0f", password_hex, sha256_hex:lower(), bytes)
end

--- Reads a note back.
--- @return table|nil { password, sha256, bytes }
function M.parse_note(text)
	if type(text) ~= "string" then return nil end
	local password, sha256, bytes = text:match("^(%x+):(%x+):(%d+)$")
	if not password or #password ~= M.PASSWORD_HEX_LENGTH or #sha256 ~= 64 or #bytes > 15 then return nil end
	return { password = password, sha256 = sha256, bytes = tonumber(bytes) }
end

--- Builds the header.
--- @param vault_text string keyring.transfer_vault()
--- @param envelope string keyring.seal_text() of the note
--- @return string
function M.build_header(vault_text, envelope)
	return M.HEADER .. "\n" .. vault_text .. "payload:" .. envelope .. "\n\n"
end

--- Splits a file's first bytes into its parts.
--- @param head string At least the header, at most MAX_HEADER_BYTES bytes.
--- @return table|nil { vault_text, envelope, size } size: bytes before the payload.
--- @return string|nil reason "not-a-transfer", or "damaged": a header cut or changed.
---   Never "malformed", the word for a recovery code typed wrong.
function M.parse_header(head)
	if type(head) ~= "string" or head:sub(1, #M.HEADER + 1) ~= M.HEADER .. "\n" then return nil, "not-a-transfer" end
	local close = head:find("\n\n", 1, true)
	if not close then return nil, "damaged" end
	local vault_text, envelope = head:sub(#M.HEADER + 2, close):match("^(.*\n)payload:([^\n]+)\n$")
	if not vault_text then return nil, "damaged" end
	return { vault_text = vault_text, envelope = envelope, size = close + 1 }
end

return M
