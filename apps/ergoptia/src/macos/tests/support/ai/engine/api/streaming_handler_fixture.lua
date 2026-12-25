--- tests/support/ai/engine/api/streaming_handler_fixture.lua

--- ==============================================================================
--- MODULE: Streaming Handler Boundary Fixture
--- DESCRIPTION:
--- Runs the real streaming handler, its real thinking filter and its real tooltip
--- port over recording neighbours: tooltip, keystats, AI core, parser and logger.
--- Every neighbour records its exact arguments and accepts one hook, so a scenario
--- can supersede the request inside any boundary the handler crosses.
--- ==============================================================================

local helpers = require("tests.helpers")
local SharedParser = require("ai.engine.api.parser_core")

local M = {}

local OWNED = {
	"ai.engine.api.parser", "ai.engine.api.streaming_handler", "ai.adapters.prediction_tooltip_port",
	"platform.focus.application_notifier", "core.logger.engine.logger",
}

-- The positional contract of tooltip.show_predictions, in order.
local VIEW_FIELDS = {
	"predictions", "current_index", "enabled", "info_bar", "shortcut_modifier", "indent",
	"navigation_modifiers", "background_color", "loading_text", "reserved_count", "session_id", "commit_guard",
}

--- Builds a recording logger: every line is kept as { level, tag, text }.
--- @param logs table Receives the rendered lines.
--- @return table logger
function M.recording_logger(logs)
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "debug", "info", "start", "success", "warn", "error" }) do
		logger[level] = function(tag, message, ...)
			logs[#logs + 1] = { level = level, tag = tag, text = string.format(message, ...) }
		end
	end
	return logger
end

--- Counts the recorded lines of one level holding one text.
--- @param logs table Recorded lines.
--- @param level string Logger variant.
--- @param text string Plain text the line must contain.
--- @return number count
function M.count_logs(logs, level, text)
	local count = 0
	for _, line in ipairs(logs) do
		if line.level == level and line.text:find(text, 1, true) then count = count + 1 end
	end
	return count
end

--- Builds a finished prediction.
--- @param text string Text the prediction types.
--- @param fields table|nil Extra or overriding fields.
--- @return table prediction
function M.prediction(text, fields)
	local result = { to_type = text, deletes = 0, chunks = { { type = "insert", text = text } }, nw = "" }
	for key, value in pairs(fields or {}) do result[key] = value end
	return result
end

--- Lists the text each prediction types, in order.
--- @param predictions table Predictions.
--- @return string joined Texts separated by "|".
function M.texts(predictions)
	local texts = {}
	for index, prediction in ipairs(predictions) do texts[index] = tostring(prediction.to_type) end
	return table.concat(texts, "|")
end

--- Replaces the handler's module neighbours and loads the real handler over them.
--- @param f table Fixture being built.
--- @param boundary function Runs the hook of a crossed boundary.
local function load_handler(f, boundary)
	package.loaded["core.logger.engine.logger"] = M.recording_logger(f.logs)
	package.loaded["ai.engine.api.parser"] = {
		new_thinking_filter = SharedParser.new_thinking_filter,
		process_prediction = function(buffer, tail, block)
			f.parsed[#f.parsed + 1] = { buffer = buffer, tail = tail, block = block }
			return boundary("parse", { to_type = " " .. block, deletes = 3, rewrite = "span", nw = block }, block)
		end,
	}
	package.loaded["platform.focus.application_notifier"] = {
		new = function(callback_fn, attributes)
			return { send = function()
				f.notifications[#f.notifications + 1] = { callback = callback_fn, attributes = attributes }
				return boundary("notify", nil)
			end }
		end,
	}
	f.handler = helpers.load_with_stubs("ai.engine.api.streaming_handler", {
		application = { frontmostApplication = function()
			return boundary("frontmost", { title = function() return "FixtureApp" end })
		end },
		timer = { secondsSinceEpoch = function() return f.epoch end },
	})
end

--- Builds the dependencies init() receives: tooltip, AI core and keystats.
--- @param f table Fixture being built.
--- @param boundary function Runs the hook of a crossed boundary.
local function build_neighbours(f, boundary)
	f.tooltip = {
		show_predictions = function(...)
			local view, args = {}, table.pack(...)
			for index, name in ipairs(VIEW_FIELDS) do view[name] = args[index] end
			f.shows[#f.shows + 1] = view
			return boundary("show", true, view)
		end,
		show_loading = function(...)
			f.loadings[#f.loadings + 1] = table.pack(...)
			return boundary("loading", true)
		end,
		hide = function(session_id, guard)
			f.hides[#f.hides + 1] = { session_id = session_id, guard = guard }
			return boundary("hide", true)
		end,
		get_current_index = function() return f.index end,
		make_diff_styled = function(chunks, nw)
			f.diffs[#f.diffs + 1] = { chunks = chunks, nw = nw }
			return boundary("diff", true, chunks, nw)
		end,
		tint = function(name) f.tints[#f.tints + 1] = name; return "tint:" .. name end,
		mark_chain_complete = function() f.marks = f.marks + 1; return boundary("mark", true) end,
	}
	f.core = {
		get_active_profile = function() return boundary("profile", { label = "Active profile" }) end,
		get_current_model = function() return "current-model" end,
		get_backend = function() return boundary("backend", f.backend) end,
	}
	f.keystats = {
		log_llm = function(...)
			f.raw_logs[#f.raw_logs + 1] = table.pack(...)
			return boundary("log_llm", nil)
		end,
		log_llm_suggested = function(...)
			f.suggested[#f.suggested + 1] = table.pack(...)
			return boundary("suggested", nil)
		end,
	}
end

--- Builds the request context handed to build_callbacks().
--- @param f table Fixture being built.
--- @param boundary function Runs the hook of a crossed boundary.
--- @param opts table Context overrides.
local function build_context(f, boundary, opts)
	f.pending, f.visible = { value = {} }, { value = false }
	f.context = {
		buffer = "typed buffer", tail = "typed tail", my_fetch_id = 7,
		get_fetch_id = function() return f.live_id end,
		is_streaming_enabled = true, is_streaming_multi_enabled = true, num_predictions = 3,
		show_info_bar = true, streaming_info_bar = "streaming bar", prediction_indent = 4,
		validation_mods = { "cmd", "shift" }, navigation_mods = { "alt" },
		model_to_use = "asked-model", llm_display_name = "Display model", profile_name = "Named profile",
		build_info_bar_text = function(...)
			f.info_bars[#f.info_bars + 1] = table.pack(...)
			return "final bar"
		end,
		resolve_backend_label = function() return "Backend label" end,
		is_noise_pred = function(text, prediction)
			f.noise[#f.noise + 1] = { text = text, prediction = prediction }
			return boundary("noise", false, text)
		end,
		reset_llm_dismiss_timer = function() f.resets = f.resets + 1; return boundary("reset", true) end,
		pending_predictions_ref = f.pending, predictions_visible_ref = f.visible,
		is_ai_preview_enabled = "preview",
		runtime_available = function() return f.runtime end,
		on_ui_unavailable = function(stage, detail)
			f.ui_failures[#f.ui_failures + 1] = { stage = stage, detail = detail }
			return boundary("ui_failure", true)
		end,
		on_request_terminal = function() f.terminals = f.terminals + 1 end,
		on_final_predictions = function(predictions) f.finals[#f.finals + 1] = predictions end,
	}
	for key, value in pairs(opts.context or {}) do f.context[key] = value end
	for _, key in ipairs(opts.without or {}) do f.context[key] = nil end
end

--- Adds the scenario actions and queries to the fixture.
--- @param f table Fixture being built.
local function bind_actions(f)
	function f.init()
		return f.handler.init({ core_llm = f.core, tooltip = f.tooltip, keystats = f.keystats })
	end
	function f.build()
		f.partial, f.success, f.fail = f.handler.build_callbacks(f.context)
		return f.partial, f.success, f.fail
	end
	function f.supersede() f.live_id = f.live_id + 1 end
	function f.logged(level, text) return M.count_logs(f.logs, level, text) end
	function f.last_show() return f.shows[#f.shows] end
end

--- Returns a fresh recording state with no hook installed.
--- @return table state
local function new_state()
	return {
		live_id = 7, runtime = true, index = 1, epoch = 0, backend = "ollama", hooks = {},
		logs = {}, shows = {}, loadings = {}, hides = {}, raw_logs = {}, suggested = {}, parsed = {},
		noise = {}, diffs = {}, resets = 0, marks = 0, terminals = 0, finals = {}, ui_failures = {},
		info_bars = {}, notifications = {}, tints = {},
	}
end

--- Runs one scenario over a fresh handler, initialised unless opts.uninitialised.
--- @param opts table|nil Context overrides (opts.context) and fixture switches.
--- @param callback function Receives the fixture.
function M.with_handler(opts, callback)
	opts = opts or {}
	helpers.with_stub_scope(OWNED, function()
		local f = new_state()
		local function boundary(name, default, ...)
			local hook = f.hooks[name]
			if hook == nil then return default end
			return hook(...)
		end
		load_handler(f, boundary)
		build_neighbours(f, boundary)
		build_context(f, boundary, opts)
		bind_actions(f)
		if not opts.uninitialised then
			assert(f.init() == true, "the fixture must own an initialised handler")
			f.build()
			for index = #f.logs, 1, -1 do f.logs[index] = nil end
		end
		callback(f)
	end)
end

--- Asserts the view of rows still streaming, painted for the fixture's live request.
--- @param f table Fixture.
--- @param view table Recorded tooltip view.
--- @param current_index number Row the cursor must be on.
function M.assert_streaming_view(f, view, current_index)
	local eq = helpers.assert_eq
	eq(view.current_index, current_index)
	eq(view.enabled, "preview")
	eq(view.info_bar, "streaming bar")
	eq(view.shortcut_modifier, nil)
	eq(view.indent, 4)
	eq(view.navigation_modifiers, f.context.navigation_mods)
	eq(view.background_color, "tint:ai_prediction")
	eq(view.loading_text, "…")
	eq(view.reserved_count, 3)
	eq(view.session_id, 7)
	eq(view.commit_guard(), true)
end

return M
