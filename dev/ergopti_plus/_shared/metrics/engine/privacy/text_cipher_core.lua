--- _shared/metrics/engine/privacy/text_cipher_core.lua

--- ==============================================================================
--- MODULE: Typed-Text Cipher Core (Shared)
--- DESCRIPTION:
--- The policy of the at-rest encryption of typed text on macOS and Linux
--- (metrics/engine/privacy/text_cipher.lua): when a value is sealed, the cached
--- key of the values stored before the vault, and what a failure means. The
--- AES primitive, the machine identity and the key derivation are platform
--- code, so each driver supplies them as ports; the envelope format is the
--- shared codec (text_crypto.lua), so a database written on one machine reads
--- on the other.
---
--- FEATURES & RATIONALE:
--- 1. Losing a statistic is the one thing that is never acceptable. Under an open
---    vault (vault_keyring.lua) every value is sealed; without one, or when a
---    value cannot be sealed, it is stored in clear, the menu says so, and the
---    pass that follows the opening of the vault seals it. A value that is not
---    an envelope decrypts to itself; an envelope that cannot be read becomes
---    the empty string, never garbage.
--- 2. The key is derived at most once per process: a derivation costs about half
---    a second, so a failed one is latched instead of retried on every flush.
--- 3. Whoever had turned encryption on before the vault existed never ends up in
---    clear (never_clear): while the vault cannot open, their values are sealed
---    under the former key, and without that key they wait in memory.
--- 4. The key store of the system can take a moment to answer at a start. Until
---    then the driver holds its rows in memory (is_waiting), rather than write
---    them in clear and seal the whole ledger again.
--- 5. encrypt() receives raw input, so it seals every nonempty value, even one
---    whose bytes look like an envelope: a content prefix proves nothing about
---    where a value came from. Not double-wrapping a STORED envelope belongs to
---    the migration, the one caller that reads stored values.
--- 6. Version 1, sealed under a key made from the machine's identifier, is read,
---    and written for never_clear alone. A version 2 value whose MAC fails is refused, never
---    decrypted.
--- ==============================================================================

local TextCrypto = require("metrics.engine.privacy.text_crypto")
local VaultCodec = require("metrics.engine.privacy.vault_codec")
local PENDING = require("metrics.engine.privacy.vault_keyring").PENDING

local M = {}




-- =============================================
-- =============================================
-- ======= 1/ Public API =======================
-- =============================================
-- =============================================

