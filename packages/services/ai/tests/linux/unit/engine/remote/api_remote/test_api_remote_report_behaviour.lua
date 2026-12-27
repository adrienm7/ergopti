--- tests/unit/ai/engine/remote/api_remote/test_api_remote_report_behaviour.lua

--- ==============================================================================
--- MODULE: What The Remote Provider Client Reports
--- DESCRIPTION:
--- The log names what was refused or skipped and why, so a report from a user's
--- machine explains itself, and it never holds an address or a key.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.remote_world")
local Json = require("core.text.engine.json")

--- @return table A provider descriptor the catalogue admits.
local function descriptor()
	return { label = "Label", base_url = "https://host.example/v1", default_model = "model-a", format = "openai" }
end

helpers.describe("api_remote reports: the catalogue", function()

	helpers.it("says the document is missing or malformed", function()
		World.run(function(remote, world)
			local _, admitted = remote.parse_catalogue(nil)
			helpers.assert_eq(admitted, false)
			helpers.assert_true(World.logged(world, "error", "api_providers.json is missing or malformed"))
		end)
	end)

	helpers.it("names a repeated provider and one that is not described", function()
		World.run(function(remote, world)
			local catalogue = remote.parse_catalogue(Json.encode({ provider_order = { "p", "p", "ghost" },
				providers = { p = descriptor() } }))
			helpers.assert_eq(#catalogue.order, 1)
			helpers.assert_true(World.logged(world, "warn", "provider 'p' is listed twice"))
			helpers.assert_true(World.logged(world, "warn", "provider 'ghost' is invalid and was skipped"))
			helpers.assert_eq(World.logged(world, "error", "ghost"), false, "nothing is said of a dialect it never had")
		end)
	end)

	helpers.it("publishes its identities from the first load on", function()
		World.run(function()
			local fresh = helpers.load_module("ai.engine.api.api_remote")
			helpers.assert_eq(fresh.provider_config_receipt().published, true)
		end)
	end)

end)
