--- _shared/tests/lua/core/vault_cipher_double.lua

--- A text cipher over both envelope versions, without any key.

local M = {}

--- @param envelope function (text) -> a version 1 envelope; one of "!text" is unreadable.
--- @param options table|nil { no_legacy_key, version_1, garbled, refuses }
function M.new(envelope, options)
	options = options or {}
	local Vault = require("metrics.engine.privacy.vault_codec")
	local double = { sealed = 0 }
	function double.legacy_available() return options.no_legacy_key ~= true end
	function double.encrypt(_, _, value)
		double.sealed = double.sealed + 1
		if options.refuses then return value end
		if options.version_1 then return envelope(value) end
		return Vault.MARKER .. ":" .. (options.garbled and "x" or value)
	end
	function double.decrypt(value)
		if Vault.is_envelope(value) then return value:sub(#Vault.MARKER + 2) end
		if value:find("wrapped:!", 1, true) then return "" end
		return (value:gsub("^.*wrapped:", ""))
	end
	double.seal = function(text) return Vault.MARKER .. ":" .. text end
	return double
end

return M
