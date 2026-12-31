--- tests/unit/dictionary/test_dictionary_layer_mutation.lua

--- ==============================================================================
--- MODULE: Dictionary Layer (Linux) — Start And Lifecycle
--- DESCRIPTION:
--- Holds the start and the states of the Linux dictionary layer over
--- recording ports: each refused port and each lifecycle state, with the exact
--- calls and log lines of each.
--- ==============================================================================

local helpers = require("tests.helpers")
local Recorder = require("tests.lua.dictionary.recorder")
local Fixture = require("tests.support.hotstrings.dictionary_layer_fixture")
local DATA_DIR = Fixture.DATA_DIR
local new_state = Fixture.new_state
local ports_over = Fixture.ports_over
local new_layer = Fixture.new_layer
local initialised = Fixture.initialised
local ready = Fixture.ready
local finished = Fixture.finished
local typing = Fixture.typing
local results = Fixture.results
local press = Fixture.press
local GLOBALS = Recorder.global_names()





-- =================================
-- =================================
-- ======= 1/ Initialization =======
-- =================================
-- =================================

--- A start reads its constants and announces itself.
local function init_announces()
	helpers.it("dictionary layer reads its constants once, asks for the Linux exclusions and says so", function()
		local state = new_state()
		local layer = new_layer(state)
		local path = DATA_DIR .. "/constants.toml"
		local handle = assert(io.open(path, "rb"))
		local shipped = handle:read("*a")
		handle:close()
		helpers.assert_eq(layer.is_initialised(), false)
		helpers.assert_eq(layer.init(ports_over(state)), true)
		helpers.assert_eq(layer.is_initialised(), true)
		helpers.assert_eq(layer.is_ready(), false, "initialising follows nothing")
		helpers.assert_eq(state.reads, { { n = 1, path } })
		helpers.assert_eq(state.decoded, shipped)
		helpers.assert_eq(state.calls, {
			{ n = 4, "excluded_app_matcher", DATA_DIR, "linux", state.read_file },
		})
		helpers.assert_eq(state.lines, {
			"start dictionary.layer Dictionary layer initialising…",
			"success dictionary.layer Dictionary layer initialised (overlay available).",
		})
	end)

	helpers.it("dictionary layer initializes without an overlay and says that none shows", function()
		local state = new_state()
		local layer = new_layer(state)
		local ports = ports_over(state)
		ports.overlay = nil
		helpers.assert_eq(layer.init(ports), true)
		helpers.assert_eq(state.lines[2], "success dictionary.layer Dictionary layer initialised "
			.. "(overlay unavailable — no completion shown).")
	end)
end

