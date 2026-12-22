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
--- 5. The vault file is the only holder of the folder key, and a synced folder
---    is written by several machines: the last writer can drop a device's line,
---    replace the file by another vault's, or lose it. Every device therefore
---    keeps its own copy of the last file it opened, outside the synced folder,
---    and heals from it: a lost file comes back, a dropped device line is
---    added again, and a write counts only once it reads back.
--- 6. Two devices that each created a vault before they synced hold two folder
---    keys. The one that then enters the surviving vault's code keeps its own
---    key as a `former` line, sealed under the surviving folder key, so rows
---    sealed under either key stay readable on every device.
--- 7. Values are sealed under a random IV. The version 1 IV, a hash of the row
---    id, repeats when a row is written again with another text, which shows in
---    CBC how much of their beginning two texts share.
--- 8. Pure: the random source, the AES primitive, the secure store and the
---    files are ports, so the macOS, Linux and Windows drivers share one policy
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

--- Highest count a vault file may ask for: a damaged or hostile synced file must
--- not freeze the driver for hours in a derivation.
M.MAX_RECOVERY_ITERATIONS = 100000

--- Context string of the key that seals former folder keys, so a folder key
--- never seals a key directly.
M.FORMER_CONTEXT = "ergopti-vault-former-v1"

--- Bytes of a recovery wrapping's salt.
M.SALT_BYTES = 16

--- Bytes of an AES block, the length of an IV.
M.IV_BYTES = 16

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
	local iv = ports.random(M.IV_BYTES)
	if type(iv) ~= "string" or #iv ~= M.IV_BYTES then return nil, "random-failed" end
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

