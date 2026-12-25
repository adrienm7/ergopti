--- _shared/tests/lua/metrics/open_vault.lua

--- ==============================================================================
--- MODULE: Open Vault Double
--- DESCRIPTION:
--- Gives a typed-text cipher a metrics vault that is open, over fixed keys: what
--- every driver has once statistics are on. Its random IVs are a counter.
--- ==============================================================================

local M = {}

M.KEY = ("cd"):rep(32)
M.ID = "0123456789abcdef"
local MAC_KEY = ("m"):rep(32)

--- @param cipher table A cipher without a vault.
--- @return table keyring Its `current` table holds the state and the reason a test may change.
function M.attach(cipher)
	local count, current = 0, { state = "unlocked" }
	local keyring = {
		current = current,
		state = function() return current.state, current.reason end,
		active = function()
			if current.state == "unlocked" then return M.KEY, M.ID, MAC_KEY end
		end,
		random_iv = function()
			count = count + 1
			return string.format("%032x", count)
		end,
		mac_key_for = function(id) return id == M.ID and MAC_KEY or nil end,
		known_ids = function() return M.ID end,
		key_hex_for = function(id) return id == M.ID and M.KEY or nil end,
	}
	cipher.attach_vault(keyring)
	return keyring
end

--- The notices about the vault that a driver's menu draws, by their names.
--- @param host table A driver's transfer host.
--- @return table names None or one of "code", "recovery", "clear" and "former".
function M.notices(host)
	return host.notice_rows(function(_, getters)
		local names = {}
		for getter, holds in pairs(getters) do
			if holds() then names[#names + 1] = getter:match("^vault_notice_is_(%a+)$") end
		end
		return names
	end)
end

return M
