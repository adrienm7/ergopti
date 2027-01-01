--- tests/support/core/ui/webview_double.lua

--- ==============================================================================
--- MODULE: Recording GTK And WebKit For The Webview Manager
--- DESCRIPTION:
--- Loads a private copy of the real webview manager over a recording native
--- toolkit: GTK, WebKit2 and GObject through lgi, the monotonic clock, the
--- event loop, the desktop appearance and the notifier. Everything between the
--- manager's public functions and those ports is the shipped code.
---
--- FEATURES & RATIONALE:
--- 1. Every native call lands in one ordered list, so a test states what the
---    toolkit was asked and in which order.
--- 2. `native.on[<object.method>]` runs inside that native call: it is how a
---    test refuses it (error, or a returned value) or re-enters the manager, as
---    GTK's synchronous signals do.
--- 3. Every replaced module is put back when the case ends, red or green.
--- ==============================================================================

local M = {}

local MANAGER = "core.ui.ui.webview_manager"
local HOST = "core.ui.ui.webkit_host"
local REPLACED = {
	"lgi", "core.logger.engine.shim", "core.logger.engine.monotonic", "core.events.loop",
	"core.ui.adapters.system_appearance", "core.ui.adapters.status_speech", "platform.focus.application_notifier", "core.network.engine.managed_http_deadline",
	HOST, MANAGER,
}

-- What a hook returns to stand for a native call that answers nothing.
M.NO_ANSWER = {}

