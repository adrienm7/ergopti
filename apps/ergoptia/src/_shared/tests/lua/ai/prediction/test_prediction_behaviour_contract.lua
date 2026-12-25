--- _shared/tests/lua/ai/prediction/test_prediction_behaviour_contract.lua

--- ==============================================================================
--- MODULE: Test Prediction Behaviour Contract
--- DESCRIPTION:
--- Pins what the AI menu's « Test a prediction » shows, sends and logs, through
--- recording ports: refusal, answer, failure, withdrawal by a newer test or a
--- pause, and the boundaries of the excerpt and of the time shown.
--- ==============================================================================

local M = {}

local TEXTS = {
	["llm.test_prediction.sample"] = "SAMPLE",
	["llm.test_prediction.running"] = "RUNNING",
	["llm.test_prediction.result"] = "RESULT {1} ({2})",
	["llm.test_prediction.duration_ms"] = "{1} ms",
	["llm.test_prediction.duration_s"] = "{1},{2} s",
	["llm.test_prediction.failed"] = "FAILED",
	["llm.test_prediction.empty"] = "EMPTY",
}

--- Translates the keys of this contract; any other key reads as « <key> ».
--- @param key string
--- @return string
local function translate(key)
	return TEXTS[key] or ("<" .. key .. ">")
end

