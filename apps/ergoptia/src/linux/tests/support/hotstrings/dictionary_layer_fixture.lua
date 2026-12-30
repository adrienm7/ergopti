--- tests/support/hotstrings/dictionary_layer_fixture.lua

--- ==============================================================================
--- MODULE: Dictionary Layer Fixture (Linux)
--- DESCRIPTION:
--- The recording ports, the scripted shared engine and the loaded layers the
--- exact-decision suites of the Linux dictionary layer share.
--- ==============================================================================

local M = {}

local helpers = require("tests.helpers")
local Recorder = require("tests.lua.dictionary.recorder")

local LAYER = "dictionary.engine.dictionary_layer"
local LAST_WORD = "dictionary.engine.last_word"
local LOGGER = "core.logger.engine.shim"
local MONOTONIC = "core.logger.engine.monotonic"
local FILE_SYSTEM = "core.fs.adapters.file_system"
-- Loaded now with the runner's own logger, so no dependency keeps a case's.
require(LAYER)
local EvdevCodes = require("platform.input.evdev_codes")
local FileSystem = require(FILE_SYSTEM)
local TAB = EvdevCodes.KEY_TAB
local DATA_DIR = require("core.fs.engine.paths").shared("dictionary/data")

-- The clock before and after a load: 250 ms apart.
local LOAD_START_MS, LOAD_END_MS = 1000, 1250

--- The engine answers of the double, by typed word.
local CORRECTIONS = {
	tres = { output = "très", erase = 4, kind = "accent", language = "fr", category = "ledger_category", section = "ledger_section" },
}
local COMPLETIONS = {
	bonj = { output = "bonjour", erase = 4, suffix = "our", language = "fr", category = "ledger_category", accept_label_key = "key.accept" },
	bonjo = { output = "bonjour", erase = 5, suffix = "ur", language = "fr", category = "ledger_category", accept_label_key = "key.accept" },
	evene = { output = "événement", erase = 5, language = "fr", category = "ledger_category", accept_label_key = "key.accept" },
}