--- Records one native call, then lets the test's hook answer for it.
--- @param native table The fixture.
--- @param name string "<object>.<method>".
--- @param ... any The call's arguments after self.
--- @return boolean answered Whether a hook replaced the default behaviour.
--- @return any answer
local function native_call(native, name, ...)
	native.calls[#native.calls + 1] = { name = name, args = { ... }, n = select("#", ...) }
	local hook = native.on[name]
	if not hook then return false end
	local answer = hook(...)
	if answer == nil then return false end
	if answer == M.NO_ANSWER then return true, nil end
	return true, answer
end

--- Builds the Gtk.Window constructor.
--- @param native table The fixture.
--- @return function
local function window_type(native)
	return function(properties)
		local window = { properties = properties, visible = false, alive = true }
		for _, method in ipairs({ "set_size_request", "move", "maximize", "set_title", "add", "present", "show_all", "hide" }) do
			window[method] = function(self, ...)
				local answered, answer = native_call(native, "window." .. method, ...)
				if answered then return answer end
				if method == "show_all" then self.visible = true end
				if method == "hide" then self.visible = false end
			end
		end
		window.destroy = function(self)
			local answered, answer = native_call(native, "window.destroy")
			if answered then return answer end
			self.alive = false
			if self.on_destroy then self.on_destroy() end
		end
		native.windows[#native.windows + 1] = window
		local answered, answer = native_call(native, "Gtk.Window", properties)
		if answered then return answer end
		return window
	end
end

--- Builds the WebKit2.UserContentManager constructor.
--- @param native table The fixture.
--- @return function
local function content_manager_type(native)
	return function()
		local ucm = { connected = {}, receivers = {} }
		ucm.register_script_message_handler = function(_, name)
			local answered, answer = native_call(native, "ucm.register", name)
			if answered then return answer end
			return true
		end
		ucm.unregister_script_message_handler = function(_, name)
			local answered, answer = native_call(native, "ucm.unregister", name)
			if answered then return answer end
		end
		ucm.on_script_message_received = { connect = function(_, receiver, detail)
			local answered, answer = native_call(native, "ucm.connect", detail)
			if answered then return answer end
			native.signals = native.signals + 1
			ucm.connected[native.signals], ucm.receivers[detail] = true, receiver
			return native.signals
		end }
		native.ucms[#native.ucms + 1] = ucm
		return ucm
	end
end

--- A JavaScriptCore string value.
--- @param text string
--- @return table
local function js_string(text)
	return { is_string = function() return true end, to_string = function() return text end }
end

--- Builds the WebKit2.WebView constructor.
--- @param native table The fixture.
--- @return function
local function web_view_type(native)
	return function(properties)
		local view = { properties = properties, alive = true, uri = nil, is_loading = false }
		view.load_html = function(self, html, uri)
			local answered, answer = native_call(native, "view.load_html", html, uri)
			if answered then return answer end
			self.html, self.uri = html, uri
		end
		view.get_uri = function(self) return self.uri end
		view.run_javascript = function(_, ...)
			local answered, answer = native_call(native, "view.run_javascript", ...)
			if answered then return answer end
		end
		view.run_javascript_finish = function(_, result)
			return { get_js_value = function() return js_string(result) end }
		end
		view.destroy = function(self)
			local answered, answer = native_call(native, "view.destroy")
			if answered then return answer end
			if not self.alive then return end
			self.alive = false
			if self.on_destroy then self.on_destroy() end
		end
		native.views[#native.views + 1] = view
		local answered, answer = native_call(native, "WebKit2.WebView", properties)
		if answered then return answer end
		return view
	end
end

--- Builds the lgi double.
--- @param native table The fixture.
--- @return table
local function toolkit(native)
	return {
		Gtk = {
			Window = window_type(native),
			WindowType = { TOPLEVEL = "TOPLEVEL", POPUP = "POPUP" },
			WindowPosition = { NONE = "NONE", CENTER = "CENTER" },
		},
		WebKit2 = {
			LoadEvent = { STARTED = 0, COMMITTED = 2, FINISHED = 3 },
			UserContentManager = content_manager_type(native),
			WebView = web_view_type(native),
		},
		GObject = {
			signal_handler_disconnect = function(ucm, id)
				local answered, answer = native_call(native, "signal.disconnect", id)
				if answered then return answer end
				ucm.connected[id] = false
			end,
			signal_handler_is_connected = function(ucm, id) return ucm.connected[id] == true end,
		},
		GLib = { MainContext = { default = function()
			if native.no_context then return nil end
			return { iteration = function(_, may_block)
				native_call(native, "context.iteration", may_block)
				return false
			end }
		end } },
	}
end

--- The recorded calls of one native method.
--- @param native table The fixture.
--- @param name string "<object>.<method>".
--- @return table[] calls
function M.calls(native, name)
	local found = {}
	for _, call in ipairs(native.calls) do
		if call.name == name then found[#found + 1] = call end
	end
	return found
end

--- The names of the recorded native calls, from a position on.
--- @param native table The fixture.
--- @param first integer|nil First position (default 1).
--- @return string[] names
function M.names(native, first)
	local names = {}
	for index = first or 1, #native.calls do names[#names + 1] = native.calls[index].name end
	return names
end

--- The messages logged at one level.
--- @param native table The fixture.
--- @param level string "error", "warn", "info", ...
--- @return string[] messages
function M.logged(native, level)
	local found = {}
	for _, line in ipairs(native.log) do
		if line.level == level then found[#found + 1] = line.text end
	end
	return found
end

--- Replaces the bridge module of an app with a recording one.
--- @param native table The fixture.
--- @param app string App directory name.
--- @param handler table|nil Extra fields of the bridge.
--- @return table bridge { bridge_name, messages, closed, ... }
function M.bridge(native, app, handler)
	local bridge = { bridge_name = require(HOST).bridge_for_app(app), messages = {}, closed = {} }
	bridge.on_message = function(payload, state, context)
		bridge.messages[#bridge.messages + 1] = { payload = payload, state = state, context = context }
		if bridge.answer then return bridge.answer(payload, state, context) end
	end
	bridge.on_window_closed = function(epoch) bridge.closed[#bridge.closed + 1] = epoch end
	for key, value in pairs(handler or {}) do bridge[key] = value end
	local name = assert(native.manager._bridge_module_for_test(app), "no bridge module for " .. app)
	if not native.bridges[name] then native.bridges[name] = { value = package.loaded[name] } end
	package.loaded[name] = bridge
	return bridge
end

M.PAGE_NONCE = string.rep("a", 36)

--- Posts an object as the page's own script channel does.
--- @param native table The fixture.
--- @param app string App directory name.
--- @param message table What the page posts.
--- @param index integer|nil Window number (default the last).
function M.post(native, app, message, index)
	local text = require("core.text.engine.json").encode(message)
	local function no() return false end
	local value = {
		is_string = no, is_number = no, is_boolean = no, is_null = no, is_undefined = no,
		is_object = function() return true end, to_json = function() return text end,
	}
	native.ucms[index or #native.ucms].receivers[require(HOST).bridge_for_app(app)](nil,
		{ get_js_value = function() return value end })
end

--- Loads a document page up to the challenge its host sends it.
--- @param native table The fixture.
--- @param app string App directory name.
--- @return table metadata What the page must send back.
function M.challenge(native, app)
	local view = native.views[#native.views]
	view.is_loading = true
	view.on_load_changed(view, "STARTED")
	view.is_loading = false
	view.on_load_changed(view, "FINISHED")
	local asked = M.calls(native, "view.run_javascript")
	local answer = assert(asked[#asked].args[3], app .. " was not asked for its page nonce")
	answer(view, M.PAGE_NONCE)
	asked = M.calls(native, "view.run_javascript")
	local list = assert(asked[#asked].args[1]:match("%.apply%(null,(%b[])%)"), "no challenge was sent")
	local values = require("core.text.engine.json").decode(list)
	return { generation = values[2], token = values[3], page_nonce = values[4] }
end

--- Loads a document page until its host accepts what it sends.
--- @param native table The fixture.
--- @param app string App directory name.
--- @return table metadata The identity every later message of the page carries.
function M.admit(native, app)
	local metadata = M.challenge(native, app)
	M.post(native, app, { __ergopti_document_ack = metadata })
	M.post(native, app, { __ergopti_document = metadata, payload = "ready" })
	return metadata
end

--- A logger that records every entry.
--- @param native table The fixture.
--- @return table
local function recording_logger(native)
	local logger = {}
	for _, level in ipairs({ "debug", "trace", "done", "info", "start", "success", "warn", "error" }) do
		logger[level] = function(source, format, ...)
			native.log[#native.log + 1] = { level = level, source = source, text = string.format(format, ...) }
		end
	end
	return logger
end

--- The page builder with its two native reads replaced: the page and the nonce.
--- @param native table The fixture.
--- @param html function|nil (app) -> the page's text.
--- @return table
local function page_builder(native, html)
	local nonces = 0
	return setmetatable({
		native_nonce = function()
			nonces = nonces + 1
			return string.format("%024d", nonces)
		end,
		build_app_html = function(root, app, locale, strings)
			native.pages[#native.pages + 1] = { root = root, app = app, locale = locale, strings = strings }
			if html then return html(app) end
			return "<html>" .. app .. "</html>"
		end,
	}, { __index = require(HOST) })
end

--- Starts a page's timer, whose close is acknowledged at once or on request.
--- @param native table The fixture.
--- @param deadline number When it expires, in monotonic milliseconds.
--- @param expired function What it calls then.
--- @return table timer
local function start_timer(native, deadline, expired)
	local timer = { started = true, settled = false, listeners = {}, deadline = deadline, expired = expired }
	timer.cancel = function(self)
		native_call(native, "timer.cancel")
		if not native.hold_timers then self:acknowledge() end
		return true
	end
	timer.is_settled = function(self) return self.settled end
	timer.on_settled = function(self, listener)
		self.listeners[#self.listeners + 1] = listener
		return true
	end
	-- The native close of the timer, which libuv acknowledges on a later turn
	timer.acknowledge = function(self)
		if self.settled then return end
		self.settled = true
		local listeners = self.listeners
		self.listeners = {}
		for _, listener in ipairs(listeners) do listener() end
	end
	native.timers[#native.timers + 1] = timer
	return timer
end

--- The notifier, recording what it is asked to show.
--- @param native table The fixture.
--- @return table
local function recording_notifier(native)
	local function record(message, notice)
		native.notices[#native.notices + 1] = { message = message, options = notice }
		return true
	end
	return {
		send = function(message, notice)
			if native.refuse_notice then error("no notifier") end
			return record(message, notice)
		end,
		send_owned = function(message, notice, admit)
			if native.before_notice then native.before_notice() end
			return admit() == true and record(message, notice)
		end,
	}
end

--- Puts the recording ports where the manager requires them.
--- @param native table The fixture.
--- @param options table As M.with takes them.
local function install(native, options)
	package.loaded["core.logger.engine.shim"] = recording_logger(native)
	package.loaded["core.logger.engine.monotonic"] = {
		now_ms = function() return native.now end,
		has_hires = function() return native.no_hires ~= true end,
	}
	package.loaded["core.events.loop"] = { add_idle_handler = function(handler)
		if native.refuse_pump then return false end
		native.idles[#native.idles + 1] = handler
	end }
	package.loaded["core.ui.adapters.system_appearance"] = {
		poll = function() native.appearance[#native.appearance + 1] = "poll" end,
		paint_canvas = function(lgi, view)
			native.appearance[#native.appearance + 1] = "paint"
			native.painted = { lgi = lgi, view = view }
		end,
		ensure_started = function(...) native.started = { ... } end,
	}
	package.loaded["core.ui.adapters.status_speech"] = {
		attach = function(lgi, ucm, app_name, ui_root, live_window)
			native.speech = { lgi = lgi, ucm = ucm, app_name = app_name, ui_root = ui_root, live_window = live_window, loaded = #native.views > 0 }
		end,
	}
	package.loaded["platform.focus.application_notifier"] = recording_notifier(native)
	package.loaded["core.network.engine.managed_http_deadline"] = {
		start = function(deadline, expired) return start_timer(native, deadline, expired) end,
	}
	package.loaded[HOST] = native.builder
	if options.lgi == false then
		package.loaded.lgi = nil
		package.preload.lgi = function() error("lgi is not installed") end
	else
		package.loaded.lgi = options.lgi or toolkit(native)
	end
	native.lgi = package.loaded.lgi
	package.loaded[MANAGER] = nil
end

--- Runs a case over a private manager and puts every module back.
--- @param options table|nil { lgi = false for no toolkit, or a table to use as is;
---   html = function(app) giving the page's text }.
--- @param body function(manager, native)
function M.with(options, body)
	options = options or {}
	local native = {
		calls = {}, on = {}, windows = {}, ucms = {}, views = {}, signals = 0, log = {}, now = 1000,
		idles = {}, timers = {}, notices = {}, appearance = {}, bridges = {}, pages = {},
	}
	-- Built first: the real builder keeps the logger found outside the case
	native.builder = page_builder(native, options.html)
	local saved = {}
	for _, name in ipairs(REPLACED) do saved[name] = { value = package.loaded[name] } end
	local lgi_preload = package.preload.lgi
	local ok, failure = xpcall(function()
		install(native, options)
		native.manager = require(MANAGER)
		body(native.manager, native)
	end, debug.traceback)
	for name, entry in pairs(native.bridges) do package.loaded[name] = entry.value end
	package.preload.lgi = lgi_preload
	for name, entry in pairs(saved) do package.loaded[name] = entry.value end
	if not ok then error(failure, 0) end
end

return M
