--- tests/support/metrics/mutation/memory_vault.lua

--- ==============================================================================
--- MODULE: In-Memory Metrics Vault
--- DESCRIPTION:
--- An open keyring holding one fresh random folder key, without the recovery
--- code whose derivation takes seconds: what a cipher needs to seal and open
--- real values in a test.
--- ==============================================================================

local Codec = require("metrics.engine.privacy.vault_codec")
local Random = require("core.crypto.engine.random_source")
local Sha256 = require("core.crypto.engine.sha256")

--- An unlocked keyring.
return function()
	local key = assert(Random.bytes(Codec.KEY_BYTES))
	local id = Codec.key_id(key, Sha256.digest)
	local key_hex, mac_key = Codec.to_hex(key), Codec.mac_key(key, Sha256.digest)
	return {
		state = function() return "unlocked" end,
		active = function() return key_hex, id, mac_key end,
		random_iv = function() return Codec.to_hex(assert(Random.bytes(16))) end,
		mac_key_for = function(wanted) return wanted == id and mac_key or nil end,
		key_hex_for = function(wanted) return wanted == id and key_hex or nil end,
		known_ids = function() return id end,
	}
end
