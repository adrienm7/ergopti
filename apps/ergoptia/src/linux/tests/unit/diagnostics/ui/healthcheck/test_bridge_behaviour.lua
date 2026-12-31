--- tests/unit/diagnostics/ui/healthcheck/test_bridge_behaviour.lua

--- ==============================================================================
--- MODULE: Diagnostics Bridge Collectors And Actions (Linux)
--- DESCRIPTION:
--- The exact value each collector derives from a controlled machine (files,
--- devices, session), and each page action's answer, refusal and ownership
--- that the flow tests of test_healthcheck_bridge_actions.lua do not reach.
--- ==============================================================================

local helpers = require("tests.helpers")
local Bridge = require("tests.support.diagnostics.healthcheck_bridge")

local with_bridge, sections, logged, page, ready =
	Bridge.with_bridge, Bridge.sections, Bridge.logged, Bridge.page, Bridge.ready

helpers.describe("diagnostics bridge (linux): paths, versions and machine", function()
	helpers.it("lists the folders under the logs folder", function()
		with_bridge(function(bridge)
			local paths = sections(bridge).paths
			helpers.assert_eq(paths.config_dir, "/conf")
			helpers.assert_eq(paths.logs_dir, "/logs")
			helpers.assert_eq(paths.log_today, "/logs/main.log")
			helpers.assert_eq(paths.errors_today, "/nonexistent/errors.log")
			helpers.assert_eq(paths.crash_dir, "/crash")
			helpers.assert_eq(paths.diagnostics_dir, "/logs/" .. bridge.config().schema.report.subdir)
			helpers.assert_eq(paths.app_dir, require("core.fs.engine.paths").driver_root())
			helpers.assert_true(bridge.config() == bridge.config(), "the documents load once")
		end)
	end)

	helpers.it("leaves out an unset logs folder", function()
		with_bridge(function(bridge, w)
			w.log_dir = ""
			local paths = sections(bridge).paths
			helpers.assert_nil(paths.logs_dir)
			helpers.assert_nil(paths.diagnostics_dir)
		end)
	end)

	helpers.it("reports the versions, the model and the hardware", function()
		with_bridge(function(bridge, w)
			local first = sections(bridge)
			helpers.assert_eq(first.versions, { ergopti_version = require("updater.engine.version").VERSION,
				commit = "abc (git)", channel = "beta", runtime = "LuaJIT" })
			helpers.assert_eq(first.hardware, { model = "LENOVO ThinkPad X1", cpu = "CPU", cpu_cores = 4,
				arch = "x86_64", ram_total = 9 })
			w.webkit, w.files = "2.44.1", {}
			local second = sections(bridge)
			helpers.assert_eq(second.versions.webview, "WebKitGTK 2.44.1")
			helpers.assert_nil(second.hardware.model)
		end)
	end)

	helpers.it("lists the monitors in pixels and marks the main one", function()
		with_bridge(function(bridge)
			local function monitor(width, scale, primary)
				return { get_geometry = function() return { width = width, height = 100 } end,
					get_scale_factor = function() return scale end, is_primary = function() return primary end }
			end
			local monitors = { [0] = monitor(200, 2, true), [1] = monitor(300, 1, false) }
			package.loaded["lgi"] = { Gdk = { Display = { get_default = function()
				return { get_n_monitors = function() return 2 end, get_monitor = function(_, i) return monitors[i] end }
			end } } }
			helpers.assert_eq(sections(bridge).hardware.displays, { "400×200 @2x (main)", "300×100 @1x" })
			package.loaded["lgi"] = { Gdk = { Display = { get_default = function() return nil end } } }
			helpers.assert_nil(sections(bridge).hardware.displays)
		end)
	end)
end)

