--- tests/support/diagnostics/healthcheck_bridge.lua

--- ==============================================================================
--- MODULE: Diagnostics Bridge Harness (Linux)
--- DESCRIPTION:
--- Loads the real diagnostics bridge over one controlled machine (files,
--- devices, session) and recording page collaborators.
--- ==============================================================================

local helpers = require("tests.helpers")

local BRIDGE = "diagnostics.ui.healthcheck.bridge"

local DEVICES = table.concat({
	'I: Bus=0011 Vendor=0001 Product=0001 Version=ab41\nN: Name="AT Keyboard"\nH: Handlers=sysrq kbd event0 leds',
	'I: Bus=0003 Vendor=046d Product=c077 Version=0111\nN: Name="USB Optical Mouse"\nH: Handlers=mouse0 event1',
	'I: Bus=0005 Vendor=05ac Product=0265 Version=0067\nN: Name="Magic TrackPad"\nH: Handlers=mouse1 event2',
	'I: Bus=0018 Vendor=06cb Product=7a13 Version=0100\nN: Name="Syna TouchPad"\nH: Handlers=mouse2 event3',
	'I: Bus=0006 Vendor=0000 Product=0000 Version=0000\nN: Name="Virtual Keyboard"\nH: Handlers=sysrq kbd event4',
	'I: Bus=0019 Vendor=0000 Product=0001 Version=0000\nN: Name="Power Button"\nH: Handlers=kbd event5',
	'I: Bus=0001 Vendor=1111 Product=2222 Version=0000\nN: Name="Odd"\nH: Handlers=mouse3 kbd event6',
	'I: Bus=0003 Vendor=aaaa Product=bbbb Version=0000\nN: Name="Camera"\nH: Handlers=event7',
}, "\n\n") .. "\n"

--- The controlled machine one test reads and scripts.
local function new_machine()
	return {
		files = {
			["/sys/class/dmi/id/sys_vendor"] = "LENOVO\n", ["/sys/class/dmi/id/product_name"] = "  ThinkPad   X1 \n",
			["/proc/self/status"] = "Name:\tl\nUid:\t1000\t0\t0\t0\nVmRSS:\t  10 kB\n",
			["/proc/bus/input/devices"] = DEVICES,
		},
		logs = {}, pushed = {}, performed = {}, cancels = 0, request_cancels = 0, epoch = 7, x11 = true, windows = {},
		uptime = 61999, held = { shift = true, meta = 1 }, caps = false, recovering = false, running = true, ready = true,
		writable = true, access = true, stat = { type = "char" }, hidden = {}, shown = {}, checked = {}, day = {},
		now = 0, tick = 0,
	}
end

--- A reader of one scripted field of the machine.
local function hook(w, field) return function() return w[field] end end