--- Records a call and its exact arguments.
local function record(calls, ...)
	calls[#calls + 1] = { n = select("#", ...), ... }
end

--- The hotstring engine, which records what the layer changes of it.
local function engine_over(state)
	local calls = state.calls
	return {
		apply_expansion = function(self, result)
			helpers.assert_true(self == state.ports.engine, "the hotstring engine is the receiver")
			record(calls, "apply_expansion", result)
		end,
		reset = function(self, ...)
			helpers.assert_true(self == state.ports.engine, "the hotstring engine is the receiver")
			record(calls, "reset", ...)
		end,
		current_buffer = function() return state.buffer end,
		buffer_starts_at_word_boundary = function() return state.at_boundary end,
		restore = function(self, ...)
			helpers.assert_true(self == state.ports.engine, "the hotstring engine is the receiver")
			record(calls, "restore", ...)
		end,
	}
end

--- The word engine shared with the phones, silent until a case makes it ready (state.words).
local function words_over(state)
	return {
		is_ready = function() return state.words.ready end,
		follow = function(...) record(state.words.calls, "follow", ...) end,
		release = function() record(state.words.calls, "release") end,
		refresh_keys = function() record(state.words.calls, "refresh_keys") end,
		correct = function(...) record(state.words.calls, "correct", ...); return state.words.corrections[(...)] end,
		best_ending = function(...) record(state.words.calls, "best_ending", ...); return state.words.endings[(...)] end,
		offer = function(...) record(state.words.calls, "offer", ...); return state.words.offers[(...)] end,
		next_word = function(...) record(state.words.calls, "next_word", ...); return state.words.following[(...)] end,
		configure = function(...) record(state.words.calls, "configure", ...) end,
		erased = function(...) record(state.words.calls, "erased", ...) end,
		learn = function(...) record(state.words.calls, "learn", ...); return true end,
		keep = function(...) record(state.words.calls, "keep", ...) end,
	}
end

--- Ports that record what the layer asks of them.
--- @param state table Mutable answers, see new_state().
--- @return table ports
local function ports_over(state)
	local calls = state.calls
	local ports = {
		data_dir = DATA_DIR,
		dictionary = {
			available_languages = function(...) record(calls, "available_languages", ...); return state.available end,
			excluded_app_matcher = function(...)
				record(calls, "excluded_app_matcher", ...)
				return function(app) return app == "kitty" or app == "code" end
			end,
			active_languages = function(...) record(calls, "active_languages", ...); return state.active end,
			new = function(opts)
				record(calls, "new", opts)
				if state.load_error then error(state.load_error, 0) end
				return state.engine
			end,
		},
		decode_toml = function(text) state.decoded = text; return state.constants end,
		settings = {
			current = function() return state.settings end,
			refresh = function() record(calls, "refresh"); return state.refresh_ok end,
		},
		typed_languages = function(...) record(calls, "typed_languages", ...); return state.typed end,
		typed_language_lists = function() return state.typed_lists end,
		defer = function(fn) state.deferred[#state.deferred + 1] = fn end,
		overlay = {
			show = function(candidates, meta)
				record(calls, "show", candidates, meta)
				if state.show_refused then return false end
				state.shown = candidates
				return true
			end,
			shows = function(candidates) return state.shown ~= nil and rawequal(state.shown, candidates) end,
			is_showing = function() return state.shown ~= nil end,
			hide = function() record(calls, "hide"); state.shown = nil; return true end,
		},
		prediction = { has_suggestions = function() return state.ai end },
		translate = function(key) return "<" .. key .. ">" end,
		capture_text_owner = function() record(calls, "capture_text_owner"); return state.owner end,
		blocks_text = function() return state.blocked end,
		inject = function(...)
			record(calls, "inject", ...)
			if state.inject_error ~= nil then error(state.inject_error, 0) end
			return state.delivery
		end,
		record_completion = function(...) record(calls, "record_completion", ...) end,
		engine = engine_over(state),
		caret_steps = function(...) record(calls, "caret_steps", ...); return state.caret_steps end,
		dry_run = false,
		words = words_over(state),
	}
	state.ports = ports
	return ports
end

--- The answers of a healthy daemon that corrects and completes.
local function new_state()
	local state = {
		calls = {}, deferred = {}, available = { "en", "fr" },
		constants = { source = "constants",
			ledger = { category = "ledger_category", correction_section = "ledger_section",
				completion_section = "completion_section", accept_label_key = "key.accept" } },
		words = { ready = false, calls = {}, corrections = {}, endings = {}, offers = {}, following = {} },
		settings = { correct = "auto", correct_send = true, grammar = true, completion = true, learn = true, learn_times = 2,
			learn_next = true, words_bold = "normal", words_mild = false, languages = { "fr" }, disabled_apps = {} },
		typed = { "en" }, typed_lists = {}, active = { source = "active" }, ai = false, blocked = false,
		buffer = "", at_boundary = true, caret_steps = 7,
		owner = { field = "owned" }, delivery = { ok = true }, refresh_ok = true,
	}
	state.engine = {
		correct = function(self, ...)
			helpers.assert_true(self == state.engine, "the shared engine is the receiver")
			record(state.calls, "correct", ...)
			local answer = CORRECTIONS[(...)]
			if answer then return answer end
			return nil, "no_candidate"
		end,
		complete = function(self, ...)
			helpers.assert_true(self == state.engine, "the shared engine is the receiver")
			record(state.calls, "complete", ...)
			local answer = COMPLETIONS[(...)]
			if answer then return answer end
			return nil, "too_short"
		end,
	}
	return state
end

--- Loads a private copy of the layer that logs into state.lines and reads the
--- disk through state.read_file, recorded in state.reads.
local function new_layer(state)
	local logger, lines = Recorder.logger()
	state.lines = lines
	local readings = { LOAD_START_MS, LOAD_END_MS }
	local clock = { now_ms = function() return table.remove(readings, 1) or LOAD_END_MS end }
	state.reads = {}
	state.read_file = function(...) record(state.reads, ...); return FileSystem.read(...) end
	local files = { read = state.read_file }
	return Recorder.with_modules({ [LOGGER] = logger, [MONOTONIC] = clock, [FILE_SYSTEM] = files,
		[LAST_WORD] = false }, function()
		return helpers.fresh_module(LAYER)
	end)
end

--- Runs the loop turns queued so far.
local function run_turns(state)
	for _, fn in ipairs(Recorder.take(state.deferred)) do fn() end
end

--- An initialised layer with nothing recorded yet.
--- @param adjust function|nil adjust(state, ports) before init.
local function initialised(adjust)
	local state = new_state()
	local layer = new_layer(state)
	local ports = ports_over(state)
	if adjust then adjust(state, ports) end
	layer.init(ports)
	Recorder.take(state.calls)
	Recorder.take(state.lines)
	return layer, state
end

--- A layer whose dictionaries are loaded, with nothing recorded yet.
local function ready(adjust)
	local layer, state = initialised(adjust)
	layer.apply_settings("test")
	run_turns(state)
	helpers.assert_eq(layer.is_ready(), true, "the fixture's layer must be loaded")
	Recorder.take(state.calls)
	Recorder.take(state.lines)
	return layer, state
end

--- The recorded calls of one name, without that name.
local function calls_of(state, name)
	local found = {}
	for _, call in ipairs(state.calls) do
		if call[1] == name then
			local arguments = { n = call.n - 1 }
			for index = 2, call.n do arguments[index - 1] = call[index] end
			found[#found + 1] = arguments
		end
	end
	return found
end

local function is_end(ch) return ch == " " or ch == "," or ch == "'" or ch == "’" or ch == "\n" end

--- A context: the defaults, then the given fields; `app = false` means no application.
local function with_fields(ctx, fields)
	for key, value in pairs(fields or {}) do ctx[key] = value end
	if ctx.app_id == false then ctx.app_id = nil end
	return ctx
end

--- The daemon's question after an end character.
local function finished(buffer, fields)
	return with_fields({ buffer = buffer, at_boundary = true, terminator = " ", app_id = "gedit",
		is_terminator = is_end, preview_showing = false, blocked = false }, fields)
end

--- The daemon's question after a letter.
local function typing(buffer, fields)
	return with_fields({ expanded = false, is_terminator = false, buffer = buffer, at_boundary = true,
		app_id = "gedit", is_terminator_char = is_end, preview_showing = false, blocked = false }, fields)
end

--- The results of a call as one list, so a missing or an extra one shows.
local function results(...)
	return { n = select("#", ...), ... }
end

local function press(mods, code)
	return { code = code or TAB, mods = mods }
end

M.DATA_DIR = DATA_DIR
M.TAB = TAB
M.record = record
M.new_state = new_state
M.ports_over = ports_over
M.new_layer = new_layer
M.run_turns = run_turns
M.initialised = initialised
M.ready = ready
M.calls_of = calls_of
M.is_end = is_end
M.finished = finished
M.typing = typing
M.results = results
M.press = press

return M
