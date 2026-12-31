--- tests/unit/ai/engine/remote/api_remote/test_api_remote_listing_reports_behaviour.lua

--- ==============================================================================
--- MODULE: What A Model Listing Reports
--- DESCRIPTION:
--- The log says how a listing ended for which provider, never its address nor its
--- key, and a page that fails on the list is named without its private text.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.remote_world")
local ErrorDescription = require("diagnostics.engine.reports.error_description")

local GEMINI = { id = "g", provider = "gemini", token = "FAKEkey-0123456789", model = "gemini-2.0-flash" }
local OPENAI = { id = "o", provider = "openai", token = "FAKEkey-0123456789", model = "gpt-4o-mini" }

helpers.describe("api_remote listing: its reports", function()

	helpers.it("says how each listing ended", function()
		local cases = {
			{ { ok = false, status = 401 }, "refused", "info", "unavailable (provider=gemini, status=401)" },
			{ { ok = false, status = 1 }, "refused", "info", "unavailable (provider=gemini, status=1)" },
			{ { ok = false, status = 0 }, "unavailable", "info", "unavailable (provider=gemini, status=0)" },
			{ { ok = false, status = "none" }, "unavailable", "info", "unavailable (provider=gemini, status=0)" },
			{ { ok = true, status = 200, body = "<html>" }, "unreadable", "warn", "could not be read (provider=gemini)" },
			{ { ok = true, status = 200 }, "unreadable", "warn", "could not be read (provider=gemini)" },
		}
		for index, case in ipairs(cases) do
			World.run(function(remote, world)
				local on_done, done = World.sink()
				helpers.assert_eq(remote.list_models(GEMINI, on_done), true)
				world.gets[1].callback(case[1])
				helpers.assert_eq(done[1][1].reason, case[2], "case " .. index)
				helpers.assert_true(World.logged(world, case[3], case[4]), "case " .. index)
				helpers.assert_nil(table.concat(world.logs, "\n"):find("FAKEkey", 1, true))
			end)
		end
	end)

	helpers.it("counts the models of a good listing and reports no fault", function()
		World.run(function(remote, world)
			local on_done, done = World.sink()
			remote.list_models(OPENAI, on_done)
			World.answer(world.gets[1], { data = { { id = "a" }, { id = "b" } } })
			helpers.assert_eq(#done[1][1].ids, 2)
			helpers.assert_true(World.logged(world, "info", "2 model(s) for provider openai"))
			helpers.assert_eq(World.logged(world, "error", ""), false)
		end)
	end)

	helpers.it("describes what a failing page raised, its text withheld", function()
		local raised = { code = 7 }
		for _, case in ipairs({ { "PRIVATE", "details withheld" }, { 42, "details withheld" },
			{ raised, ErrorDescription.describe(raised) } }) do
			World.run(function(remote, world)
				remote.list_models(OPENAI, function() error(case[1], 0) end)
				World.answer(world.gets[1], { data = { { id = "a" } } })
				helpers.assert_true(World.logged(world, "error", "listing callback raised — " .. case[2]))
				helpers.assert_nil(table.concat(world.logs, "\n"):find("PRIVATE", 1, true))
			end)
		end
	end)

	helpers.it("says a chat canceled while it asks for its access token is not running", function()
		World.run(function(remote, world)
			world.on_request = function() world.on_request = nil; remote.cancel() end
			helpers.assert_eq(remote.chat({ id = "w", provider = "watsonx", token = "ibm-key", model = "m",
				base_url = "https://us-south.ml.cloud.ibm.com/ml/v1" }, nil, { { role = "user", content = "u" } }), false)
		end)
	end)

end)
