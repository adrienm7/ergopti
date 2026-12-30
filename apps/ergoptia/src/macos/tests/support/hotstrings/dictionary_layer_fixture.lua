--- tests/support/hotstrings/dictionary_layer_fixture.lua

--- ==============================================================================
--- MODULE: Dictionary Layer Fixture (macOS)
--- DESCRIPTION:
--- The recording ports, the scripted shared engine and the loaded layers the
--- exact-decision suites of the macOS dictionary layer share.
--- ==============================================================================

local M = {}

local helpers = require("tests.helpers")
local Recorder = require("tests.lua.dictionary.recorder")

local LAYER = "dictionary.engine.dictionary_layer"
local DATA_DIR = "/data/dictionary"
local STARTED_NS = 7000

-- Loaded now with the runner's own logger, so no dependency keeps a case's.
require(LAYER)

--- Records a call and its exact arguments.
local function record(calls, ...)
	calls[#calls + 1] = { n = select("#", ...), ... }
end

--- The results of a call as one list, so a missing or an extra one shows.
local function results(...)
	return { n = select("#", ...), ... }
end

--- A charset double: the lowercase letters and « é ».
local function letters()
	local to_lower = { ["é"] = "é" }
	for byte = ("a"):byte(), ("z"):byte() do to_lower[string.char(byte)] = string.char(byte) end
	return { to_lower = to_lower }
end

local CORRECTION = { output = "très", erase = 4, kind = "accent", language = "fr", category = "autocorrection",
	section = "dictionary" }
local COMPLETION = { output = "pourquoi", erase = 5, suffix = "uoi", language = "fr", category = "autocorrection",
	section = "dictionary_completion", accept_label_key = "ui_typing.key_tab" }
-- The driver's own manifest declares the settings; the cases choose their defaults.
local find_entry_by_path = require("menu.engine.manifest_reader").find_entry_by_path
local DEFAULTS = { correct = "off", correct_send = true, grammar = true, completion = false, learn = true, learn_times = 2,
	learn_next = true, words_bold = "normal", words_mild = false, languages = { "fr" }, disabled_apps = {} }

--- The defaults with some settings replaced.
function M.settings_with(changes)
	local settings = {}
	for name, value in pairs(DEFAULTS) do settings[name] = value end
	for name, value in pairs(changes) do settings[name] = value end
	return settings
end

--- The constants the double of the TOML codec reads: the text, and what the word engine asks of them.
function M.decoded(text)
	return { decoded = text,
		ledger = { correction_section = "dictionary", completion_section = "dictionary_completion" },
		completion = { min_prefix_length = 3, min_extra_letters = 2 } }
end

--- The clock the layer is given: its timers wait to be fired, and what it asks is recorded.
local function clock_of(world)
	local calls = world.calls
	return {
		after = function(delay, fn)
			local handle = { delay = delay, fire = fn }
			world.timers[#world.timers + 1] = handle
			return handle, world.armed
		end,
		cancel = function(...) record(calls, "cancel", ...); return true end,
		now_ns = function() return STARTED_NS end,
		elapsed_ms = function(started) record(calls, "elapsed_ms", started); return 12.4 end,
	}
end

--- Builds a private copy of the layer, its ports and what they record.
--- @return table layer, table world
local function new_layer()
	local logger, lines = Recorder.logger()
	local world = {
		lines = lines, calls = {}, timers = {}, armed = true, constants = "constants text", watcher_absent = false,
		front = { true, "com.example.Notes", "Notes" }, typed = { "en" }, defaults = {},
	}
	for key, value in pairs(DEFAULTS) do world.defaults[key] = value end
	local calls = world.calls
	world.engine = {
		charset = letters(),
		correct = function(self, ...)
			helpers.assert_true(self == world.engine, "the shared engine is the receiver")
			record(calls, "correct", ...)
			if (...) == "tres" then return CORRECTION end
			return nil, "no_candidate"
		end,
		complete = function(self, ...)
			helpers.assert_true(self == world.engine, "the shared engine is the receiver")
			record(calls, "complete", ...)
			if (...) == "pourq" then return COMPLETION end
			return nil, "too_short"
		end,
	}
	world.deps = {
		data_dir = DATA_DIR,
		read_file = function(...) record(calls, "read_file", ...); return world.constants end,
		clock = clock_of(world),
		start_words = function() return require("tests.lua.dictionary.words_double").silent() end,
		learnable = function() return world.learnable == true end,
		front = {
			read = function()
				if world.front_error then error(world.front_error, 0) end
				return table.unpack(world.front, 1, 3)
			end,
			watch = function(callback)
				if world.watcher_absent then return nil end
				world.activate = callback
				world.watcher = { stop = function(self) record(calls, "stop", self) end }
				return world.watcher
			end,
		},
	}
	local layer = Recorder.with_modules({
		[LAYER] = false,
		["dictionary.engine.dictionary_settings"] = false,
		["core.logger.engine.logger"] = logger,
		["dictionary.engine"] = {
			available_languages = function(...) record(calls, "available_languages", ...); return { "en", "fr" } end,
			new = function(...)
				record(calls, "new", ...)
				if world.engine_error then error(world.engine_error, 0) end
				return world.engine
			end,
			excluded_app_matcher = function(...)
				record(calls, "excluded_app_matcher", ...)
				if world.matcher_error then error(world.matcher_error, 0) end
				return function(name) return name == "Terminal" end
			end,
			active_languages = function(...) record(calls, "active_languages", ...); return { source = "active" } end,
		},
		["core.text.engine.toml_codec.codec"] = { decode = function(text) return M.decoded(text) end },
		["hotstrings.engine.language_conflicts"] = {
			languages_for = function(...) record(calls, "languages_for", ...); return world.typed, true end,
		},
		["hotstrings.engine.expander.language_filter"] = { settings = function() return { source = "filter" } end },
		["menu.engine.manifest_reader"] = {
			default_for = function(path) return world.defaults[path:match("^hotstrings%.dictionary%.([%w_]+)$")] end,
			find_entry_by_path = find_entry_by_path,
		},
	}, function() return require(LAYER) end)
	return layer, world
end

--- The recorded calls of one name, without that name.
local function calls_of(world, name)
	local found = {}
	for _, call in ipairs(world.calls) do
		if call[1] == name then found[#found + 1] = table.pack(table.unpack(call, 2, call.n)) end
	end
	return found
end

--- Forgets what was recorded so far.
local function forget(world)
	Recorder.take(world.calls)
	Recorder.take(world.lines)
end

--- A layer that is initialised and ready, with its settings published and nothing recorded.
local function prepared(settings, adjust)
	local layer, world = new_layer()
	if adjust then adjust(world) end
	layer.init(world.deps)
	layer.configure(settings or { correct = "auto", completion = true })
	layer.mark_ready()
	forget(world)
	return layer, world
end

--- A layer whose dictionaries are loaded, with nothing recorded.
local function loaded(settings, adjust)
	local layer, world = prepared(settings, adjust)
	Recorder.take(world.timers)[1].fire()
	helpers.assert_eq(layer.is_loaded(), true, "the fixture's layer must be loaded")
	forget(world)
	return layer, world
end

local RELEASED = "info dictionary.layer Dictionaries released: autocorrection and completion are off."

M.DATA_DIR = DATA_DIR
M.STARTED_NS = STARTED_NS
M.DEFAULTS = DEFAULTS
M.RELEASED = RELEASED
M.record = record
M.results = results
M.letters = letters
M.new_layer = new_layer
M.calls_of = calls_of
M.forget = forget
M.prepared = prepared
M.loaded = loaded

return M
