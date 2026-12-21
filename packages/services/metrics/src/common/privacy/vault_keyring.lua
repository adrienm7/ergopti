--- _shared/metrics/engine/privacy/vault_keyring.lua

--- ==============================================================================
--- MODULE: Metrics Vault Keyring (Shared)
--- DESCRIPTION:
--- Owns the keys of the metrics vault (option « Coffre + code ») for the three
--- drivers: one random folder key that seals every version 2 envelope of the
--- ledger, a copy of it wrapped by a key derived from the recovery code, and one
--- copy per device wrapped by that device's own random key, which only the
--- operating system's secure store holds. The wrapped copies live in one text
--- file next to data.sql (vault.key), so a synced folder carries them with the
--- ledger while no secret ever leaves a machine unwrapped.
---
--- FEATURES & RATIONALE:
--- 1. The recovery code carries 160 random bits, so its wrapping key needs no
---    slow derivation to resist guessing; PBKDF2-HMAC-SHA256 with a modest,
---    stored count only separates it from any other use of the secret and lets
---    a later version raise the count without losing old files.
--- 2. Every wrapped copy is a version 2 envelope (vault_codec.lua) under its
---    wrapping key, so a tampered file is refused by its MAC before the AES
---    port runs, and the unwrapped folder key must also match the key id the
---    file names: a wrong recovery code can never yield a wrong key.
--- 3. The folder key is wrapped as its 64 hex characters, never as raw bytes,
---    so every AES port (native EVP, openssl over stdin, CNG) carries text.
--- 4. Fail closed: a vault file that exists but cannot be opened on this
---    device leaves the keyring locked, and the cipher then refuses to store
---    typed text instead of falling back to the version 1 machine-id key.
--- 5. Pure: the random source, the AES primitive, the secure store and the
---    file are ports, so the macOS, Linux and Windows drivers share one policy
---    and a test drives every branch in memory.
--- ==============================================================================

local Codec = require("metrics.engine.privacy.vault_codec")

local M = {}





-- ============================
-- ============================
-- ======= 1/ Constants =======
-- ============================
-- ============================

--- First line of a vault file. A later format names a new header.
M.HEADER = "ergopti-vault-v1"

--- Name of the vault file, next to data.sql.
M.FILE_NAME = "vault.key"

--- Name under which the secure store keeps this device's wrapping key.
M.DEVICE_KEY_NAME = "ergopti-metrics-vault-device"

--- PBKDF2 count of a new recovery wrapping (see FEATURES & RATIONALE 1).
M.RECOVERY_ITERATIONS = 2048

--- Bytes of a recovery wrapping's salt.
M.SALT_BYTES = 16

local HEX_KEY_LENGTH = Codec.KEY_BYTES * 2





-- =============================
-- =============================
-- ======= 2/ Primitives =======
-- =============================
-- =============================

local function to_hex(raw)
	return (raw:gsub(".", function(ch) return string.format("%02x", ch:byte()) end))
end

local function from_hex(hex)
	if type(hex) ~= "string" or #hex % 2 ~= 0 or hex:find("[^%x]") then return nil end
	return (hex:gsub("%x%x", function(pair) return string.char(tonumber(pair, 16)) end))
end

local function xor_bytes(a, b)
	local out = {}
	for index = 1, #a do
		local x, y, value, bit = a:byte(index), b:byte(index), 0, 1
		for _ = 1, 8 do
			if (x % 2) ~= (y % 2) then value = value + bit end
			x, y, bit = math.floor(x / 2), math.floor(y / 2), bit * 2
		end
		out[index] = string.char(value)
	end
	return table.concat(out)
end

