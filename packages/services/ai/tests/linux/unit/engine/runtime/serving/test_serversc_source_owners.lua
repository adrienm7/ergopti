--- tests/unit/ai/engine/runtime/serving/test_serversc_source_owners.lua

--- ==============================================================================
--- MODULE: Runtime Source Owners
--- DESCRIPTION:
--- The runtime source refuses to be built without its owners, instead of
--- failing later on a call to an absent function.
--- ==============================================================================

local helpers = require("tests.helpers")

local function build()
	local answer = function() end
	return pcall(require("ai.engine.local_servers.runtime_source").new, {
		backend_key = "llm.models.selected",
		path = "/owned/config.toml",
		manifest = { find_entry_by_path = function() return {} end, sparse_operation = answer },
		preferences = { get_many = answer },
		profiles = {},
		writer = {},
		engine = {},
	})
end

helpers.describe("Runtime source construction", function()
	helpers.it("refuses owners that are absent after the first one", function()
		local built, refusal = build()
		helpers.assert_eq(built, false)
		helpers.assert_true(tostring(refusal):find("runtime source owner unavailable", 1, true) ~= nil)
	end)
end)
