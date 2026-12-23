--- _shared/metrics/engine/privacy/text_cipher_core.lua

--- ==============================================================================
--- MODULE: Typed-Text Cipher Core (Shared)
--- DESCRIPTION:
--- The policy of the at-rest encryption of typed text on macOS and Linux
--- (metrics/engine/privacy/text_cipher.lua): when a value is encrypted, the cached
--- key, and what a failure means. The
--- AES primitive, the machine identity and the key derivation are platform
--- code, so each driver supplies them as ports; the envelope format is the
--- shared codec (text_crypto.lua), so a database written on one machine reads
--- on the other.
---
--- FEATURES & RATIONALE:
--- 1. Fail CLOSED on encryption, OPEN on decryption. If encryption is enabled
---    but impossible, the caller is told so and must not store the plaintext it
---    was about to protect. A value that is not an envelope decrypts to itself,
---    so a database written before the feature was enabled still reads; an
---    envelope that cannot be read becomes the empty string, never garbage.
--- 2. The key is derived at most once per process: a derivation costs about half
---    a second, so a failed one is latched instead of retried on every flush.
--- 3. Disabled is genuinely disabled: with the toggle off, encrypt() returns the
---    plaintext untouched and starts nothing.
--- 4. encrypt() receives raw input, so it seals every nonempty value, even one
---    whose bytes look like an envelope: a content prefix proves nothing about
---    where a value came from. Not double-wrapping a STORED envelope belongs to
---    the migration, the one caller that reads stored values.
--- 5. Version 2 (the metrics vault, vault_keyring.lua) takes over once a vault
---    exists: values are sealed under the folder key with a MAC, and a vault
---    that exists but is locked on this device refuses to store typed text
---    rather than falling back to the version 1 machine-id key. Version 1 and
---    plaintext values stay readable, and a version 2 value whose MAC fails is
---    refused, never decrypted. A vault also stays on: whatever the toggle says,
---    encryption is enabled while one exists.
--- ==============================================================================

local TextCrypto = require("metrics.engine.privacy.text_crypto")
local VaultCodec = require("metrics.engine.privacy.vault_codec")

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
---     the version 1 IV and the vault envelope's MAC,
---   derive_key = function() -> string|nil: the 64-hex key; logs its own failure,
---   ready = function(action) -> boolean: whether the AES primitive can serve
---     "encrypt" or "decrypt" (logs why not),
---   encrypt = function(key, iv, plaintext) -> string|nil: the envelope payload,
---     nil after logging a refusal,
---   decrypt = function(key, iv, payload) -> string|nil: the plaintext, nil after
---     logging a refusal }
--- @return table cipher { set_enabled, is_enabled, is_available, encrypt, decrypt, reset_key }
function M.new(ports)
	assert(type(ports) == "table" and type(ports.logger) == "table" and type(ports.log) == "string",
		"a text cipher needs a logger and a log namespace")
	for _, name in ipairs({ "sha256", "derive_key", "ready", "encrypt", "decrypt" }) do
		assert(type(ports[name]) == "function", "a text cipher needs the port " .. name)
	end
	local Logger, LOG = ports.logger, ports.log
	local cipher = {}
	-- The metrics vault's keyring (vault_keyring.lua), once attached; until
	-- then only version 1 is written.
	local vault = nil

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
		if not key_hex then
			local _, reason = vault.state()
			Logger.error(LOG, "The metrics vault is locked on this device (%s) — refusing to store typed text.",
				tostring(reason))
			return nil
		end
		local iv = vault.random_iv()
		if not iv then
			Logger.error(LOG, "No random IV for %s/%s — refusing to store plaintext.",
				tostring(device_id), tostring(event_id))
			return nil
		end
		local payload = ports.encrypt(key_hex, iv, plaintext)
		if payload == nil then return nil end
		local sealed, envelope = pcall(VaultCodec.wrap, key_id, iv, payload, mac_key, digest)
		if sealed then return envelope end
		Logger.error(LOG, "A vault value could not be sealed (%s) — refusing to store typed text.", tostring(envelope))
		return nil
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

	-- Whether at-rest encryption is active. Off by default, matching the shared
	-- manifest's metrics.encrypt.
	local enabled = false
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

	--- Turns at-rest encryption on or off.
	--- @param value boolean
	--- @return boolean acknowledged
	function cipher.set_enabled(value)
		enabled = (value == true)
		Logger.debug(LOG, "At-rest encryption: %s.", tostring(enabled))
		return true
	end

	--- Whether a vault exists on this device, open or not.
	local function vault_present()
		return vault ~= nil and vault.state() ~= "absent"
	end

	--- Returns whether at-rest encryption is active: the toggle, or a vault.
	--- @return boolean
	function cipher.is_enabled()
		return enabled or vault_present()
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

	--- Reports whether a usable key can be derived on this machine. Used by the
	--- menu to refuse to tick a box the backend cannot honour.
	--- @return boolean
	function cipher.is_available()
		if vault_present() then return vault.state() == "unlocked" end
		return ensure_key() ~= nil
	end

	--- Encrypts one value for storage.
	--- @param device_id string Owning device.
	--- @param event_id number|string Row identifier, unique per device.
	--- @param plaintext string Raw value to protect, never an already stored value.
	--- @return string|nil The envelope, the untouched plaintext when disabled, or
	---   nil when encryption is enabled but impossible: the caller must NOT store
	---   the plaintext in that case.
	function cipher.encrypt(device_id, event_id, plaintext)
		if not cipher.is_enabled() then return plaintext end
		if type(plaintext) ~= "string" or plaintext == "" then return plaintext end
		-- No envelope-prefix shortcut here: this is the raw-input API, and typed
		-- text may legitimately begin with the marker or copy a whole envelope.
		-- Only the migration, which reads stored values, skips stored envelopes
		-- (text_migration.needs_conversion) before it calls this.
		if not ports.ready("encrypt") then return nil end
		if vault_present() then return encrypt_v2(device_id, event_id, plaintext) end

		local key = ensure_key()
		if not key then return nil end

		local iv = TextCrypto.iv_for(device_id, event_id, ports.sha256)
		if not iv then
			Logger.error(LOG, "Cannot derive an IV for %s/%s — refusing to store plaintext.",
				tostring(device_id), tostring(event_id))
			return nil
		end

		local payload = ports.encrypt(key, iv, plaintext)
		if payload == nil then return nil end
		return (TextCrypto.wrap(iv, payload))
	end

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