--- Builds one owner over recording ports.
--- @param helpers table Driver assertions.
--- @return table fx The owner and everything it showed, sent and logged.
local function fixture(helpers)
	local TestPrediction = require("ai.engine.prediction.test_prediction")
	local fx = { shown = {}, show_counts = {}, sent = {}, info = {}, warn = {}, live = true, clock = 1000 }
	local function recorder(lines)
		return function(fmt, ...) lines[#lines + 1] = string.format(fmt, ...) end
	end
	fx.ports = {
		text = translate,
		refusal = function() return fx.refusal end,
		may_publish = function() return fx.live end,
		send = function(sample, on_text, on_fail, current)
			fx.sent[#fx.sent + 1] = { sample = sample, on_text = on_text, on_fail = on_fail,
				current = current, shown_before = fx.shown[#fx.shown] }
			if fx.during_send then fx.during_send(fx.sent[#fx.sent]) end
		end,
		now_ms = function() return fx.clock end,
		show = function(...)
			fx.show_counts[#fx.show_counts + 1] = select("#", ...)
			fx.shown[#fx.shown + 1] = (...)
		end,
		info = recorder(fx.info),
		warn = recorder(fx.warn),
	}
	fx.owner = TestPrediction.new(fx.ports)
	fx.module = TestPrediction
	fx.last = function() return fx.shown[#fx.shown] end
	return fx
end

--- Asserts that a logged line holds a fragment.
--- @param helpers table Driver assertions.
--- @param line string|nil
--- @param fragment string
--- @param label string
local function holds(helpers, line, fragment, label)
	helpers.assert_true(type(line) == "string" and line:find(fragment, 1, true) ~= nil,
		label .. ": « " .. fragment .. " » in " .. tostring(line))
end

--- Registers the construction and dispatch cases.
--- @param helpers table Driver assertions and case registration.
local function dispatch_cases(helpers)
	helpers.it("a missing or wrong port is named at construction", function()
		local TestPrediction = require("ai.engine.prediction.test_prediction")
		for _, bad in ipairs({ false, "ports", 3 }) do
			local ok, err = pcall(TestPrediction.new, bad or nil)
			helpers.assert_eq(ok, false, tostring(bad))
			holds(helpers, tostring(err), "needs its ports", tostring(bad))
		end
		for _, name in ipairs({ "text", "refusal", "may_publish", "send", "now_ms", "show", "info", "warn" }) do
			for _, value in ipairs({ false, "not a function" }) do
				local ports = fixture(helpers).ports
				ports[name] = value or nil
				local ok, err = pcall(TestPrediction.new, ports)
				helpers.assert_eq(ok, false, name)
				holds(helpers, tostring(err), "needs a " .. name .. " port", name)
			end
		end
	end)

	helpers.it("a refusal is translated, logged and sends nothing", function()
		local fx = fixture(helpers)
		fx.refusal = "refused.key"
		helpers.assert_eq(fx.owner.run(), false)
		helpers.assert_eq(#fx.shown, 1)
		helpers.assert_eq(fx.shown[1], "<refused.key>")
		helpers.assert_eq(#fx.sent, 0)
		holds(helpers, fx.info[1], "refused.key", "the refusal is logged")
	end)

	helpers.it("the running notice shows before the sample leaves, and the send is logged", function()
		local fx = fixture(helpers)
		helpers.assert_eq(fx.owner.run(), true)
		helpers.assert_eq(fx.sent[1].sample, "SAMPLE")
		helpers.assert_eq(fx.sent[1].shown_before, "RUNNING")
		holds(helpers, fx.info[1], "#1 ", "first test")
		fx.owner.run()
		holds(helpers, fx.info[2], "#2 ", "second test")
	end)

	helpers.it("an answer given during the send is timed from before it and follows the running notice", function()
		local fx = fixture(helpers)
		fx.during_send = function(request)
			fx.clock = fx.clock + 75
			request.on_text("lundi")
		end
		helpers.assert_eq(fx.owner.run(), true)
		helpers.assert_eq(#fx.shown, 2)
		helpers.assert_eq(fx.shown[1], "RUNNING")
		helpers.assert_eq(fx.shown[2], "RESULT lundi (75 ms)")
	end)

	helpers.it("a send that raises is a failure, with its error in the log only", function()
		local fx = fixture(helpers)
		fx.during_send = function() error("refused dispatch", 0) end
		helpers.assert_eq(fx.owner.run(), false)
		helpers.assert_eq(fx.last(), "FAILED")
		holds(helpers, fx.warn[1], "refused dispatch", "the error is logged")
		holds(helpers, fx.warn[1], "#1 ", "with its test")
	end)
end

--- Registers the answer and failure cases.
--- @param helpers table Driver assertions and case registration.
local function answer_cases(helpers)
	helpers.it("the trimmed answer is shown with its time, only sizes are logged", function()
		local fx = fixture(helpers)
		fx.owner.run()
		fx.clock = fx.clock + 42.7
		fx.sent[1].on_text(" \t mardi\n ")
		helpers.assert_eq(fx.last(), "RESULT mardi (43 ms)")
		helpers.assert_eq(fx.show_counts[#fx.show_counts], 1, "the notice receives one text")
		holds(helpers, fx.info[2], "#1 ", "which test")
		holds(helpers, fx.info[2], "5 byte", "its size")
		holds(helpers, fx.info[2], "42 ms", "its whole milliseconds")
		for _, line in ipairs(fx.info) do
			helpers.assert_eq(line:find("mardi", 1, true), nil, "the answer is not logged")
		end
	end)

	helpers.it("an answer is cut after 200 characters, never inside one", function()
		for _, case in ipairs({
			{ "200 letters stay", string.rep("a", 200), string.rep("a", 200) },
			{ "201 letters are cut", string.rep("a", 200) .. "b", string.rep("a", 200) .. "…" },
			{ "200 accents stay", string.rep("é", 200), string.rep("é", 200) },
			{ "a long run of accents is cut", string.rep("é", 260), string.rep("é", 200) .. "…" },
			{ "four byte characters count once", string.rep("😀", 201), string.rep("😀", 200) .. "…" },
			{ "placeholders are data", "{2} {1}", "{2} {1}" },
			{ "percent signs are data", "50% %1", "50% %1" },
		}) do
			local fx = fixture(helpers)
			fx.owner.run()
			fx.sent[1].on_text(case[2])
			helpers.assert_eq(fx.last(), "RESULT " .. case[3] .. " (0 ms)", case[1])
		end
	end)

	helpers.it("a blank or non-text answer is the empty sentence", function()
		for _, answer in ipairs({ "", "  \n\t", false, 12, { "x" } }) do
			local fx = fixture(helpers)
			fx.owner.run()
			fx.sent[1].on_text(answer or nil)
			helpers.assert_eq(fx.last(), "EMPTY", tostring(answer))
			holds(helpers, fx.warn[1], "returned an empty answer", tostring(answer))
			helpers.assert_eq(#fx.shown, 2, "one notice after the running one")
		end
	end)

	helpers.it("a failure shows a translated sentence and logs the backend's reason", function()
		local silent = "the backend did not answer"
		for _, case in ipairs({
			{ "a string", "quota exceeded", "quota exceeded" },
			{ "a reason", { reason = "no model", message = "other" }, "no model" },
			{ "a message", { message = "timed out" }, "timed out" },
			{ "nothing", false, silent },
			{ "an empty string", "", silent },
			{ "an empty table", {}, silent },
			{ "a number", 500, silent },
			{ "a non-text reason", { reason = 7 }, silent },
		}) do
			local fx = fixture(helpers)
			fx.owner.run()
			fx.sent[1].on_fail(case[2] or nil)
			helpers.assert_eq(fx.last(), "FAILED", case[1])
			holds(helpers, fx.warn[1], case[3], case[1])
		end
	end)
end

--- Registers the withdrawal cases.
--- @param helpers table Driver assertions and case registration.
local function withdrawal_cases(helpers)
	helpers.it("a newer test withdraws the one in flight", function()
		local fx = fixture(helpers)
		fx.owner.run()
		fx.owner.run()
		helpers.assert_eq(fx.sent[1].current(), false)
		helpers.assert_eq(fx.sent[2].current(), true)
		fx.sent[1].on_text("late")
		fx.sent[1].on_fail("late")
		helpers.assert_eq(fx.last(), "RUNNING")
		helpers.assert_eq(#fx.warn, 0)
		fx.sent[2].on_text("new")
		helpers.assert_eq(fx.last(), "RESULT new (0 ms)")
	end)

	helpers.it("a pause or switch-off during flight drops the answer and the failure", function()
		for _, live in ipairs({ false, "paused", 1 }) do
			local fx = fixture(helpers)
			fx.owner.run()
			fx.live = live
			helpers.assert_eq(fx.sent[1].current(), false, tostring(live))
			fx.sent[1].on_text("late")
			fx.sent[1].on_fail("late")
			helpers.assert_eq(#fx.shown, 1, tostring(live))
			helpers.assert_eq(#fx.warn, 0, tostring(live))
		end
	end)

	helpers.it("a send that raises after a pause shows no failure", function()
		local fx = fixture(helpers)
		fx.during_send = function()
			fx.live = false
			error("cancelled", 0)
		end
		helpers.assert_eq(fx.owner.run(), false)
		helpers.assert_eq(fx.last(), "RUNNING")
	end)
end

--- Registers the time formatting cases.
--- @param helpers table Driver assertions and case registration.
local function duration_cases(helpers)
	helpers.it("the time reads whole milliseconds under a second, then rounded tenths", function()
		local TestPrediction = require("ai.engine.prediction.test_prediction")
		for _, case in ipairs({
			{ 0, "0 ms" }, { 0.4, "0 ms" }, { 0.5, "1 ms" }, { 42.6, "43 ms" }, { 999, "999 ms" },
			{ 999.4, "999 ms" }, { 999.5, "1,0 s" }, { 1000, "1,0 s" }, { 1049, "1,0 s" }, { 1050, "1,1 s" },
			{ 1949, "1,9 s" }, { 1950, "2,0 s" }, { 9999, "10,0 s" }, { 12340, "12,3 s" }, { 61000, "61,0 s" },
		}) do
			local shown = TestPrediction.duration(case[1], translate)
			helpers.assert_eq(shown, case[2], tostring(case[1]))
			helpers.assert_eq(select("#", TestPrediction.duration(case[1], translate)), 1, "one value")
		end
	end)
end

--- Registers every case of the contract.
--- @param helpers table Driver assertions and case registration.
function M.run(helpers)
	helpers.describe("Test prediction behaviour", function()
		dispatch_cases(helpers)
		answer_cases(helpers)
		withdrawal_cases(helpers)
		duration_cases(helpers)
	end)
end

return M