helpers.describe("diagnostics bridge (linux): system and input", function()
	helpers.it("copies the system facts, the daemon's memory, uptime and elevation", function()
		with_bridge(function(bridge, w)
			w.layout = "ergopti"
			local system = sections(bridge).system
			helpers.assert_eq(system, { os = "OS", kernel = "K", display_server = "x11", desktop = "kde", locale = "fr",
				keyboard_layout = "ergopti", ram_free = 3, process_memory = 10240, uptime = 61, elevated = true })
			w.files["/proc/self/status"], w.uptime, w.layout = "Name:\tl\n", nil, false
			local bare = sections(bridge).system
			helpers.assert_nil(bare.process_memory)
			helpers.assert_nil(bare.elevated)
			helpers.assert_nil(bare.uptime)
			helpers.assert_nil(bare.keyboard_layout)
			w.files["/proc/self/status"] = "Name:\tl\nUid:\t0\t1000\t0\t0\n"
			helpers.assert_eq(sections(bridge).system.elevated, false, "the effective uid decides")
		end)
	end)

	helpers.it("lists open applications once, sorted, only with details on X11", function()
		with_bridge(function(bridge, w)
			w.windows = { { appId = "zed", windowTitle = "a" }, { appId = "ant", windowTitle = "b" },
				{ appId = "zed", windowTitle = "c" }, { appId = "", windowTitle = "d" },
				{ appId = "hidden", windowTitle = "" }, "junk", { windowTitle = "e" } }
			helpers.assert_eq(sections(bridge, {}, true).system.running_apps, { "ant", "zed" })
			helpers.assert_nil(sections(bridge, {}, false).system.running_apps)
			w.x11 = false
			helpers.assert_nil(sections(bridge, {}, true).system.running_apps)
			helpers.assert_true(logged(w, "info: Open applications are not listed"))
		end)
	end)

	helpers.it("reads the modifiers, CapsLock and text automation", function()
		with_bridge(function(bridge, w)
			local input = sections(bridge).input
			helpers.assert_eq(input, { shift = true, ctrl = false, alt = false, altgr = false, meta = false,
				caps_lock = false, remap_phase = "active", keymap_resolved = true,
				text_automation = "blocked", text_automation_reason = "password" })
			helpers.assert_true(not logged(w, "CapsLock"))
			w.caps, w.ready = nil, "yes"
			input = sections(bridge).input
			helpers.assert_nil(input.caps_lock)
			helpers.assert_eq(input.keymap_resolved, false)
			helpers.assert_true(logged(w, "warn: Diagnostics could not read the CapsLock state: no led."))
		end)
	end)

	helpers.it("names the remapping phase by priority", function()
		with_bridge(function(bridge, w)
			local paused = { is_paused = function() return true end }
			helpers.assert_eq(sections(bridge, paused).input.remap_phase, "paused")
			helpers.assert_eq(sections(bridge, { is_paused = function() return false end }).input.paused, false)
			w.running = false
			helpers.assert_eq(sections(bridge, paused).input.remap_phase, "idle")
			w.recovering = true
			helpers.assert_eq(sections(bridge, paused).input.remap_phase, "recovering")
		end)
	end)

	helpers.it("lists the features in order and omits what nobody can answer", function()
		with_bridge(function(bridge)
			local function on() return { is_enabled = function() return true end } end
			local state = { config = { get_groups = function() return { "a" } end, is_group_enabled = function() return false end },
				shortcuts = on(), gestures = {}, keystats = on() }
			helpers.assert_eq(sections(bridge, state).features.items, { { id = "hotstrings", enabled = false },
				{ id = "shortcuts", enabled = true }, { id = "tapholds", enabled = true }, { id = "metrics", enabled = true } })
			state = { config = { get_groups = function() return nil end, is_group_enabled = function() return true end } }
			helpers.assert_eq(sections(bridge, state).features.items[1], { id = "hotstrings", enabled = false })
			state = { config = { get_groups = function() return {} end } }
			helpers.assert_eq(sections(bridge, state).features.items, { { id = "tapholds", enabled = true } })
		end)
	end)
end)

