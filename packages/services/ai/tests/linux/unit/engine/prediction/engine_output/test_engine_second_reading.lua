--- tests/unit/ai/engine/prediction/engine_output/test_engine_second_reading.lua

--- ==============================================================================
--- MODULE: Prediction Engine, Second Reading
--- DESCRIPTION:
--- Answers of the prediction engine under conditions an ordinary run never
--- meets: the count live mode announces when the features manifest gives none.
---
--- ROOT CAUSE ENCODED:
--- The notice and the requests each read the menu's count and each fall back to
--- one prediction. A different fallback in the notice would promise the user a
--- number of predictions live mode never asks for.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.output.offers_world")
local Manifest = require("menu.engine.manifest_reader")

local COUNT = require("settings._generated.keys").KEY.LLM_PROFILES_NUM_PREDICTIONS
-- The built-in prompt whose menu label names the count.
local COUNTED_PROMPT = "batch_advanced"

--- Runs body while the features manifest gives no default for one setting.
--- @param path string
--- @param body function
local function without_default(path, body)
	local original = Manifest.default_for
	Manifest.default_for = function(asked)
		if asked == path then error("no default for " .. path) end
		return original(asked)
	end
	local ok, err = pcall(body)
	Manifest.default_for = original
	if not ok then error(err, 0) end
end

helpers.describe("engine second reading: live mode without a shipped count", function()
	helpers.it("announces the single prediction it then asks for", function()
		without_default(COUNT, function()
			World.with_engine(nil, function(world)
				package.loaded["core.i18n.engine.i18n"].get = function(key)
					if key == "llm.live.on" then return "Live: {1}" end
					if key == "llm.profile." .. COUNTED_PROMPT .. ".label" then return "{n} prediction{s}" end
					return "<" .. key .. ">"
				end
				helpers.assert_nil(require("ai.engine.settings.profile_settings").get("num_predictions"),
					"the fixture's manifest gives no count")
				helpers.assert_eq(world.engine.set_live(COUNTED_PROMPT), true)
				helpers.assert_eq(world.notices[#world.notices], "Live: 1 prediction")
				world.engine.on_char(" ", "on se voit demain ", { app_id = "editor", focus = "win-1" })
				world.scheduler.test.advance(5)
				helpers.assert_eq(#world.chats, 1)
				helpers.assert_true(world.logged("info: Sending live prediction request", "count=1,"))
			end)
		end)
	end)
end)
