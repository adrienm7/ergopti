--- tests/unit/ai/engine/prediction/check/test_perform_check_noise_gate.lua

--- ==============================================================================
--- MODULE: Prediction Noise Gate
--- DESCRIPTION:
--- Which answers of a model are kept on offer, through the real engine, the real
--- streaming handler and the public prediction list. A model that chats instead
--- of continuing the text must show nothing; a legitimate continuation must
--- never be dropped.
--- ==============================================================================

local helpers = require("tests.helpers")
local Check = require("tests.support.ai.perform_check_fixture")

--- Tells whether an answer to a typed text is kept on offer.
--- @param buffer string The typed text.
--- @param prediction table The model's parsed answer.
--- @return boolean kept
local function kept(buffer, prediction)
	local result
	Check.run({ buffer = buffer }, function(fx)
		fx.engine.perform_check(true)
		helpers.assert_eq(fx.fetches, 1, "the request must leave for its answer to be judged")
		local answer = { deletes = 0, chunks = {}, nw = prediction.to_type }
		for key, value in pairs(prediction) do answer[key] = value end
		-- A plain continuation goes with it, so an empty list can only come from the gate.
		fx.on_success({ answer, { to_type = " control", deletes = 0, chunks = {}, nw = " control" } }, 5, true)
		local texts = {}
		for _, offered in ipairs(fx.engine.get_predictions()) do texts[offered.to_type] = true end
		helpers.assert_eq(texts[" control"], true, "the control continuation must be on offer")
		result = texts[answer.to_type] == true
	end)
	return result
end

helpers.describe("prediction noise gate", function()
	for _, case in ipairs({
		{ "an ellipsis alone", "hello world", " … " },
		{ "dots alone", "hello world", "..." },
		{ "the end marker", "hello world", " suite finale" },
		{ "the end marker spaced out in capitals", "Fini. ", "SUITE  Finale" },
		{ "a closing tag", "hello world", " </answer>" },
		{ "an offer for more", "vous dites", " vous avez besoin de plus" },
		{ "a compliment", "vous dites", "vous etes les plus forts" },
		{ "an address to the user nobody typed", "hello world", " vous pouvez" },
		{ "a capital in the middle of a sentence", "hello world", " Next" },
		{ "a capital after a comma", "hello, ", "Next" },
		{ "a label", "hello world", " answer: next" },
		{ "a colon at the end", "hello world", " next:" },
		{ "a colon at the start", "hello world", ":next" },
	}) do
		helpers.it("drops " .. case[1], function()
			helpers.assert_eq(kept(case[2], { to_type = case[3] }), false)
		end)
	end

	for _, case in ipairs({
		{ "an ordinary continuation", "hello world", " next words" },
		{ "a continuation after an ellipsis", "hello world", "… next" },
		{ "the end marker quoted inside a sentence", "hello world", " la suite finale" },
		{ "a word that only starts like the end marker", "hello world", " suitefinale" },
		{ "a tag inside a sentence", "hello world", " a </b> tag" },
		{ "an opening tag", "hello world", " <b> tag" },
		{ "a polite form the user already uses", "Pouvez-Vous venir, si", " vous pouvez" },
		{ "a word that only starts like the polite form", "hello world", " vousoyer" },
		{ "the polite form later in the continuation", "hello world", " pour vous dire" },
		{ "the offer quoted inside a sentence", "vous dites", " que vous avez besoin de plus" },
		{ "the compliment quoted inside a sentence", "vous dites", " que vous etes les plus forts" },
		{ "a capital inside the continuation", "hello world", " from Paris" },
		{ "an accented capital", "hello world", " États" },
		{ "a capital after a full stop", "Hello. ", "Next" },
		{ "a capital after an exclamation mark", "Hello! ", "Next" },
		{ "a capital after a question mark", "Hello? ", "Next" },
		{ "a capital after an ellipsis", "Hello… ", "Next" },
		{ "a capital after a colon", "Hello: ", "Next" },
		{ "a capital after a semicolon", "Hello; ", "Next" },
		{ "a capital when nothing but spaces was typed", "   ", "Next" },
	}) do
		helpers.it("keeps " .. case[1], function()
			helpers.assert_eq(kept(case[2], { to_type = case[3] }), true)
		end)
	end
end)

helpers.describe("prediction noise gate: rewrites", function()
	helpers.it("keeps a rewrite that starts with a capital and holds a colon", function()
		helpers.assert_eq(kept("hello world", { to_type = "Rendez-vous : 14 h", deletes = 11, rewrite = true }), true)
	end)

	helpers.it("keeps a rewrite that only types", function()
		helpers.assert_eq(kept("hello world", { to_type = "Next: 1", deletes = 0, rewrite = true }), true)
	end)

	helpers.it("judges only a true rewrite flag as a rewrite", function()
		helpers.assert_eq(kept("hello world", { to_type = " Next: 1", rewrite = "yes" }), false)
	end)

	-- The handler skips a prediction without text, so the gate it is given is asked directly.
	helpers.it("tells an empty rewrite from one that only erases", function()
		Check.run({}, function(fx)
			fx.engine.perform_check(true)
			local is_noise = fx.args.callbacks[1].is_noise_pred
			for _, case in ipairs({
				{ text = "", deletes = 0, noise = true },
				{ text = nil, deletes = 0, noise = true },
				{ text = "", deletes = nil, noise = true },
				{ text = "", deletes = 1, noise = false },
				{ text = "", deletes = "2", noise = false },
				{ text = "a", deletes = 0, noise = false },
			}) do
				helpers.assert_eq(is_noise(case.text, { rewrite = true, deletes = case.deletes }), case.noise,
					string.format("text %q, erasing %s", tostring(case.text), tostring(case.deletes)))
			end
		end)
	end)

	helpers.it("answers a strict boolean, also without a prediction table", function()
		Check.run({ buffer = "" }, function(fx)
			fx.engine.perform_check(true)
			local is_noise = fx.args.callbacks[1].is_noise_pred
			helpers.assert_eq(is_noise(nil), true)
			helpers.assert_eq(is_noise(""), true)
			helpers.assert_eq(is_noise("Next"), false, "nothing typed yet is the start of a sentence")
		end)
	end)
end)
