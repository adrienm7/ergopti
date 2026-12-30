--- tests/unit/ai/engine/api/test_network_env_unusable_override.lua

--- ==============================================================================
--- MODULE: A Proxy Override That Cannot Be Used
--- DESCRIPTION:
--- A stored proxy override that is not valid stops the managed receiver and the
--- bootstrap at once, with its own reason: no other route is prepared for them.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE, STORAGE = "ai.engine.api.network_env", "core.fs.adapters.storage"
local INVALID = "the proxy override in the settings is not valid"

helpers.describe("network environment: an unusable proxy override", function()
	helpers.it("is refused by name before any other route is prepared", function()
		helpers.with_fresh_modules({ MODULE, STORAGE }, function()
			package.loaded[STORAGE] = { get = function() return "http://relay example" end }
			local env = require(MODULE)
			local prepared = {}
			env.opaque_prelude = function(tag)
				prepared[#prepared + 1] = tag
				return nil, "another route"
			end
			for label, build in pairs({
				receiver = function() return env.managed_http_prelude("TEST") end,
				bootstrap = function() return env.bootstrap_prelude("TEST", "/usr/bin/python3") end,
			}) do
				local prelude, reason = build()
				helpers.assert_nil(prelude, label)
				helpers.assert_eq(reason, INVALID, label)
			end
			helpers.assert_eq(prepared, {})
		end)
	end)
end)