--- The starts the layer refuses.
local function init_refusals()
	helpers.it("dictionary layer names the port it lacks and stays uninitialized", function()
		local cases = { { "data_dir", { 5, "" }, "its data_dir" }, { "dry_run", { "no" }, "the dry_run flag" } }
		for _, name in ipairs({ "typed_language_lists", "translate",
			"capture_text_owner", "blocks_text", "inject", "caret_steps", "decode_toml", "record_completion" }) do
			cases[#cases + 1] = { name, { {} }, "the " .. name .. " port" }
		end
		for _, name in ipairs({ "dictionary", "settings", "engine", "words" }) do
			cases[#cases + 1] = { name, { function() end }, "the " .. name .. " port" }
		end
		for _, case in ipairs(cases) do
			local name, wrong_values, needed = case[1], case[2], case[3]
			for index = 0, #wrong_values do
				local state = new_state()
				local layer = new_layer(state)
				local ports = ports_over(state)
				ports[name] = wrong_values[index]
				helpers.assert_eq(Recorder.refusal_at_caller(function() layer.init(ports) end),
					"the dictionary layer needs " .. needed, name .. " value " .. index)
				helpers.assert_eq(layer.is_initialised(), false)
				helpers.assert_eq(state.lines, {}, "a refused init is not announced")
			end
		end
	end)

	helpers.it("dictionary layer refuses to start without a ports table, or twice", function()
		local state = new_state()
		local layer = new_layer(state)
		helpers.assert_eq(Recorder.refusal_at_caller(function() layer.init(nil) end), "the dictionary layer needs its ports")
		layer.init(ports_over(state))
		helpers.assert_eq(Recorder.refusal_at_caller(function() layer.init(state.ports) end),
			"the dictionary layer is already initialized")
	end)

	helpers.it("dictionary layer refuses constants it cannot read or parse", function()
		local state = new_state()
		local layer = new_layer(state)
		local ports = ports_over(state)
		ports.data_dir = "/nonexistent/dictionary"
		helpers.assert_contains(helpers.assert_throws(function() layer.init(ports) end),
			"dictionary constants.toml missing")
		helpers.assert_eq(state.reads, { { n = 1, "/nonexistent/dictionary/constants.toml" } })
		helpers.assert_eq(layer.is_initialised(), false)
		ports.data_dir, state.constants = DATA_DIR, nil
		helpers.assert_contains(helpers.assert_throws(function() layer.init(ports) end),
			"dictionary constants.toml is malformed")
		helpers.assert_eq(layer.is_initialised(), false)
		state.constants = {}
		helpers.assert_eq(layer.init(ports), true, "a refused start can be tried again")
	end)
end

helpers.describe("dictionary layer initialisation, exactly", function()
	init_announces()
	init_refusals()
end)





-- ============================
-- ============================
-- ======= 2/ Lifecycle =======
-- ============================
-- ============================

--- What the settings of the fixture tell the word engine.
local function configured(completion)
	return { n = 2, "configure", { grammar = true, words_mild = false, learn_times = 2, completion = completion } }
end

--- Requests before the start, and the languages followed.
local function lifecycle_follows()
	helpers.it("dictionary layer answers before its start without a port to ask", function()
		local state = new_state()
		local layer = new_layer(state)
		helpers.assert_eq(Recorder.refusal_at_caller(function() layer.apply_settings("early") end),
			"the dictionary layer is not initialized")
		helpers.assert_eq(results(layer.on_config_changed("a menu")), { n = 1, false })
		helpers.assert_eq(state.lines, { "debug dictionary.layer Configuration change (a menu) before the layer started; "
			.. "its start reads it." })
		helpers.assert_eq(results(layer.correction(finished("tres "))), { n = 2, nil, "not_loaded" })
		helpers.assert_eq(results(layer.on_key(typing("bonj"))), { n = 2, false, "not_loaded" })
		helpers.assert_eq(results(layer.handle_shortcut(press({}))), { n = 1, false })
		layer.withdraw()
		helpers.assert_eq(layer.is_ready(), false)
	end)

	helpers.it("dictionary layer follows the languages while either switch is on, and answers once their words are here", function()
		for _, switch in ipairs({ { "correct", "auto" }, { "correct", "offer" }, { "completion", true } }) do
			local layer, state = initialised(function(state)
				state.settings.correct, state.settings.completion = "off", false
				state.settings[switch[1]] = switch[2]
				state.typed_lists = { { "en" }, { "de" } }
			end)
			helpers.assert_eq(layer.apply_settings("startup"), "waiting", switch[1])
			helpers.assert_eq(state.lines, { "info dictionary.layer Dictionary layer on (startup)." })
			helpers.assert_eq(state.words.calls, { configured(switch[1] == "completion"),
				{ n = 4, "follow", { "fr" }, { { "en" }, { "de" } }, { "fr" } } })
			helpers.assert_eq(layer.is_ready(), false)
			helpers.assert_eq(results(layer.correction(finished("tres "))), { n = 2, nil, "not_loaded" })
			helpers.assert_eq(#state.words.calls, 2, "an engine without its words is asked nothing")
			state.words.ready = true
			helpers.assert_eq(layer.is_ready(), true)
			helpers.assert_eq(layer.apply_settings("again"), "ready", switch[1])
			helpers.assert_eq(#state.words.calls, 4, "each change is followed")
			helpers.assert_eq(#state.lines, 1, "it is announced once")
		end
	end)
end

--- What a release lets go.
local function lifecycle_releases()
	helpers.it("dictionary layer lets the words go once, and only when it was on", function()
		local layer, state = ready()
		helpers.assert_eq(layer.on_key(typing("bonj")), true)
		Recorder.take(state.calls)
		Recorder.take(state.lines)
		Recorder.take(state.words.calls)
		state.settings.correct, state.settings.completion = "off", false
		helpers.assert_eq(layer.apply_settings("the menu"), "off")
		helpers.assert_eq(state.words.calls, { { n = 1, "release" } })
		helpers.assert_eq(state.calls, { { n = 1, "hide" } }, "the completion on screen goes with them")
		helpers.assert_eq(state.lines,
			{ "info dictionary.layer Dictionary layer released (the menu): autocorrection and completion are off." })
		helpers.assert_eq(layer.apply_settings("again"), "off")
		helpers.assert_eq(#state.lines, 1, "a layer that is off has nothing to release")
	end)

	helpers.it("dictionary layer withdraws a completion once a language without its words is added", function()
		local layer, state = ready()
		helpers.assert_eq(layer.on_key(typing("bonj")), true)
		state.words.ready = false
		helpers.assert_eq(results(layer.on_key(typing("bonjo"))), { n = 2, false, "not_loaded" })
		helpers.assert_eq(state.shown, nil)
	end)
end

--- Configuration changes and resets.
local function lifecycle_changes()
	helpers.it("dictionary layer follows a configuration change only when the file was read", function()
		local layer, state = initialised()
		state.refresh_ok = false
		helpers.assert_eq(results(layer.on_config_changed("a window")), { n = 1, false })
		helpers.assert_eq(state.words.calls, {})
		helpers.assert_eq(state.calls, { { n = 1, "refresh" } })
		state.refresh_ok = true
		helpers.assert_eq(results(layer.on_config_changed("a window")), { n = 1, true })
		helpers.assert_eq(state.lines, { "info dictionary.layer Dictionary layer on (a window)." })
		helpers.assert_eq(state.words.calls, { { n = 1, "refresh_keys" }, configured(true), { n = 4, "follow", { "fr" }, {}, { "fr" } } })
	end)

	helpers.it("dictionary layer keeps its whole state to itself", function()
		local layer, state = ready()
		layer.correction(finished("tres "))
		layer.correction(finished("tres ", { blocked = true }))
		layer.on_key(typing("bonj"))
		helpers.assert_eq(Recorder.new_globals(GLOBALS), {}, "with an offer on screen")
		layer.on_key(typing("bonj", { blocked = true }))
		state.settings.languages = { "en" }
		layer.apply_settings("another language")
		helpers.assert_eq(Recorder.new_globals(GLOBALS), {})
	end)

	helpers.it("dictionary layer forgets its offer and its ports on a reset", function()
		local layer, state = ready()
		layer.on_key(typing("bonj"))
		Recorder.take(state.calls)
		layer._reset_for_tests()
		helpers.assert_eq(layer.is_initialised(), false)
		helpers.assert_eq(layer.is_ready(), false)
		helpers.assert_eq(results(layer.handle_shortcut(press({}))), { n = 1, false })
		helpers.assert_eq(state.calls, {})
		helpers.assert_eq(layer.init(state.ports), true)
	end)
end

helpers.describe("dictionary layer lifecycle, exactly", function()
	lifecycle_follows()
	lifecycle_releases()
	lifecycle_changes()
end)
