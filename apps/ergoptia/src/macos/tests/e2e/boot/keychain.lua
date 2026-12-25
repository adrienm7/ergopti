--- tests/e2e/boot/keychain.lua

--- ==============================================================================
--- MODULE: The E2E Mac's Keychain
--- DESCRIPTION:
--- Answers the launcher's three Keychain modes as KeychainTokenWorker.swift does:
--- a secret arrives on standard input, never in the arguments, and an item that is
--- not there has its own exit code. The metrics vault keeps its key there.
--- ==============================================================================

local M = {}

local ITEM_NOT_FOUND = 69

-- The secrets of this Mac, by account.
local _secrets = {}

--- Answers one Keychain mode of the launcher.
--- @param args table Arguments of the launcher.
--- @return table|nil answer A machine answer of world.lua; nil for another mode.
function M.answer(args)
	local account = args[2]
	if args[1] == "--keychain-token-write" then
		return { interactive = function(api)
			return function(secret)
				_secrets[account] = tostring(secret)
				api.exit(0)
			end
		end }
	end
	if args[1] ~= "--keychain-token-read" and args[1] ~= "--keychain-token-delete" then return nil end
	local secret = _secrets[account]
	if secret == nil then return { code = ITEM_NOT_FOUND } end
	if args[1] == "--keychain-token-read" then return { code = 0, stdout = secret } end
	_secrets[account] = nil
	return { code = 0 }
end

return M
