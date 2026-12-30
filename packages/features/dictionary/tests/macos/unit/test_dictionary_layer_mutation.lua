--- tests/unit/dictionary/test_dictionary_layer_mutation.lua

--- ==============================================================================
--- MODULE: Dictionary Layer (macOS) — Ports, Settings And Load
--- DESCRIPTION:
--- Holds the start, the settings and the load of the macOS dictionary layer over
--- recording ports and a scripted shared engine: each refused port and setting
--- and each state of the load.
--- ==============================================================================

local helpers = require("tests.helpers")
local Recorder = require("tests.lua.dictionary.recorder")
local Fixture = require("tests.support.hotstrings.dictionary_layer_fixture")
local DATA_DIR = Fixture.DATA_DIR
local STARTED_NS = Fixture.STARTED_NS
local DEFAULTS = Fixture.DEFAULTS
local RELEASED = Fixture.RELEASED
local results = Fixture.results
local new_layer = Fixture.new_layer
local calls_of = Fixture.calls_of
local forget = Fixture.forget
local prepared = Fixture.prepared
local loaded = Fixture.loaded
local GLOBALS = Recorder.global_names()





-- =====================================
-- =====================================
-- ======= 1/ Ports and settings =======
-- =====================================
-- =====================================

--- The starts and their announcements.
local function port_starts()
	helpers.it("names the setting path of each leaf", function()
		local layer = new_layer()
		local paths, fields = {}, {}
		for name in pairs(DEFAULTS) do
			paths[name] = "hotstrings.dictionary." .. name
			fields["dictionary_" .. name] = "kept " .. name
		end
		helpers.assert_eq(layer.SETTING, paths)
		fields.other = "not a dictionary setting"
		local leaves = {}
		for name in pairs(DEFAULTS) do leaves[name] = "kept " .. name end
		helpers.assert_eq(layer.of_state(fields), leaves, "the menu state holds each under its own field")
		helpers.assert_eq(layer.of_state({}), {}, "an absent field stays absent: the default applies")
	end)

	helpers.it("refuses a start without each of its ports, and can still start after", function()
		local layer, world = new_layer()
		local needed = "dictionary layer: init needs data_dir, read_file, start_words, learnable, clock and front ports"
		helpers.assert_eq(Recorder.refusal_at_caller(function() layer.init(nil) end), needed)
		for _, name in ipairs({ "data_dir", "read_file", "start_words", "learnable", "clock", "front" }) do
			local good = world.deps[name]
			world.deps[name] = 5
			helpers.assert_eq(Recorder.refusal_at_caller(function() layer.init(world.deps) end), needed, name)
			world.deps[name] = good
		end
		for group, names in pairs({ front = { "read", "watch" }, clock = { "after", "cancel", "now_ns", "elapsed_ms" } }) do
			for _, name in ipairs(names) do
				local good = world.deps[group][name]
				world.deps[group][name] = nil
				helpers.assert_eq(Recorder.refusal_at_caller(function() layer.init(world.deps) end), needed, name)
				world.deps[group][name] = good
			end
		end
		helpers.assert_eq(world.lines, {}, "a refused start is not announced")
		layer.init(world.deps)
		helpers.assert_eq(world.lines, {
			"start dictionary.layer Initializing the dictionary layer…",
			"success dictionary.layer Dictionary layer initialized (off).",
		})
		helpers.assert_eq(Recorder.refusal_at_caller(function() layer.init(world.deps) end),
			"dictionary layer: init called twice")
	end)

	helpers.it("refuses to be ready before its start, or twice, and says what ready means", function()
		local layer, world = new_layer()
		helpers.assert_eq(Recorder.refusal_at_caller(function() layer.mark_ready() end),
			"dictionary layer: mark_ready before init")
		layer.init(world.deps)
		Recorder.take(world.lines)
		layer.mark_ready()
		helpers.assert_eq(world.lines, { "debug dictionary.layer Driver ready — dictionaries stay unloaded." })
		helpers.assert_eq(#world.timers, 0)
		helpers.assert_eq(Recorder.refusal_at_caller(function() layer.mark_ready() end),
			"dictionary layer: mark_ready called twice")
	end)

	helpers.it("announces a start and a ready driver with the layer on", function()
		for _, switch in ipairs({ { "correct", "auto" }, { "correct", "offer" }, { "completion", true } }) do
			local layer, world = new_layer()
			helpers.assert_eq(layer.configure({ [switch[1]] = switch[2] }), true, "settings may come before the ports")
			Recorder.take(world.lines)
			layer.init(world.deps)
			helpers.assert_eq(#world.timers, 0, "no load before the driver is ready")
			layer.mark_ready()
			helpers.assert_eq(world.lines, {
				"start dictionary.layer Initializing the dictionary layer…",
				"success dictionary.layer Dictionary layer initialized (on).",
				"debug dictionary.layer Driver ready — dictionaries load now.",
			}, switch[1])
			helpers.assert_eq(#world.timers, 1, switch[1])
		end
	end)
end

--- The settings published and the languages listed.
local function port_settings()
	helpers.it("accepts settings that are off before its ports", function()
		local layer, world = new_layer()
		helpers.assert_eq(layer.configure({}), true)
		helpers.assert_eq(world.calls, {})
	end)

	helpers.it("takes the manifest default of each absent setting", function()
		local layer, world = new_layer()
		helpers.assert_eq(layer.settings(), DEFAULTS, "before any publication")
		world.defaults = Fixture.settings_with({ correct = "auto", completion = true, learn = false, languages = { "en" },
			disabled_apps = { "com.example.Mail" } })
		layer.configure({})
		helpers.assert_eq(layer.settings(), world.defaults)
		local given = { correct = "off", correct_send = false, grammar = false, completion = false, learn = false, learn_times = 7,
			learn_next = false, words_bold = "eager", words_mild = true, languages = { "fr", "en" }, disabled_apps = { "a", "b" } }
		layer.configure(given)
		helpers.assert_eq(layer.settings(), given, "a published false wins over a default that is on")
		helpers.assert_eq(world.lines[#world.lines], "debug dictionary.layer Settings: correct off, completion false, "
			.. "languages fr,en, 2 disabled application(s).")
	end)

	helpers.it("refuses malformed settings with their reason and keeps those in force", function()
		local layer, world = new_layer()
		local in_force = Fixture.settings_with({ correct = "auto", languages = { "en" }, disabled_apps = { "a" } })
		layer.configure(in_force)
		Recorder.take(world.lines)
		local cases = {
			{ "on", "dictionary settings must be a table" },
			{ { correct = "yes" }, "dictionary settings: correct refuses this value" },
			{ { correct = true }, "dictionary settings: correct refuses this value" },
			{ { completion = 1 }, "dictionary settings: completion refuses this value" },
			{ { learn = 1 }, "dictionary settings: learn refuses this value" },
			{ { words_bold = "loud" }, "dictionary settings: words_bold refuses this value" },
			{ { learn_times = 0 }, "dictionary settings: learn_times refuses this value" },
			{ { learn_times = 2.5 }, "dictionary settings: learn_times refuses this value" },
			{ { languages = "fr" }, "dictionary settings: languages must be a list" },
			{ { languages = { "fr", "" } }, "dictionary settings: languages[2] is not a non-empty string" },
			{ { languages = { 1 } }, "dictionary settings: languages[1] is not a non-empty string" },
			{ { disabled_apps = true }, "dictionary settings: disabled_apps must be a list" },
			{ { disabled_apps = { "a", "b", {} } }, "dictionary settings: disabled_apps[3] is not a non-empty string" },
		}
		local position = nil
		for _, case in ipairs(cases) do
			local raised = helpers.assert_throws(function() layer.configure(case[1]) end)
			local where, message = raised:match("^(.-:%d+): (.*)$")
			helpers.assert_eq(message, case[2])
			position = position or where
			helpers.assert_eq(where, position, "every refusal names the publication, not the check that found it")
			helpers.assert_eq(layer.settings(), in_force)
			helpers.assert_eq(world.lines, {})
			helpers.assert_eq(results(layer.publish(case[1])), { n = 1, false })
			helpers.assert_eq(Recorder.take(world.lines),
				{ "error dictionary.layer Dictionary settings refused: " .. raised })
			helpers.assert_eq(layer.settings(), in_force)
		end
		helpers.assert_eq(results(layer.publish({ completion = true })), { n = 1, true })
		helpers.assert_eq(layer.settings().completion, true)
		helpers.assert_eq(#world.lines, 1, "an accepted publication logs its settings only")
	end)

	helpers.it("lists the shipped languages once it has its ports", function()
		local layer, world = new_layer()
		helpers.assert_eq(Recorder.refusal_at_caller(function() layer.available_languages() end),
			"dictionary layer: available_languages before init")
		layer.init(world.deps)
		helpers.assert_eq(layer.available_languages(), { "en", "fr" })
		helpers.assert_eq(world.calls, { { n = 3, "available_languages", DATA_DIR, world.deps.read_file } })
	end)
end

helpers.describe("dictionary layer ports, exactly (macOS)", function()
	port_starts()
	port_settings()
end)





-- ===================================
-- ===================================
-- ======= 2/ Load and release =======
-- ===================================
-- ===================================

--- Loads scheduled, canceled and refused.
local function load_scheduling()
	helpers.it("loads every shipped dictionary on the next timer turn, once", function()
		local layer, world = prepared({ correct = "auto" })
		helpers.assert_eq(#world.timers, 1)
		helpers.assert_eq(world.timers[1].delay, 0)
		layer.configure({ completion = true })
		helpers.assert_eq(#world.timers, 1, "a pending load is not asked for twice")
		forget(world)
		world.timers[1].fire()
		helpers.assert_eq(layer.is_loaded(), true)
		helpers.assert_eq(world.calls, {
			{ n = 2, "read_file", DATA_DIR .. "/constants.toml" },
			{ n = 3, "available_languages", DATA_DIR, world.deps.read_file },
			{ n = 2, "new", { data_dir = DATA_DIR, languages = { "en", "fr" }, constants = Fixture.decoded("constants text"),
				read_file = world.deps.read_file } },
			{ n = 4, "excluded_app_matcher", DATA_DIR, "macos", world.deps.read_file },
			{ n = 2, "elapsed_ms", STARTED_NS },
		})
		helpers.assert_eq(world.lines, {
			"start dictionary.layer Loading the dictionaries…",
			"success dictionary.layer Dictionaries loaded in 12 ms (en, fr).",
		})
		layer.configure({ correct = "auto" })
		helpers.assert_eq(#world.timers, 1, "a loaded layer does not load again")
		forget(world)
		world.timers[1].fire()
		helpers.assert_eq(world.calls, {}, "a late second turn changes nothing")
		helpers.assert_eq(world.lines, {})
	end)

	helpers.it("cancels a load that has not run, and ignores a turn that still comes", function()
		local layer, world = prepared({ correct = "auto" })
		local handle = world.timers[1]
		layer.configure({ correct = "off" })
		local cancelled = calls_of(world, "cancel")
		helpers.assert_eq(#cancelled, 1)
		helpers.assert_true(rawequal(cancelled[1][1], handle), "the pending timer itself")
		handle.fire()
		helpers.assert_eq(layer.is_loaded(), false)
		helpers.assert_eq(calls_of(world, "read_file"), {})
		layer.configure({ correct = "off" })
		helpers.assert_eq(#calls_of(world, "cancel"), 1, "a canceled load is forgotten")
		for _, line in ipairs(world.lines) do
			helpers.assert_true(line ~= RELEASED, "nothing was loaded, nothing is released")
		end
		layer.configure({ correct = "auto" })
		helpers.assert_eq(#world.timers, 2, "switching on again asks for a load again")
	end)

	helpers.it("reports a load the timer refused and asks again later", function()
		for _, refusal in ipairs({ false, "armed" }) do
			local layer, world = prepared({ correct = "auto" }, function(world) world.armed = refusal end)
			helpers.assert_eq(#world.timers, 1)
			layer.configure({ correct = "auto" })
			helpers.assert_eq(world.lines[#world.lines], "error dictionary.layer The dictionary load could not be scheduled.")
			helpers.assert_eq(#world.timers, 2, "a refused timer is not kept as pending")
			layer.configure({ correct = "off" })
			helpers.assert_eq(calls_of(world, "cancel"), {}, "nor cancelled")
		end
	end)
end

--- Failed loads, releases and resets.
local function load_release()
	helpers.it("stays off after a failed load and loads on the next request", function()
		local cases = {
			{ "constants", nil, "constants.toml unreadable under " .. DATA_DIR },
			{ "engine_error", "fr.txt is damaged", "fr.txt is damaged" },
			{ "matcher_error", "excluded_apps.json is damaged", "excluded_apps.json is damaged" },
		}
		for _, case in ipairs(cases) do
			local field, broken, reason = case[1], case[2], case[3]
			local layer, world = prepared({ correct = "auto" })
			local healthy = world[field]
			world[field] = broken
			world.timers[1].fire()
			helpers.assert_eq(layer.is_loaded(), false, field)
			helpers.assert_eq(#world.lines, 2, field)
			helpers.assert_eq(world.lines[1], "start dictionary.layer Loading the dictionaries…")
			helpers.assert_contains(world.lines[2],
				"error dictionary.layer The dictionaries could not be loaded — the layer stays off: ")
			helpers.assert_contains(world.lines[2], reason)
			helpers.assert_eq(world.watcher, nil, "no application is followed for nothing")
			world[field] = healthy
			layer.configure({ correct = "auto" })
			helpers.assert_eq(#world.timers, 2, field)
			world.timers[2].fire()
			helpers.assert_eq(layer.is_loaded(), true, field)
		end
	end)

	helpers.it("releases the dictionaries and the watcher once when both switches go off", function()
		local layer, world = loaded()
		layer.configure({ correct = "auto", completion = false })
		helpers.assert_eq(layer.is_loaded(), true, "one switch is enough to keep them")
		forget(world)
		layer.configure({ correct = "off", completion = false })
		helpers.assert_eq(layer.is_loaded(), false)
		helpers.assert_eq(#world.calls, 1, "a finished load has no timer left to cancel")
		helpers.assert_eq(world.calls[1][1], "stop")
		helpers.assert_true(rawequal(world.calls[1][2], world.watcher))
		helpers.assert_eq(world.lines[2], RELEASED)
		layer.configure({})
		helpers.assert_eq(#world.calls, 1)
		helpers.assert_eq(#world.lines, 3)
	end)

	helpers.it("keeps its whole state to itself", function()
		local layer = loaded()
		layer.correction_for("tres", true, " ")
		layer.completion_for("pourq", true)
		helpers.assert_eq(Recorder.new_globals(GLOBALS), {})
	end)

	helpers.it("forgets its ports, its settings and its ready driver on a reset", function()
		local layer, world = prepared({ correct = "auto", languages = { "en" } })
		layer._reset_for_tests()
		helpers.assert_eq(#calls_of(world, "cancel"), 1)
		layer._reset_for_tests()
		helpers.assert_eq(layer.settings(), DEFAULTS)
		layer.init(world.deps)
		layer.configure({ correct = "auto" })
		helpers.assert_eq(#world.timers, 1, "the driver is not ready again yet")
		layer.mark_ready()
		helpers.assert_eq(#world.timers, 2)
	end)
end

helpers.describe("dictionary layer load, exactly (macOS)", function()
	load_scheduling()
	load_release()
end)
