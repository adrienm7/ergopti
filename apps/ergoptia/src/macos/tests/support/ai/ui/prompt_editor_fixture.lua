--- tests/support/ai/ui/prompt_editor_fixture.lua

--- ==============================================================================
--- MODULE: Prompt Editor Behaviour Fixture
--- DESCRIPTION:
--- Loads the real prompt editor over recording native ports: the WebView factory,
--- the JavaScript bridge, the logger, the deferred-work queue and the dialogs.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

local MODULES = {
	"ai.ui.prompt_editor", "core.ui.ui.builder", "core.logger.engine.logger", "core.fs.engine.paths",
	"core.i18n.engine.i18n", "hs", "tests.stubs.hs", "core.timing.engine.deferred_work",
	"core.ui.engine.dialog_util",
}

--- Installs the recording JavaScript bridge factory.
--- @param state table Fixture state.
--- @param hs_stub table Native stub.
local function install_bridge(state, hs_stub)
	hs_stub.webview.usercontent.new = function(name)
		state.bridge_names[#state.bridge_names + 1] = name
		if state.options.usercontent then return state.options.usercontent() end
		local bridge = {}
		function bridge:setCallback(fn)
			if fn == nil and state.options.unbind_refuses then return false end
			self.callback = fn
			return self
		end
		state.bridges[#state.bridges + 1] = bridge
		return bridge
	end
end

--- Installs a logger that records every line and callback label.
--- @param state table Fixture state.
local function install_logger(state)
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "debug", "info", "warn", "error" }) do
		logger[level] = function(module_name, message, ...)
			state.logs[#state.logs + 1] = {
				level = level, module = module_name, message = string.format(message, ...),
			}
			if state.options.on_log then state.options.on_log(level, message) end
		end
	end
	local callback = logger.callback
	state.labels = {}
	logger.callback = function(module_name, label, fn, ...)
		state.labels[#state.labels + 1] = { module_name, label }
		return callback(module_name, label, fn, ...)
	end
	package.loaded["core.logger.engine.logger"] = logger
end

--- Installs paths, translations, deferred work and dialogs.
--- @param state table Fixture state.
local function install_services(state)
	package.loaded["core.fs.engine.paths"] = {
		shared = function(relative)
			state.shared_path = relative
			if state.options.no_shared then return nil end
			return "/shared/" .. relative
		end,
	}
	package.loaded["core.i18n.engine.i18n"] = { get = function(key) return "t:" .. key end }
	package.loaded["core.timing.engine.deferred_work"] = {
		after = function(delay, callback, label)
			if state.options.schedule_refuses then return false end
			state.deferred[#state.deferred + 1] = { delay = delay, callback = callback, label = label }
			return true
		end,
	}
	package.loaded["core.ui.engine.dialog_util"] = {
		block_alert = function(...)
			if state.options.alert_throws then error("alert refused") end
			state.alerts[#state.alerts + 1] = table.pack(...)
		end,
	}
end

--- Installs the recording WebView factory.
--- @param state table Fixture state.
local function install_builder(state)
	package.loaded["core.ui.ui.builder"] = {
		get_app_geometry = function(name)
			state.geometry_names[#state.geometry_names + 1] = name
			if state.options.geometry_nil then return nil end
			return { width = 640, height = 480 }
		end,
		get_centered_frame = function(width, height)
			state.frames[#state.frames + 1] = { width, height }
			if state.options.frame_nil then return nil end
			return { marker = "frame" }
		end,
		force_focus = function(view, exact, opts)
			state.focuses[#state.focuses + 1] = { view = view, exact = exact, opts = opts }
			return true
		end,
		show_webview = function(spec)
			local view = { options = spec, scripts = {} }
			function view:evaluateJavaScript(script, completion)
				self.scripts[#self.scripts + 1] = script
				state.completion = completion
				if state.options.eval then return state.options.eval(self) end
				return self
			end
			function view:delete()
				state.deletes = state.deletes + 1
				self.deleted = true
			end
			state.views[#state.views + 1] = view
			if state.options.before_created then state.options.before_created(view, spec) end
			if not state.options.skip_created then state.created_answer = spec.on_webview_created(view) end
			if state.options.during_show then state.options.during_show(view, spec) end
			if state.options.no_view then return nil end
			return view
		end,
	}
end

--- Runs a scenario over a freshly loaded editor.
--- @param options table|nil Port behaviour read at call time (state.options).
--- @param scenario function Receives the editor, the recorded state and the hs stub.
function M.with_editor(options, scenario)
	local previous_hs = rawget(_G, "hs")
	local ok, err = xpcall(function()
		helpers.with_fresh_modules(MODULES, function()
			local hs_stub = require("tests.stubs.hs")
			hs_stub.__reset()
			_G.hs = hs_stub
			local state = {
				options = options or {}, views = {}, bridges = {}, logs = {}, focuses = {},
				deletes = 0, bridge_names = {}, geometry_names = {}, frames = {}, deferred = {}, alerts = {},
			}
			install_bridge(state, hs_stub)
			install_logger(state)
			install_services(state)
			install_builder(state)
			scenario(require("ai.ui.prompt_editor"), state, hs_stub)
		end)
	end, debug.traceback)
	_G.hs = previous_hs
	if not ok then error(err, 0) end
end

--- Loads the page and returns the context the editor published to it.
--- @param state table Fixture state.
--- @param hs_stub table Native stub.
--- @param index number|nil View index, the last one by default.
--- @return table context Decoded payload.
function M.publish(state, hs_stub, index)
	local view = state.views[index or #state.views]
	view.options.on_navigation("didFinishNavigation")
	local script = view.scripts[#view.scripts]
	return hs_stub.json.decode(script:match("^init%((.*)%)$"))
end

--- Sends one page message carrying the context identity through the latest bridge.
--- @param state table Fixture state.
--- @param context table Published context.
--- @param fields table Message fields; they override the identity.
function M.post(state, context, fields)
	local body = { edit_id = context.edit_id, epoch = context.epoch }
	for key, value in pairs(fields) do body[key] = value end
	return state.bridges[#state.bridges].callback({ body = body })
end

--- Filters the recorded log lines of one level.
--- @param state table Fixture state.
--- @param level string Level name.
--- @return table messages
function M.messages(state, level)
	local out = {}
	for _, line in ipairs(state.logs) do
		if line.level == level then out[#out + 1] = line.message end
	end
	return out
end

return M
