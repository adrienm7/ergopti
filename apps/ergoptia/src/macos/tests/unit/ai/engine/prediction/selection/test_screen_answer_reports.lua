--- tests/unit/ai/engine/prediction/selection/test_screen_answer_reports.lua

--- ==============================================================================
--- MODULE: Screen Answer Reports (macOS)
--- DESCRIPTION:
--- What a screen reading writes in the log: a broken collaborator or data file
--- is named under the module's own tag, and a reading that went well, or a
--- notice that was shown, warns about nothing.
--- ==============================================================================

local helpers = require("tests.helpers")
local LogFixture = require("tests.support.ai.agt_log_fixture")
local Fixture = require("tests.support.ai.agt_screen_fixture")
local Json = require("core.text.engine.json")

local TAG = "llm.screen_answer"

helpers.describe("screen answer reports", function()
	helpers.it("name an engine module that returned nothing", function()
		Fixture.with(function(_, world)
			package.loaded["ai.engine.prediction.engine"] = true
			helpers.assert_eq(Fixture.run(world), false)
			helpers.assert_eq(Fixture.logged(world, "error", "admit_answer_request' is unavailable").tag, TAG)
		end)
	end)

	helpers.it("warn of a notice only when it could not be shown", function()
		for _, broken in ipairs({ false, true }) do
			Fixture.with(function(_, world)
				if broken then package.loaded["core.ui.ui.tooltip"] = true end
				Fixture.run(world)
				world.captures[1].done("failed", "no permission")
				helpers.assert_eq(#world.notices, broken and 0 or 1)
				helpers.assert_eq(LogFixture.count(world.logs, "warn"), broken and 1 or 0)
			end)
		end
	end)

	helpers.it("warn of nothing when every answer arrives", function()
		Fixture.with(function(_, world)
			Fixture.transcribed(world)
			while #world.shows < #world.chats do world.chats[#world.chats].on_raw("ANSWER: fine") end
			helpers.assert_eq(#world.shows, 3)
			helpers.assert_eq(LogFixture.count(world.logs, "warn"), 0)
			helpers.assert_eq(world.labels, { "Screen reading", "Screen reading", "Screen reading" })
		end)
	end)

	helpers.it("name the data file of an incomplete answer", function()
		Fixture.with(function(Screen, world)
			local config = Json.decode(Fixture.real_config())
			config.answers[2].prompt = nil
			world.config_text = Json.encode(config)
			local _, err = pcall(Screen.config)
			helpers.assert_contains(tostring(err), "screen_answer: vision.json answers entry 2 needs an id and a prompt")
		end)
	end)
end)
