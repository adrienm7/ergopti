--- tests/unit/dictionary/test_dictionary_layer_completion_mutation.lua

--- ==============================================================================
--- MODULE: Dictionary Layer (Linux) — Completion
--- DESCRIPTION:
--- Holds the completion the layer draws and every outcome of a Tab on it, with
--- the exact calls and log lines of each.
--- ==============================================================================

local helpers = require("tests.helpers")
local Recorder = require("tests.lua.dictionary.recorder")
local Fixture = require("tests.support.hotstrings.dictionary_layer_fixture")
local TAB = Fixture.TAB
local ready = Fixture.ready
local calls_of = Fixture.calls_of
local typing = Fixture.typing
local results = Fixture.results
local press = Fixture.press





-- ===================================
-- ===================================
-- ======= 1/ Completion shown =======
-- ===================================
-- ===================================

--- The candidates the overlay receives for « bonj ».
local BONJ_CANDIDATES = { { to_type = "bonjour", shortcut_label = "<key.accept>",
	chunks = { { type = "equal", text = "bonj" }, { type = "insert", text = "our" } } } }

--- What is drawn, and why nothing is.
local function offer_drawn()
	helpers.it("dictionary completion draws the typed letters, then the missing ones", function()
		local layer, state = ready()
		helpers.assert_eq(results(layer.on_key(typing("dis bonj"))), { n = 1, true })
		helpers.assert_eq(state.calls, {
			{ n = 3, "show", BONJ_CANDIDATES, {} },
		})
		helpers.assert_eq(state.words.calls, { { n = 4, "best_ending", "bonj", "dis bonj", "normal" } })
	end)

	helpers.it("dictionary completion tells the engine every key, even where nothing is offered (statistics-words)", function()
		local layer, state = ready()
		layer.on_key(typing("dis bonj"))
		layer.on_key(typing("dis bonj", { blocked = true }))
		helpers.assert_eq(state.words.keys, 2, "a day of the statistics is never read under a key")
	end)

	helpers.it("dictionary completion draws the whole word when its accents differ", function()
		local layer, state = ready()
		helpers.assert_eq(layer.on_key(typing("evene")), true)
		helpers.assert_eq(state.shown, { { to_type = "événement", shortcut_label = "<key.accept>",
			chunks = { { type = "insert", text = "événement" } } } })
	end)

	helpers.it("dictionary completion gives its first reason for staying silent and withdraws the previous one", function()
		local layer, state = ready(function(state) state.settings.disabled_apps = { "gimp" } end)
		local all = { expanded = true, is_terminator = true, preview_showing = true, blocked = true, app_id = "kitty" }
		local steps = {
			{ "expanded", "expanded" }, { "is_terminator", "word_end" }, { "preview_showing", "preview_shown" },
			{ "blocked", "protected_field" },
		}
		for _, step in ipairs(steps) do
			state.ai = false
			helpers.assert_eq(layer.on_key(typing("bonj")), true)
			state.ai = true
			Recorder.take(state.calls)
			helpers.assert_eq(results(layer.on_key(typing("bonj", all))), { n = 2, false, step[2] })
			helpers.assert_eq(state.calls, { { n = 1, "hide" } }, step[2])
			all[step[1]] = false
		end
		helpers.assert_eq(results(layer.on_key(typing("bonj", all))), { n = 2, false, "ai_offer" })
		state.ai = false
		helpers.assert_eq(results(layer.on_key(typing("bonj", all))), { n = 2, false, "excluded_app" })
		helpers.assert_eq(results(layer.on_key(typing("bonj", { app_id = "Gimp" }))), { n = 2, false, "disabled_app" })
		helpers.assert_eq(results(layer.on_key(typing("bonj", { at_boundary = false }))), { n = 2, false, "word_start_unseen" })
		helpers.assert_eq(results(layer.on_key(typing("a "))), { n = 2, false, "empty" })
		helpers.assert_eq(layer.on_key(typing("bonj")), true)
		Recorder.take(state.calls)
		helpers.assert_eq(results(layer.on_key(typing("b"))), { n = 2, false, "no_completion" })
		helpers.assert_eq(state.calls[#state.calls], { n = 1, "hide" })
		helpers.assert_eq(layer.on_key(typing("bonj")), true)
		state.settings.completion = false
		helpers.assert_eq(results(layer.on_key(typing("bonj", { expanded = true }))), { n = 2, false, "off" })
		helpers.assert_eq(state.shown, nil)
	end)
end

--- Who owns the bubble on screen.
local function offer_ownership()
	helpers.it("dictionary completion needs an overlay, whatever the AI shows", function()
		local layer = ready(function(state, ports) ports.overlay = nil; state.ai = true end)
		helpers.assert_eq(results(layer.on_key(typing("bonj"))), { n = 2, false, "no_overlay" })
		helpers.assert_eq(results(layer.handle_shortcut(press({}))), { n = 1, false })
	end)

	helpers.it("dictionary completion works without an AI prediction engine", function()
		local layer, state = ready(function(_, ports) ports.prediction = nil end)
		helpers.assert_eq(layer.on_key(typing("bonj")), true)
		helpers.assert_eq(layer.handle_shortcut(press({})), true)
		helpers.assert_eq(#calls_of(state, "inject"), 1)
	end)

	helpers.it("dictionary completion replaces its own offer and accepts the last one", function()
		local layer, state = ready()
		helpers.assert_eq(layer.on_key(typing("bonj")), true)
		helpers.assert_eq(results(layer.on_key(typing("bonjo"))), { n = 1, true }, "its own bubble is no obstacle")
		helpers.assert_eq(#calls_of(state, "show"), 2)
		helpers.assert_eq(layer.handle_shortcut(press({})), true)
		helpers.assert_eq(calls_of(state, "inject"), { { n = 3, 0, "ur", { field = "owned" } } })
	end)

	helpers.it("dictionary completion never draws over another owner's bubble", function()
		local layer, state = ready()
		local other = { { to_type = "an AI answer" } }
		state.shown = other
		helpers.assert_eq(results(layer.on_key(typing("bonj"))), { n = 2, false, "overlay_busy" })
		helpers.assert_eq(calls_of(state, "show"), {})
		helpers.assert_eq(calls_of(state, "hide"), {})

		state.shown = nil
		helpers.assert_eq(layer.on_key(typing("bonj")), true)
		local own = state.shown
		state.shown = other
		helpers.assert_eq(results(layer.on_key(typing("bonjo"))), { n = 2, false, "overlay_busy" })
		state.shown = own
		helpers.assert_eq(layer.handle_shortcut(press({})), false, "the replaced offer is forgotten")
	end)

	helpers.it("dictionary completion forgets its offer when the overlay refuses the next one", function()
		local layer, state = ready()
		helpers.assert_eq(layer.on_key(typing("bonj")), true)
		state.show_refused = true
		helpers.assert_eq(results(layer.on_key(typing("bonjo"))), { n = 2, false, "overlay_refused" })
		helpers.assert_eq(layer.handle_shortcut(press({})), false)
		helpers.assert_eq(calls_of(state, "inject"), {})
	end)

	helpers.it("dictionary completion withdraws only what it still shows", function()
		local layer, state = ready()
		layer.withdraw()
		helpers.assert_eq(state.calls, {}, "nothing on screen, nothing to hide")
		helpers.assert_eq(layer.on_key(typing("bonj")), true)
		local own = state.shown
		state.shown = { { to_type = "an AI answer" } }
		layer.withdraw()
		helpers.assert_eq(calls_of(state, "hide"), {}, "another owner's bubble stays")
		state.shown = own
		layer.withdraw()
		helpers.assert_eq(calls_of(state, "hide"), {}, "a withdrawn offer is forgotten")
		helpers.assert_eq(layer.handle_shortcut(press({})), false)
	end)
end

helpers.describe("dictionary layer completion offer, exactly", function()
	offer_drawn()
	offer_ownership()
end)





-- ======================================
-- ======================================
-- ======= 2/ Completion accepted =======
-- ======================================
-- ======================================

--- A layer with « bonj » completed on screen and nothing recorded yet.
local function offering(word)
	local layer, state = ready()
	helpers.assert_eq(layer.on_key(typing(word or "bonj")), true)
	Recorder.take(state.calls)
	Recorder.take(state.lines)
	return layer, state
end

--- What Tab types, and which keys are left alone.
local function accept_typed()
	helpers.it("dictionary completion types the missing letters, follows the field and joins the ledger", function()
		local layer, state = offering()
		helpers.assert_eq(results(layer.handle_shortcut(press({ shift = false }))), { n = 1, true })
		helpers.assert_eq(state.calls, {
			{ n = 1, "hide" },
			{ n = 1, "capture_text_owner" },
			{ n = 4, "inject", 0, "our", { field = "owned" } },
			{ n = 2, "apply_expansion", { backspace_count = 0, replacement = "our" } },
			{ n = 5, "record_completion", "bonj", "bonjour", 0, "ledger_category" },
		})
		helpers.assert_eq(state.lines,
			{ "debug dictionary.layer Completion accepted: 0 char(s) erased, 3 typed." })
		helpers.assert_eq(layer.handle_shortcut(press({})), false, "an offer is accepted once")
	end)

	helpers.it("dictionary completion replaces a prefix typed without its accents", function()
		local layer, state = offering("evene")
		helpers.assert_eq(layer.handle_shortcut(press(nil)), true, "a press without modifiers is bare")
		helpers.assert_eq(calls_of(state, "inject"), { { n = 3, 5, "événement", { field = "owned" } } })
		helpers.assert_eq(calls_of(state, "apply_expansion"), { { n = 1, { backspace_count = 5, replacement = "événement" } } })
		helpers.assert_eq(calls_of(state, "record_completion"), { { n = 4, "evene", "événement", 5, "ledger_category" } })
		helpers.assert_eq(state.lines,
			{ "debug dictionary.layer Completion accepted: 5 char(s) erased, 9 typed." }, "letters, not bytes")
	end)

	helpers.it("dictionary completion leaves every other key to the application and keeps its offer", function()
		local layer, state = offering()
		for name, detail in pairs({
			none = "tab", other = press({}, TAB + 1), before = press({}, TAB - 1), codeless = { mods = {} },
			shift = press({ shift = true }), both = press({ ctrl = false, alt = true }),
		}) do
			helpers.assert_eq(results(layer.handle_shortcut(detail)), { n = 1, false }, name)
		end
		helpers.assert_eq(results(layer.handle_shortcut(nil)), { n = 1, false })
		helpers.assert_eq(state.calls, {})
		helpers.assert_eq(layer.handle_shortcut(press({})), true, "the offer was still there")
	end)
end

--- Every outcome that types nothing.
local function accept_withdrawn()
	helpers.it("dictionary completion gives Tab back once an AI suggestion is on screen", function()
		local layer, state = offering()
		state.ai = true
		helpers.assert_eq(results(layer.handle_shortcut(press({}))), { n = 1, false })
		state.ai = false
		helpers.assert_eq(layer.handle_shortcut(press({})), false, "the outranked offer is forgotten")
		helpers.assert_eq(state.calls, {})
	end)

	helpers.it("dictionary completion gives Tab back once another owner's bubble replaced its own", function()
		local layer, state = offering()
		local own, other = state.shown, { { to_type = "an AI answer" } }
		state.shown = other
		helpers.assert_eq(results(layer.handle_shortcut(press({}))), { n = 1, false })
		helpers.assert_eq(state.calls, {}, "nothing is typed and the other bubble stays")
		state.shown = own
		helpers.assert_eq(layer.handle_shortcut(press({})), false, "the replaced offer is forgotten")
	end)

	helpers.it("dictionary completion types nothing into a field that became protected", function()
		local layer, state = offering()
		state.blocked = true
		helpers.assert_eq(results(layer.handle_shortcut(press({}))), { n = 1, false })
		helpers.assert_eq(state.calls, { { n = 1, "hide" } })
		helpers.assert_eq(state.lines,
			{ "info dictionary.layer Completion withdrawn: the field no longer admits text automation." })
	end)

	helpers.it("dictionary completion consumes Tab and types nothing in dry-run", function()
		local layer, state = ready(function(_, ports) ports.dry_run = true end)
		layer.on_key(typing("bonj"))
		Recorder.take(state.calls)
		Recorder.take(state.lines)
		helpers.assert_eq(results(layer.handle_shortcut(press({}))), { n = 1, true })
		helpers.assert_eq(state.calls, { { n = 1, "hide" } })
		helpers.assert_eq(state.lines, { "info dictionary.layer Completion not typed: dry-run mode." })
	end)

	helpers.it("dictionary completion types nothing without a typing target", function()
		local layer, state = offering()
		state.owner = nil
		helpers.assert_eq(results(layer.handle_shortcut(press({}))), { n = 1, false })
		helpers.assert_eq(state.calls, { { n = 1, "hide" }, { n = 1, "capture_text_owner" } })
		helpers.assert_eq(state.lines, { "info dictionary.layer Completion withdrawn: the typing target is unavailable." })
	end)

	helpers.it("dictionary completion resets the word buffer after any output that was not confirmed", function()
		local cases = {
			{ delivery = { ok = false, error = "refused" }, detail = "refused" },
			{ delivery = { ok = "yes", error = "unconfirmed" }, detail = "unconfirmed" },
			{ delivery = "no receipt", detail = "no receipt" },
			{ delivery = nil, detail = "nil" },
			{ raised = "the device is gone", detail = "the device is gone" },
		}
		for _, case in ipairs(cases) do
			local layer, state = offering()
			state.delivery, state.inject_error = case.delivery, case.raised
			helpers.assert_eq(results(layer.handle_shortcut(press({}))), { n = 1, true }, case.detail)
			helpers.assert_eq(calls_of(state, "reset"), { { n = 4, false, nil, nil, "gone" } }, case.detail)
			helpers.assert_eq(calls_of(state, "apply_expansion"), {}, case.detail)
			helpers.assert_eq(calls_of(state, "record_completion"), {}, case.detail)
			helpers.assert_eq(state.lines, { "error dictionary.layer Completion not typed; the word buffer is reset: "
				.. case.detail .. "." })
		end
	end)

	helpers.it("dictionary completion never takes a raised value for a delivery", function()
		local layer, state = offering()
		state.inject_error = { ok = true, error = "misleading" }
		helpers.assert_eq(layer.handle_shortcut(press({})), true)
		helpers.assert_eq(#calls_of(state, "reset"), 1)
		helpers.assert_eq(calls_of(state, "apply_expansion"), {})
		helpers.assert_eq(#state.lines, 1)
		helpers.assert_contains(state.lines[1], "the word buffer is reset: table: ")
	end)
end

helpers.describe("dictionary layer completion accepted, exactly", function()
	accept_typed()
	accept_withdrawn()
end)
