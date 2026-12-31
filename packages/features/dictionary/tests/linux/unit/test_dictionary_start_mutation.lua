--- tests/unit/dictionary/test_dictionary_start_mutation.lua

--- ==============================================================================
--- MODULE: Dictionary Layer Start (Linux) — Exact Ports
--- DESCRIPTION:
--- The start hands the layer the daemon's ports on a later loop turn, then
--- applies the settings. Each port is called and answers from its own owner, the
--- real layer accepts the set, and a refusal is logged without reaching the loop.
--- ==============================================================================

local helpers = require("tests.helpers")
local Recorder = require("tests.lua.dictionary.recorder")

local START = "dictionary.engine.daemon_start"
local LAYER = "dictionary.engine.dictionary_layer"
local SETTINGS = "dictionary.engine.dictionary_settings"
local LANGUAGES = "hotstrings.engine.catalogue.language_settings"
local LOGGER = "core.logger.engine.shim"
local I18N = "core.i18n.engine.i18n"
local WORDS = "dictionary.engine.word_owner"

--- The word engine shared with the phones, silent, which records what it was started with.
local function words_double()
	local words = require("tests.lua.dictionary.words_double").silent()
	words.init = function(given) words.started = given; return true end
	return words
end

-- What these owners require is loaded now, with the runner's own logger: a
-- dependency first loaded inside a case would keep that case's logger.
for _, name in ipairs({ LAYER, SETTINGS, LANGUAGES, I18N, "dictionary.engine", "core.text.engine.toml_codec.codec" }) do
	require(name)
end