--- Builds one driver's cipher.
--- @param ports table {
---   logger = central logger, log = log namespace,
---   sha256 = function(bytes) -> string|nil: the driver's native hex digest, for
---     the vault envelope's MAC,
---   derive_key = function() -> string|nil: the 64-hex key; logs its own failure,
---   ready = function(action) -> boolean: whether the AES primitive can serve
---     "encrypt" or "decrypt" (logs why not),
---   encrypt = function(key, iv, plaintext) -> string|nil: the envelope payload,
---     nil after logging a refusal,
---   decrypt = function(key, iv, payload) -> string|nil: the plaintext, nil after
---     logging a refusal }
--- @return table cipher { is_enabled, is_sealing, is_waiting, set_never_clear, encrypt, decrypt, attach_vault, vault_state, legacy_available, readable_keys, reset_key }
function M.new(ports)
	assert(type(ports) == "table" and type(ports.logger) == "table" and type(ports.log) == "string",
		"a text cipher needs a logger and a log namespace")
	for _, name in ipairs({ "sha256", "derive_key", "ready", "encrypt", "decrypt" }) do
		assert(type(ports[name]) == "function", "a text cipher needs the port " .. name)
	end
	local Logger, LOG = ports.logger, ports.log
	local cipher = {}
	-- The metrics vault's keyring (vault_keyring.lua), once attached.
	local vault = nil
	-- Whether this person's texts may never be written in clear.
	local never_clear = false
	-- The former key, once derived (ensure_key below).
	local former_key

	--- The raw digest the vault codec takes, from the driver's native one: every
	--- stored value is hashed whole, too much for a digest written in Lua.
	local function digest(bytes)
		local hex = ports.sha256(bytes)
		if type(hex) ~= "string" or #hex ~= 64 then error("the native SHA-256 refused", 0) end
		return (hex:gsub("%x%x", function(pair) return string.char(tonumber(pair, 16)) end))
	end

	--- Seals one value as a version 2 envelope under the vault's folder key.
	--- @return string|nil envelope, nil after logging the refusal.
	local function encrypt_v2(device_id, event_id, plaintext)
		local key_hex, key_id, mac_key = vault.active()
		local iv = vault.random_iv()
		if not iv then
			Logger.error(LOG, "No random IV for %s/%s.", tostring(device_id), tostring(event_id))
			return nil
		end
		local payload = ports.encrypt(key_hex, iv, plaintext)
		if payload == nil then return nil end
		local sealed, envelope = pcall(VaultCodec.wrap, key_id, iv, payload, mac_key, digest)
		if sealed then return envelope end
		Logger.error(LOG, "A vault value could not be sealed (%s).", tostring(envelope))
		return nil
	end

	--- Seals one value as a version 1 envelope under the former key.
	--- @return string|nil envelope, nil after logging the refusal.
	local function encrypt_v1(plaintext)
		local key = former_key()
		local iv = key and vault and vault.random_iv()
		local payload = iv and ports.ready("encrypt") and ports.encrypt(key, iv, plaintext) or nil
		return payload and TextCrypto.wrap(iv, payload) or nil
	end

	--- Opens one version 2 envelope; "" when it cannot be read.
	local function decrypt_v2(value, quiet)
		local called, fields, reason = pcall(VaultCodec.unwrap, value,
			vault and vault.mac_key_for or function() return nil end, digest)
		if not called then
			Logger.error(LOG, "A vault value could not be checked (%s) — refused.", tostring(fields))
			return ""
		end
		if not fields then
			if quiet then return "" end
			if reason == "mac-mismatch" or reason == "malformed" then
				Logger.error(LOG, "A vault value failed its integrity check (%s) — refused.", reason)
			else
				Logger.warn(LOG, "A vault value cannot be read here: its key is not unlocked on this device.")
			end
			return ""
		end
		if not ports.ready("decrypt") then return "" end
		local plaintext = ports.decrypt(vault.key_hex_for(fields.key_id), fields.iv_hex, fields.ciphertext_b64)
		if type(plaintext) ~= "string" then return "" end
		return plaintext
	end

	-- Cached derived key (64 hex characters). nil until first use.
	local key_hex = nil
	-- Set once a derivation has failed, so a broken install does not re-run a
	-- 600 000-iteration derivation on every flush.
	local derivation_failed = false

	--- Derives and caches the session key. Runs at most once per process.
	--- @return string|nil The 64-hex key, or nil when it cannot be derived.
	local function ensure_key()
		if key_hex then return key_hex end
		if derivation_failed then return nil end
		local key = ports.derive_key()
		if not key then
			derivation_failed = true
			return nil
		end
		key_hex = key
		Logger.success(LOG, "At-rest key derived (cached for this session).")
		return key_hex
	end
	former_key = ensure_key

	--- Attaches the metrics vault's keyring. Once only: two keyrings would seal
	--- under two folder keys.
	--- @param keyring table A loaded vault_keyring.
	function cipher.attach_vault(keyring)
		assert(vault == nil, "the metrics vault is already attached to this cipher")
		assert(type(keyring) == "table" and type(keyring.state) == "function" and keyring.state() ~= nil,
			"attach_vault needs a loaded keyring")
		vault = keyring
		Logger.info(LOG, "Metrics vault attached (%s).", tostring(keyring.state()))
	end

	--- Forgets the cached key and the failure latch (test seam of the drivers).
	function cipher.reset_key()
		key_hex = nil
		derivation_failed = false
	end

	--- Whether what is stored now is sealed: the vault is open.
	--- @return boolean
	function cipher.is_enabled()
		return vault ~= nil and vault.state() == "unlocked"
	end

	--- Whether what is stored now is sealed, by the vault or under the former key.
	--- @return boolean
	function cipher.is_sealing()
		return cipher.is_enabled() or (never_clear and ensure_key() ~= nil)
	end

	--- Forbids or allows clear values while the vault is not open.
	--- @param forbidden boolean The preference metrics.never_clear.
	function cipher.set_never_clear(forbidden)
		assert(type(forbidden) == "boolean", "set_never_clear needs a boolean")
		never_clear = forbidden
	end

	--- Whether the driver keeps its rows: the vault may open in a moment, or nothing
	--- can seal them and they may not be written in clear.
	--- @param last boolean|nil True for the last write of the process, which no longer
	---   waits for the vault.
	--- @return boolean
	function cipher.is_waiting(last)
		if never_clear and not cipher.is_sealing() then return true end
		if last or not vault then return false end
		local state, reason = vault.state()
		return state == "locked" and reason == PENDING
	end

	--- The attached vault's state, "absent" when none is attached.
	--- @return string state "absent", "locked" or "unlocked"
	function cipher.vault_state()
		return vault and vault.state() or "absent"
	end

	--- Whether this machine can open its own version 1 values, which a vault
	--- pass must read before it seals them again.
	--- @return boolean
	function cipher.legacy_available()
		return ensure_key() ~= nil
	end

	--- Seals one value for storage.
	--- @param device_id string Owning device.
	--- @param event_id number|string Row identifier, unique per device.
	--- @param plaintext string Raw value to protect, never an already stored value.
	--- @return string|nil stored The envelope, or the value itself when it cannot be
	---   sealed; nil when it then may not be written at all.
	function cipher.encrypt(device_id, event_id, plaintext)
		if type(plaintext) ~= "string" or plaintext == "" or not (never_clear or cipher.is_enabled()) then return plaintext end
		-- No envelope-prefix shortcut here: this is the raw-input API, and typed
		-- text may legitimately begin with the marker or copy a whole envelope.
		-- Only the migration, which reads stored values, skips stored envelopes
		-- (text_migration_core.needs_seal) before it calls this.
		local sealed = cipher.is_enabled() and ports.ready("encrypt") and encrypt_v2(device_id, event_id, plaintext) or nil
		sealed = sealed or (never_clear and encrypt_v1(plaintext)) or nil
		if sealed then return sealed end
		if never_clear then
			Logger.error(LOG, "A text was not stored: it could not be sealed, and may not be written in clear.")
			return nil
		end
		Logger.error(LOG, "A text was stored in clear: it could not be sealed. The next start seals it.")
		return plaintext
	end

	--- Which folder keys can be read with now (vault_keyring.lua, known_ids).
	--- @return string
	function cipher.readable_keys() return vault and vault.known_ids() or "" end

	--- Decrypts one stored value.
	--- @param value any Stored column value.
	--- @param quiet boolean|nil True for a reader of many rows, which counts the
	---   values it cannot open and logs them once instead of a line per row.
	--- @return any The plaintext, or the value unchanged when it is not an envelope.
	function cipher.decrypt(value, quiet)
		if VaultCodec.is_envelope(value) then return decrypt_v2(value, quiet) end
		local iv, payload = TextCrypto.unwrap(value)
		if not iv then return value end
		if not ports.ready("decrypt") then return "" end

		local key = ensure_key()
		if not key then
			if not quiet then Logger.warn(LOG, "Encrypted row cannot be read: no key on this machine.") end
			return ""
		end

		local plaintext = ports.decrypt(key, iv, payload)
		if type(plaintext) ~= "string" then return "" end
		return plaintext
	end

	return cipher
end

return M
