--- tests/unit/dictionary/test_dictionary_layer_mutation.lua

--- ==============================================================================
--- MODULE: Dictionary Layer (Linux) — Start And Lifecycle
--- DESCRIPTION:
--- Holds the start and the load states of the Linux dictionary layer over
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
local run_turns = Fixture.run_turns
local initialised = Fixture.initialised
local ready = Fixture.ready
local calls_of = Fixture.calls_of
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
		helpers.assert_eq(layer.is_ready(), false, "initialising loads nothing")
		helpers.assert_eq(state.reads, { { n = 1, path } })
		helpers.assert_eq(state.decoded, shipped)
		helpers.assert_eq(state.calls, {
			{ n = 3, "available_languages", DATA_DIR, state.read_file },
			{ n = 4, "excluded_app_matcher", DATA_DIR, "linux", state.read_file },
		})
		helpers.assert_eq(state.lines, {
			"start dictionary.layer Dictionary layer initialising…",
			"success dictionary.layer Dictionary layer initialised (shipped languages: en,fr; overlay available).",
		})
		helpers.assert_eq(#state.deferred, 0)
	end)

	helpers.it("dictionary layer initializes without an overlay and says that none shows", function()
		local state = new_state()
		local layer = new_layer(state)
		local ports = ports_over(state)
		ports.overlay = nil
		helpers.assert_eq(layer.init(ports), true)
		helpers.assert_eq(state.lines[2], "success dictionary.layer Dictionary layer initialised "
			.. "(shipped languages: en,fr; overlay unavailable — no completion shown).")
	end)
end

