--- tests/unit/ai/engine/prediction/test_engine_a_inline.lua

--- ==============================================================================
--- MODULE: Prediction Names And Inline Mode
--- DESCRIPTION:
--- The name of the profile the tooltip shows, and inline mode, which types a
--- finished prediction without an accept: never one that erases more than the
--- typed trigger, never a rewrite, and never once the request is no longer the
--- current one.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.ai.engine.prediction.test_engine_a_world")

local TEXT = "Bonjour à tous "
local ANSWER = "et à toutes"
local TRIGGER = { app_id = "kate", input_chars = 2 }
local INLINE = { ["llm.trigger.inline_autotype"] = true }
local KEPT = "Inline mode leaves an erasing prediction to the offer."





-- =====================================
-- =====================================
-- ======= 1/ The Profile's Name =======
-- =====================================
-- =====================================

--- The name the tooltip shows for a profile.
local function shown_name(w, profile)
	profile.system_single = "{context}"
	w.engine.predict(TEXT, nil, { profile = profile })
	local name = w.shows[#w.shows].profile
	w.engine.dismiss()
	return name
end

--- Runs body with the catalogue answering `labels` only.
local function with_catalogue(labels, body)
	local I18n = require("core.i18n.engine.i18n")
	local has, get = I18n.has, I18n.get
	I18n.has = labels and function(key) return labels[key] ~= nil end or nil
	I18n.get = function(key) return labels and labels[key] or key end
	local ok, err = pcall(body)
	I18n.has, I18n.get = has, get
	if not ok then error(err, 0) end
end

World.it("shows a user prompt's own label, and « translate »'s", {}, function(w)
	helpers.assert_eq(shown_name(w, { id = "user_17_3", label = "Mon style" }), "Mon style")
	helpers.assert_eq(shown_name(w, { id = "translate", label = "Vers l'anglais" }), "Vers l'anglais")
end)

World.it("shows the id of a user prompt without a label", {}, function(w)
	helpers.assert_eq(shown_name(w, { id = "user_17_3", label = "" }), "user_17_3")
	helpers.assert_eq(shown_name(w, { id = "user_17_3" }), "user_17_3")
end)

World.it("shows a built-in prompt's translated name, never its own label", {}, function(w)
	with_catalogue({ ["llm.profile.raw.label"] = "○○○ Brut — Rien que le texte", ["llm.profile.super_user_x.label"] = "Autre" }, function()
		helpers.assert_eq(shown_name(w, { id = "raw", label = "Raw" }), "○○○ Brut")
		helpers.assert_eq(shown_name(w, { id = "super_user_x", label = "Raw" }), "Autre", "a user id starts with user_")
	end)
end)

for name, labels in pairs({
	["does not know it"] = {},
	["holds nothing for it"] = { ["llm.profile.raw.label"] = "" },
	["answers its own key"] = { ["llm.profile.raw.label"] = "llm.profile.raw.label" },
	["holds only spaces"] = { ["llm.profile.raw.label"] = "  " },
	["holds no text"] = { ["llm.profile.raw.label"] = 12 },
}) do
	World.it("shows the id when the catalogue " .. name, {}, function(w)
		with_catalogue(labels, function() helpers.assert_eq(shown_name(w, { id = "raw", label = "Raw" }), "raw") end)
	end)
end

World.it("shows the id when the catalogue cannot be probed", {}, function(w)
	with_catalogue(nil, function() helpers.assert_eq(shown_name(w, { id = "raw" }), "raw") end)
	w.without("core.i18n.engine.i18n", function() helpers.assert_eq(shown_name(w, { id = "raw" }), "raw") end)
end)





-- ==================================
-- ==================================
-- ========= 2/ Inline Mode =========
-- ==================================
-- ==================================

World.it("types the finished prediction, and asks for one only", {
	preferences = { ["llm.trigger.inline_autotype"] = true, ["llm.profiles.num_predictions"] = 3 },
}, function(w)
	w.engine.predict(TEXT, { app_id = "kate" })
	helpers.assert_eq(#w.chats, 1, "several variants cannot all be typed")
	w.last().done(ANSWER)
	helpers.assert_eq(#w.typed, 1)
	helpers.assert_eq(w.typed[1].text, ANSWER)
	helpers.assert_eq(w.rows(), {})
	w.assert_logged("info", "Inline mode: typing the finished prediction (" .. #ANSWER .. " byte(s)).")
	w.assert_logged("info", KEPT, 0)
end)

World.it("offers the prediction when inline mode is off", {}, function(w)
	w.engine.predict(TEXT)
	w.last().done(ANSWER)
	helpers.assert_eq(w.typed, {})
	helpers.assert_eq(w.rows(), { ANSWER })
	w.assert_logged("info", "Inline mode", 0)
end)

World.it("keeps live mode's offer, and types a named prompt's answer", { preferences = INLINE }, function(w)
	local profile = { id = "user_x", label = "X", system_single = "{context}" }
	w.engine.predict(TEXT, nil, { profile = profile, num_predictions = 1, live = true })
	w.last().done(ANSWER)
	helpers.assert_eq(w.typed, {})
	helpers.assert_eq(w.rows(), { ANSWER })
	helpers.assert_eq(w.offered[1].context.live, true)
	w.engine.dismiss()
	w.engine.predict(TEXT, nil, { profile = profile, num_predictions = 1 })
	w.last().done(ANSWER)
	helpers.assert_eq(#w.typed, 1)
end)

World.it("keeps a rewrite on offer", { preferences = INLINE }, function(w)
	w.engine.predict("Bonjour", nil, { profile = { id = "user_r", label = "R", system_single = "REWRITE: {context}" } })
	w.last().done("REWRITE: Bonjour")
	helpers.assert_eq(w.typed, {})
	w.assert_logged("info", KEPT, #w.offered)
	w.engine.dismiss()
	w.engine.predict("Bonjour", { input_chars = 0 }, { profile = { id = "user_r", label = "R", system_single = "REWRITE: {context}" } })
	w.last().done("REWRITE: Bonjour à toi")
	helpers.assert_eq(w.typed, {})
	helpers.assert_eq(#w.engine.get_suggestions(), 1)
end)

--- Answers one inline request with a candidate erasing `deletes` characters of its own.
local function answer_erasing(w, deletes)
	local Parser = require("ai.engine.api.parser_core")
	local real = Parser.process_prediction
	Parser.process_prediction = function() return { to_type = "là", deletes = deletes } end
	w.engine.predict("Bonjour //", TRIGGER)
	local ok, err = pcall(w.last().done, "là")
	Parser.process_prediction = real
	if not ok then error(err, 0) end
end

World.it("types what erases the trigger only, and offers what erases more", { preferences = INLINE }, function(w)
	answer_erasing(w, 0)
	helpers.assert_eq(w.typed[1].deletes, 2)
	answer_erasing(w, 1)
	helpers.assert_eq(#w.typed, 1)
	helpers.assert_eq(w.rows(), { "là" })
	w.assert_logged("info", KEPT)
end)

World.it("types nothing when the request was withdrawn as its offer appeared", { preferences = INLINE }, function(w)
	w.on.show = function(candidates) if #candidates > 0 then w.engine.dismiss() end end
	w.engine.predict(TEXT)
	w.last().done(ANSWER)
	helpers.assert_eq(w.typed, {})
	w.assert_logged("info", "Inline mode: typing", 0)
end)

World.it("types nothing when the backend changed as its offer appeared", { preferences = INLINE }, function(w)
	w.on.show = function(candidates) if #candidates > 0 then w.model = "other"; w.preferences.set("llm.models.selected", "api") end end
	w.engine.predict(TEXT)
	w.last().done(ANSWER)
	helpers.assert_eq(w.typed, {})
	w.assert_logged("info", "Prediction retired: its backend changed while it was in flight.")
	helpers.assert_eq(w.rows(), {})
end)
