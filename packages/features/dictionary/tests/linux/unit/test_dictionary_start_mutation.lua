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
local LEARNED = "dictionary.engine.learned_owner"

--- The word engine shared with the phones, silent, which records what it was started with.
local function words_double()
	local words = require("tests.lua.dictionary.words_double").silent()
	words.init = function(given) words.started = given; return true end
	return words
end

--- The learned words, which records what they were started with and who follows them.
local function learned_double()
	local learned = {}
	learned.init = function(given) learned.started = given end
	learned.follow = function(listener) learned.listener = listener end
	learned.set_times = function(times) learned.times = times end
	return learned
end

-- What these owners require is loaded now, with the runner's own logger: a
-- dependency first loaded inside a case would keep that case's logger.
for _, name in ipairs({ LAYER, SETTINGS, LANGUAGES, I18N, "dictionary.engine", "dictionary.engine.learned_ports", "core.text.engine.toml_codec.codec" }) do
	require(name)
end

--- The daemon's side: distinct values, so a swapped port shows.
local function daemon_double()
	local daemon = { deferred = {}, refresh_menu = function() end }
	daemon.engine, daemon.overlay, daemon.prediction = { name = "engine" }, { name = "overlay" }, { name = "prediction" }
	daemon.dry_run = true
	daemon.injected, daemon.recorded = {}, {}
	daemon.injector = { caret_steps = function() end,
		inject = function(...) daemon.injected = { n = select("#", ...), ... }; return "delivery" end }
	daemon.keystats = { record_hotstring = function(...) daemon.recorded = { n = select("#", ...), ... } end }
	daemon.app_id = function() return daemon.app end
	daemon.preview_showing = function() return daemon.preview == true end
	daemon.learnable = function() return daemon.teaches == true end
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
	daemon.words, daemon.learned = words_double(), learned_double()
	Recorder.with_modules({
		[START] = false, ["dictionary.engine.learned_start"] = false, [LOGGER] = logger, [WORDS] = daemon.words, [LEARNED] = daemon.learned,
		[LANGUAGES] = { current = function() return language_settings end },
		[I18N] = { get = function(key) return "text of " .. key end },
		[LAYER] = {
			init = function(given) events[#events + 1] = "init"; ports = given; return true end,
			before_key = function(detail, read_field) daemon.key = { detail, read_field() }; return true end,
			take_back = function(given) daemon.undo = given; return true end,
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
				overlay = daemon.overlay, prediction = daemon.prediction,
				caret_steps = daemon.injector.caret_steps, engine = daemon.engine,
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

	helpers.it("dictionary start reads the languages typed everywhere, then in each application", function()
		started({ languages = { "en" }, apps = { Gedit = { "de" }, writer = { "es", "it" } } }, function(ports)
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
			[START] = false, [LAYER] = false, [LOGGER] = logger, [WORDS] = words_double(), [LEARNED] = learned_double(),
			[LANGUAGES] = { current = function() return { languages = { "en" }, apps = {} } end },
			[SETTINGS] = { current = function()
				return { correct = "auto", completion = false, learn_times = 2, languages = { "fr" }, disabled_apps = {} }
			end, refresh = function() return true end },
		}, function()
			require(START).start(daemon)
			daemon.deferred[1]()
			local layer = require(LAYER)
			helpers.assert_eq(layer.is_initialised(), true)
			helpers.assert_eq(lines[#lines], "info dictionary.layer Dictionary layer on (startup).")
		end)
	end)

end)

helpers.describe("dictionary layer start (Linux): a part that cannot start", function()
	helpers.it("dictionary start gives the layer even when the learned words cannot start", function()
		local logger, lines = Recorder.logger()
		local daemon, layered = daemon_double(), false
		Recorder.with_modules({
			[START] = false, ["dictionary.engine.learned_start"] = false, [LOGGER] = logger, [WORDS] = words_double(),
			[LEARNED] = { init = function() error("no key store", 0) end },
			[LAYER] = { init = function() layered = true end, apply_settings = function() return "off" end },
		}, function()
			require(START).start(daemon)
			daemon.deferred[1]()
		end)
		helpers.assert_eq(layered, true)
		helpers.assert_true(lines[1]:find("error dictionary.learned The learned words were not started: no key store", 1, true) == 1, lines[1])
	end)

	helpers.it("dictionary start reports a refusal and lets the loop go on", function()
		local logger, lines = Recorder.logger()
		local daemon = daemon_double()
		Recorder.with_modules({
			[START] = false, ["dictionary.engine.learned_start"] = false, [LOGGER] = logger, [WORDS] = words_double(), [LEARNED] = learned_double(),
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
			helpers.assert_true(rawequal(given.changed, daemon.refresh_menu), "the tray is drawn again as the words come")
			helpers.assert_eq(given.learned_path, nil, "what typing taught is learned_owner.lua's, sealed")
			local forgotten = {}
			daemon.words.forget = function(word) forgotten[#forgotten + 1] = word or "every word" end
			helpers.assert_eq(daemon.learned.started.limits.times, 2)
			daemon.learned.listener("zorblax", false)
			daemon.learned.listener("wibbly", true)
			daemon.learned.listener(nil, false)
			helpers.assert_eq(forgotten, { "zorblax", "every word" })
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
					helpers.assert_eq({ asked.n, asked[2] }, { 6, case[2] })
					helpers.assert_true(rawequal(asked[3], daemon.defer) and rawequal(asked[5], arrived)
						and rawequal(asked[6], kind), "the kind of the files goes through")
					helpers.assert_eq(type(asked[4]), "function", "a failed download is asked for again later")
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

helpers.describe("dictionary layer start (Linux): the daemon at each key", function()
	helpers.it("answers nothing before the layer started", function()
		Recorder.with_modules({ [START] = false }, function()
			helpers.assert_eq(require(START).before_key({ code = 28 }), false)
			helpers.assert_eq(require(START).take_back(), false)
		end)
	end)

	helpers.it("dictionary start types and records through the daemon's own injector and ledger", function()
		started({ languages = {}, apps = {} }, function(ports, daemon)
			helpers.assert_eq(ports.inject(4, "suis", "field"), "delivery")
			helpers.assert_eq(daemon.injected, { n = 5, 4, "suis", false, nil, "field" })
			for _, app in ipairs({ false, "gedit" }) do
				daemon.app = app or nil
				ports.record_completion("sius", "suis", 4, "words")
				local use = daemon.recorded
				helpers.assert_eq({ use[1], use[2], use[3], use[5], use[6], use[7] },
					{ app or "Unknown", "sius", "suis", "words", 4, false })
				helpers.assert_eq(use[4], math.floor(use[4]), "a whole number of milliseconds")
			end
		end)
	end)

	helpers.it("tells the layer what the daemon knows of the field at the key", function()
		started({ languages = {}, apps = {} }, function(_, daemon)
			daemon.app, daemon.preview, daemon.blocks = "gedit", true, false
			local detail = { code = 28, mods = {} }
			helpers.assert_eq(require(START).before_key(detail), true)
			helpers.assert_true(rawequal(daemon.key[1], detail))
			local field = daemon.key[2]
			helpers.assert_eq({ field.app_id, field.preview_showing, field.blocked, field.learnable }, { "gedit", true, false, false })
			daemon.teaches = true
			require(START).before_key(detail)
			helpers.assert_eq(daemon.key[2].learnable, true)
			helpers.assert_eq({ field.is_terminator(" "), field.is_terminator("a") }, { true, false })
		end)
	end)

	helpers.it("lets a hotstring keep its word: a trigger, or a dynamic one that is on", function()
		started({ languages = {}, apps = {} }, function(_, daemon)
			daemon.engine.is_known_trigger = function(_, word) return word == "btw" end
			daemon.engine.current_buffer = function() return "sum 1+1" end
			daemon.engine.buffer_starts_at_word_boundary = function() return true end
			local function claimed(word)
				require(START).before_key({ code = 28 })
				return daemon.key[2].claimed(word)
			end
			helpers.assert_eq({ claimed("btw"), claimed("1+1") }, { true, false })
			local on, asked = true, nil
			daemon.dyn_hotstrings = { is_enabled = function() return on end,
				claims = function(...) asked = { ... }; return true end }
			helpers.assert_eq(claimed("1+1"), true)
			helpers.assert_eq(asked, { "sum 1+1", true })
			on = false
			helpers.assert_eq(claimed("1+1"), false)
		end)
	end)

	helpers.it("gives the Backspace after Enter the user's own undo settings", function()
		started({ languages = {}, apps = {} }, function(_, daemon)
			local WordReset = require("hotstrings.engine.word_reset")
			helpers.assert_eq(require(START).take_back(), true)
			helpers.assert_eq(daemon.undo, { enabled = WordReset.backspace_restore_enabled(),
				window_ms = WordReset.backspace_restore_window_ms() })
		end)
	end)
end)