--- The starts the layer refuses.
local function init_refusals()
	helpers.it("dictionary layer names the port it lacks and stays uninitialized", function()
		local cases = { { "data_dir", { 5, "" }, "its data_dir" }, { "dry_run", { "no" }, "the dry_run flag" } }
		for _, name in ipairs({ "typed_languages", "typed_language_lists", "defer", "translate",
			"capture_text_owner", "blocks_text", "inject", "caret_steps", "decode_toml", "record_completion" }) do
			cases[#cases + 1] = { name, { {} }, "the " .. name .. " port" }
		end
		for _, name in ipairs({ "dictionary", "settings", "engine" }) do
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

--- Requests before the start, and the loads asked for.
local function lifecycle_loads()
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

	helpers.it("dictionary layer loads the produced and the typed languages that ship, sorted and once each", function()
		local layer, state = initialised(function(state)
			state.available = { "de", "en", "es", "fr" }
			state.settings.languages = { "fr", "xx", "fr" }
			state.typed_lists = { { "en", "fr" }, { "de", "yy" } }
		end)
		helpers.assert_eq(layer.apply_settings("startup"), "pending")
		helpers.assert_eq(state.lines, { "info dictionary.layer Dictionaries (de,en,fr) scheduled to load (startup)." })
		helpers.assert_eq(#state.deferred, 1)
		helpers.assert_eq(state.calls, {}, "nothing is read inside the request")
		Recorder.take(state.lines)
		run_turns(state)
		helpers.assert_eq(state.calls, { { n = 2, "new",
			{ data_dir = DATA_DIR, languages = { "de", "en", "fr" }, constants = state.constants,
				read_file = state.read_file } } })
		helpers.assert_eq(state.lines, {
			"start dictionary.layer Loading the dictionaries (de,en,fr)…",
			"success dictionary.layer Dictionaries (de,en,fr) loaded in 250 ms.",
		})
		helpers.assert_eq(layer.is_ready(), true)
	end)

	helpers.it("dictionary layer loads for either switch alone", function()
		for _, switch in ipairs({ { "correct", "auto" }, { "correct", "offer" }, { "completion", true } }) do
			local layer, state = initialised(function(state)
				state.settings.correct, state.settings.completion = "off", false
				state.settings[switch[1]] = switch[2]
			end)
			helpers.assert_eq(layer.apply_settings("test"), "pending", switch[1])
			helpers.assert_eq(#state.deferred, 1, switch[1])
		end
	end)

	helpers.it("dictionary layer schedules one load per set of languages", function()
		local layer, state = initialised()
		layer.apply_settings("first")
		helpers.assert_eq(layer.apply_settings("second"), "pending")
		helpers.assert_eq(#state.deferred, 1, "the same languages are asked for once")
		helpers.assert_eq(#state.lines, 1)
		state.settings.languages = { "fr", "en" }
		helpers.assert_eq(layer.apply_settings("third"), "pending")
		helpers.assert_eq(#state.deferred, 2, "other languages replace the request")
		run_turns(state)
		local loads = calls_of(state, "new")
		helpers.assert_eq(#loads, 1, "the replaced request loads nothing")
		helpers.assert_eq(loads[1][1].languages, { "en", "fr" })
		helpers.assert_eq(layer.apply_settings("fourth"), "ready")
		helpers.assert_eq(#state.deferred, 0)
		state.settings.languages = { "fr" }
		helpers.assert_eq(layer.apply_settings("fifth"), "pending", "a loaded layer follows a change of languages")
		helpers.assert_eq(#state.deferred, 1)
		run_turns(state)
		helpers.assert_eq(calls_of(state, "new")[2][1].languages, { "fr" })
	end)
end

--- Releases, failed loads and what a reset forgets.
local function lifecycle_releases()
	helpers.it("dictionary layer releases its dictionaries once, and only when it holds something", function()
		local layer, state = ready()
		helpers.assert_eq(layer.on_key(typing("bonj")), true)
		Recorder.take(state.calls)
		Recorder.take(state.lines)
		state.settings.correct, state.settings.completion = "off", false
		helpers.assert_eq(layer.apply_settings("the menu"), "off")
		helpers.assert_eq(layer.is_ready(), false)
		helpers.assert_eq(state.calls, { { n = 1, "hide" } }, "the completion on screen goes with them")
		helpers.assert_eq(state.lines,
			{ "info dictionary.layer Dictionary layer released (the menu): autocorrection and completion are off." })
		helpers.assert_eq(layer.apply_settings("again"), "off")
		helpers.assert_eq(#state.lines, 1, "an empty layer has nothing to release")
		state.settings.completion = true
		helpers.assert_eq(layer.apply_settings("on again"), "pending", "a released layer loads again")
		run_turns(state)
		helpers.assert_eq(layer.is_ready(), true)
	end)

	helpers.it("dictionary layer releases a load that has not run", function()
		local layer, state = initialised()
		layer.apply_settings("on")
		Recorder.take(state.lines)
		state.settings.correct, state.settings.completion = "off", false
		helpers.assert_eq(layer.apply_settings("off"), "off")
		helpers.assert_eq(state.lines,
			{ "info dictionary.layer Dictionary layer released (off): autocorrection and completion are off." })
		run_turns(state)
		helpers.assert_eq(calls_of(state, "new"), {})
		helpers.assert_eq(layer.is_ready(), false)
	end)
end

--- Failed loads, configuration changes and resets.
local function lifecycle_failures()
	helpers.it("dictionary layer reports a failed load, stays off and can load later", function()
		local layer, state = initialised(function(state) state.load_error = "fr.txt is damaged" end)
		layer.apply_settings("on")
		Recorder.take(state.lines)
		run_turns(state)
		helpers.assert_eq(layer.is_ready(), false)
		helpers.assert_eq(state.lines, {
			"start dictionary.layer Loading the dictionaries (fr)…",
			"error dictionary.layer The dictionaries (fr) were not loaded; the layer stays off: fr.txt is damaged.",
		})
		state.load_error = nil
		helpers.assert_eq(layer.apply_settings("retry"), "pending")
		run_turns(state)
		helpers.assert_eq(layer.is_ready(), true)
	end)

	helpers.it("dictionary layer drops the old dictionaries when their replacement fails", function()
		local layer, state = ready()
		helpers.assert_eq(layer.on_key(typing("bonj")), true)
		state.load_error = "en.txt is damaged"
		state.settings.languages = { "en", "fr" }
		layer.apply_settings("one more language")
		run_turns(state)
		helpers.assert_eq(layer.is_ready(), false)
		helpers.assert_eq(results(layer.correction(finished("tres "))), { n = 2, nil, "not_loaded" })
		Recorder.take(state.calls)
		Recorder.take(state.lines)
		-- The completion drawn before the failure is all the layer still holds.
		state.settings.correct, state.settings.completion = "off", false
		layer.apply_settings("off")
		helpers.assert_eq(state.calls, { { n = 1, "hide" } })
		helpers.assert_eq(#state.lines, 1, "the release is announced")
	end)

	helpers.it("dictionary layer follows a configuration change only when the file was read", function()
		local layer, state = initialised()
		state.refresh_ok = false
		helpers.assert_eq(results(layer.on_config_changed("a window")), { n = 1, false })
		helpers.assert_eq(#state.deferred, 0)
		helpers.assert_eq(state.calls, { { n = 1, "refresh" } })
		state.refresh_ok = true
		helpers.assert_eq(results(layer.on_config_changed("a window")), { n = 1, true })
		helpers.assert_eq(state.lines, { "info dictionary.layer Dictionaries (fr) scheduled to load (a window)." })
		helpers.assert_eq(#state.deferred, 1)
	end)

	helpers.it("dictionary layer keeps its whole state to itself", function()
		local layer, state = ready()
		layer.correction(finished("tres "))
		layer.correction(finished("tres ", { blocked = true }))
		layer.on_key(typing("bonj"))
		helpers.assert_eq(Recorder.new_globals(GLOBALS), {}, "with an offer on screen")
		layer.on_key(typing("bonj", { blocked = true }))
		state.settings.languages = { "en" }
		layer.apply_settings("one more load")
		helpers.assert_eq(Recorder.new_globals(GLOBALS), {})
	end)

	helpers.it("dictionary layer forgets its load, its offer and its ports on a reset", function()
		local layer, state = ready()
		layer.on_key(typing("bonj"))
		state.settings.languages = { "en" }
		layer.apply_settings("pending")
		Recorder.take(state.calls)
		layer._reset_for_tests()
		helpers.assert_eq(layer.is_initialised(), false)
		helpers.assert_eq(layer.is_ready(), false)
		run_turns(state)
		helpers.assert_eq(results(layer.handle_shortcut(press({}))), { n = 1, false })
		helpers.assert_eq(state.calls, {})
		helpers.assert_eq(layer.init(state.ports), true)
	end)
end

helpers.describe("dictionary layer lifecycle, exactly", function()
	lifecycle_loads()
	lifecycle_releases()
	lifecycle_failures()
end)
