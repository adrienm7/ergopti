--- tests/unit/ai/engine/settings/entries/test_api_token_store_lock_probe_behaviour.lua

--- ==============================================================================
--- MODULE: Keyring Lock Probe
--- DESCRIPTION:
--- The probe reports what the backend answers: locked, unlocked, or unknown
--- when it cannot say. A plain "not locked" is never read as "cannot say".
--- ==============================================================================

local helpers = require("tests.helpers")

local function probe(backend)
	local Store = helpers.load_module("ai.engine.settings.api_token_store")
	local previous = package.loaded["ai.engine.settings.api_token_store"]
	Store._set_backend_for_test(backend)
	local seen
	Store.probe_lock_async(1000, function(state) seen = state end)
	Store._set_backend_for_test(nil)
	package.loaded["ai.engine.settings.api_token_store"] = previous
	return seen
end

helpers.describe("secret store lock probe with a replaced backend", function()
	helpers.it("tells an unlocked keyring from one that cannot say", function()
		helpers.assert_eq(probe({ locked = function() return true end }), "locked")
		helpers.assert_eq(probe({ locked = function() return false end }), "unlocked")
		helpers.assert_eq(probe({ locked = function() return nil end }), "unknown")
		helpers.assert_eq(probe({}), "unknown")
	end)
end)
