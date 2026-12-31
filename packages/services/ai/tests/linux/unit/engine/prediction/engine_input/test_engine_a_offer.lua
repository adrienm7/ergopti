--- tests/unit/ai/engine/prediction/engine_input/test_engine_a_offer.lua

--- ==============================================================================
--- MODULE: Prediction Offers
--- DESCRIPTION:
--- What a finished or streamed answer becomes on screen and for the metrics:
--- the rows shown, what accepting them erases, which observer hears about them,
--- and what happens when the tooltip or an observer fails.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.prediction_engine_world")

local TEXT = "Bonjour à tous "
local ANSWER = "et à toutes"

--- Asks once and answers.
local function offer(w, context, output_context)
	w.engine.predict(context or TEXT, output_context)
	w.last().done(ANSWER)
end

--- The user turn of the last request.
local function user_turn(w)
	local messages = w.last().messages
	return messages[#messages].content
end





-- ======================================
-- ======================================
-- ========== 1/ The Observers ==========
-- ======================================
-- ======================================

World.it("reports one offer per request, streamed or not", { preferences = { ["llm.display.streaming"] = true } }, function(w)
	w.engine.predict(TEXT)
	helpers.assert_eq(w.offered, {}, "an empty tooltip is no offer")
	w.last().delta("et à")
	w.last().delta(" toutes")
	w.last().done(ANSWER)
	helpers.assert_eq(#w.offered, 1)
	helpers.assert_eq(w.offered[1].count, 1)
	helpers.assert_eq(w.offered[1].context.profile, "raw")
	w.engine.dismiss()
	offer(w)
	helpers.assert_eq(#w.offered, 2, "the next request is another offer")
end)

World.it("reports a dismissal with what was shown", {}, function(w)
	offer(w)
	w.engine.dismiss()
	helpers.assert_eq(#w.dismissed, 1)
	helpers.assert_eq(w.dismissed[1].shown, { ANSWER })
	helpers.assert_eq(w.dismissed[1].context, w.offered[1].context)
	w.engine.dismiss()
	helpers.assert_eq(#w.dismissed, 1, "an offer is dismissed once")
end)

local on_dismissal
World.it("keeps the request a dismissal observer starts", { ports = { on_dismiss = function() on_dismissal() end } }, function(w)
	offer(w)
	local dismissals = 0
	on_dismissal = function()
		dismissals = dismissals + 1
		if dismissals == 1 then w.engine.predict(TEXT) end
	end
	w.engine.dismiss()
	helpers.assert_eq(dismissals, 1, "one offer, one dismissal")
	w.last().done(ANSWER)
	helpers.assert_eq(w.rows(), { ANSWER }, "the offer of the new request is drawn")
	helpers.assert_eq(w.engine.accept(1), true, "and can be accepted")
end)

World.it("reports no dismissal for a request that offered nothing", {}, function(w)
	w.engine.predict(TEXT)
	w.engine.dismiss()
	helpers.assert_eq(w.dismissed, {})
	helpers.assert_eq(w.visible, false)
end)

World.it("reports no dismissal for an accepted offer", {}, function(w)
	offer(w)
	helpers.assert_eq(w.engine.accept(1), true)
	helpers.assert_eq(w.typed[1].text, ANSWER)
	helpers.assert_eq(w.outputs[1].text, ANSWER)
	helpers.assert_eq(w.dismissed, {})
	helpers.assert_eq(w.rows(), {})
end)

for name, port in pairs({ dismissal = "on_dismiss", offer = "on_offer", generation = "on_generation" }) do
	World.it("keeps working when the " .. name .. " observer fails", { ports = { [port] = function() error("metrics.db is locked") end } },
		function(w)
			offer(w)
			helpers.assert_eq(w.rows(), { ANSWER })
			w.engine.dismiss()
			helpers.assert_eq(w.rows(), {})
			w.assert_logged("warn", "Prediction " .. name .. " observer failed: ")
		end)
	World.it("needs no " .. name .. " observer", { ports = { [port] = false } }, function(w)
		offer(w)
		helpers.assert_eq(w.rows(), { ANSWER })
		w.engine.dismiss()
		helpers.assert_eq(w.logged("warn", "observer"), 0)
	end)
end

World.it("reports what the backend counted", {}, function(w)
	w.engine.predict(TEXT)
	w.last().done(ANSWER, nil, { prompt_tokens = 7, completion_tokens = "5", est_cost_usd = 0.25 })
	helpers.assert_eq(w.generations[1].info,
		{ prompt_tokens = 7, completion_tokens = 5, total_tokens = 12, est_cost_usd = 0.25, count = 1 })
	w.engine.dismiss()
	offer(w)
	helpers.assert_eq(w.generations[2].info, { count = 1 }, "a backend that counts nothing reports no zero")
	w.engine.dismiss()
	w.engine.predict(TEXT)
	w.last().done(ANSWER, nil, {})
	helpers.assert_eq(w.generations[3].info,
		{ prompt_tokens = 0, completion_tokens = 0, total_tokens = 0, est_cost_usd = 0, count = 1 })
end)





-- ====================================
-- ====================================
-- ========== 2/ The Tooltip ==========
-- ====================================
-- ====================================

World.it("shows the wait, then the answer, with the request's labels", {}, function(w)
	offer(w)
	local modifiers = require("ai.engine.settings.navigation_settings").get()
	local label = w.shows[1].profile
	helpers.assert_eq(w.shows, {
		{ rows = {}, loading = true, model = "local-model", profile = label, modifiers = modifiers },
		{ rows = { ANSWER }, loading = false, model = "local-model", profile = label, modifiers = modifiers },
	})
	helpers.assert_eq(w.display, { started = "production", shown = 1 }, "the display delay is judged at the answer")
end)

World.it("judges no display the tooltip refused", {}, function(w)
	w.on.show = function() return false end
	offer(w)
	helpers.assert_eq(w.display.shown, 0)
	helpers.assert_eq(w.rows(), { ANSWER }, "the offer can still be accepted by its chord")
end)

World.it("offers without a tooltip, and judges no display", { ports = { overlay = false } }, function(w)
	offer(w)
	helpers.assert_eq(w.rows(), { ANSWER })
	helpers.assert_eq(#w.offered, 1)
	helpers.assert_eq(w.display.shown, 0)
	w.engine.dismiss()
	helpers.assert_eq(w.rows(), {})
end)





-- ========================================
-- ========================================
-- ======= 3/ What Accepting Erases =======
-- ========================================
-- ========================================

for name, case in pairs({
	["a trigger"] = { "Bonjour //", 2, "Bonjour ", 2 },
	["a multi-byte trigger"] = { "Bonjour →", 3, "Bonjour ", 1 },
	["a trigger alone"] = { "//", 2, "", 2 },
	["no trigger"] = { "Bonjour", 0, "Bonjour", 0 },
	["a fractional length"] = { "Bonjour //", 2.9, "Bonjour ", 2 },
	["a textual length"] = { "Bonjour //", "2", "Bonjour ", 2 },
	["a negative length"] = { "Bonjour //", -2, "Bonjour //", 0 },
	["an unreadable length"] = { "Bonjour //", "deux", "Bonjour //", 0 },
	["a length beyond the text"] = { "//", 3, "//", 0 },
}) do
	World.it("sends the text and erases " .. name, {}, function(w)
		offer(w, case[1], { app_id = "kate", input_chars = case[2] })
		helpers.assert_eq(user_turn(w), case[3])
		helpers.assert_eq(w.engine.get_suggestions()[1].deletes, case[4])
		helpers.assert_eq(w.offered[1].context.input_chars, case[4])
	end)
end

--- Replaces the parser's verdict on one answer.
local function parse_as(candidate, body)
	local Parser = require("ai.engine.api.parser_core")
	local real = Parser.process_prediction
	Parser.process_prediction = function() return candidate end
	local ok, err = pcall(body)
	Parser.process_prediction = real
	if not ok then error(err, 0) end
end

for name, candidate in pairs({ ["nothing"] = false, ["no text"] = { deletes = 1 }, ["an empty text"] = { to_type = "", deletes = 1 } }) do
	World.it("offers nothing when the parser finds " .. name, {}, function(w)
		parse_as(candidate, function() offer(w) end)
		helpers.assert_eq(w.rows(), {})
		helpers.assert_eq(w.offered, {})
	end)
end

for name, case in pairs({ ["negative"] = { -3, 2 }, ["fractional"] = { 1.9, 3 }, ["missing"] = { nil, 2 }, ["counted"] = { 4, 6 } }) do
	World.it("adds the trigger to a " .. name .. " correction length", {}, function(w)
		parse_as({ to_type = "là", deletes = case[1] }, function()
			offer(w, "Bonjour //", { app_id = "kate", input_chars = 2 })
		end)
		helpers.assert_eq(w.engine.get_suggestions()[1].deletes, case[2])
	end)
end
