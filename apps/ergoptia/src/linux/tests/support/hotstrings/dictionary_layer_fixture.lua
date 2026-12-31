--- tests/support/hotstrings/dictionary_layer_fixture.lua

--- ==============================================================================
--- MODULE: Dictionary Layer Fixture (Linux)
--- DESCRIPTION:
--- The recording ports, the scripted word engine and the started layers the
--- exact-decision suites of the Linux dictionary layer share.
--- ==============================================================================

local M = {}

local helpers = require("tests.helpers")
local Recorder = require("tests.lua.dictionary.recorder")

local LAYER = "dictionary.engine.dictionary_layer"
local LAST_WORD = "dictionary.engine.last_word"
local LOGGER = "core.logger.engine.shim"
-- Loaded anew: it writes the layer's lines with the logger it was loaded with.
local LOCAL_OFFER = "hotstrings.engine.expander.local_offer"
local FILE_SYSTEM = "core.fs.adapters.file_system"
-- Loaded now with the runner's own logger, so no dependency keeps a case's.
require(LAYER)
local EvdevCodes = require("platform.input.evdev_codes")
local FileSystem = require(FILE_SYSTEM)
local TAB = EvdevCodes.KEY_TAB
local DATA_DIR = require("core.fs.engine.paths").shared("dictionary/data")

--- What the scripted word engine answers: a slip by the word that ends the text, a completion by the word typed.
local SLIPS = { tres = { text = "très", kind = "accent" } }
local COMPLETIONS = { bonj = "bonjour", bonjo = "bonjour", evene = "événement" }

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

--- The correction of a text: the one a case wrote for the whole of it, else that of the slip it ends with.
local function correction_of(words, before)
	local slip = before:match("[^ ,]*$")
	local made = words.slips[slip]
	return words.corrections[before]
		or made and { text = made.text, erase = utf8.len(slip), kind = made.kind, word = slip } or nil
end

--- The word engine shared with the phones, silent until a case makes it ready (state.words).
local function words_over(state)
	return {
		is_ready = function() return state.words.ready end,
		follow = function(...) record(state.words.calls, "follow", ...) end,
		release = function() record(state.words.calls, "release") end,
		refresh_keys = function() record(state.words.calls, "refresh_keys") end,
		correct = function(...) record(state.words.calls, "correct", ...); return correction_of(state.words, (...)) end,
		-- Apart from what it is asked: each key is told, whatever is offered.
		typed = function() state.words.keys = (state.words.keys or 0) + 1 end,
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
			excluded_app_matcher = function(...)
				record(calls, "excluded_app_matcher", ...)
				return function(app) return app == "kitty" or app == "code" end
			end,
		},
		decode_toml = function(text) state.decoded = text; return state.constants end,
		settings = {
			current = function() return state.settings end,
			refresh = function() record(calls, "refresh"); return state.refresh_ok end,
		},
		typed_language_lists = function() return state.typed_lists end,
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
		calls = {},
		constants = { source = "constants",
			ledger = { category = "ledger_category", correction_section = "ledger_section",
				completion_section = "completion_section", accept_label_key = "key.accept" } },
		words = { ready = false, calls = {}, slips = SLIPS, corrections = {}, endings = COMPLETIONS, offers = {}, following = {} },
		settings = { correct = "auto", correct_send = true, grammar = true, completion = true, learn = true, learn_times = 2,
			learn_next = true, words_bold = "normal", words_mild = false, languages = { "fr" }, disabled_apps = {} },
		typed_lists = {}, ai = false, blocked = false, buffer = "", at_boundary = true, caret_steps = 7,
		owner = { field = "owned" }, delivery = { ok = true }, refresh_ok = true,
	}
	return state
end

--- Loads a private copy of the layer that logs into state.lines and reads the
--- disk through state.read_file, recorded in state.reads.
local function new_layer(state)
	local logger, lines = Recorder.logger()
	state.lines = lines
	state.reads = {}
	state.read_file = function(...) record(state.reads, ...); return FileSystem.read(...) end
	local files = { read = state.read_file }
	return Recorder.with_modules({ [LOGGER] = logger, [FILE_SYSTEM] = files, [LAST_WORD] = false, [LOCAL_OFFER] = false }, function()
		return helpers.fresh_module(LAYER)
	end)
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

--- A layer whose words are here, with nothing recorded yet.
local function ready(adjust)
	local layer, state = initialised(adjust)
	layer.apply_settings("test")
	state.words.ready = true
	helpers.assert_eq(layer.is_ready(), true, "the fixture's layer must answer")
	Recorder.take(state.calls)
	Recorder.take(state.lines)
	Recorder.take(state.words.calls)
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
M.initialised = initialised
M.ready = ready
M.calls_of = calls_of
M.is_end = is_end
M.finished = finished
M.typing = typing
M.results = results
M.press = press

return M