--- The owners of the machine's facts, input and permissions.
local function machine_stubs(w)
	return {
		["core.fs.engine.regular_file_reader"] = { read_source = function(path) return w.files[path] end },
		["diagnostics.engine.reports.snapshot"] = {
			system_facts = function()
				return { os_name = "OS", cpu_model = "CPU", cpu_cores = 4, arch = "x86_64", ram_total = 9, ram_free = 3,
					kernel = "K", display_server = "x11", desktop = "kde", locale = "fr", runtime = "LuaJIT" }
			end,
			resolve_commit = function() return "abc", "git" end,
		},
		["diagnostics.engine.reports.crash_reporter"] = { get_crash_dir = function() return "/crash" end },
		["updater.engine.manager"] = { get_channel = function() return "beta" end },
		["core.ui.engine.gui_stack"] = { webkit_version = function() return w.webkit end },
		["core.ui.engine.display_server"] = { is_x11 = hook(w, "x11") },
		["platform.focus.window_info"] = { getAll = function() return w.windows end },
		["core.logger.engine.boot_profiler"] = { uptime_ms = hook(w, "uptime") },
		["layouts.adapters.keyboard_layout"] = { layout_name = function() return w.layout end, is_ready = hook(w, "ready") },
		["platform.input.keyboard_hook"] = {
			held_modifiers = hook(w, "held"),
			caps_lock_on = function() return w.caps, "no led" end,
			isRecovering = hook(w, "recovering"),
			isRunning = hook(w, "running"),
		},
		["platform.focus.text_automation_status"] = { summary = function() return "blocked", "password" end },
		["tap_hold.engine.manager"] = { feature_enabled = function() return true end },
		["platform.input.uinput_writer"] = { UINPUT_PATH = "/dev/uinput" },
		["settings.engine.paths"] = setmetatable({ home = function() return "/home/jdoe" end,
			get_config_dir = function() return "/conf" end, config = function(name) return "/conf/" .. name end },
			{ __index = require("settings.engine.paths") }),
		["luv"] = {
			fs_stat = function(path) w.stat_path = path; return w.stat, "msg", w.stat_code end,
			fs_access = function(path, mode)
				w.checked[#w.checked + 1] = { path, mode }
				if mode == "W" then return w.writable, "EIO boom" end
				return w.access, "msg", w.access_code
			end,
		},
	}
end

--- The window, the session and the diagnostics engines behind the page.
local function page_stubs(w)
	return {
		["core.ui.ui.webview_manager"] = {
			current_epoch = hook(w, "epoch"),
			eval_js = function(app, js) w.pushed[#w.pushed + 1] = { app, js }; return true end,
			get_daemon_state = function() return {} end,
			hide = function(app, epoch) w.hidden[#w.hidden + 1] = { app, epoch }; return not w.refuse_hide end,
			show = function(app, locale) w.shown[#w.shown + 1] = { app, locale }; return true end,
		},
		["core.i18n.engine.i18n"] = { get = function(key) return key end, get_locale = function() return "es" end },
		["core.logger.engine.monotonic"] = { now_ms = function() w.now = w.now + w.tick; return w.now end },
		["diagnostics.ui.healthcheck.probes"] = { start = function(_, _, _, publish)
			w.publish = publish
			return { cancel = function() w.cancels = w.cancels + 1 end }
		end },
		["diagnostics.ui.healthcheck.report"] = {
			redaction_context = function() return { home = "/home/jdoe" } end,
			perform = function(action, paths, _, _, _, snapshot, owner)
				w.performed[#w.performed + 1] = { action = action, paths = paths, snapshot = snapshot }
				w.owner = owner
				if w.perform then return w.perform(owner) end
				return { cancel = function() w.request_cancels = w.request_cancels + 1 end }
			end,
			deliver_without_window = function(info) w.delivered = info; return "delivered" end,
		},
		["diagnostics.engine.healthcheck.configuration"] = {
			complete = function(snapshot, context)
				w.completed = { snapshot, context }
				return w.configuration_error
			end,
		},
		["diagnostics.engine.healthcheck.share"] = {
			capture_page_checks = function() return w.capture ~= false end,
			document = function(_, _, notice, with_log) w.document = { notice, with_log }; return { text = "SHARED" } end,
		},
		["diagnostics.engine.healthcheck.day_log"] = {
			discard = function(snapshot) w.day.discarded = snapshot end,
			prepare = function(snapshot, _, context, read)
				w.day.prepared, w.day.context = snapshot, context
				w.day.text = read(100)
				return w.day.reply
			end,
			read_file = function(path, cap) return path .. "#" .. cap end,
		},
	}
end

--- Runs body(bridge, w) over a controlled machine.
--- @param body function
local function with_bridge(body)
	local w = new_machine()
	local stubs = machine_stubs(w)
	for name, stub in pairs(page_stubs(w)) do stubs[name] = stub end
	local saved, saved_bridge, saved_lgi = {}, package.loaded[BRIDGE], package.loaded["lgi"]
	for name, stub in pairs(stubs) do saved[name], package.loaded[name] = package.loaded[name], stub end
	package.loaded["lgi"] = false
	local sink = require("core.logger.engine.sink")
	local paths = { log_dir = sink.log_dir, main_log_path = sink.main_log_path, errors_log_path = sink.errors_log_path }
	w.log_dir = "/logs"
	sink.log_dir = function() return w.log_dir end
	sink.main_log_path = function() return "/logs/main.log" end
	sink.errors_log_path = function() return "/nonexistent/errors.log" end
	local logger = require("core.logger.engine.shim")
	local real = {}
	for _, level in ipairs({ "start", "success", "info", "warn", "error" }) do
		real[level] = logger[level]
		logger[level] = function(tag, message, ...)
			if tag == "bridge.healthcheck" then w.logs[#w.logs + 1] = level .. ": " .. string.format(message, ...) end
		end
	end
	local ok, err = xpcall(function() body(helpers.load_module(BRIDGE), w) end, debug.traceback)
	for level, fn in pairs(real) do logger[level] = fn end
	for name, fn in pairs(paths) do sink[name] = fn end
	for name in pairs(stubs) do package.loaded[name] = saved[name] end
	package.loaded[BRIDGE], package.loaded["lgi"] = saved_bridge, saved_lgi
	if not ok then error(err, 0) end
end

--- The sections of one snapshot.
local function sections(bridge, state, detailed) return bridge.build_snapshot(state or {}, detailed).sections end

--- Whether a log line holds the text.
local function logged(w, text)
	for _, line in ipairs(w.logs) do if line:find(text, 1, true) then return true end end
	return false
end

--- The routed context of the current page.
local function page(w)
	return { epoch = w.epoch, close_owned_window = function() w.closed = (w.closed or 0) + 1 end }
end

--- Opens the page and returns its first message.
local function ready(bridge, w) return bridge.on_message("ready", {}, page(w)) end

return { with_bridge = with_bridge, sections = sections, logged = logged, page = page, ready = ready }