helpers.describe("diagnostics bridge (linux): system and input", function()
	helpers.it("reports the AI engine's switch, backend and model", function()
		with_bridge(function(bridge, w)
			helpers.assert_eq(sections(bridge).ai, {})
			local llm = { is_enabled = function() return true end, get_backend = function() return "ollama" end,
				get_current_model = function() return "m1" end }
			helpers.assert_eq(sections(bridge, { llm = llm }).ai, { ai_enabled = true, ai_backend = "ollama", ai_model = "m1" })
			helpers.assert_eq(sections(bridge, { llm = {} }).ai, {})
			llm.get_backend = function() return 5 end
			helpers.assert_nil(sections(bridge, { llm = llm }).ai.ai_backend)
			helpers.assert_true(logged(w, "warn: Diagnostics could not read the AI backend: 5."))
		end)
	end)

	helpers.it("names the log level and whether it is detailed", function()
		with_bridge(function(bridge)
			local Logger = require("core.logger.engine")
			local developer = sections(bridge).developer
			helpers.assert_eq(Logger.LEVELS[developer.log_level], Logger.get_level())
			helpers.assert_eq(developer.ring_lines, #Logger.ring_buffer_snapshot())
			helpers.assert_eq(developer.detailed_log, require("core.logger.engine.level_setting").is_detailed(
				developer.log_level, require("menu.engine.manifest_reader").find_entry_by_path(
					require("settings._generated.keys").KEY.SCRIPT_LOG_LEVEL), Logger))
		end)
	end)

	helpers.it("names each log level the daemon can run at", function()
		with_bridge(function(bridge)
			local Logger = require("core.logger.engine")
			local before = Logger.get_level()
			local named = {}
			for name in pairs(Logger.LEVELS) do
				Logger.set_level(name)
				local ok, developer = pcall(function() return sections(bridge).developer end)
				Logger.set_level(before)
				assert(ok, developer)
				named[name] = developer.log_level
			end
			helpers.assert_eq(named, { DEBUG = "DEBUG", INFO = "INFO", WARNING = "WARNING", ERROR = "ERROR" })
		end)
	end)
end)

helpers.describe("diagnostics bridge (linux): devices and permissions", function()
	helpers.it("lists keyboards, mice and touchpads by bus, without names unless asked", function()
		with_bridge(function(bridge)
			local function row(bus, kind, vendor, product, name)
				return { bus = bus, kind = kind, vendor_id = vendor, product_id = product, name = name }
			end
			helpers.assert_eq(sections(bridge).peripherals.items, {
				row("internal", "keyboard", "0001", "0001"), row("usb", "mouse", "046d", "c077"),
				row("bluetooth", "touchpad", "05ac", "0265"), row("internal", "touchpad", "06cb", "7a13"),
				row("internal", "keyboard", "0000", "0001"), row("other", "mouse", "1111", "2222"),
			})
			helpers.assert_eq(sections(bridge, {}, true).peripherals.items[1].name, "AT Keyboard")
		end)
	end)

	helpers.it("checks the first keyboard's node for reading and uinput for writing", function()
		with_bridge(function(bridge, w)
			local items = sections(bridge).permissions.items
			helpers.assert_eq(items, { { id = "input_devices", state = "granted" }, { id = "uinput", state = "granted" } })
			helpers.assert_eq(w.stat_path, "/dev/input/event0")
			helpers.assert_eq(w.checked, { { "/dev/input/event0", "R" }, { "/dev/uinput", "W" } })
			w.writable, w.access = false, false
			helpers.assert_eq(sections(bridge).permissions.items,
				{ { id = "input_devices", state = "missing" }, { id = "uinput", state = "missing" } })
			w.writable = nil
			helpers.assert_eq(sections(bridge).permissions.items[2].state, "unknown")
			helpers.assert_true(logged(w, "warn: Diagnostics could not check /dev/uinput: EIO boom."))
			w.files["/proc/bus/input/devices"] = nil
			local none = sections(bridge)
			helpers.assert_eq(none.permissions.items[1].state, "unknown")
			helpers.assert_eq(none.peripherals.items, {})
		end)
	end)

	for _, case in ipairs({
		{ "stat EACCES", nil, "EACCES", "missing" }, { "stat EPERM", nil, "EPERM", "missing" },
		{ "stat 13", nil, 13, "missing" }, { "stat 1", nil, 1, "missing" }, { "absent", nil, "ENOENT", "unknown" },
		{ "a regular file", { type = "file" }, nil, "unknown" },
	}) do
		helpers.it("judges a device node: " .. case[1], function()
			with_bridge(function(bridge, w)
				w.stat, w.stat_code = case[2], case[3]
				helpers.assert_eq(bridge._device_access_for_test("/d"), case[4])
			end)
		end)
	end

	for _, case in ipairs({ { "EACCES", "missing" }, { "EPERM", "missing" }, { 13, "missing" }, { 1, "missing" },
		{ "EIO", "unknown" } }) do
		helpers.it("judges a refused access " .. tostring(case[1]), function()
			with_bridge(function(bridge, w)
				w.access, w.access_code = nil, case[1]
				helpers.assert_eq(bridge._device_access_for_test("/d"), case[2])
			end)
		end)
	end
end)

helpers.describe("diagnostics bridge (linux): the snapshot", function()
	helpers.it("stamps the driver, schema and flags, strictly boolean", function()
		with_bridge(function(bridge, w)
			local snapshot = bridge.build_snapshot("junk", "yes", 1)
			helpers.assert_eq({ snapshot.schema_version, snapshot.driver, snapshot.detailed, snapshot.extensive },
				{ bridge.config().schema.schema_version, "linux", false, false })
			helpers.assert_nil(w.completed, "phase A reads no configuration")
			helpers.assert_true(not logged(w, "over the"))
			helpers.assert_true(not logged(w, "does not declare"))
			snapshot = bridge.build_snapshot({}, true, true)
			helpers.assert_eq({ snapshot.detailed, snapshot.extensive }, { true, true })
			helpers.assert_eq(snapshot.probes.github_api.state, "pending")
		end)
	end)

	helpers.it("completes the configuration for a local report and logs its failure", function()
		with_bridge(function(bridge, w)
			w.configuration_error = "toml broke"
			local snapshot = bridge.build_snapshot({}, false, false, true)
			helpers.assert_true(w.completed[1] == snapshot)
			helpers.assert_eq(w.completed[2].driver, "linux")
			helpers.assert_true(logged(w, "error: The configuration could not be collected: toml broke."))
		end)
	end)

	helpers.it("measures phase A and notes a budget overrun", function()
		with_bridge(function(bridge, w)
			local budget = bridge.config().schema.phase_a_budget_ms
			w.tick = budget
			local snapshot = bridge.build_snapshot({}, false)
			helpers.assert_true(snapshot.sections.developer.phase_a_ms > budget)
			helpers.assert_true(logged(w, "info: The synchronous diagnostics took "))
		end)
	end)

	helpers.it("leaves a raising section empty and names it", function()
		with_bridge(function(bridge, w)
			w.held = nil
			helpers.assert_eq(sections(bridge).input, {})
			helpers.assert_true(logged(w, "error: Diagnostics collector 'input' raised: "))
		end)
	end)

	helpers.it("resolves the configuration probe's ports, overrides first", function()
		with_bridge(function(bridge)
			local schema = bridge.config().schema
			local context = bridge.configuration_context(schema)
			local id, name = next(schema.configuration.file_names)
			helpers.assert_eq(context.path_of(id), "/conf/" .. name)
			helpers.assert_true(context.schema == schema and context.open_fn == nil)
			helpers.assert_eq(context.features(), require("menu.engine.manifest_reader").features())
			helpers.assert_eq(context.clock(), 0)
			local features, path_of, open_fn, clock = function() end, function() end, function() end, function() end
			context = bridge.configuration_context(schema, { features = features, path_of = path_of, open_fn = open_fn, clock = clock })
			helpers.assert_true(context.features == features and context.path_of == path_of
				and context.open_fn == open_fn and context.clock == clock)
		end)
	end)
end)

helpers.describe("diagnostics bridge (linux): page actions", function()
	helpers.it("merges a probe answer into the snapshot and pushes it", function()
		with_bridge(function(bridge, w)
			local snapshot = ready(bridge, w).snapshot
			w.publish("github_api", { state = "ok" }, { network = { github_api = "v" } })
			helpers.assert_eq(snapshot.sections.network.github_api, "v")
			helpers.assert_eq(snapshot.probes.github_api, { state = "ok" })
			local prefix = "if(window.receiveDiagnostics)window.receiveDiagnostics("
			local js = w.pushed[1][2]
			helpers.assert_eq(w.pushed[1][1], "healthcheck")
			helpers.assert_eq(js:sub(1, #prefix), prefix)
			helpers.assert_eq(require("core.text.engine.json").decode(js:sub(#prefix + 1, -2)),
				{ type = "probe", id = "github_api", result = { state = "ok" }, sections = { network = { github_api = "v" } } })
		end)
	end)

	helpers.it("logs a probe answer it cannot encode", function()
		with_bridge(function(bridge, w)
			ready(bridge, w)
			local Json = require("core.text.engine.json")
			local encode = Json.encode
			Json.encode = function() error("nope") end
			local ok, err = pcall(w.publish, "github_api", { state = "ok" })
			Json.encode = encode
			helpers.assert_true(ok, tostring(err))
			helpers.assert_eq(#w.pushed, 0)
			helpers.assert_true(logged(w, "error: A diagnostics message could not be encoded: "))
		end)
	end)

	helpers.it("warns about a message for a page that is gone", function()
		with_bridge(function(bridge, w)
			helpers.assert_nil(bridge.on_message({ action = "close" }, {}, page(w)))
			helpers.assert_true(logged(w, "warn: A diagnostics page message arrived for a page that is gone."))
		end)
	end)

	helpers.it("prepares or drops today's log", function()
		with_bridge(function(bridge, w)
			local snapshot = ready(bridge, w).snapshot
			helpers.assert_eq(bridge.on_message({ action = "day_log", enabled = false }, {}, page(w)),
				{ type = "action", action = "day_log", ok = true, state = "off" })
			helpers.assert_true(w.day.discarded == snapshot)
			helpers.assert_nil(w.day.prepared)
			w.day.reply = { state = "ready", lines = 2, bytes = 30 }
			helpers.assert_true(bridge.on_message({ action = "day_log", enabled = true }, {}, page(w)) == w.day.reply)
			helpers.assert_true(w.day.prepared == snapshot)
			helpers.assert_eq(w.day.context, { home = "/home/jdoe" })
			helpers.assert_eq(w.day.text, "/logs/main.log#100")
			helpers.assert_true(logged(w, "success: Today's log is ready: 2 lines, 30 bytes."))
			w.day.reply = { state = "too_large" }
			bridge.on_message({ action = "day_log", enabled = true }, {}, page(w))
			helpers.assert_true(logged(w, "warn: Today's log is not attachable: too_large."))
		end)
	end)

	helpers.it("exports the shared document, reading the configuration only while pending", function()
		with_bridge(function(bridge, w)
			local snapshot = ready(bridge, w).snapshot
			snapshot.probes.configuration = { state = "ok" }
			local answer = bridge.on_message({ action = "export_snapshot", export_sequence = 3, day_log = true }, {}, page(w))
			helpers.assert_nil(w.completed)
			helpers.assert_eq(answer.share_text, "SHARED")
			helpers.assert_eq(w.document, { bridge.config().schema.share_policy.notice_key, true })
			snapshot.probes.configuration, w.configuration_error = nil, "bad"
			bridge.on_message({ action = "export_snapshot", export_sequence = 4 }, {}, page(w))
			helpers.assert_true(w.completed[1] == snapshot)
			helpers.assert_eq(w.document[2], false)
			helpers.assert_true(logged(w, "error: The configuration could not be collected: bad."))
		end)
	end)
end)

helpers.describe("diagnostics bridge (linux): page actions", function()
	helpers.it("refuses an export whose page checks cannot be captured", function()
		with_bridge(function(bridge, w)
			ready(bridge, w)
			w.capture = false
			helpers.assert_eq(bridge.on_message({ action = "export_snapshot", export_sequence = 5 }, {}, page(w)),
				{ type = "action", action = "export_snapshot", ok = false, export_sequence = 5 })
			helpers.assert_nil(w.document)
		end)
	end)

	helpers.it("numbers each refreshed snapshot", function()
		with_bridge(function(bridge, w)
			helpers.assert_eq(ready(bridge, w).snapshot.export_revision, 1)
			helpers.assert_eq(bridge.on_message({ action = "refresh" }, {}, page(w)).snapshot.export_revision, 2)
			helpers.assert_eq(bridge.on_message({ action = "refresh" }, {}, page(w)).snapshot.export_revision, 3)
		end)
	end)

	helpers.it("hands the retained snapshot's paths to the action and pushes its later result once", function()
		with_bridge(function(bridge, w)
			local snapshot = ready(bridge, w).snapshot
			helpers.assert_nil(bridge.on_message({ action = "open_path", id = "logs_dir" }, {}, page(w)))
			local call = w.performed[1]
			helpers.assert_true(call.paths == snapshot.sections.paths and call.snapshot == snapshot)
			local owner = w.owner
			helpers.assert_eq(owner.current(), true)
			owner.complete({ ok = true })
			owner.complete({ ok = false })
			helpers.assert_eq(#w.pushed, 1)
			helpers.assert_contains(w.pushed[1][2], '"action":"open_path"')
			helpers.assert_contains(w.pushed[1][2], '"type":"action"')
			bridge.on_message({ action = "cancel" }, {}, page(w))
			helpers.assert_eq(w.request_cancels, 0, "a finished request is not held")
		end)
	end)

	helpers.it("answers an inline result and cancels the finished request", function()
		with_bridge(function(bridge, w)
			ready(bridge, w)
			w.perform = function(owner)
				owner.complete({ ok = true, path = "/p" })
				return { cancel = function() w.request_cancels = w.request_cancels + 1 end }
			end
			helpers.assert_eq(bridge.on_message({ action = "open_path", id = "logs_dir" }, {}, page(w)),
				{ type = "action", action = "open_path", ok = true, path = "/p" })
			helpers.assert_eq(w.request_cancels, 1)
			helpers.assert_eq(#w.pushed, 0)
		end)
	end)

	for _, retiring in ipairs({ "cancel", "refresh", "close", "window" }) do
		helpers.it("cancels a running action on " .. retiring, function()
			with_bridge(function(bridge, w)
				ready(bridge, w)
				bridge.on_message({ action = "open_path", id = "logs_dir" }, {}, page(w))
				if retiring == "window" then bridge.on_window_closed(nil)
				else bridge.on_message({ action = retiring }, {}, page(w)) end
				helpers.assert_eq(w.request_cancels, 1)
				helpers.assert_eq(w.owner.current(), false)
			end)
		end)
	end

	helpers.it("answers a raising action as a failure", function()
		with_bridge(function(bridge, w)
			ready(bridge, w)
			w.perform = function() error("sink boom") end
			helpers.assert_eq(bridge.on_message({ action = "open_path", id = "logs_dir" }, {}, page(w)),
				{ type = "action", action = "open_path", ok = false })
			helpers.assert_true(logged(w, "error: The diagnostics action 'open_path' failed: "))
		end)
	end)
end)

helpers.describe("diagnostics bridge (linux): page actions", function()
	helpers.it("ignores another page's close box", function()
		with_bridge(function(bridge, w)
			ready(bridge, w)
			bridge.on_window_closed(w.epoch + 1)
			helpers.assert_eq(w.cancels, 0)
			bridge.on_window_closed(w.epoch)
			helpers.assert_eq(w.cancels, 1)
		end)
	end)

	helpers.it("opens in the session's locale and refuses to stack windows", function()
		with_bridge(function(bridge, w)
			w.epoch = nil
			helpers.assert_eq(bridge.open(), true)
			helpers.assert_eq(#w.hidden, 0)
			helpers.assert_eq(w.shown, { { "healthcheck", "es" } })
			w.epoch, w.refuse_hide = 3, true
			helpers.assert_eq(bridge.open(), false)
			helpers.assert_eq(#w.shown, 1)
			helpers.assert_true(logged(w, "error: The open diagnostics window could not be replaced."))
		end)
	end)

	helpers.it("delegates the windowless delivery with the manager's facts", function()
		with_bridge(function(bridge, w)
			local info = { component = "lgi" }
			helpers.assert_eq(bridge.on_window_unavailable(info), "delivered")
			helpers.assert_true(w.delivered == info)
			helpers.assert_eq({ bridge.bridge_name, bridge.DRIVER }, { "healthcheck", "linux" })
		end)
	end)
end)
