--- tests/unit/diagnostics/ui/healthcheck/test_helpers_behaviour.lua

--- ==============================================================================
--- MODULE: Healthcheck Collectors Behaviour (macOS)
--- DESCRIPTION:
--- The real collectors over controlled native ports: every field of every
--- section, the boundaries of the numeric facts, the failures that leave a fact
--- out with its warning, and the facts gated by "Include details".
--- ==============================================================================

local helpers = require("tests.helpers")
local Identifiers = require("core.text._generated.identifiers")

-- The application's version field, named after the project's layout brand
local VERSION_FIELD = Identifiers.product_names.layout:lower() .. "_version"

local World = require("tests.support.core.diagnostics_healthcheck.helpers_world")

local boom, screen, app, case = World.boom, World.screen, World.app, World.case

helpers.describe("healthcheck collectors: paths and versions", function()
	case("lists every path from its own source", function(H, world)
		world.env.launcher = "/launcher.log"
		helpers.assert_eq(H.collect_paths("diagnostics"), {
			config_dir = "/cfg/", logs_dir = "/logs", log_today = "/logs/today.log", errors_today = "/logs/errors.log",
			crash_dir = "/crash", diagnostics_dir = "/logs/diagnostics", app_dir = "/bundle/config",
			launcher_log = "/launcher.log",
		})
		helpers.assert_eq(world.warns, {})
	end)

	case("leaves unknown paths out instead of inventing them", function(H, world)
		world.paths_ready, world.logs_dir = false, nil
		world.env.launcher = ""
		hs.configdir = 42
		package.loaded["diagnostics.engine.reports.crash_reporter"].reports_dir = boom
		local paths = H.collect_paths("diagnostics")
		helpers.assert_nil(paths.config_dir)
		helpers.assert_nil(paths.diagnostics_dir)
		helpers.assert_nil(paths.logs_dir)
		helpers.assert_nil(paths.app_dir)
		helpers.assert_nil(paths.crash_dir)
		helpers.assert_nil(paths.launcher_log, "an empty variable names no log")
		helpers.assert_eq(world.warns, { "Diagnostics could not read the crash reports folder: native refusal." })
		world.env.launcher = nil
		helpers.assert_nil(H.collect_paths("diagnostics").launcher_log)
	end)

	case("reports the versions a report is triaged by", function(H, world)
		helpers.assert_eq(H.collect_versions(), {
			[VERSION_FIELD] = "2.4.0", commit = "abc1234 (build)", channel = "beta",
			runtime = "Hammerspoon 1.0.0", karabiner = "15.3.0",
		})
		helpers.assert_eq(world.exists, { "/ke/cli" })
	end)

	case("says when the pinned Karabiner is not installed and omits an unread runtime", function(H, world)
		world.installed, world.runtime = false, nil
		local versions = H.collect_versions()
		helpers.assert_eq(versions.karabiner, "15.3.0 (not installed)")
		helpers.assert_nil(versions.runtime)
	end)

	case("drops each version that raises, with one warning each", function(H, world)
		package.loaded["updater.engine"] = { current_version = boom, installed_channel = boom }
		package.loaded["core.fs.adapters.file_system"].exists = boom
		local versions = H.collect_versions()
		helpers.assert_nil(versions[VERSION_FIELD])
		helpers.assert_nil(versions.channel)
		helpers.assert_nil(versions.karabiner)
		helpers.assert_eq(#world.warns, 3)
		helpers.assert_true(world.warns[1]:match("^Diagnostics could not read the %a+ version: native refusal%.$") ~= nil)
		helpers.assert_eq({ world.warns[2], world.warns[3] }, {
			"Diagnostics could not read the update channel: native refusal.",
			"Diagnostics could not read the Karabiner-Elements version: native refusal.",
		})
	end)
end)

helpers.describe("healthcheck collectors: hardware and system", function()
	case("describes every display with its scale and the main one", function(H, world)
		world.main = screen(2, { w = 1, h = 1 })
		world.screens = {
			screen(1, { w = 1920, h = 1080, scale = 2 }),
			screen(2, { w = 2560, h = 1440, scale = 1.5 }),
			screen(3, { w = 800, h = 600, scale = 0 }),
			screen(4, { w = 640, h = 480, scale = "2" }),
			screen(5, { h = 480 }),
			screen(6, { w = 640 }),
			screen(7, nil),
			screen(8, { w = 320, h = 200, scale = 1 }),
		}
		helpers.assert_eq(H.collect_hardware(), {
			arch = "arm64", ram_total = 8000,
			displays = { "1920×1080 @2x", "2560×1440 @1.5x (main)", "800×600", "640×480", "320×200 @1x" },
		})
	end)

	case("marks no display when there is no main screen", function(H, world)
		world.screens = { screen(1, { w = 10, h = 20 }) }
		helpers.assert_eq(H.collect_hardware().displays, { "10×20" })
	end)

	case("warns when the displays cannot be read", function(H, world)
		hs.screen.allScreens = boom
		helpers.assert_nil(H.collect_hardware().displays)
		helpers.assert_eq(world.warns, { "Diagnostics could not read the displays: native refusal." })
	end)

end)

helpers.describe("healthcheck collectors: memory, system and applications", function()
	case("accepts a memory size from one byte and nothing else", function(H, world)
		for _, row in ipairs({ { 1, 1 }, { 0, nil }, { -1, nil }, { "8000", nil } }) do
			world.vm = { memSize = row[1] }
			helpers.assert_eq(H.collect_hardware().ram_total, row[2])
		end
		world.vm = nil
		helpers.assert_nil(H.collect_hardware().ram_total)
		hs.host.vmStat = boom
		helpers.assert_nil(H.collect_hardware().ram_total)
		helpers.assert_eq(world.warns[#world.warns], "Diagnostics could not read the memory statistics: native refusal.")
	end)

	case("computes free memory only from plausible page facts", function(H, world)
		for _, row in ipairs({
			{ 3, 4096, 12288 }, { 0, 4096, 0 }, { 3, 1, 3 }, { -1, 4096, nil }, { 3, 0, nil }, { 3, -1, nil },
			{ "3", 4096, nil }, { 3, "4096", nil }, { nil, 4096, nil },
		}) do
			world.vm = { pagesFree = row[1], pageSize = row[2] }
			helpers.assert_eq(H.collect_system(false, 0).ram_free, row[3])
		end
		world.vm = "unreadable"
		helpers.assert_nil(H.collect_system(false, 0).ram_free)
	end)

	case("reports the system section", function(H, world)
		helpers.assert_eq(H.collect_system(false, 77), {
			os = "macOS 15.1", locale = "fr_FR", keyboard_layout = "Test layout", ram_free = 12288, uptime = 77,
			elevated = false,
		})
		world.elevated, world.os_version = "true", nil
		hs.host.locale.current = boom
		local system = H.collect_system(false, 0)
		helpers.assert_eq(system.elevated, true)
		helpers.assert_nil(system.os)
		helpers.assert_nil(system.locale)
		helpers.assert_eq(world.warns, { "Diagnostics could not read the locale: native refusal." })
	end)

	case("lists the named regular applications sorted, only with details", function(H, world)
		world.apps = {
			app(1, "Zed"), app(0, "Agent"), app(2, "Background"), app(1, ""), app(1, nil), app(1, 12), app(1, "Arc"),
		}
		helpers.assert_eq(H.collect_system(true, 0).running_apps, { "Arc", "Zed" })
		helpers.assert_nil(H.collect_system(false, 0).running_apps)
		hs.application.runningApplications = boom
		helpers.assert_nil(H.collect_system(true, 0).running_apps)
		helpers.assert_eq(world.warns, { "Diagnostics could not read the open applications: native refusal." })
	end)
end)

helpers.describe("healthcheck collectors: input", function()
	case("maps each modifier to its own key", function(H, world)
		for _, row in ipairs({ { "shift", "shift" }, { "ctrl", "ctrl" }, { "alt", "alt" }, { "cmd", "meta" } }) do
			world.pressed = { [row[1]] = true }
			local input = H.collect_input()
			for _, field in ipairs({ "shift", "ctrl", "alt", "meta" }) do
				helpers.assert_eq(input[field], field == row[2], row[1] .. " → " .. field)
			end
			helpers.assert_eq(input.altgr, false)
		end
		world.altgr = true
		helpers.assert_eq(H.collect_input().altgr, true)
	end)

	case("reads the pause, CapsLock and lease phase", function(H, world)
		local input = H.collect_input()
		helpers.assert_eq(input.paused, false)
		helpers.assert_eq(input.caps_lock, false)
		helpers.assert_eq(input.remap_phase, "running")
		world.paused, world.caps, world.lease_ready = true, true, false
		input = H.collect_input()
		helpers.assert_eq(input.paused, true)
		helpers.assert_eq(input.caps_lock, true)
		helpers.assert_eq(input.remap_phase, "uninitialized")
		world.paused, world.lease_ready, world.lease_status = "yes", "yes", nil
		input = H.collect_input()
		helpers.assert_eq(input.paused, false)
		helpers.assert_eq(input.remap_phase, "uninitialized", "only true is an initialized controller")
		world.lease_ready = true
		helpers.assert_nil(H.collect_input().remap_phase)
		world.lease_status = 7
		helpers.assert_eq(H.collect_input().remap_phase, "7")
	end)

	case("leaves an unreadable CapsLock state out with its reason", function(H, world)
		world.caps, world.caps_error = nil, "no HID state"
		helpers.assert_nil(H.collect_input().caps_lock)
		helpers.assert_contains(world.warns[1], "Diagnostics could not read the CapsLock state: ")
		helpers.assert_contains(world.warns[1], "no HID state")
	end)

	case("publishes each key counter under its own field", function(H, world)
		world.health = {
			downs = 11, ups = 12, ups_without_down = 13, downs_without_up = 14, stuck = 15, long_holds = 16,
			late_downs = 17, late_ups = 100, stale_passed = 18, lease = { a = 2, b = 5 },
		}
		local input = H.collect_input()
		helpers.assert_eq(input.key_downs, 11)
		helpers.assert_eq(input.key_ups, 12)
		helpers.assert_eq(input.key_ups_orphaned, 13)
		helpers.assert_eq(input.key_ups_lost, 14)
		helpers.assert_eq(input.key_stuck, 15)
		helpers.assert_eq(input.key_long_holds, 16)
		helpers.assert_eq(input.key_late, 117)
		helpers.assert_eq(input.key_late_passed, 18)
		helpers.assert_eq(input.key_lease_failures, 7)
		world.health = nil
		input = H.collect_input()
		helpers.assert_nil(input.key_downs)
		helpers.assert_nil(input.key_lease_failures)
		helpers.assert_eq(world.warns, { "Diagnostics could not read the key event counters: native refusal." })
	end)
end)

helpers.describe("healthcheck collectors: what each unreadable fact is called", function()
	case("names the launcher log, pause state, lease and AI switch", function(H, world)
		os.getenv = boom
		helpers.assert_nil(H.collect_paths("diagnostics").launcher_log)
		package.loaded["shortcuts.engine.script_control"].is_paused = boom
		package.loaded["keyboard.adapters.karabiner.lease_controller"].is_initialized = boom
		local input = H.collect_input()
		helpers.assert_nil(input.paused)
		helpers.assert_nil(input.remap_phase)
		package.loaded["ai.engine"].get_runtime_llm_enabled = boom
		helpers.assert_nil(H.collect_ai().ai_enabled)
		helpers.assert_eq(world.warns, {
			"Diagnostics could not read the launcher log: native refusal.",
			"Diagnostics could not read the pause state: native refusal.",
			"Diagnostics could not read the remapping lease: native refusal.",
			"Diagnostics could not read the key event counters: native refusal.",
			"Diagnostics could not read the AI switch: native refusal.",
		})
	end)
end)

helpers.describe("healthcheck collectors: features, network and AI", function()
	case("lists the feature switches in order", function(H)
		helpers.assert_eq(H.collect_features({
			hotstrings = { a = false, b = true }, keymap = true, shortcuts = false, gestures = true,
			keystats_enabled = false,
		}), { items = {
			{ id = "hotstrings", enabled = true }, { id = "layout", enabled = true },
			{ id = "shortcuts", enabled = false }, { id = "gestures", enabled = true },
			{ id = "metrics", enabled = false }, { id = "llm", enabled = true },
		} })
	end)

	case("counts only true as an enabled hotstring group or AI", function(H, world)
		world.llm = "yes"
		helpers.assert_eq(H.collect_features({ hotstrings = { a = "yes", b = false }, keymap = "yes" }), { items = {
			{ id = "hotstrings", enabled = false }, { id = "llm", enabled = false },
		} })
	end)

	case("answers only the AI switch without a menu state", function(H, world)
		helpers.assert_eq(H.collect_features(nil), { items = { { id = "llm", enabled = true } } })
		helpers.assert_eq(H.collect_features({ hotstrings = "all" }), { items = { { id = "llm", enabled = true } } })
		package.loaded["ai.engine"].get_runtime_llm_enabled = boom
		helpers.assert_eq(H.collect_features(nil), { items = {} })
		helpers.assert_eq(world.warns, { "Diagnostics could not read the AI switch: native refusal." })
	end)

	case("formats the Wi-Fi signal as a percentage", function(H, world)
		world.signal = 64
		helpers.assert_eq(H.collect_network(), { wifi_signal = "64%" })
		world.signal = "64"
		helpers.assert_eq(H.collect_network(), {})
		world.signal = nil
		helpers.assert_eq(H.collect_network(), {})
	end)

	case("asks the shared collector about the menu manifest", function(H)
		helpers.assert_true(rawequal(H.collect_unavailable().reader, package.loaded["menu.engine.manifest_reader"]))
	end)

	case("reports the AI section and drops what raises", function(H, world)
		helpers.assert_eq(H.collect_ai(),
			{ ai_enabled = true, ai_backend = "ollama", ai_model = "model-a", ai_profile = "profile-b" })
		package.loaded["ai.engine"] = { get_runtime_llm_enabled = function() return 1 end,
			get_backend = boom, get_current_model = boom, get_active_profile = boom }
		helpers.assert_eq(H.collect_ai(), { ai_enabled = false })
		helpers.assert_eq(world.warns, {
			"Diagnostics could not read the AI backend: native refusal.",
			"Diagnostics could not read the AI model: native refusal.",
			"Diagnostics could not read the AI profile: native refusal.",
		})
	end)
end)

helpers.describe("healthcheck collectors: configuration context", function()
	local schema = { configuration = { file_names = { config = "config.toml", layers = "layers.toml" } } }

	case("resolves each configuration file where macOS keeps it", function(H)
		local context = H.configuration_context(schema)
		helpers.assert_true(context.schema == schema)
		helpers.assert_eq(context.driver, "macos")
		helpers.assert_eq(context.path_of("config"), "/resolved/ConfigTomlPath")
		helpers.assert_eq(context.path_of("layers"), "/cfg/layers.toml")
		helpers.assert_eq(context.features(), { "from-manifest" })
		helpers.assert_true(context.decode == package.loaded["core.text.engine.toml_codec"].decode)
		helpers.assert_nil(context.open_fn)
		helpers.assert_eq(context.clock(), 2.5, "milliseconds from nanoseconds")
	end)

	case("lets a test replace features, paths, opener and clock", function(H)
		local overrides = {
			features = function() end, path_of = function() end, open_fn = function() end, clock = function() end,
		}
		local context = H.configuration_context(schema, overrides)
		for key, value in pairs(overrides) do helpers.assert_true(context[key] == value, key) end
	end)
end)

helpers.describe("healthcheck collectors: permissions", function()
	case("maps native answers to granted, missing and unknown", function(H, world)
		for _, id in ipairs({ "accessibility", "screen_recording" }) do
			world[id] = { true }
			helpers.assert_eq(H.read_permission(id), { id = id, state = "granted" })
			world[id] = { false }
			helpers.assert_eq(H.read_permission(id), { id = id, state = "missing" })
			helpers.assert_eq(world.warns, {})
		end
		world.accessibility = { nil, "ax down" }
		helpers.assert_eq(H.read_permission("accessibility").state, "unknown")
		world.screen_recording = { nil }
		helpers.assert_eq(H.read_permission("screen_recording").state, "unknown")
		helpers.assert_eq(world.warns, {
			"The accessibility permission could not be read: ax down.",
			"The screen_recording permission could not be read: no answer.",
		})
	end)

	case("answers unknown when a reader raises", function(H, world)
		package.loaded["onboarding.adapters.accessibility_permission"].is_trusted = boom
		helpers.assert_eq(H.read_permission("accessibility"), { id = "accessibility", state = "unknown" })
		helpers.assert_eq(world.warns, { "Diagnostics could not read the permission accessibility: native refusal." })
	end)

	case("refuses an id without a reader", function(H)
		local ok, err = pcall(H.read_permission, "camera")
		helpers.assert_eq(ok, false)
		helpers.assert_contains(tostring(err), "no reader for the permission camera")
	end)

end)

helpers.describe("healthcheck collectors: remap approval and order", function()
	case("maps each guardian state of a loaded remap owner", function(H, world)
		helpers.assert_eq(H.read_permission("login_items").state, "unknown", "never loaded")
		package.loaded["keyboard.engine"] = true
		helpers.assert_eq(H.read_permission("login_items").state, "unknown")
		package.loaded["keyboard.engine"] = {}
		helpers.assert_eq(H.read_permission("login_items").state, "unknown")
		for _, row in ipairs({
			{ "ready", "granted" }, { "requires_approval", "missing" }, { "unavailable", "unavailable" },
			{ "not_used", "not_used" }, { "surprise", "unknown" },
		}) do
			package.loaded["keyboard.engine"] = { guardian_state = function() return row[1] end }
			helpers.assert_eq(H.read_permission("login_items").state, row[2], row[1])
		end
		helpers.assert_eq(world.warns, {})
	end)

	case("keeps the schema's order", function(H)
		helpers.assert_eq(H.collect_permissions({ "screen_recording", "input_monitoring", "accessibility" }), { items = {
			{ id = "screen_recording", state = "granted" }, { id = "input_monitoring", state = "unknown" },
			{ id = "accessibility", state = "granted" },
		} })
		helpers.assert_eq(H.collect_permissions({}), { items = {} })
	end)
end)

helpers.describe("healthcheck collectors: devices", function()
	case("classifies a device by the words of its name", function(H)
		for _, row in ipairs({
			{ "Magic Keyboard", "keyboard" }, { "Magic TRACKPAD", "touchpad" }, { "USB Touchpad", "touchpad" },
			{ "Gaming Mouse", "mouse" }, { "Keyboard with mouse", "keyboard" }, { "Webcam", "other" },
			{ "", "other" },
		}) do
			helpers.assert_eq(H.device_kind(row[1]), row[2], row[1])
		end
		helpers.assert_eq(H.device_kind(nil), "other")
		helpers.assert_eq(H.device_kind(5), "other")
	end)

	case("lists USB ids in four hex digits and names only with details", function(H, world)
		world.usb = {
			{ productName = "Magic Keyboard", vendorID = 0x5ac, productID = 0x24f },
			{ productName = "Hub", vendorID = "5ac" },
		}
		local first = { bus = "usb", kind = "keyboard", vendor_id = "05ac", product_id = "024f" }
		helpers.assert_eq(H.collect_peripherals(false), { items = { first, { bus = "usb", kind = "other" } } })
		local detailed = H.collect_peripherals(true)
		helpers.assert_eq(detailed.items[1].name, "Magic Keyboard")
		helpers.assert_eq(detailed.items[2].name, "Hub")
	end)

	case("answers an empty list when USB cannot be read", function(H, world)
		world.usb = nil
		helpers.assert_eq(H.collect_peripherals(false), { items = {} })
		helpers.assert_eq(world.warns, {})
		hs.usb.attachedDevices = boom
		helpers.assert_eq(H.collect_peripherals(false), { items = {} })
		helpers.assert_eq(world.warns, { "Diagnostics could not read the USB devices: native refusal." })
	end)
end)
