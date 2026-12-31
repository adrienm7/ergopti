--- tests/unit/dictionary/test_dictionary_layer.lua

--- ==============================================================================
--- MODULE: Dictionary Layer (Linux) — Unit Tests
--- DESCRIPTION:
--- The Linux owner of the dictionary layer over a scripted word engine and the
--- shipped data: when it answers, the gates of a correction, the result handed
--- to the daemon, and the completion offered in the prediction overlay and
--- accepted with a bare Tab.
--- ==============================================================================

local helpers = require("tests.helpers")

local Words = require("tests.lua.dictionary.words_double")

local LAYER = "dictionary.engine.dictionary_layer"
local TAB = require("platform.input.evdev_codes").KEY_TAB

--- A fresh layer with recording ports.
--- @param overrides table|nil Settings fields and port replacements.
--- @return table layer, table state
local function layer_with(overrides)
	overrides = overrides or {}
	local state = { injected = {}, applied = {}, resets = 0,
		settings = { correct = "auto", completion = true, learn_times = 2, languages = { "fr" }, disabled_apps = { "Gimp" } } }
	for key, value in pairs(overrides.settings or {}) do state.settings[key] = value end
	state.overlay = {
		show = function(candidates) state.shown = candidates; return true end,
		shows = function(candidates) return state.shown ~= nil and rawequal(state.shown, candidates) end,
		is_showing = function() return state.shown ~= nil end,
		hide = function() state.shown = nil; return true end,
	}
	local layer = helpers.load_module(LAYER)
	local ports = {
		data_dir = require("core.fs.engine.paths").shared("dictionary/data"),
		dictionary = require("dictionary.engine"),
		decode_toml = require("core.text.engine.toml_codec.codec").decode,
		settings = { current = function() return state.settings end, refresh = function() return true end },
		typed_language_lists = function() return {} end,
		overlay = state.overlay,
		prediction = { has_suggestions = function() return state.ai == true end },
		translate = function(key) return key == "ui_typing.key_tab" and "Tab" or key end,
		capture_text_owner = function() return state.no_target and nil or { field = "owned" } end,
		blocks_text = function() return state.blocked == true end,
		inject = function(erase, text, destination)
			state.injected[#state.injected + 1] = { erase = erase, text = text, destination = destination }
			return { ok = state.inject_fails ~= true, error = state.inject_fails and "refused" or nil }
		end,
		engine = {
			apply_expansion = function(_, result) state.applied[#state.applied + 1] = result end,
			reset = function() state.resets = state.resets + 1 end,
		},
		record_completion = function(typed, output, erase)
			state.ledger = { typed = typed, output = output, erase = erase }
		end,
		caret_steps = function() error("no Backspace is counted here") end,
		dry_run = overrides.dry_run == true,
		words = overrides.silent and Words.silent() or Words.scripted({ learned = {}, kept = {},
			corrections = { tres = { text = "très", kind = "accent" } },
			endings = { bonj = "bonjour", evene = "événement" } }),
	}
	layer.init(ports)
	return layer, state
end

--- A layer that answers.
local function ready_layer(overrides)
	local layer, state = layer_with(overrides)
	helpers.assert_eq(layer.apply_settings("test"), "ready")
	return layer, state
end

local function is_end(ch) return ch == " " or ch == "," or ch == "'" or ch == "-" end

--- A correction request for `buffer`, typed at a word start in `app`.
local function correction_ctx(buffer, fields)
	local ctx = { buffer = buffer, at_boundary = true, terminator = buffer:match("[%z\1-\127\194-\244][\128-\191]*$"),
		app_id = "gedit", is_terminator = is_end, preview_showing = false, blocked = false }
	for key, value in pairs(fields or {}) do ctx[key] = value end
	return ctx
end

local function key_ctx(buffer, fields)
	local ctx = { expanded = false, is_terminator = false, buffer = buffer, at_boundary = true, app_id = "gedit",
		is_terminator_char = is_end, preview_showing = false, blocked = false }
	for key, value in pairs(fields or {}) do ctx[key] = value end
	return ctx
end

helpers.describe("dictionary layer lifecycle", function()
	helpers.it("dictionary layer refuses a second initialization", function()
		local layer = layer_with()
		helpers.assert_throws(function() layer.init({}) end, "already initialised")
		layer._reset_for_tests()
	end)

	helpers.it("dictionary layer corrects nothing until the words are here", function()
		local layer = layer_with({ silent = true })
		helpers.assert_eq(layer.apply_settings("menu"), "waiting")
		helpers.assert_eq(select(2, layer.correction(correction_ctx("tres "))), "not_loaded")
		helpers.assert_eq(select(2, layer.on_key(key_ctx("bonj"))), "not_loaded")
		layer._reset_for_tests()
	end)
end)

helpers.describe("dictionary layer correction", function()
	helpers.it("dictionary correction is an autocorrection result that replays the end character", function()
		local layer = ready_layer()
		local result = layer.correction(correction_ctx("on tres "))
		helpers.assert_eq(result.replacement, "très")
		helpers.assert_eq(result.typed_trigger, "tres")
		helpers.assert_eq(result.backspace_count, 5, "the word and its end character are erased")
		helpers.assert_eq(result.replay_terminator, " ")
		helpers.assert_eq(result.end_char, true)
		helpers.assert_eq(result.is_private, false)
		helpers.assert_eq(result.group, "autocorrection")
		helpers.assert_eq(result.section, "dictionary")
		layer._reset_for_tests()
	end)

	helpers.it("dictionary correction stays silent where it must", function()
		local layer, state = ready_layer()
		local cases = {
			{ correction_ctx("tres ", { preview_showing = true }), "preview_shown" },
			{ correction_ctx("tres ", { blocked = true }), "protected_field" },
			{ correction_ctx("tres ", { app_id = "kitty" }), "excluded_app" },
			{ correction_ctx("tres ", { app_id = "gimp" }), "disabled_app" },
			{ correction_ctx("tres'"), "not_a_word_end" },
			{ correction_ctx("tres\n"), "not_a_word_end" },
			{ correction_ctx("tres ", { at_boundary = false }), "word_start_unseen" },
			{ correction_ctx("x "), "no_correction" },
		}
		for _, case in ipairs(cases) do
			local result, reason = layer.correction(case[1])
			helpers.assert_eq(result, nil, case[2])
			helpers.assert_eq(reason, case[2])
		end
		local Quiet = require("hotstrings.engine.matcher.quiet_typing")
		Quiet.install(function() return "★" end)
		Quiet.toggle()
		local _, quiet = layer.correction(correction_ctx("tres "))
		Quiet.toggle()
		helpers.assert_eq(quiet, "quiet_typing")
		helpers.assert_eq(layer.correction(correction_ctx("tres ")).replacement, "très", "and the correction is back")
		state.settings.correct = "off"
		helpers.assert_eq(select(2, layer.correction(correction_ctx("tres "))), "off")
		layer._reset_for_tests()
	end)

	helpers.it("dictionary correction reads the word after the previous end character", function()
		local layer = ready_layer()
		helpers.assert_eq(layer.word_before("ab, tres ", false, is_end, true), "tres",
			"an end character inside the buffer proves the word start")
		helpers.assert_eq(select(2, layer.word_before("tres ", false, is_end, true)), "word_start_unseen")
		helpers.assert_eq(select(2, layer.word_before("a  ", true, is_end, true)), "empty")
		layer._reset_for_tests()
	end)
end)

helpers.describe("dictionary layer completion", function()
	helpers.it("dictionary completion shows in the overlay and Tab types its missing letters", function()
		local layer, state = ready_layer()
		helpers.assert_true(layer.on_key(key_ctx("bonj")))
		helpers.assert_eq(state.shown[1].to_type, "bonjour")
		helpers.assert_eq(state.shown[1].shortcut_label, "Tab")
		helpers.assert_eq(layer.handle_shortcut({ code = TAB, mods = { shift = true } }), false,
			"a modified Tab reaches the application")
		helpers.assert_true(state.shown ~= nil, "a refused chord keeps the offer")
		helpers.assert_true(layer.handle_shortcut({ code = TAB, mods = {} }))
		helpers.assert_eq(state.injected[1], { erase = 0, text = "our", destination = { field = "owned" } })
		helpers.assert_eq(state.applied[1], { backspace_count = 0, replacement = "our" })
		helpers.assert_eq(state.ledger, { typed = "bonj", output = "bonjour", erase = 0 }, "the accepted completion is ledgered")
		helpers.assert_eq(state.shown, nil, "the accepted offer leaves the screen")
		helpers.assert_eq(layer.handle_shortcut({ code = TAB, mods = {} }), false, "a second Tab is the application's")
		layer._reset_for_tests()
	end)

	helpers.it("dictionary completion erases the prefix when its accents differ", function()
		local layer, state = ready_layer()
		helpers.assert_true(layer.on_key(key_ctx("evene")))
		helpers.assert_true(layer.handle_shortcut({ code = TAB, mods = {} }))
		helpers.assert_eq(state.injected[1].erase, 5)
		helpers.assert_eq(state.injected[1].text, "événement")
		layer._reset_for_tests()
	end)

	helpers.it("dictionary completion yields to an expansion, a preview, the AI and an end character", function()
		local layer, state = ready_layer()
		for _, case in ipairs({
			{ key_ctx("bonj", { expanded = true }), "expanded" },
			{ key_ctx("bonj", { preview_showing = true }), "preview_shown" },
			{ key_ctx("bonj,", { is_terminator = true }), "word_end" },
			{ key_ctx("bonj", { blocked = true }), "protected_field" },
			{ key_ctx("bonj", { app_id = "kitty" }), "excluded_app" },
		}) do
			helpers.assert_true(layer.on_key(key_ctx("bonj")))
			local shown, reason = layer.on_key(case[1])
			helpers.assert_eq(shown, false, case[2])
			helpers.assert_eq(reason, case[2])
			helpers.assert_eq(state.shown, nil, "the previous offer is withdrawn: " .. case[2])
		end
		state.ai = true
		helpers.assert_eq(select(2, layer.on_key(key_ctx("bonj"))), "ai_offer")
		layer._reset_for_tests()
	end)

	helpers.it("dictionary completion never accepts an offer another owner replaced", function()
		local layer, state = ready_layer()
		helpers.assert_true(layer.on_key(key_ctx("bonj")))
		state.shown = { { to_type = "an AI answer" } }
		helpers.assert_eq(layer.handle_shortcut({ code = TAB, mods = {} }), false)
		helpers.assert_eq(#state.injected, 0)
		helpers.assert_eq(select(2, layer.on_key(key_ctx("bonj"))), "overlay_busy", "nor draws over it")
		helpers.assert_eq(state.shown[1].to_type, "an AI answer")
		layer._reset_for_tests()
	end)

	helpers.it("dictionary completion types nothing in dry-run and resets the buffer on a refused output", function()
		local layer, state = ready_layer({ dry_run = true })
		helpers.assert_true(layer.on_key(key_ctx("bonj")))
		helpers.assert_true(layer.handle_shortcut({ code = TAB, mods = {} }))
		helpers.assert_eq(#state.injected, 0)
		layer._reset_for_tests()
		layer, state = ready_layer()
		state.inject_fails = true
		helpers.assert_true(layer.on_key(key_ctx("bonj")))
		helpers.assert_true(layer.handle_shortcut({ code = TAB, mods = {} }))
		helpers.assert_eq(state.resets, 1, "an uncommitted output leaves the line unknown")
		helpers.assert_eq(#state.applied, 0)
		layer._reset_for_tests()
	end)
end)
