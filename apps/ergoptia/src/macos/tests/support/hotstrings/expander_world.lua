--- tests/support/hotstrings/expander_world.lua

--- ==============================================================================
--- MODULE: Expander World
--- DESCRIPTION:
--- The real state, registry and expander over a recording desktop: synthetic
--- output, terminal serializer, end-character replay, statistics, AI bridge and
--- language filter, each of which a case can script to refuse.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

M.STAR = "\u{2605}"

--- A synthetic-output double: every call succeeds unless `w.fail` scripts it.
local function synthetic(w)
	local function note(name, value) w.calls[#w.calls + 1] = name return value end
	return {
		begin = function() return { batches = {} } end,
		with_transaction = function(_, fn) if w.fail.emit then error("emit refused") end return fn() end,
		cancel = function() return note("cancel", true) end,
		seal = function() return note("seal", not w.fail.seal) end,
		on_complete = function() return true end,
		abort_callback = function() return true end,
		is_collecting_callback = function() return true end,
		emit_key_strokes = function() return true end,
		prepare_collected_paced = function() return {} end,
		paced_settlement_budget = function() return w.fail.budget and "none" or 1 end,
		authorize_collected_paced = function() return not w.fail.authorize_paced end,
		commit_collected_paced = function() note("commit paced") end,
	}
end

local function replay(w)
	return {
		prepare = function() return {} end,
		cancel_prepared = function() w.calls[#w.calls + 1] = "cancel replay" end,
		authorize_prepared = function() return not w.fail.authorize_replay end,
		commit_prepared = function() end,
		cancel_pending = function() end,
		init = function() return true end,
	}
end

local function statistics(w)
	local function record(kind) return function(...) w.metrics[#w.metrics + 1] = { kind, ... } end end
	return { notify_synthetic = record("synthetic"), log_hotstring = record("hotstring"),
		log_private_hotstring = record("private"), set_buffer = function() end }
end

local function doubles(w)
	local logger = helpers.make_logger_stub()
	logger.error = function(_, message, ...) w.errors[#w.errors + 1] = string.format(message, ...) end
	return {
		["core.logger.engine.logger"] = logger,
		["platform.input.synthetic_input"] = synthetic(w),
		["platform.input.text_sender"] = { eraseChars = function(count) w.erased[#w.erased + 1] = count return true end },
		["core.ui.adapters.tooltip_renderer"] = { hide = function() w.hidden = w.hidden + 1 end },
		["hotstrings.engine.expander.terminator_replay"] = replay(w),
		["ai.engine.prediction.app_filter"] = { inline_completion_length = function() return 0 end },
		["metrics.engine"] = statistics(w),
		["hotstrings.engine.expander.language_filter"] = setmetatable({
			runs = function() return true end, silences = function() return false end,
			blocks = function() return false end,
			note_fired = function(m) w.noted = m.source_trigger end,
		}, { __index = function() return function() return false end end }),
	}
end

--- Replaces the keymap output helpers on the loaded module.
local function script_output(w)
	local Utils = require("hotstrings.engine.expander.utils")
	Utils.emit_text = function(text)
		w.typed[#w.typed + 1] = text
		return require("core.text.engine.utils").utf8_len(text), text, text, 0
	end
	Utils.emit_tokens = function()
		w.tokens = w.tokens + 1
		return 1, "", "", 0
	end
	Utils.window_mode_admits = function() return false end
end

--- Builds a world and runs `body(world)`.
--- @param options table|nil { no_metrics = boolean, modules = { name = double } }
--- @param body function
function M.with(options, body)
	options = options or {}
	local w = { calls = {}, errors = {}, erased = {}, typed = {}, metrics = {}, hidden = 0, tokens = 0, fail = {} }
	local set = doubles(w)
	for name, module in pairs(options.modules or {}) do set[name] = module end
	local names = { "hotstrings.engine.expander.expander", "hotstrings.engine.expander.registry",
		"hotstrings.engine.expander.registry_groups", "hotstrings.engine.expander.utils",
		"hotstrings.engine.expander.registry_index",
		"hotstrings.engine.expander.state", "hotstrings.engine.template.runtime" }
	for name in pairs(set) do names[#names + 1] = name end
	helpers.with_fresh_modules(names, function()
		for name, module in pairs(set) do package.loaded[name] = module end
		if options.no_metrics then
			package.loaded["metrics.engine"] = nil
			package.preload["metrics.engine"] = function() error("no statistics") end
		end
		local State = require("hotstrings.engine.expander.state")
		local Registry = require("hotstrings.engine.expander.registry")
		script_output(w)
		local Expander = require("hotstrings.engine.expander.expander")
		package.preload["metrics.engine"] = nil
		local state = State.new({ trigger_char = M.STAR, expansion_delay = 0.4 }, {})
		Registry.init(state)
		w.llm = { update_preview = function() end, get_llm_enabled = function() return false end,
			mark_private_context = function() end, start_timer = function() end }
		assert(Expander.init(state, Registry, w.llm) == true)
		state.start_is_word_boundary = true
		state.CASCADE_MAX_ARROWS = 3
		w.state, w.registry, w.expander = state, Registry, Expander
		--- Registers a mapping; `options.group` names its group.
		function w.add(trigger, output, flags)
			flags = flags or {}
			state.current_group = flags.group or ("g " .. trigger)
			flags.group = nil
			Registry.add(trigger, output, flags)
			Registry.sort_mappings()
		end
		--- Types characters through the arbitration, the key appended first.
		function w.type(text, is_ignored)
			local fired
			for ch in text:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
				state.buffer = state.buffer .. ch
				fired = Expander.expand_typed(ch, 1, is_ignored == true)
			end
			return fired
		end
		body(w)
	end)
end

return M
