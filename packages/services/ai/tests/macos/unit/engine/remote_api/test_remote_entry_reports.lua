--- tests/unit/ai/engine/remote_api/test_remote_entry_reports.lua

--- ==============================================================================
--- MODULE: Remote Entries And Catalogue — Accepted Shapes And Their Reports
--- DESCRIPTION:
--- An entry without a key is accepted, a catalogue without a probe offers none,
--- and the log says how many entries and providers were loaded and which entry
--- is active.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.remote_api_world")
local Cases = require("tests.support.ai.engine.remote_api_cases")

helpers.describe("remote entries and catalogue reports", function()
	helpers.it("accepts an entry that carries no key", function()
		World.with(nil, function(world)
			world.remote.set_entries({ { id = "local", provider = "ollama_local", model = "m" }, Cases.entry("a") })
			helpers.assert_eq(world.logged("debug", "API entries set (2 entry/entries)."), 1)
			world.remote.set_active_entry_id("a")
			helpers.assert_eq(world.logged("debug", "Active API entry id: 'a'."), 1)
		end)
	end)

	helpers.it("says how many providers the catalogue gave", function()
		World.with({ catalogue = Cases.catalogue() }, function(world)
			helpers.assert_eq(world.logged("info", "Loaded API provider catalogue (1 providers) from "), 1)
			helpers.assert_eq(world.remote.get_test_request_spec().user_text, "ping")
		end)
	end)

	helpers.it("offers no probe when the catalogue has none", function()
		World.with({ catalogue = Cases.catalogue({ test_request = "ABSENT" }) }, function(world)
			helpers.assert_nil(world.remote.get_test_request_spec())
		end)
	end)
end)

return true