--- PBKDF2-HMAC-SHA256 producing one 32-byte block (RFC 8018).
--- @param secret string Raw password bytes.
--- @param salt string Raw salt bytes.
--- @param iterations integer At least 1.
--- @param digest function sha256 digest port.
--- @return string key 32 raw bytes.
function M.pbkdf2_sha256(secret, salt, iterations, digest)
	assert(type(secret) == "string" and type(salt) == "string", "vault_keyring.pbkdf2_sha256: secret and salt are strings")
	assert(type(iterations) == "number" and iterations % 1 == 0 and iterations >= 1,
		"vault_keyring.pbkdf2_sha256: the count is a positive integer")
	-- The HMAC key is fixed across the iterations, so its padded blocks are
	-- built once: rebuilding them per iteration would triple the cost.
	local key = #secret > 64 and digest(secret) or secret
	key = key .. string.rep("\0", 64 - #key)
	local inner, outer = xor_bytes(key, string.rep("\54", 64)), xor_bytes(key, string.rep("\92", 64))
	local function mac(message) return digest(outer .. digest(inner .. message)) end
	local block = mac(salt .. "\0\0\0\1")
	local result = block
	for _ = 2, iterations do
		block = mac(block)
		result = xor_bytes(result, block)
	end
	return result
end





-- ===========================
-- ===========================
-- ======= 3/ Wrapping =======
-- ===========================
-- ===========================

--- Wraps the folder key under a wrapping key as one version 2 envelope.
--- @return string|nil envelope, string|nil reason
local function seal(ports, wrap_key, folder_key)
	local iv = ports.random(16)
	if type(iv) ~= "string" or #iv ~= 16 then return nil, "random-failed" end
	local payload = ports.aes_encrypt(to_hex(wrap_key), to_hex(iv), to_hex(folder_key))
	if type(payload) ~= "string" or payload == "" then return nil, "encrypt-failed" end
	return Codec.wrap(Codec.key_id(wrap_key, ports.digest), to_hex(iv), payload,
		Codec.mac_key(wrap_key, ports.digest), ports.digest)
end

--- Opens one wrapped copy of the folder key.
--- @return string|nil folder_key 32 raw bytes, string|nil reason
local function open(ports, wrap_key, envelope, folder_id)
	local wrap_id = Codec.key_id(wrap_key, ports.digest)
	local mac_key = Codec.mac_key(wrap_key, ports.digest)
	local fields, reason = Codec.unwrap(envelope, function(id) return id == wrap_id and mac_key or nil end, ports.digest)
	if not fields then return nil, reason end
	local plain = ports.aes_decrypt(to_hex(wrap_key), fields.iv_hex, fields.ciphertext_b64)
	local folder_key = type(plain) == "string" and #plain == HEX_KEY_LENGTH and from_hex(plain) or nil
	if not folder_key then return nil, "decrypt-failed" end
	if Codec.key_id(folder_key, ports.digest) ~= folder_id then return nil, "key-mismatch" end
	return folder_key
end





-- ==============================
-- ==============================
-- ======= 4/ File format =======
-- ==============================
-- ==============================

--- Parses a vault file.
--- @param text string
--- @return table|nil file { folder_id, recovery = { salt, iterations, envelope }, devices = { [id] = envelope }, order = { id } }
--- @return string|nil reason
function M.parse(text)
	if type(text) ~= "string" then return nil, "malformed" end
	local lines = {}
	for line in (text:gsub("\r\n", "\n") .. "\n"):gmatch("([^\n]*)\n") do
		if line ~= "" then lines[#lines + 1] = line end
	end
	if lines[1] ~= M.HEADER then return nil, "unknown-format" end
	local file = { devices = {}, order = {} }
	for index = 2, #lines do
		local line = lines[index]
		local folder_id = line:match("^folder:(%x+)$")
		local salt, iterations, recovery = line:match("^recovery:(%x+):(%d+):(.+)$")
		local device_id, device = line:match("^device:(%x+):(.+)$")
		if folder_id and #folder_id == Codec.KEY_ID_HEX_LENGTH and not file.folder_id then
			file.folder_id = folder_id
		elseif salt and #salt == M.SALT_BYTES * 2 and Codec.is_envelope(recovery) and not file.recovery then
			file.recovery = { salt = salt, iterations = tonumber(iterations), envelope = recovery }
		elseif device_id and #device_id == Codec.KEY_ID_HEX_LENGTH and Codec.is_envelope(device)
			and not file.devices[device_id] then
			file.devices[device_id] = device
			file.order[#file.order + 1] = device_id
		else
			return nil, "malformed"
		end
	end
	if not file.folder_id or not file.recovery or file.recovery.iterations < 1 then return nil, "malformed" end
	return file
end

--- Serializes a vault file; device lines keep their first-seen order.
--- @param file table As returned by parse().
--- @return string text
function M.serialize(file)
	local lines = {
		M.HEADER,
		"folder:" .. file.folder_id,
		table.concat({ "recovery", file.recovery.salt, tostring(file.recovery.iterations), file.recovery.envelope }, ":"),
	}
	for _, id in ipairs(file.order) do lines[#lines + 1] = "device:" .. id .. ":" .. file.devices[id] end
	return table.concat(lines, "\n") .. "\n"
end





-- ==========================
-- ==========================
-- ======= 5/ Keyring =======
-- ==========================
-- ==========================

--- Builds one driver's keyring.
--- @param ports table {
---   digest = function(raw) -> 32 raw bytes (sha256),
---   random = function(count) -> count raw bytes from the OS random source, or nil,
---   aes_encrypt = function(key_hex, iv_hex, text) -> base64 or nil,
---   aes_decrypt = function(key_hex, iv_hex, base64) -> text or nil,
---   store_get = function(name) -> raw|nil, reason|nil: nil, nil when absent,
---   store_put = function(name, raw) -> true|nil, reason,
---   read_file = function() -> text|nil|false, reason: nil when the vault file
---     is absent, false and a reason when it exists but cannot be read,
---   write_file = function(text) -> true|nil, reason: atomic replacement }
--- @return table keyring
function M.new(ports)
	assert(type(ports) == "table", "a vault keyring needs its ports")
	for _, name in ipairs({ "digest", "random", "aes_encrypt", "aes_decrypt", "store_get", "store_put",
		"read_file", "write_file" }) do
		assert(type(ports[name]) == "function", "a vault keyring needs the port " .. name)
	end
	local keyring = {}
	local folder_key, folder_id, mac_key = nil, nil, nil
	-- "absent", "locked" or "unlocked"; nil before load().
	local state = nil
	local locked_reason = nil

	local function unlock(key)
		folder_key = key
		folder_id = Codec.key_id(key, ports.digest)
		mac_key = Codec.mac_key(key, ports.digest)
		state, locked_reason = "unlocked", nil
	end

	--- This device's wrapping key, created and stored when `create` is true.
	local function device_key(create)
		local raw, reason = ports.store_get(M.DEVICE_KEY_NAME)
		if type(raw) == "string" then
			if #raw ~= Codec.KEY_BYTES then return nil, "store-corrupt" end
			return raw
		end
		if reason then return nil, reason end
		if not create then return nil, "no-device-key" end
		local fresh = ports.random(Codec.KEY_BYTES)
		if type(fresh) ~= "string" or #fresh ~= Codec.KEY_BYTES then return nil, "random-failed" end
		local stored, store_reason = ports.store_put(M.DEVICE_KEY_NAME, fresh)
		if not stored then return nil, store_reason or "store-failed" end
		return fresh
	end

	--- A recovery wrapping of the folder key under a fresh secret.
	--- @return table|nil recovery, string|nil code or reason
	local function new_recovery(key)
		local secret, salt = ports.random(Codec.RECOVERY_BYTES), ports.random(M.SALT_BYTES)
		if type(secret) ~= "string" or #secret ~= Codec.RECOVERY_BYTES
			or type(salt) ~= "string" or #salt ~= M.SALT_BYTES then return nil, "random-failed" end
		local wrap_key = M.pbkdf2_sha256(secret, salt, M.RECOVERY_ITERATIONS, ports.digest)
		local envelope, reason = seal(ports, wrap_key, key)
		if not envelope then return nil, reason end
		return { salt = to_hex(salt), iterations = M.RECOVERY_ITERATIONS, envelope = envelope },
			Codec.recovery_code(secret, ports.digest)
	end

	--- Adds or replaces this device's wrapped copy in a parsed file.
	local function add_device(file, key)
		local wrapping, reason = device_key(true)
		if not wrapping then return nil, reason end
		local envelope, seal_reason = seal(ports, wrapping, key)
		if not envelope then return nil, seal_reason end
		local id = Codec.key_id(wrapping, ports.digest)
		if not file.devices[id] then file.order[#file.order + 1] = id end
		file.devices[id] = envelope
		return true
	end

	--- Reads the vault file and opens it with this device's key when it can.
	--- @return string state "absent", "locked" or "unlocked"
	--- @return string|nil reason Why the vault stays locked.
	function keyring.load()
		folder_key, folder_id, mac_key = nil, nil, nil
		local text, read_reason = ports.read_file()
		if text == nil then
			state, locked_reason = "absent", nil
			return state
		end
		state = "locked"
		if text == false then
			locked_reason = read_reason or "unreadable"
			return state, locked_reason
		end
		local file, reason = M.parse(text)
		if not file then
			locked_reason = reason
			return state, reason
		end
		local wrapping, store_reason = device_key(false)
		if not wrapping then
			-- A device that never held a copy opens the vault with the code.
			locked_reason = store_reason == "no-device-key" and "needs-recovery" or store_reason
			return state, locked_reason
		end
		local envelope = file.devices[Codec.key_id(wrapping, ports.digest)]
		if not envelope then
			locked_reason = "needs-recovery"
			return state, locked_reason
		end
		local key, open_reason = open(ports, wrapping, envelope, file.folder_id)
		if not key then
			locked_reason = open_reason
			return state, open_reason
		end
		unlock(key)
		return state
	end

	--- Creates a vault: a folder key, its recovery wrapping and this device's copy.
	--- @return string|nil code The recovery code to show once, or nil.
	--- @return string|nil reason
	function keyring.create()
		local existing, read_reason = ports.read_file()
		if existing == false then return nil, read_reason or "unreadable" end
		if existing ~= nil then return nil, "exists" end
		local key = ports.random(Codec.KEY_BYTES)
		if type(key) ~= "string" or #key ~= Codec.KEY_BYTES then return nil, "random-failed" end
		local recovery, code = new_recovery(key)
		if not recovery then return nil, code end
		local file = { folder_id = Codec.key_id(key, ports.digest), recovery = recovery, devices = {}, order = {} }
		local added, reason = add_device(file, key)
		if not added then return nil, reason end
		local written, write_reason = ports.write_file(M.serialize(file))
		if not written then return nil, write_reason or "write-failed" end
		unlock(key)
		return code
	end

	--- Opens the vault with a recovery code and adds this device's copy.
	--- @param code string As typed by the user.
	--- @return boolean|nil ok, string|nil reason
	function keyring.unlock_with_recovery(code)
		local file, reason = M.parse(ports.read_file())
		if not file then return nil, reason end
		local secret, code_reason = Codec.parse_recovery_code(code, ports.digest)
		if not secret then return nil, code_reason end
		local salt = from_hex(file.recovery.salt)
		local wrap_key = M.pbkdf2_sha256(secret, salt, file.recovery.iterations, ports.digest)
		local key, open_reason = open(ports, wrap_key, file.recovery.envelope, file.folder_id)
		if not key then return nil, open_reason == "unknown-key" and "wrong-code" or open_reason end
		local added, add_reason = add_device(file, key)
		if not added then return nil, add_reason end
		local written, write_reason = ports.write_file(M.serialize(file))
		if not written then return nil, write_reason or "write-failed" end
		unlock(key)
		return true
	end

	--- Replaces the recovery wrapping: the previous code stops opening the vault.
	--- @return string|nil code The new recovery code to show once.
	--- @return string|nil reason
	function keyring.renew_recovery()
		if state ~= "unlocked" then return nil, "locked" end
		local file, reason = M.parse(ports.read_file())
		if not file then return nil, reason end
		if file.folder_id ~= folder_id then return nil, "key-mismatch" end
		local recovery, code = new_recovery(folder_key)
		if not recovery then return nil, code end
		file.recovery = recovery
		local written, write_reason = ports.write_file(M.serialize(file))
		if not written then return nil, write_reason or "write-failed" end
		return code
	end

	--- @return string|nil state, string|nil reason
	function keyring.state() return state, locked_reason end

	--- The folder key and its id, while unlocked.
	--- @return string|nil key_hex, string|nil key_id, string|nil mac_key
	function keyring.active()
		if state ~= "unlocked" then return nil end
		return to_hex(folder_key), folder_id, mac_key
	end

	--- The MAC key of a key id, while unlocked; nil for an unknown id.
	function keyring.mac_key_for(id)
		if state == "unlocked" and id == folder_id then return mac_key end
		return nil
	end

	--- The AES key of a key id, while unlocked; nil for an unknown id.
	function keyring.key_hex_for(id)
		if state == "unlocked" and id == folder_id then return to_hex(folder_key) end
		return nil
	end

	return keyring
end

return M