--- Parses a vault file. A cut line refuses the whole file: publishing it again
--- would make the loss of a recovery code permanent.
--- @param text string
--- @return table|nil file { folder_id, recovery = { salt, iterations, envelope },
---   devices = { [id] = envelope }, order = { id }, former = { [id] = envelope }, former_order = { id } }
--- @return string|nil reason
function M.parse(text)
	if type(text) ~= "string" or text == "" then return nil, "malformed" end
	local lines = {}
	for line in (text:gsub("\r\n", "\n") .. "\n"):gmatch("([^\n]*)\n") do
		if line ~= "" then lines[#lines + 1] = line end
	end
	if lines[1] ~= M.HEADER then return nil, "unknown-format" end
	local file = { devices = {}, order = {}, former = {}, former_order = {} }
	for index = 2, #lines do
		local line = lines[index]
		local folder_id = line:match("^folder:(%x+)$")
		local salt, iterations, recovery = line:match("^recovery:(%x+):(%d+):(.+)$")
		local device_id, device = line:match("^device:(%x+):(.+)$")
		local former_id, former = line:match("^former:(%x+):(.+)$")
		if folder_id and #folder_id == Codec.KEY_ID_HEX_LENGTH and not file.folder_id then
			file.folder_id = folder_id
		elseif salt and #salt == M.SALT_BYTES * 2 and Codec.fields(recovery) and not file.recovery then
			file.recovery = { salt = salt, iterations = tonumber(iterations), envelope = recovery }
		elseif device_id and #device_id == Codec.KEY_ID_HEX_LENGTH and Codec.fields(device)
			and not file.devices[device_id] then
			file.devices[device_id] = device
			file.order[#file.order + 1] = device_id
		elseif former_id and #former_id == Codec.KEY_ID_HEX_LENGTH and Codec.fields(former)
			and not file.former[former_id] then
			file.former[former_id] = former
			file.former_order[#file.former_order + 1] = former_id
		else
			return nil, "malformed"
		end
	end
	if not file.folder_id or not file.recovery or file.recovery.iterations < 1
		or file.recovery.iterations > M.MAX_RECOVERY_ITERATIONS then return nil, "malformed" end
	return file
end

--- Serializes a vault file; device and former lines keep their first-seen order.
--- @param file table As returned by parse().
--- @return string text
function M.serialize(file)
	local lines = {
		M.HEADER,
		"folder:" .. file.folder_id,
		table.concat({ "recovery", file.recovery.salt, tostring(file.recovery.iterations), file.recovery.envelope }, ":"),
	}
	for _, id in ipairs(file.order) do lines[#lines + 1] = "device:" .. id .. ":" .. file.devices[id] end
	for _, id in ipairs(file.former_order) do lines[#lines + 1] = "former:" .. id .. ":" .. file.former[id] end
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
---   write_file = function(text) -> true|nil, reason: durable atomic replacement,
---   read_copy = function() -> text|nil|false, reason: this device's own copy of
---     the vault file, outside the synced folder, with read_file's convention,
---   write_copy = function(text) -> true|nil, reason,
---   warn = function(message): reports what the keyring healed or could not copy }
--- @return table keyring
function M.new(ports)
	assert(type(ports) == "table", "a vault keyring needs its ports")
	for _, name in ipairs({ "digest", "random", "aes_encrypt", "aes_decrypt", "store_get", "store_put",
		"read_file", "write_file", "read_copy", "write_copy", "warn" }) do
		assert(type(ports[name]) == "function", "a vault keyring needs the port " .. name)
	end
	local keyring = {}
	local folder_key, folder_id = nil, nil
	-- Every folder key this device opened: key id -> { key_hex, mac_key }.
	local known = {}
	-- "absent", "locked" or "unlocked"; nil before load().
	local state = nil
	local locked_reason = nil

	local function learn(key)
		known[Codec.key_id(key, ports.digest)] = { key_hex = to_hex(key), mac_key = Codec.mac_key(key, ports.digest) }
	end

	--- The key that seals former folder keys under the current one.
	local function former_key(key)
		return Codec.hmac_sha256(key, M.FORMER_CONTEXT, ports.digest)
	end

	--- Takes the folder key and every former key its file carries.
	local function unlock(key, file)
		folder_key, folder_id, known = key, Codec.key_id(key, ports.digest), {}
		learn(key)
		for _, id in ipairs(file.former_order) do
			local former, reason = open(ports, former_key(key), file.former[id], id)
			if former then
				learn(former)
			else
				ports.warn("The former folder key " .. id .. " could not be opened (" .. tostring(reason) .. ").")
			end
		end
		state, locked_reason = "unlocked", nil
	end

	local function lock(reason)
		folder_key, folder_id, known = nil, nil, {}
		state, locked_reason = "locked", reason
		return state, reason
	end

	--- This device's copy of the vault file.
	--- @return table|nil file, string|nil reason Set when a copy exists but cannot be used.
	local function own_copy()
		local text, reason = ports.read_copy()
		if text == nil then return nil end
		if text == false then return nil, reason or "unreadable" end
		return M.parse(text)
	end

	--- The vault file, or this device's copy when the file was lost or damaged.
	--- A file of a later format is neither: it stays locked and untouched.
	--- @return table|nil file, string|nil reason, boolean|nil lost
	local function current_file()
		local text, reason = ports.read_file()
		if text == false then return nil, reason or "unreadable" end
		if text ~= nil then
			local file, parse_reason = M.parse(text)
			if file or parse_reason ~= "malformed" then return file, parse_reason end
		end
		local copy, copy_reason = own_copy()
		if copy then return copy, nil, true end
		if copy_reason then return nil, copy_reason end
		return nil, text == nil and "absent" or "malformed"
	end

	--- Keeps this device's copy equal to the vault file.
	local function keep_copy(text)
		if ports.read_copy() == text then return end
		local written, reason = ports.write_copy(text)
		if not written then
			ports.warn("This device's copy of the vault file could not be written (" .. tostring(reason) .. ").")
		end
	end

	--- Publishes a vault file; it counts only once it reads back.
	--- @return boolean|nil ok, string|nil reason
	local function publish(file)
		local text = M.serialize(file)
		local written, reason = ports.write_file(text)
		if not written then return nil, reason or "write-failed" end
		if ports.read_file() ~= text then return nil, "write-not-verified" end
		keep_copy(text)
		return true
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

	--- Opens this device's line of a parsed file.
	local function open_line(file, wrapping, id)
		local envelope = file.devices[id]
		if not envelope then return nil, "needs-recovery" end
		return open(ports, wrapping, envelope, file.folder_id)
	end

	--- Adds the former keys of this device's copy that a synced file lacks: the
	--- lines of the same vault as they are, and the key of another vault this
	--- device created or used before, sealed under the current one.
	--- @return boolean|nil changed, string|nil reason
	local function keep_former(file, key, copy, wrapping)
		if not copy then return false end
		local changed = false
		local function add(id, envelope)
			if id == file.folder_id or file.former[id] then return end
			file.former[id] = envelope
			file.former_order[#file.former_order + 1] = id
			changed = true
		end
		if copy.folder_id == file.folder_id then
			for _, id in ipairs(copy.former_order) do add(id, copy.former[id]) end
			return changed
		end
		local other, reason = open_line(copy, wrapping, Codec.key_id(wrapping, ports.digest))
		if not other then return nil, reason end
		local carried = { { copy.folder_id, other } }
		for _, id in ipairs(copy.former_order) do
			local former, former_reason = open(ports, former_key(other), copy.former[id], id)
			if not former then return nil, former_reason end
			carried[#carried + 1] = { id, former }
		end
		for _, entry in ipairs(carried) do
			local envelope, seal_reason = seal(ports, former_key(key), entry[2])
			if not envelope then return nil, seal_reason end
			add(entry[1], envelope)
		end
		return changed
	end

	--- Reads the vault file, opens it with this device's key when it can and
	--- heals what a sync lost from this device's copy.
	--- @return string state "absent", "locked" or "unlocked"
	--- @return string|nil reason Why the vault stays locked.
	function keyring.load()
		local file, reason, lost = current_file()
		if not file then
			if reason ~= "absent" then return lock(reason) end
			lock(nil)
			state = "absent"
			return state
		end
		local wrapping, store_reason = device_key(false)
		-- A device that never held a copy opens the vault with the code.
		if not wrapping then return lock(store_reason == "no-device-key" and "needs-recovery" or store_reason) end
		local id = Codec.key_id(wrapping, ports.digest)
		local copy, copy_reason = own_copy()
		if copy_reason then ports.warn("This device's copy of the vault file is unusable (" .. copy_reason .. ").") end
		local key, open_reason = open_line(file, wrapping, id)
		local healed = lost == true
		if not key and copy and copy.folder_id == file.folder_id then
			key = open_line(copy, wrapping, id)
			if key then
				if not file.devices[id] then file.order[#file.order + 1] = id end
				file.devices[id] = copy.devices[id]
				healed = true
			end
		end
		if not key then return lock(open_reason) end
		local added, former_reason = keep_former(file, key, copy, wrapping)
		if added == nil then
			ports.warn("The former vault of this device could not be carried over (" .. tostring(former_reason) .. ").")
		end
		unlock(key, file)
		if healed or added then
			local published, publish_reason = publish(file)
			ports.warn(published and "The vault file had lost entries of this device; they were restored from its copy."
				or "The vault file could not be healed (" .. tostring(publish_reason) .. ").")
		elseif added ~= nil then
			-- A copy whose key could not be carried over is the last trace of
			-- that key: it is never overwritten.
			keep_copy(M.serialize(file))
		end
		return state
	end

	--- Creates a vault: a folder key, its recovery wrapping and this device's copy.
	--- @return string|nil code The recovery code to show once, or nil.
	--- @return string|nil reason
	function keyring.create()
		local existing, read_reason = ports.read_file()
		if existing == false then return nil, read_reason or "unreadable" end
		if existing ~= nil then return nil, "exists" end
		local copy, copy_reason = own_copy()
		if copy or copy_reason then return nil, copy_reason or "exists" end
		local key = ports.random(Codec.KEY_BYTES)
		if type(key) ~= "string" or #key ~= Codec.KEY_BYTES then return nil, "random-failed" end
		local recovery, code = new_recovery(key)
		if not recovery then return nil, code end
		local file = { folder_id = Codec.key_id(key, ports.digest), recovery = recovery,
			devices = {}, order = {}, former = {}, former_order = {} }
		local added, reason = add_device(file, key)
		if not added then return nil, reason end
		local published, publish_reason = publish(file)
		if not published then return nil, publish_reason end
		unlock(key, file)
		return code
	end

	--- The folder key of a parsed file, opened with a recovery code.
	--- @return string|nil folder_key, string|nil reason "malformed", "check-mismatch", "wrong-code", …
	local function recover(file, code)
		local secret, code_reason = Codec.parse_recovery_code(code, ports.digest)
		if not secret then return nil, code_reason end
		local salt = from_hex(file.recovery.salt)
		local wrap_key = M.pbkdf2_sha256(secret, salt, file.recovery.iterations, ports.digest)
		local key, open_reason = open(ports, wrap_key, file.recovery.envelope, file.folder_id)
		if not key then return nil, open_reason == "unknown-key" and "wrong-code" or open_reason end
		return key
	end

	--- Opens the vault with a recovery code and adds this device's copy.
	--- @param code string As typed by the user.
	--- @return boolean|nil ok, string|nil reason
	function keyring.unlock_with_recovery(code)
		local file, reason = current_file()
		if not file then return nil, reason end
		local key, recover_reason = recover(file, code)
		if not key then return nil, recover_reason end
		local wrapping, wrapping_reason = device_key(true)
		if not wrapping then return nil, wrapping_reason end
		local copy, copy_reason = own_copy()
		-- A copy that cannot be read may still hold another vault's key; a
		-- damaged one holds nothing any more.
		if copy_reason and copy_reason ~= "malformed" then return nil, copy_reason end
		-- Without this device's key the copy opens nothing any more: its other
		-- vault, if any, was already lost with that key.
		if copy and not copy.devices[Codec.key_id(wrapping, ports.digest)] then copy = nil end
		local kept, kept_reason = keep_former(file, key, copy, wrapping)
		if kept == nil then return nil, kept_reason end
		local added, add_reason = add_device(file, key)
		if not added then return nil, add_reason end
		local published, publish_reason = publish(file)
		if not published then return nil, publish_reason end
		unlock(key, file)
		return true
	end

	--- Replaces the recovery wrapping: the previous code stops opening the vault.
	--- @return string|nil code The new recovery code to show once.
	--- @return string|nil reason
	function keyring.renew_recovery()
		if state ~= "unlocked" then return nil, "locked" end
		local file, reason = current_file()
		if not file then return nil, reason end
		if file.folder_id ~= folder_id then return nil, "key-mismatch" end
		local recovery, code = new_recovery(folder_key)
		if not recovery then return nil, code end
		file.recovery = recovery
		local published, publish_reason = publish(file)
		if not published then return nil, publish_reason end
		return code
	end

	--- The part of the vault file that travels with a transfer: everything but the
	--- device lines, which open nothing on another computer.
	--- @return string|nil text, string|nil reason
	function keyring.transfer_vault()
		if state ~= "unlocked" then return nil, "locked" end
		local file, reason = current_file()
		if not file then return nil, reason end
		if file.folder_id ~= folder_id then return nil, "key-mismatch" end
		file.devices, file.order = {}, {}
		return M.serialize(file)
	end

	--- Seals one short text under the folder key.
	--- @return string|nil envelope, string|nil reason
	function keyring.seal_text(text)
		if state ~= "unlocked" then return nil, "locked" end
		local iv = keyring.random_iv()
		local payload = iv and ports.aes_encrypt(known[folder_id].key_hex, iv, text)
		if type(payload) ~= "string" or payload == "" then return nil, "encrypt-failed" end
		return Codec.wrap(folder_id, iv, payload, known[folder_id].mac_key, ports.digest)
	end

	--- Opens the vault part of a transfer with its recovery code. Nothing changes
	--- on this device until adopt().
	--- @param text string As transfer_vault() wrote it.
	--- @param code string As typed by the user.
	--- @return table|nil transfer {
	---   open_text = function(envelope) -> string|nil, reason: what seal_text() sealed there,
	---   adopt = function() -> boolean|nil, reason: makes the transferred rows readable here }
	--- @return string|nil reason
	function keyring.open_transfer(text, code)
		local file, reason = M.parse(text)
		if not file then return nil, reason end
		local key, recover_reason = recover(file, code)
		if not key then return nil, recover_reason end
		local id, transfer = file.folder_id, {}

		function transfer.open_text(envelope)
			local mac_key = Codec.mac_key(key, ports.digest)
			local fields, open_reason = Codec.unwrap(envelope, function(name) return name == id and mac_key or nil end,
				ports.digest)
			if not fields then return nil, open_reason end
			local plain = ports.aes_decrypt(to_hex(key), fields.iv_hex, fields.ciphertext_b64)
			if type(plain) ~= "string" then return nil, "decrypt-failed" end
			return plain
		end

		--- The transferred vault becomes this device's when it has none; otherwise
		--- its key joins this device's vault as a former key.
		function transfer.adopt()
			if state == "locked" then return nil, "locked" end
			local wrapping, wrapping_reason = device_key(true)
			if not wrapping then return nil, wrapping_reason end
			local target, target_key = file, key
			if state == "unlocked" then
				local own, own_reason = current_file()
				if not own then return nil, own_reason end
				if own.folder_id ~= folder_id then return nil, "key-mismatch" end
				target, target_key = own, folder_key
				local wrapped, seal_reason = seal(ports, wrapping, key)
				if not wrapped then return nil, seal_reason end
				file.devices = { [Codec.key_id(wrapping, ports.digest)] = wrapped }
				local kept, kept_reason = keep_former(own, folder_key, file, wrapping)
				if kept == nil then return nil, kept_reason end
				if not kept then return true end
			else
				local added, add_reason = add_device(target, target_key)
				if not added then return nil, add_reason end
			end
			local published, publish_reason = publish(target)
			if not published then return nil, publish_reason end
			unlock(target_key, target)
			return true
		end

		return transfer
	end

	--- @return string|nil state, string|nil reason
	function keyring.state() return state, locked_reason end

	--- The folder key and its id, while unlocked.
	--- @return string|nil key_hex, string|nil key_id, string|nil mac_key
	function keyring.active()
		if state ~= "unlocked" then return nil end
		return known[folder_id].key_hex, folder_id, known[folder_id].mac_key
	end

	--- A fresh random IV for one value.
	--- @return string|nil iv_hex 32 hex characters, nil when the random source failed.
	function keyring.random_iv()
		local iv = ports.random(M.IV_BYTES)
		if type(iv) ~= "string" or #iv ~= M.IV_BYTES then return nil end
		return to_hex(iv)
	end

	--- The MAC key of a folder key this device opened; nil for an unknown id.
	function keyring.mac_key_for(id)
		return known[id] and known[id].mac_key
	end

	--- The AES key of a folder key this device opened; nil for an unknown id.
	function keyring.key_hex_for(id)
		return known[id] and known[id].key_hex
	end

	return keyring
end

return M
