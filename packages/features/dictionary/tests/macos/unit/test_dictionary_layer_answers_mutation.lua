--- tests/unit/dictionary/test_dictionary_layer_answers_mutation.lua

--- ==============================================================================
--- MODULE: Dictionary Layer (macOS) — Answers And Production Ports
--- DESCRIPTION:
--- Holds the application in front, the order of the reasons that keep the layer
--- silent, the complete answers and the production ports.
--- ==============================================================================

local helpers = require("tests.helpers")
local Recorder = require("tests.lua.dictionary.recorder")
local Fixture = require("tests.support.hotstrings.dictionary_layer_fixture")
local results = Fixture.results
local letters = Fixture.letters
local new_layer = Fixture.new_layer
local calls_of = Fixture.calls_of
local forget = Fixture.forget
local prepared = Fixture.prepared
local loaded = Fixture.loaded





-- =======================================
-- =======================================
-- ======= 1/ Application in front =======
-- =======================================
-- =======================================

--- Why the loaded layer refuses « tres », or nil when it corrects it.
local function refusal(layer)
	local answer, reason = layer.correction_for("tres", true, " ")
	helpers.assert_eq(answer == nil, reason ~= nil, "a refusal always has its reason")
	return reason
end

helpers.describe("dictionary layer application in front, exactly (macOS)", function()
	helpers.it("follows the activations after one read", function()
		local layer, world = loaded({ correct = "auto", disabled_apps = { "com.example.Mail", "com.apple.Terminal" } })
		helpers.assert_eq(refusal(layer), nil)
		world.activate("com.example.Mail", "Mail")
		helpers.assert_eq(refusal(layer), "disabled_application")
		world.activate("com.apple.Terminal", "Terminal")
		helpers.assert_eq(refusal(layer), "excluded_application", "the shipped exclusion comes first")
		world.activate(nil, "Mail")
		helpers.assert_eq(refusal(layer), nil, "an application without an identifier cannot be listed")
	end)

	helpers.it("stays silent until an activation when the first read fails", function()
		local layer, world = prepared({ correct = "auto" }, function(world)
			world.front = { false, "NSWorkspace is gone" }
		end)
		layer.set_front("com.example.Old", "Old")
		world.timers[1].fire()
		helpers.assert_eq(world.lines[2],
			"error dictionary.layer The application in front could not be read: NSWorkspace is gone.")
		helpers.assert_eq(refusal(layer), "unknown_application")
		helpers.assert_eq(results(layer.completion_for("pourq", true)), { n = 2, nil, "off" })
		world.activate("com.example.Notes", "Notes")
		helpers.assert_eq(refusal(layer), nil)
	end)

	helpers.it("stays silent without an application watcher", function()
		local layer, world = prepared({ correct = "auto" }, function(world) world.watcher_absent = true end)
		world.timers[1].fire()
		helpers.assert_eq(world.lines[2], "error dictionary.layer No application watcher — the layer stays silent.")
		helpers.assert_eq(refusal(layer), "unknown_application", "the application read at load may be gone")
		layer.configure({})
		helpers.assert_eq(layer.is_loaded(), false, "a release has no watcher to stop")
		helpers.assert_eq(calls_of(world, "stop"), {})
	end)

	helpers.it("reports a read that raises and trusts no earlier application", function()
		local layer, world = loaded({ correct = "auto" })
		layer.configure({})
		layer.configure({ correct = "auto" })
		world.front_error = "bridge failure"
		forget(world)
		world.timers[#world.timers].fire()
		helpers.assert_eq(#world.lines, 2)
		helpers.assert_contains(world.lines[2], "error dictionary.layer The dictionary load raised: bridge failure")
		helpers.assert_eq(refusal(layer), "unknown_application")
	end)

	helpers.it("knows no application before the load nor after a reset", function()
		local first, first_world = prepared({ correct = "auto" }, function(world) world.front_error = "bridge failure" end)
		first_world.timers[1].fire()
		helpers.assert_eq(refusal(first), "unknown_application", "a layer that never read one")
		local layer, world = loaded({ correct = "auto" })
		layer._reset_for_tests()
		helpers.assert_eq(layer.is_loaded(), false)
		helpers.assert_eq(#calls_of(world, "stop"), 1)
		layer.set_front("com.example.Old", "Old")
		layer._reset_for_tests()
		world.front_error = "bridge failure"
		layer.init(world.deps)
		layer.configure({ correct = "auto" })
		layer.mark_ready()
		world.timers[#world.timers].fire()
		helpers.assert_eq(refusal(layer), "unknown_application")
	end)
end)





-- ========================
-- ========================
-- ======= 2/ Words =======
-- ========================
-- ========================

helpers.describe("dictionary layer answers, exactly (macOS)", function()
	helpers.it("reads the letters after the last character that is not one", function()
		local layer = new_layer()
		local charset = letters()
		local cases = {
			{ "tres", true, "tres" }, { "x", true, "x" }, { "été", true, "été" }, { "tres", false, nil },
			{ "tres", "yes", nil }, { " x", false, "x" }, { "a été", false, "été" }, { "l’été", false, "été" },
			{ "", true, nil }, { "tres ", true, nil }, { "1x", true, nil }, { "x_y", true, nil }, { "@x", true, nil },
			{ "Zx", true, nil }, { ".x", false, "x" }, { "\u{2019}x", false, "x" }, { "1 x", false, "x" },
		}
		for _, case in ipairs(cases) do
			helpers.assert_eq(results(layer.trailing_word(charset, case[1], case[2])), { n = 1, case[3] },
				string.format("%q, boundary %s", case[1], tostring(case[2])))
		end
	end)

	helpers.it("answers a correction with everything the keymap sends and records", function()
		local layer, world = loaded({ correct = "auto", languages = { "fr" } })
		helpers.assert_eq(results(layer.correction_for("il est tres", false, " ")), { n = 1,
			{ word = "tres", output = "très", erase = 4, kind = "accent", language = "fr", section = "dictionary" } })
		helpers.assert_eq(world.calls, {
			{ n = 4, "languages_for", { source = "filter" }, "macos", "com.example.Notes" },
			{ n = 4, "active_languages", { "fr" }, { "en" }, { "en", "fr" } },
			{ n = 3, "correct", "tres", { source = "active" } },
		})
	end)

	helpers.it("gives the first reason a correction is refused", function()
		local layer, world = prepared({ correct = "off", completion = true })
		helpers.assert_eq(results(layer.correction_for("tres", true, " ")), { n = 2, nil, "not_loaded" })
		world.timers[1].fire()
		world.activate("com.apple.Terminal", "Terminal")
		helpers.assert_eq(results(layer.correction_for("", true, " ")), { n = 2, nil, "excluded_application" })
		world.activate("com.example.Notes", "Notes")
		helpers.assert_eq(results(layer.correction_for("tres", true, " ")), { n = 2, nil, "off" })
		layer.configure({ correct = "offer" })
		helpers.assert_eq(results(layer.correction_for("tres", true, " ")), { n = 2, nil, "off" },
			"an offered correction waits for its key")
		layer.configure({ correct = "auto", correct_send = false })
		for _, ending in ipairs({ "'", "\u{2019}", "\r", "\n", "\t" }) do
			helpers.assert_eq(results(layer.correction_for("tres", true, ending)), { n = 2, nil, "not_a_word_end" },
				string.format("%q", ending))
		end
		layer.configure({ correct = "auto" })
		for _, ending in ipairs({ "\r", "\n", "\t" }) do
			helpers.assert_eq(layer.correction_for("tres", true, ending).output, "très", string.format("%q", ending))
		end
		helpers.assert_eq(results(layer.correction_for("tres", true, "\u{2019}")), { n = 2, nil, "not_a_word_end" })
		helpers.assert_eq(results(layer.correction_for("tres", false, " ")), { n = 2, nil, "no_word" })
		helpers.assert_eq(results(layer.correction_for("maison", true, " ")), { n = 2, nil, "no_candidate" })
	end)

	helpers.it("answers a completion with everything the bubble shows and Tab types", function()
		local layer, world = loaded({ completion = true, languages = { "en" } })
		helpers.assert_eq(layer.completion_wanted(), true)
		helpers.assert_eq(results(layer.completion_for("et pourq", false)), { n = 1,
			{ word = "pourq", output = "pourquoi", erase = 5, suffix = "uoi", language = "fr",
				section = "dictionary_completion" } })
		helpers.assert_eq(world.calls, {
			{ n = 4, "languages_for", { source = "filter" }, "macos", "com.example.Notes" },
			{ n = 4, "active_languages", { "en" }, { "en" }, { "en", "fr" } },
			{ n = 3, "complete", "pourq", { source = "active" } },
		})
	end)

	helpers.it("gives the first reason a completion is refused", function()
		local layer, world = prepared({ completion = true })
		helpers.assert_eq(layer.completion_wanted(), false, "wanted only once loaded")
		helpers.assert_eq(results(layer.completion_for("pourq", true)), { n = 2, nil, "off" })
		world.timers[1].fire()
		world.activate("com.apple.Terminal", "Terminal")
		helpers.assert_eq(results(layer.completion_for("", true)), { n = 2, nil, "excluded_application" })
		world.activate("com.example.Notes", "Notes")
		helpers.assert_eq(results(layer.completion_for("pourq", false)), { n = 2, nil, "no_word" })
		helpers.assert_eq(results(layer.completion_for("po", true)), { n = 2, nil, "too_short" })
		layer.configure({ correct = "auto", completion = false })
		helpers.assert_eq(layer.completion_wanted(), false)
		helpers.assert_eq(results(layer.completion_for("pourq", true)), { n = 2, nil, "off" })
	end)
end)





-- ===================================
-- ===================================
-- ======= 3/ Production ports =======
-- ===================================
-- ===================================

helpers.describe("dictionary layer production ports (macOS)", function()
	helpers.it("hands each port its own owner", function()
		local function named() return function() end end
		local scheduler = { after = named(), cancel = named(), now_ns = named() }
		local files = { read = named() }
		local front = { frontmost_identity = named(), watch = named() }
		local profiler = { elapsed_ms = named() }
		local asked, tree = nil, "/shared/dictionary/data"
		Recorder.with_modules({
			["core.fs.engine.paths"] = { shared = function(relative) asked = relative; return tree end },
			["core.events.timer_scheduler"] = scheduler, ["core.fs.adapters.file_system"] = files,
			["hotstrings.adapters.front_application"] = front, ["metrics.engine.perf.hotpath_profiler"] = profiler,
		}, function()
			local layer = new_layer()
			package.loaded["dictionary.engine.layer_ports"] = nil
			local ports = require("dictionary.engine.layer_ports")
			local deps = ports.production()
			helpers.assert_eq(asked, "dictionary/data")
			helpers.assert_eq(deps.data_dir, tree)
			for _, pair in ipairs({
				{ "read_file", deps.read_file, files.read }, { "clock.after", deps.clock.after, scheduler.after },
				{ "clock.cancel", deps.clock.cancel, scheduler.cancel }, { "clock.now_ns", deps.clock.now_ns, scheduler.now_ns },
				{ "clock.elapsed_ms", deps.clock.elapsed_ms, profiler.elapsed_ms },
				{ "front.read", deps.front.read, front.frontmost_identity }, { "front.watch", deps.front.watch, front.watch },
			}) do
				helpers.assert_true(type(pair[2]) == "function" and rawequal(pair[2], pair[3]), pair[1])
			end
			layer.init(deps)
			tree = nil
			helpers.assert_contains(helpers.assert_throws(function() ports.production() end),
				"the shared tree is unreachable")
		end)
	end)
end)