--- The daemon's side: distinct values, so a swapped port shows.
local function daemon_double()
	local daemon = { deferred = {} }
	daemon.engine, daemon.overlay, daemon.prediction = { name = "engine" }, { name = "overlay" }, { name = "prediction" }
	daemon.dry_run = true
	daemon.inject = function() end
	daemon.record_completion = function() end
	daemon.defer = function(fn) daemon.deferred[#daemon.deferred + 1] = fn end
	daemon.focus_guard = {
		capture_text_owner = function() return daemon.owner end,
		blocks_text = function() return daemon.blocks end,
	}
	return daemon
end

--- Starts the layer double and runs the deferred turn, inside `body`'s scope.
--- @param body function body(ports, daemon, events, lines)
local function started(language_settings, body)
	local logger, lines = Recorder.logger()
	local events, ports = {}, nil
	local daemon = daemon_double()
	daemon.words = words_double()
	Recorder.with_modules({
		[START] = false, [LOGGER] = logger, [WORDS] = daemon.words,
		[LANGUAGES] = { current = function() return language_settings end },
		[I18N] = { get = function(key) return "text of " .. key end },
		[LAYER] = {
			init = function(given) events[#events + 1] = "init"; ports = given; return true end,
			apply_settings = function(reason) events[#events + 1] = "apply " .. reason; return "off" end,
		},
	}, function()
		require(START).start(daemon)
		helpers.assert_eq(events, {}, "nothing starts inside the boot")
		helpers.assert_eq(#daemon.deferred, 1)
		daemon.deferred[1]()
		body(ports, daemon, events, lines)
	end)
end

helpers.describe("dictionary layer start (Linux)", function()
	helpers.it("dictionary start gives the layer the daemon's own ports, then its settings", function()
		started({ languages = {}, apps = {} }, function(ports, daemon, events, lines)
			helpers.assert_eq(events, { "init", "apply startup" })
			helpers.assert_eq(lines, {})
			helpers.assert_eq(ports.data_dir, require("core.fs.engine.paths").shared("dictionary/data"))
			for name, owner in pairs({
				dictionary = require("dictionary.engine"), settings = require(SETTINGS),
				decode_toml = require("core.text.engine.toml_codec.codec").decode,
				defer = daemon.defer, overlay = daemon.overlay, prediction = daemon.prediction, inject = daemon.inject,
				record_completion = daemon.record_completion, engine = daemon.engine,
			}) do
				helpers.assert_true(rawequal(ports[name], owner), name .. " must be its owner's")
			end
			helpers.assert_eq(ports.dry_run, true)
			helpers.assert_eq(ports.translate("ui.key"), "text of ui.key")
		end)
	end)

	helpers.it("dictionary start asks the focus guard at each question", function()
		started({ languages = {}, apps = {} }, function(ports, daemon)
			for _, case in ipairs({ { true, true }, { false, false }, { "yes", false }, { nil, false } }) do
				daemon.blocks = case[1]
				helpers.assert_eq(ports.blocks_text(), case[2], tostring(case[1]))
			end
			helpers.assert_eq(ports.capture_text_owner(), nil)
			daemon.owner = { field = "focused" }
			helpers.assert_true(rawequal(ports.capture_text_owner(), daemon.owner))
		end)
	end)

	helpers.it("dictionary start reads the languages typed in an application, and those of every one", function()
		started({ languages = { "en" }, apps = { Gedit = { "de" }, writer = { "es", "it" } } }, function(ports)
			-- A Linux identity ignores case; one value only, never the override flag beside it.
			helpers.assert_eq({ n = select("#", ports.typed_languages("gedit")), ports.typed_languages("gedit") },
				{ n = 1, { "de" } })
			helpers.assert_eq(ports.typed_languages("other"), { "en" })
			helpers.assert_eq(ports.typed_languages(nil), { "en" })
			local lists = ports.typed_language_lists()
			helpers.assert_eq(lists[1], { "en" }, "the global list comes first")
			local texts = {}
			for _, list in ipairs(lists) do texts[#texts + 1] = table.concat(list, "+") end
			table.sort(texts)
			helpers.assert_eq(texts, { "de", "en", "es+it" })
		end)
	end)

	helpers.it("dictionary start satisfies the real layer", function()
		local logger, lines = Recorder.logger()
		local daemon = daemon_double()
		Recorder.with_modules({
			[START] = false, [LAYER] = false, [LOGGER] = logger, [WORDS] = words_double(),
			[LANGUAGES] = { current = function() return { languages = { "en" }, apps = {} } end },
			[SETTINGS] = { current = function()
				return { autocorrect = true, completion = false, languages = { "fr" }, disabled_apps = {} }
			end, refresh = function() return true end },
		}, function()
			require(START).start(daemon)
			daemon.deferred[1]()
			local layer = require(LAYER)
			helpers.assert_eq(layer.is_initialised(), true)
			helpers.assert_eq(#daemon.deferred, 2, "the load waits for a turn of its own")
			helpers.assert_eq(lines[#lines], "info dictionary.layer Dictionaries (en,fr) scheduled to load (startup).")
		end)
	end)

	helpers.it("dictionary start reports a refusal and lets the loop go on", function()
		local logger, lines = Recorder.logger()
		local daemon = daemon_double()
		Recorder.with_modules({
			[START] = false, [LOGGER] = logger, [WORDS] = words_double(),
			[LAYER] = { init = function() error("no dictionary data", 0) end, apply_settings = function() return "off" end },
		}, function()
			require(START).start(daemon)
			daemon.deferred[1]()
		end)
		helpers.assert_eq(lines, { "error dictionary.start The dictionary layer was not started: no dictionary data." })
	end)
end)

helpers.describe("dictionary layer start (Linux): the word engine shared with the phones", function()
	helpers.it("dictionary start gives the layer the word engine, started over the daemon's loop and its data", function()
		started({ languages = {}, apps = {} }, function(ports, daemon)
			helpers.assert_true(rawequal(ports.words, daemon.words), "words must be the word engine's owner")
			local given = daemon.words.started
			helpers.assert_eq(given.shared_dir, ports.data_dir)
			helpers.assert_true(rawequal(given.defer, daemon.defer), "the words load on the daemon's loop turns")
			helpers.assert_eq(given.learned_path:match("dictionary/learned_words%.txt$"), "dictionary/learned_words.txt")
			helpers.assert_eq(type(given.files), "function")
			helpers.assert_eq(type(given.keyboard), "function")
		end)
	end)

	helpers.it("dictionary start offers the words of the release that runs, none to a build from the sources", function()
		for _, case in ipairs({ { "build", "1.2.3" }, { "default", nil } }) do
			local asked
			Recorder.with_modules({
				["updater.engine.version"] = { SOURCE = case[1], SOURCE_BUILD = "build", VERSION = "1.2.3" },
				["dictionary.engine.word_downloads"] = { files = function(...) asked = { n = select("#", ...), ... }; return "files" end },
			}, function()
				started({ languages = {}, apps = {} }, function(ports, daemon)
					local function arrived() end
					local kind = require("dictionary.engine.words.packed").MODELS
					helpers.assert_eq(daemon.words.started.files(arrived, kind), "files")
					helpers.assert_eq({ asked.n, asked[2] }, { 5, case[2] })
					helpers.assert_true(rawequal(asked[3], daemon.defer) and rawequal(asked[4], arrived)
						and rawequal(asked[5], kind), "the kind of the files goes through")
					helpers.assert_eq(type(asked[1].languages), "table")
				end)
			end)
		end
	end)

	helpers.it("dictionary start names the layout the daemon emulates, and no other", function()
		started({ languages = {}, apps = {} }, function(ports, daemon)
			local status
			Recorder.with_modules({ ["layouts.engine.registry.emulation"] = { status = function() return status end } }, function()
				for _, case in ipairs({ { { active = true, id = "ergopti" }, "ergopti" }, { { active = false, id = "ergopti" } },
					{ { active = 1, id = "ergopti" } }, { { active = true, id = 3 } }, { 3 }, { nil } }) do
					status = case[1]
					helpers.assert_eq(daemon.words.started.keyboard(), case[2])
				end
			end)
		end)
	end)

	helpers.it("dictionary start names the list of words it does not find", function()
		local logger, lines = Recorder.logger()
		local daemon = daemon_double()
		Recorder.with_modules({
			[START] = false, [LOGGER] = logger, [WORDS] = words_double(),
			["core.fs.adapters.file_system"] = { read = function() return nil end },
			[LAYER] = { init = function() return true end, apply_settings = function() return "off" end },
		}, function()
			require(START).start(daemon)
			daemon.deferred[1]()
		end)
		helpers.assert_eq(#lines, 1)
		helpers.assert_eq(lines[1]:match("^error dictionary%.start The dictionary layer was not started: .-(word_downloads.*)$"),
			"word_downloads.json missing.")
	end)
end)
