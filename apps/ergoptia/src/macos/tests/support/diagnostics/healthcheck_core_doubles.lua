--- tests/support/diagnostics/healthcheck_core_doubles.lua

--- ==============================================================================
--- MODULE: Healthcheck Core Doubles (test support)
--- DESCRIPTION:
--- Recording doubles of every collaborator and native of
--- diagnostics.ui.healthcheck.core: each notes its arguments into one world.
--- ==============================================================================

local helpers = require("tests.helpers")
local Contract = require("tests.support.diagnostics.healthcheck_core_contract")

local M = {}





-- =================================
-- =================================
-- ======= 1/ Native Doubles =======
-- =================================
-- =================================

--- A window double recording every native call.
--- @param w table World.
--- @return table
local function make_webview(w)
	local view = {}
	local function note(name, ...) w.native[#w.native + 1] = { name, ... } end
	function view:allowNewWindows(value)
		if value == nil then return self.children ~= false end
		note("allowNewWindows", value)
		if w.policy == "unacknowledged" then return {} end
		if w.policy ~= "stuck" then self.children = value end
		return self
	end
	for _, name in ipairs({ "windowTitle", "allowTextEntry", "allowGestures" }) do
		view[name] = function(self, value)
			note(name, value)
			return self
		end
	end
	function view:navigationCallback(callback)
		if w.navigation_error then error("navigation refused", 0) end
		w.navigate = callback
		return self
	end
	function view:html(html)
		note("html", html)
		if w.html_mode == "throw" then error("html refused", 0) end
		if w.html_mode == "nil" then return nil end
		if w.html_mode == "false" then return false end
		return self
	end
	function view:show()
		note("show")
		if w.show_mode == "throw" then error("show refused", 0) end
		if w.show_mode == "nil" then return nil end
		if w.show_mode == "false" then return false end
		return self
	end
	function view:delete()
		note("delete")
		if w.delete then return w.delete(self) end
		setmetatable(self, nil)
	end
	function view:evaluateJavaScript(script, callback)
		if w.evaluate_error then error("no page", 0) end
		w.scripts[#w.scripts + 1] = script
		if callback then callback(nil, w.script_error) end
		return self
	end
	return setmetatable(view, { __index = {} })
end

--- The hs.webview table: windows and message handlers, or their refusals.
--- @param w table World.
--- @return table
local function webview_api(w)
	return {
			windowMasks = w.masks,
			new = function(frame, preferences, controller)
				if w.webview_mode == "throw" then error("webkit gone", 0) end
				if w.webview_mode == "nil" then return nil end
				local view = make_webview(w)
				view.frame, view.preferences, view.controller = frame, preferences, controller
				w.views[#w.views + 1] = view
				w.view = view
				return view
			end,
			usercontent = {
				new = function(name)
					if w.controller_mode == "throw" then error("no controller", 0) end
					if w.controller_mode == "nil" then return nil end
					local controller = { name = name, released = 0 }
					function controller:setCallback(callback)
						if callback == nil then
							self.released = self.released + 1
							if w.release_error then error("release refused", 0) end
						elseif w.callback_error then
							error("callback refused", 0)
						end
						self.callback = callback
						return self
					end
					w.controllers[#w.controllers + 1] = controller
					w.controller = controller
					return controller
				end,
			},
	}
end

--- The global hs double.
--- @param w table World.
--- @return table
local function make_hs(w)
	return {
		timer = { absoluteTime = function() return w.clock end },
		json = {
			encode = function(value)
				if w.encode_error then error("cycle", 0) end
				if w.encode_result ~= nil then return w.encode_result end
				local copy = {}
				for key, entry in pairs(value) do copy[key] = entry end
				w.encoded[#w.encoded + 1] = copy
				return "J" .. #w.encoded
			end,
		},
		screen = {
			mainScreen = function()
				if w.screen == "throw" then error("no screen", 0) end
				if w.screen == "nil" then return nil end
				if w.screen == "frameless" then return {} end
				return { frame = function() return w.frame end }
			end,
		},
		webview = webview_api(w),
	}
end





-- =======================================
-- =======================================
-- ======= 2/ Collaborator Doubles =======
-- =======================================
-- =======================================

--- A recording logger.
--- @param w table World.
local function install_logger(w)
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "start", "success", "info", "debug", "warn", "error" }) do
		logger[level] = function(tag, message, ...)
			w.logs[#w.logs + 1] = { level = level, tag = tag, text = string.format(message, ...) }
			if w.on_log then w.on_log(level, message) end
		end
	end
	logger.current_level = logger.LEVELS.WARNING
	logger.ring_buffer_snapshot = function() return w.ring end
	logger.session_issues = function() return "session-issues" end
	logger.today_errors_path = function() return "/logs/errors.log" end
	logger.today_log_path = function() return "/logs/today.log" end
	logger.flush_repeats = function(force) w.events[#w.events + 1] = "flush:" .. tostring(force) end
	w.ring = { "a", "b", "c" }
	w.logger = logger
	package.loaded["core.logger.engine.logger"] = logger
end

--- The collectors, each costing the time and raising as the world asks.
--- @param w table World.
local function install_collectors(w)
	local H = {}
	local function collector(name, result)
		return function(...)
			w.clock = w.clock + (w.cost[name] or 0) * 1e6
			w.collected[name] = table.pack(...)
			w.events[#w.events + 1] = "collect:" .. name
			if w.raising == name then error(name .. " exploded", 0) end
			return result()
		end
	end
	H.collect_paths = collector("paths", function() return { diagnostics_dir = "/d" } end)
	H.collect_hardware = collector("hardware", function() return { arch = "arm64" } end)
	H.collect_system = collector("system", function() return { os = "mac" } end)
	H.collect_features = collector("features", function() return { items = { "f" } } end)
	H.collect_unavailable = collector("platform_coverage", function() return { items = { "u" } } end)
	H.collect_ai = collector("ai", function() return { model = "m" } end)
	H.collect_versions = collector("versions", function() return { ergopti_version = "9.9" } end)
	H.collect_input = collector("input", function() return { layout = "ergopti" } end)
	H.collect_peripherals = collector("peripherals", function()
		local items = {}
		for index, item in ipairs(w.peripherals) do items[index] = item end
		return { items = items }
	end)
	H.collect_network = collector("network", function() return { wifi_signal = 64, ssid = "not-published" } end)
	H.read_permission = function(id)
		w.events[#w.events + 1] = "permission:" .. id
		return { id = id }
	end
	H.configuration_context = function(schema, configuration)
		return { schema = schema, configuration = configuration }
	end
	package.loaded["diagnostics.ui.healthcheck.helpers"] = H
end

--- The shared snapshot engine and the cleanup owner.
--- @param w table World.
local function install_snapshot(w)
	package.loaded["core.fs.engine.paths"] = { shared = function(relative) return "/shared/" .. relative end }
	package.loaded["diagnostics.engine.healthcheck.snapshot"] = {
		load_config = function(shared)
			w.configs = w.configs + 1
			w.load_config_port = shared
			return { schema = w.schema, templates = { "t" }, redaction = {}, repository = {} }
		end,
		utc_now = function()
			if w.clock_error then error("no date", 0) end
			return "2026-01-02T03:04:05Z"
		end,
		pending_probes = function(schema, driver, extensive)
			return { asked = { schema == w.schema, driver, extensive } }
		end,
		check_fields = function(snapshot, schema)
			w.checked = { snapshot, schema }
			return w.undeclared or {}
		end,
		slowest_collectors = function(timings, count)
			w.slowest = { timings, count }
			return " (slowest)"
		end,
		issues_section = function(ports)
			w.issue_ports = ports
			return { recent = {} }
		end,
		init_message = function(session, config, context)
			return { type = "init", snapshot = session.snapshot, schema_is_config = config.schema == w.schema,
				context = context() }
		end,
	}
	package.loaded["diagnostics.engine.healthcheck.cleanup"] = {
		archive = function(session) w.events[#w.events + 1] = "archive"; w.archived = session end,
		refresh = function(session)
			w.events[#w.events + 1] = "refresh"
			if w.on_refresh then w.on_refresh(session) end
		end,
		cancel = function(session) w.events[#w.events + 1] = "cleanup-cancel"; w.cancelled_session = session end,
	}
end

--- The engines behind the page's actions.
--- @param w table World.
local function install_actions(w)
	package.loaded["diagnostics.engine.healthcheck.actions"] = {
		validate = function(body, context)
			w.validated = { body, context }
			if body.refuse then return nil, body.refuse end
			return body
		end,
	}
	package.loaded["diagnostics.engine.healthcheck.share"] = {
		capture_page_checks = function(snapshot, action)
			w.captured = { snapshot, action }
			return w.capture ~= false
		end,
		document = function(snapshot, schema, notice, day_log)
			w.documented = { snapshot, schema, notice, day_log }
			return { text = "shared text" }
		end,
	}
	package.loaded["diagnostics.engine.healthcheck.day_log"] = {
		discard = function(snapshot) w.discarded = snapshot end,
		prepare = function(snapshot, documents, context, reader)
			w.prepared = { snapshot, documents, context, reader(42) }
			return w.day_reply
		end,
		read_file = function(path, cap) return path .. ":" .. cap end,
	}
	package.loaded["diagnostics.engine.healthcheck.configuration"] = {
		complete = function(snapshot, context)
			w.events[#w.events + 1] = "configuration"
			w.configuration = { snapshot, context }
			return w.configuration_error
		end,
	}
end

--- The probes and the report owner.
--- @param w table World.
local function install_report(w)
	package.loaded["diagnostics.ui.healthcheck.probes"] = {
		start = function(schema, snapshot, on_result, options)
			local run = { schema = schema, snapshot = snapshot, answer = on_result, options = options, cancelled = 0 }
			w.probes = w.probes or {}
			w.probes[#w.probes + 1] = run
			w.events[#w.events + 1] = "probes"
			return { cancel = function() run.cancelled = run.cancelled + 1 end }
		end,
	}
	w.report = {
		redaction_context = function() return "redaction-context" end,
		perform = function(...)
			local call = table.pack(...)
			call.cancelled = 0
			w.performed = w.performed or {}
			w.performed[#w.performed + 1] = call
			if w.on_perform then w.on_perform(call) end
			return { cancel = function() call.cancelled = call.cancelled + 1 end }
		end,
		deliver_without_window = function(opts)
			w.delivered = w.delivered or {}
			w.delivered[#w.delivered + 1] = opts
			if w.deliver_error then error("disk gone", 0) end
			return w.deliver_result
		end,
		log_path_for_alert = function() return "/logs/alert.log" end,
		alert_window_unavailable = function(id, body, opts)
			w.alert = { id, body, opts }
			if w.alert_error then error("no alert", 0) end
		end,
	}
	package.loaded["diagnostics.ui.healthcheck.report"] = w.report
end

--- The timers, the close owner and the strings.
--- @param w table World.
local function install_ownership(w)
	package.loaded["core.timing.engine.deferred_work"] = {}
	package.loaded["core.events.timer_scheduler"] = {
		cancel = function() return true end,
		after = function() return { timer = {} }, true end,
	}
	package.loaded["core.ui.ui.webview_close_owner"] = {
		new = function()
			return {
				retry_cleanup = function()
					if w.cleanup_pending then return false end
					return true
				end,
				disarm = function(view)
					if w.disarm_error then error("disarm refused", 0) end
					w.disarmed = view
				end,
				bind = function(view, callback)
					if w.bind_error then error("bind refused", 0) end
					w.bound = view
					w.closed_natively = callback
				end,
			}
		end,
	}
	package.loaded["core.i18n.engine.i18n"] = {
		get = function(key) return "tr:" .. key end,
		format = function(...) return table.concat({ ... }, "|") end,
	}
	package.loaded["core.i18n.engine.locale"] = {
		catalogue = function()
			if w.catalogue_error then error("no strings", 0) end
			return w.catalogue
		end,
	}
	w.catalogue = { key = "value" }
end

--- The window builder and the menu's detail level.
--- @param w table World.
local function install_interface(w)
	package.loaded["core.ui.ui.builder"] = {
		window_title = function(label) return "title(" .. label .. ")" end,
		build_injected_html = function(dir)
			w.html_dir = dir
			if w.build_error then error("no template", 0) end
			return w.built == nil and "<page>" or w.built
		end,
		get_app_geometry = function(id)
			w.geometry_id = id
			return w.geometry
		end,
		window_chrome_steps = function(view, style)
			w.chrome = { view, style }
			return {
				{ name = "shadow", apply = function() error("no shadow", 0) end },
				{ name = "level", apply = function() w.events[#w.events + 1] = "level-applied" end },
			}
		end,
		force_focus = function(view, is_new, lifecycle)
			w.focused = { view, is_new, lifecycle }
			if w.focus == "throw" then error("focus refused", 0) end
			return w.focus
		end,
	}
	package.loaded["core.ui.ui.reading_views"] = { track = function(view) w.tracked = view end }
	package.loaded["core.logger.engine.level_setting"] = {
		is_detailed = function(name, entry, engine)
			w.detail_args = { name, entry, engine }
			return "detailed-answer"
		end,
	}
	package.loaded["menu.engine.manifest_reader"] = {
		find_entry_by_path = function(path) return "entry:" .. path end,
	}
	package.loaded["settings._generated.keys"] = { KEY = { SCRIPT_LOG_LEVEL = "script.log_level" } }
end

--- Every adapter the diagnostics check, with the two the cases read.
local function install_adapters()
	for _, spec in ipairs(Contract.ADAPTERS) do
		package.loaded[spec[1]] = package.loaded[spec[1]] or Contract.adapter_double(spec[2])
	end
	-- Adapters that are also collaborators keep their double and gain the contract
	for _, spec in ipairs(Contract.ADAPTERS) do
		local double = package.loaded[spec[1]]
		for method in spec[2]:gmatch("%S+") do
			if double[method] == nil then double[method] = function() end end
		end
	end
	package.loaded["platform.system.info"].runtime_version = function() return "1.1.1" end
	package.loaded["core.ui.adapters.webview_result"].is_error = function(value) return value ~= nil end
end





-- ============================
-- ============================
-- ======= 3/ The World =======
-- ============================
-- ============================

--- Installs every double and returns the world they record into.
--- @return table w
function M.install()
	local w = {
		logs = {}, events = {}, native = {}, scripts = {}, encoded = {}, views = {}, controllers = {},
		clock = 0, now = 1000, cost = {}, collected = {}, configs = 0,
		schema = { schema_version = 7, phase_a_budget_ms = 5, phase_a_slowest_named = 3,
			report = { subdir = "diag-sub" }, permissions = { macos = { zeta = {}, alpha = {} } },
			share_policy = { notice_key = "notice.key" } },
		geometry = { width = 860, height = 720 }, frame = { x = 10, y = 20, w = 1001, h = 801 },
		masks = { titled = 100, closable = 200, miniaturizable = 400, resizable = 800 },
		focus = true, peripherals = { { bus = "usb", name = "keyboard" } },
	}
	for _, install in ipairs({ install_logger, install_collectors, install_snapshot, install_actions,
		install_report, install_ownership, install_interface }) do
		install(w)
	end
	install_adapters()
	_G.hs = make_hs(w)
	return w
end

return M
