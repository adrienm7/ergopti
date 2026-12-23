--- _shared/tests/lua/ai/test_prediction_contract.lua

--- ==============================================================================
--- MODULE: Test Prediction Contract
--- DESCRIPTION:
--- Proves the behaviour of the AI menu's « Test a prediction » the macOS and Linux
--- drivers share. Each driver replays it and adds its own test that its engine
--- feeds the ports and that the answer never becomes an offer.
--- ==============================================================================

return function(helpers)
	local TestPrediction = require("ai.engine.prediction.test_prediction")

	local function fixture()
		local fx = { shown = {}, sent = {}, logged = {}, refusal = nil, live = true, clock = 1000 }
		fx.owner = TestPrediction.new({
			text = function(key)
				return ({
					["llm.test_prediction.sample"] = "SAMPLE",
					["llm.test_prediction.running"] = "RUNNING",
					["llm.test_prediction.result"] = "RESULT {1} ({2})",
					["llm.test_prediction.duration_ms"] = "{1} ms",
					["llm.test_prediction.duration_s"] = "{1}.{2} s",
					["llm.test_prediction.failed"] = "FAILED",
					["llm.test_prediction.empty"] = "EMPTY",
				})[key] or key
			end,
			refusal = function() return fx.refusal end,
			may_publish = function() return fx.live end,
			send = function(sample, on_text, on_fail, current)
				if fx.raises then error(fx.raises, 0) end
				fx.sent[#fx.sent + 1] = { sample = sample, on_text = on_text, on_fail = on_fail, current = current }
			end,
			now_ms = function() return fx.clock end,
			show = function(text) fx.shown[#fx.shown + 1] = text end,
			info = function(fmt, ...) fx.logged[#fx.logged + 1] = string.format(fmt, ...) end,
			warn = function(fmt, ...) fx.logged[#fx.logged + 1] = string.format(fmt, ...) end,
		})
		fx.last = function() return fx.shown[#fx.shown] end
		return fx
	end

	helpers.describe("Test prediction", function()
	helpers.it("a refusal says why and sends nothing", function()
		local fx = fixture()
		fx.refusal = "refused.key"
		helpers.assert_eq(fx.owner.run(), false)
		helpers.assert_eq(fx.last(), "refused.key")
		helpers.assert_eq(#fx.sent, 0)
	end)

	helpers.it("the trimmed answer of the sample is shown and stays out of the log", function()
		local fx = fixture()
		helpers.assert_eq(fx.owner.run(), true)
		helpers.assert_eq(fx.last(), "RUNNING", "at once visible")
		helpers.assert_eq(fx.sent[1].sample, "SAMPLE", "on the sample, never on what was typed")
		fx.clock = fx.clock + 42
		fx.sent[1].on_text("  mardi\n")
		helpers.assert_eq(fx.last(), "RESULT mardi (42 ms)", "with the time the backend took")
		for _, line in ipairs(fx.logged) do
			helpers.assert_eq(line:find("mardi", 1, true), nil, "the answer is not logged")
		end
	end)

	helpers.it("a long answer is cut on a character with a mark", function()
		local fx = fixture()
		fx.owner.run()
		fx.sent[1].on_text(string.rep("é", TestPrediction.EXCERPT_CHARS + 5))
		helpers.assert_eq(fx.last(), "RESULT " .. string.rep("é", TestPrediction.EXCERPT_CHARS) .. "… (0 ms)")
	end)

	helpers.it("the duration reads milliseconds under a second, then tenths of a second", function()
		local text = function(key)
			return ({ ["llm.test_prediction.duration_ms"] = "{1} ms", ["llm.test_prediction.duration_s"] = "{1},{2} s" })[key]
		end
		for _, case in ipairs({ { 0, "0 ms" }, { 999, "999 ms" }, { 999.6, "1,0 s" }, { 1000, "1,0 s" }, { 1949, "1,9 s" },
			{ 1950, "2,0 s" }, { 12340, "12,3 s" } }) do
			helpers.assert_eq(TestPrediction.duration(case[1], text), case[2])
		end
	end)

	helpers.it("an answer holding a placeholder stays as it is", function()
		local fx = fixture()
		fx.owner.run()
		fx.sent[1].on_text("{2} {1}")
		helpers.assert_eq(fx.last(), "RESULT {2} {1} (0 ms)")
	end)

	-- The backend's reason is English detail: it goes to the log, never into
	-- the localized notice (i18n-raw-reason-2026-12-16).
	helpers.it("a failure is told in the user's language, a blank answer is its own sentence", function()
		local fx = fixture()
		fx.owner.run()
		fx.sent[1].on_fail("quota exceeded")
		helpers.assert_eq(fx.last(), "FAILED")
		fx.owner.run()
		fx.sent[2].on_fail({ reason = "no model" })
		helpers.assert_eq(fx.last(), "FAILED")
		fx.owner.run()
		fx.sent[3].on_text("   ")
		helpers.assert_eq(fx.last(), "EMPTY")
		fx.owner.run()
		fx.sent[4].on_fail(nil)
		helpers.assert_eq(fx.last(), "FAILED")
		fx.raises = "refused dispatch"
		helpers.assert_eq(fx.owner.run(), false, "a refused dispatch reports")
		helpers.assert_eq(fx.last(), "FAILED")
	end)

	helpers.it("a newer test, a pause or the switch-off withdraws the one in flight", function()
		local fx = fixture()
		fx.owner.run()
		fx.owner.run()
		helpers.assert_eq(fx.sent[1].current(), false, "superseded")
		helpers.assert_eq(fx.sent[2].current(), true)
		fx.sent[1].on_text("late")
		helpers.assert_eq(fx.last(), "RUNNING", "a superseded answer is dropped")
		fx.live = false
		helpers.assert_eq(fx.sent[2].current(), false, "paused or off")
		fx.sent[2].on_text("late")
		fx.sent[2].on_fail("late")
		helpers.assert_eq(fx.last(), "RUNNING", "nothing after the switch-off")
	end)
	end)
end
