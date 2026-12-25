--- tests/unit/ai/engine/settings/test_api_token_store_clear.lua

--- ==============================================================================
--- MODULE: API Token Store Deletion Outcome
--- DESCRIPTION:
--- Deleting a key reports a reason only when the deletion failed.
--- ==============================================================================

local helpers = require("tests.helpers")

--- Clears one reference over a backend with a fixed answer.
--- @param ok boolean
--- @param reason string|nil
--- @return table answer What the callback received, with its count.
local function clear(ok, reason)
	local saved = package.loaded["ai.engine.settings.api_token_store"]
	local Store = helpers.load_module("ai.engine.settings.api_token_store")
	Store._set_backend_for_test({ unavailable = function() return nil end, clear = function() return ok, reason end })
	local answer
	local ran, err = pcall(Store.clear_async, "secret-service:cerebras-1#1", 1000, function(...)
		answer = { ok = (...), reason = select(2, ...) }
	end)
	package.loaded["ai.engine.settings.api_token_store"] = saved
	if not ran then error(err, 0) end
	return answer
end

helpers.describe("api token store: the outcome of a deletion", function()
	helpers.it("gives no reason for a deleted key (lua-success-errors)", function()
		local answer = clear(true, nil)
		helpers.assert_eq(answer.ok, true)
		helpers.assert_eq(answer.reason, nil)
	end)

	helpers.it("gives the backend's reason for a refused deletion (lua-success-errors)", function()
		local answer = clear(false, "the keyring is locked")
		helpers.assert_eq(answer.ok, false)
		helpers.assert_eq(answer.reason, "the keyring is locked")
	end)
end)
