--- tests/support/hotstrings/worlds/expander_ledger_world.lua

--- ==============================================================================
--- MODULE: Expander Ledger World
--- DESCRIPTION:
--- The expander world with a desktop that writes down everything it is asked:
--- the output transaction step by step, every log line, what the preview, the
--- AI bridge, the statistics, CapsWord and the typography layer are told.
---
--- FEATURES & RATIONALE:
--- 1. `w.fail[name]` makes one step refuse; `w.boom[name]` makes it raise.
--- 2. `w.asked[name]` holds the arguments of each call of that step, in order.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.expander_world")

local M = {}

M.STAR = World.STAR

--- A function that records its call under `name`, then answers or refuses.
local function step(w, name, answer, refusal)
	return function(...)
		local list = w.asked[name] or {}
		w.asked[name] = list
		list[#list + 1] = table.pack(...)
		w.order[#w.order + 1] = name
		if w.boom[name] then error(name .. " raised") end
		if w.fail[name] then return refusal end
		if type(answer) == "function" then return answer(...) end
		return answer
	end
end

local function synthetic(w)
	local double = {
		begin = step(w, "begin", function() return { batches = {} } end),
		with_transaction = function(_, fn) return fn() end,
		on_complete = step(w, "on_complete", true),
		is_collecting_callback = function() return w.collecting end,
		enter_paced_collection = step(w, "enter", function() w.collecting = true return {} end),
		leave_paced_collection = step(w, "leave", true, false),
		abort_callback = step(w, "abort", true),
		cancel = step(w, "cancel", true),
		seal = step(w, "seal", true, false),
		emit_key_strokes = step(w, "keys", true, false),
		prepare_collected_paced = step(w, "prepare_paced", function() return {} end),
		paced_settlement_budget = step(w, "budget", 7),
		authorize_collected_paced = step(w, "authorize_paced", true, false),
		commit_collected_paced = step(w, "commit_paced", true),
	}
	return double
end

local function logger(w)
	local stub = helpers.make_logger_stub()
	for _, level in ipairs({ "trace", "debug", "info", "done", "start", "success", "warn", "error" }) do
		stub[level] = function(_, message, ...)
			local line = string.format(message, ...)
			w.lines[#w.lines + 1] = level .. " " .. line
			if level == "error" then w.errors[#w.errors + 1] = line end
		end
	end
	return stub
end

--- The doubles that replace or extend the expander world's own.
local function modules(w)
	return {
		["core.logger.engine.logger"] = logger(w),
		["platform.input.synthetic_input"] = synthetic(w),
		["platform.input.text_sender"] = {
			eraseChars = step(w, "erase", true, false),
			terminalInputTarget = function()
				if w.boom.target then error("no front application") end
				return w.terminal, w.pace
			end,
			focusedAppIdentity = function() return "app", "App" end,
		},
		["hotstrings.engine.expander.terminator_replay"] = {
			init = function() return true end,
			prepare = step(w, "prepare_replay", function() return {} end),
			authorize_prepared = step(w, "authorize_replay", true, false),
			commit_prepared = step(w, "commit_replay", true),
			cancel_prepared = step(w, "cancel_replay", true),
		},
		["core.ui.adapters.tooltip_renderer"] = { hide = step(w, "hide", true) },
		["ai.engine.prediction.app_filter"] = { inline_completion_length = function() return w.selected end },
		["ai.engine.api.context"] = { reset = step(w, "context_reset"), replace_tail = step(w, "replace_tail") },
		["keyboard.engine.capsword_output"] = { report = step(w, "capsword") },
		["hotstrings.engine.dynamic.typography.layer"] = {
			hold = step(w, "hold"), undone = step(w, "undone"), forget = step(w, "layer_forget"),
		},
		["metrics.engine.perf.hotpath_profiler"] = {
			trace = step(w, "perf_start", 1), done = step(w, "perf_done"),
		},
		["metrics.engine"] = {
			notify_synthetic = step(w, "notify"), set_buffer = step(w, "set_buffer"),
			log_hotstring = step(w, "log_hotstring"), log_private_hotstring = step(w, "log_private"),
		},
	}
end

--- Builds a world and runs `body(world)`.
--- @param body function
--- @param options table|nil { no_metrics = boolean }
function M.with(body, options)
	local w = { fail = {}, boom = {}, asked = {}, order = {}, lines = {}, errors = {}, selected = 0,
		collecting = true }
	World.with({ modules = modules(w), no_metrics = options and options.no_metrics }, function(base)
		-- The base world's lists stay: it fills `typed` as the output is emitted.
		w.typed, w.state, w.registry, w.expander = base.typed, base.state, base.registry, base.expander
		w.add, w.type, w.llm = base.add, base.type, base.llm
		w.llm.update_preview = step(w, "preview")
		w.llm.mark_private_context = step(w, "mark_private")
		w.llm.get_llm_enabled = function() return w.llm_on == true end
		w.llm.start_timer = step(w, "llm_timer")
		body(w)
	end)
end

--- One replacement asked outside the keyboard.
--- @param w table
--- @param o table|nil { deletes, emit, buffer, final, ignored, source, variant, private, terminator, terminal }
--- @return any accepted
--- @return any transaction
function M.replace(w, o)
	o = o or {}
	return w.expander.perform_text_replacement(o.deletes or 1,
		o.emit or function() return 1, "x", "x", 0 end,
		o.buffer, o.final == true, o.ignored == true, o.source, o.variant, o.private,
		o.terminator, o.terminal)
end

--- Registers `entries` ({ trigger, output, flags }), leaving the flag tables intact.
function M.add_all(w, entries)
	for _, e in ipairs(entries) do
		local flags = {}
		for name, value in pairs(e[3] or {}) do flags[name] = value end
		w.add(e[1], e[2], flags)
	end
end

--- The entry registered for a trigger as written.
function M.entry(w, trigger)
	for _, mapping in ipairs(w.state.mappings) do
		if mapping.trigger == trigger then return mapping end
	end
	error("no entry for " .. trigger)
end

--- Refuses the first sealed output only.
function M.refuse_first_seal(w)
	local refused = false
	w.fail = setmetatable({}, { __index = function(_, name)
		if name ~= "seal" or refused then return nil end
		refused = true
		return true
	end })
end

--- Runs `body` while the action runner only collects the actions in `ran`.
function M.with_actions(body)
	local ran = {}
	local previous = package.loaded["hotstrings.engine.action_runner"]
	package.loaded["hotstrings.engine.action_runner"] = { run = function(fields) ran[#ran + 1] = fields.action end }
	local ok, problem = pcall(body, ran)
	package.loaded["hotstrings.engine.action_runner"] = previous
	if not ok then error(problem, 0) end
end

--- How often a step was asked.
function M.count(w, name)
	return #(w.asked[name] or {})
end

--- The first error logged, or an empty string.
function M.first_error(w)
	return w.errors[1] or ""
end

return M
