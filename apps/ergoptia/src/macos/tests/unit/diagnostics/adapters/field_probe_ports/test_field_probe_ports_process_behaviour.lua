--- tests/unit/diagnostics/adapters/field_probe_ports/test_field_probe_ports_process_behaviour.lua

--- ==============================================================================
--- MODULE: Field Run Probe Ports Process Facts
--- DESCRIPTION:
--- The process ids, clocks, forwarded owners and engine icon reading of the field
--- probe ports.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.diagnostics.field_probe_ports_world")

local with_ports = World.with_ports





-- ================================
-- ================================
-- ======= 1/ Process facts =======
-- ================================
-- ================================

-- The launcher publishes its process id under the brand's own prefix.
local LAUNCHER_PID = World.brand:upper() .. "_LAUNCHER_PID"

helpers.describe("field probe ports: process facts", function()
	helpers.it("reads the process ids, clocks and heap", function()
		local collected = {}
		local real = collectgarbage
		local timer = { absoluteTime = function() return 3500000 end }
		with_ports({
			env = { [LAUNCHER_PID] = "77" },
			hs = { processInfo = { processID = 4321 }, timer = timer },
			globals = {
				{ os, "clock", function() return 2.5 end },
				{ _G, "collectgarbage", function(option)
					collected[#collected + 1] = option
					return 88
				end },
			},
		}, function(ports)
			helpers.assert_eq(ports.pid(), 4321)
			helpers.assert_eq(ports.app_start_pid(), 77)
			helpers.assert_eq(ports.cpu_ms(), 2500)
			helpers.assert_eq(ports.now_ms(), 3.5)
			helpers.assert_true(ports.now == os.time)
			helpers.assert_eq(ports.lua_heap_kb(), 88)
			ports.collect_garbage()
		end)
		helpers.assert_true(collectgarbage == real)
		helpers.assert_eq(collected, { "count", "collect" })
		for _, value in ipairs({ false, "", "12a", "a12" }) do
			with_ports({ env = { [LAUNCHER_PID] = value } }, function(ports)
				helpers.assert_eq(ports.app_start_pid(), 4321)
			end)
		end
	end)

	helpers.it("forwards text, log, accounting, gesture and shortcut owners", function()
		local calls = {}
		local action = {}
		with_ports({ modules = {
			["core.fs.adapters.file_system"] = { read = function(path) return "read:" .. path end },
			["core.logger.engine.logger"] = {
				today_log_path = function() return "/today" end,
				begin_callback_accounting = function() calls[#calls + 1] = "begin" end,
				end_callback_accounting = function() calls[#calls + 1] = "end"; return { "totals" } end,
			},
			["gestures.engine.frame_evidence"] = { counts = function() return { frames = 4 } end },
			["gestures.engine.apple_shortcut_action"] = action,
			["shortcuts.engine.keyboard_shortcuts"] = {
				get_action = function(slot) return "action:" .. slot end,
				is_slot_bound = function(slot) return "bound:" .. slot end,
				physical_assignments = function()
					return { { action = "copy" }, { action = "none" }, {}, { action = "paste" } }
				end,
				physical_delivery_available = function() return true end,
			},
			["keyboard.engine.keys.capslock_chord_evidence"] = {
				counts = function() return { presses = 5, deliveries = 6 } end,
			},
			["shortcuts.adapters.physical_shortcut_hook"] = {
				counts = function() return { suppressed = 1, delivered = 2, unacknowledged = 3, dropped = 4 } end,
			},
		} }, function(ports)
			helpers.assert_eq(ports.read_text("/f"), "read:/f")
			helpers.assert_eq(ports.today_log_path(), "/today")
			ports.begin_callback_accounting()
			helpers.assert_eq(ports.end_callback_accounting(), { "totals" })
			helpers.assert_eq(ports.gesture_frame_counts(), { frames = 4 })
			helpers.assert_true(ports.apple_shortcut_action() == action)
			helpers.assert_eq(ports.capslock_chord_facts(), { action = "action:secondary_capslock",
				bound = "bound:secondary_capslock", presses = 5, deliveries = 6 })
			helpers.assert_eq(ports.physical_shortcut_facts(), { available = true, bound = 2, suppressed = 1,
				delivered = 2, unacknowledged = 3, dropped = 4 })
			package.loaded["shortcuts.engine.keyboard_shortcuts"].physical_delivery_available = function()
				return "yes"
			end
			helpers.assert_eq(ports.physical_shortcut_facts().available, false)
		end)
		helpers.assert_eq(calls, { "begin", "end" })
	end)
end)





-- ==============================
-- ==============================
-- ======= 2/ Engine icon =======
-- ==============================
-- ==============================

--- Runs engine_icon_facts over scripted bundle files.
local function icon_facts(script)
	local facts
	local Identifiers = require("core.text._generated.identifiers").app
	local app = "/Applications/" .. Identifiers.bundle
	local engine = app .. "/Contents/Frameworks/" .. Identifiers.engine_bundle
	local plists = {
		[engine .. "/Contents/Info.plist"] = script.engine,
		[app .. "/Contents/Info.plist"] = script.app,
	}
	local read = {}
	with_ports({ hs = {
		processInfo = { bundlePath = script.path or engine },
		plist = { read = function(path)
			read[#read + 1] = path
			if plists[path] == "raise" then error("bad plist") end
			return plists[path]
		end },
		fs = { attributes = function(path, what)
			if path == engine .. "/Contents/Resources/Icon.icns" and what == "mode" then return script.icns end
			return nil
		end },
	} }, function(ports) facts = ports.engine_icon_facts() end)
	return facts, read
end

helpers.describe("field probe ports: engine icon", function()
	helpers.it("compares the engine bundle's icon with the app's", function()
		local facts = icon_facts({ icns = "file", app = { CFBundleIconFile = "AppIcon" },
			engine = { CFBundleIconFile = "Icon.icns", CFBundleIconName = "Name" } })
		helpers.assert_eq(facts, { embedded = true, readable = true, icon_file = "Icon.icns",
			app_icon_file = "AppIcon", icon_name = "Name", icns_present = true })
		facts = icon_facts({ icns = "directory", app = "raise", engine = { CFBundleIconFile = "Icon" } })
		helpers.assert_eq(facts, { embedded = true, readable = true, icon_file = "Icon", icns_present = false })
		facts = icon_facts({ icns = "file", app = "text", engine = { CFBundleIconFile = "" } })
		helpers.assert_eq(facts, { embedded = true, readable = true, icon_file = "", icns_present = false })
	end)

	helpers.it("says when the engine is not embedded or its plist cannot be read", function()
		local facts, read = icon_facts({ path = "/Applications/Hammerspoon.app" })
		helpers.assert_eq(facts, { embedded = false })
		helpers.assert_eq(#read, 0)
		for _, engine in ipairs({ "raise", "text" }) do
			helpers.assert_eq(icon_facts({ engine = engine }), { embedded = true, readable = false })
		end
	end)
end)
