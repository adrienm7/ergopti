--- tests/unit/dictionary/test_dictionary_layer_stale_load.lua

--- ==============================================================================
--- MODULE: Dictionary Layer While Its Languages Change (Linux)
--- DESCRIPTION:
--- The settings change at once, the dictionaries on a later loop turn. The layer
--- runs here over the real shared engine and dictionaries: a word finished in
--- between is answered « not loaded », and a load the settings no longer ask for
--- never replaces the dictionaries in use.
--- ==============================================================================

local helpers = require("tests.helpers")
local Dictionary = require("dictionary.engine")

--- A layer over the real engine with its loop turns held back.
--- @param languages table The layer's languages at the start.
--- @return table layer
--- @return table state { settings, typed, loads, run_turns }
local function layer_with(languages)
	local queued = {}
	local state = { typed = {}, loads = {},
		settings = { correct = "auto", completion = true, languages = languages, disabled_apps = {},
			learn_times = 2 } }
	function state.run_turns()
		local turns = queued
		queued = {}
		for _, turn in ipairs(turns) do turn() end
	end
	local unused = function() error("this port is not used here") end
	local layer = helpers.load_module("dictionary.engine.dictionary_layer")
	layer.init({
		data_dir = require("core.fs.engine.paths").shared("dictionary/data"),
		dictionary = {
			available_languages = Dictionary.available_languages,
			excluded_app_matcher = Dictionary.excluded_app_matcher,
			active_languages = Dictionary.active_languages,
			new = function(options)
				state.loads[#state.loads + 1] = table.concat(options.languages, ",")
				return Dictionary.new(options)
			end,
		},
		decode_toml = require("core.text.engine.toml_codec.codec").decode,
		settings = { current = function() return state.settings end, refresh = function() return true end },
		typed_languages = function() return state.typed end,
		typed_language_lists = function() return { state.typed } end,
		defer = function(turn) queued[#queued + 1] = turn end,
		overlay = {
			show = function(candidates) state.shown = candidates; return true end,
			shows = function(candidates) return state.shown ~= nil and rawequal(state.shown, candidates) end,
			is_showing = function() return state.shown ~= nil end,
			hide = function() state.shown = nil; return true end,
		},
		translate = function(key) return key end,
		capture_text_owner = unused, blocks_text = unused, inject = unused, record_completion = unused,
		caret_steps = function() error("no Backspace is counted here") end,
		engine = {}, dry_run = false,
		words = require("tests.lua.dictionary.words_double").silent(),
	})
	layer.apply_settings("start")
	state.run_turns()
	return layer, state
end

local function is_end(ch) return ch == " " end

--- The replacement of « tres » finished by a space, or the refusal.
local function correct(layer)
	local result, reason = layer.correction({ buffer = "tres ", at_boundary = true, terminator = " ", app_id = "gedit",
		is_terminator = is_end, preview_showing = false, blocked = false })
	return result and result.replacement or reason
end

--- Whether « bonj » is completed, and the refusal.
local function complete(layer)
	return { layer.on_key({ expanded = false, is_terminator = false, buffer = "bonj", at_boundary = true,
		app_id = "gedit", is_terminator_char = is_end, preview_showing = false, blocked = false }) }
end

helpers.describe("dictionary layer while its languages change (dictionary-stale-load)", function()
	helpers.it("drops a queued load once the loaded languages are wanted again", function()
		local layer, state = layer_with({ "en", "fr" })
		state.settings.languages = { "fr" }
		helpers.assert_eq(layer.apply_settings("untick en"), "pending")
		state.settings.languages = { "en", "fr" }
		helpers.assert_eq(layer.apply_settings("tick en"), "ready")
		state.run_turns()
		helpers.assert_eq(state.loads, { "en,fr" }, "the French-only load is not run")
		helpers.assert_eq(correct(layer), "très")
		helpers.assert_eq(complete(layer), { true })
		-- The dropped request does not pass for one still queued.
		state.settings.languages = { "fr" }
		helpers.assert_eq(layer.apply_settings("untick en again"), "pending")
		state.run_turns()
		helpers.assert_eq(state.loads, { "en,fr", "fr" })
		layer._reset_for_tests()
	end)

	helpers.it("answers « not loaded » while an added language waits for its load", function()
		local layer, state = layer_with({ "fr" })
		helpers.assert_eq({ correct(layer), complete(layer) }, { "très", { true } })
		state.settings.languages = { "en", "fr" }
		helpers.assert_eq(layer.apply_settings("tick en"), "pending")
		helpers.assert_eq(correct(layer), "not_loaded")
		helpers.assert_eq(complete(layer), { false, "not_loaded" })
		helpers.assert_nil(state.shown, "the previous completion is withdrawn")
		state.run_turns()
		helpers.assert_eq({ correct(layer), complete(layer) }, { "très", { true } })
		layer._reset_for_tests()
	end)

	helpers.it("answers « not loaded » while a typed language waits for its load", function()
		local layer, state = layer_with({ "fr" })
		state.typed = { "en" }
		helpers.assert_eq(layer.apply_settings("typed languages"), "pending")
		helpers.assert_eq(correct(layer), "not_loaded")
		helpers.assert_eq(complete(layer), { false, "not_loaded" })
		state.run_turns()
		helpers.assert_eq(correct(layer), "très")
		layer._reset_for_tests()
	end)

	helpers.it("keeps answering while a removed language waits for its unload", function()
		local layer, state = layer_with({ "en", "fr" })
		state.settings.languages = { "fr" }
		helpers.assert_eq(layer.apply_settings("untick en"), "pending")
		helpers.assert_eq({ correct(layer), complete(layer) }, { "très", { true } })
		layer._reset_for_tests()
	end)
end)
