--- tests/unit/gestures/test_desktop_overlap_notice.lua

--- ==============================================================================
--- MODULE: Desktop Gesture Overlap Notice
--- DESCRIPTION:
--- Checks which assignments are reported as a possible overlap with the desktop,
--- which settings panel each desktop opens, what the deferred warning asks and
--- remembers, the single boot announcement and the status rows.
--- ==============================================================================

local helpers = require("tests.helpers")

local NAMES = { "gestures.ui.conflicts", "core.i18n.engine.i18n", "core.fs.adapters.storage",
	"core.process.adapters.shell_runner", "core.logger.engine.shim", "core.events.loop", "core.ui.ui.modal",
	"core.ui.ui.native_dialog", "menu.engine.manifest_menu", "menu.engine.renderer" }

--- Records every effect of the module at its own boundaries.
--- @return table world
local function new_world()
	return {
		store = {}, queued = {}, logs = {}, commands = {}, runs = {}, probed = {},
		installed = true, run_answer = true, set_answer = true, selection = "", accepted = true,
		env = {}, defer_answer = true,
	}
end

--- @param world table
local function install(world)
	package.loaded["core.i18n.engine.i18n"] = {
		get = function(key)
			if key == "gestures.system.slot_unknown_caption" then return "%s — unknown" end
			return key
		end,
		section = function(key) return key end,
	}
	package.loaded["core.fs.adapters.storage"] = {
		get = function(key, default)
			local value = world.store[key]
			if value == nil then return default end
			return value
		end,
		set = function(key, value)
			if world.set_answer then world.store[key] = value end
			return world.set_answer
		end,
	}
	package.loaded["core.process.adapters.shell_runner"] = {
		quote = function(value) return "<" .. value .. ">" end,
		has_command = function(name) world.probed[#world.probed + 1] = name; return world.installed end,
		run = function(command) world.runs[#world.runs + 1] = command; return world.run_answer end,
		exec_checked = function(command)
			world.commands[#world.commands + 1] = command
			return world.accepted, world.selection
		end,
	}
	local function log(level)
		return function(tag, message) world.logs[#world.logs + 1] = level .. " " .. tag .. ": " .. message end
	end
	package.loaded["core.logger.engine.shim"] = { warn = log("warn"), error = log("error"), info = log("info"),
		debug = log("debug") }
	package.loaded["core.events.loop"] = { defer = function(fn, delay)
		world.queued[#world.queued + 1] = { fn = fn, delay = delay }
		return world.defer_answer
	end }
	package.loaded["core.ui.ui.modal"] = { run = function(fn) return fn() end }
	package.loaded["core.ui.ui.native_dialog"] = { command = function() return "dialog-host" end }
end

--- Runs one case against a fresh module.
--- @param body function Receives the module and the world.
local function with_conflicts(body)
	local saved, world = {}, new_world()
	for _, name in ipairs(NAMES) do saved[name] = package.loaded[name]; package.loaded[name] = nil end
	install(world)
	local getenv = os.getenv
	os.getenv = function(name)
		if name == "XDG_CURRENT_DESKTOP" or name == "DESKTOP_SESSION" then return world.env[name] end
		return getenv(name)
	end
	local ok, err = xpcall(function() body(require("gestures.ui.conflicts"), world) end, debug.traceback)
	os.getenv = getenv
	for _, name in ipairs(NAMES) do package.loaded[name] = saved[name] end
	if not ok then error(err, 0) end
end

--- @param actions table Slot -> action.
--- @return table gestures
local function manager(actions)
	local defaults = {}
	for slot in pairs(actions) do defaults[slot] = "none" end
	return {
		DEFAULT_GESTURES = defaults,
		is_enabled = function() return true end,
		is_reading = function() return false end,
		get_action = function(slot) return actions[slot] end,
	}
end

--- @param groups table
--- @return table keys
local function keys_of(groups)
	local keys = {}
	for index, group in ipairs(groups) do keys[index] = group.key .. " " .. group.slot end
	return keys
end

helpers.describe("overlapping gesture assignments", function()
	helpers.it("keeps one bound slot per gesture, sorted by gesture", function()
		with_conflicts(function(module)
			local groups = module.groups(manager({
				swipe_4_up = "tab_next", swipe_3_right = "tab_next", swipe_3_left = "tab_prev",
				tap_2 = "none", tap_3 = "   ", tap_4 = false, pinch = "tab_next",
				swipe_2_up = "enter", swipe_20_up = "enter",
			}))
			helpers.assert_eq(keys_of(groups), {
				"swipe_2 swipe_2_up", "swipe_20 swipe_20_up", "swipe_3 swipe_3_left", "swipe_4 swipe_4_up",
			})
		end)
	end)

	helpers.it("reports nothing while the gestures are off", function()
		with_conflicts(function(module)
			local gestures = manager({ tap_3 = "enter" })
			gestures.is_enabled = function() return false end
			helpers.assert_eq(module.groups(gestures), {})
		end)
	end)
end)

helpers.describe("desktop touchpad settings", function()
	local panels = {
		{ "ubuntu:GNOME", "gnome-control-center mouse" }, { "Unity", "gnome-control-center mouse" },
		{ "KDE", "systemsettings kcm_touchpad" }, { "XFCE", "xfce4-mouse-settings" },
		{ "X-Cinnamon", "cinnamon-settings mouse" }, { "Cinnamon", "cinnamon-settings mouse" }, { "MATE", "mate-mouse-properties" },
	}
	for _, panel in ipairs(panels) do
		helpers.it("has a panel for " .. panel[1], function()
			with_conflicts(function(module)
				helpers.assert_eq(module.settings_command(panel[1]), panel[2])
			end)
		end)
	end

	helpers.it("has none for an unknown or absent desktop", function()
		with_conflicts(function(module)
			helpers.assert_eq(module.settings_command("sway"), nil)
			helpers.assert_eq(module.settings_command(nil), nil)
		end)
	end)

	helpers.it("opens the current desktop's panel in the background", function()
		with_conflicts(function(module, world)
			world.env.XDG_CURRENT_DESKTOP = "KDE"
			helpers.assert_eq(module.open_settings(), true)
			helpers.assert_eq(world.probed, { "systemsettings" })
			helpers.assert_eq(world.runs, { "systemsettings kcm_touchpad >/dev/null 2>&1 &" })
			helpers.assert_eq(world.logs, {})
		end)
	end)

	helpers.it("falls back to the session name when the desktop is not declared", function()
		with_conflicts(function(module, world)
			world.env.DESKTOP_SESSION = "mate"
			helpers.assert_eq(module.open_settings(), true)
			helpers.assert_eq(world.runs, { "mate-mouse-properties >/dev/null 2>&1 &" })
		end)
	end)

	helpers.it("refuses an unsupported desktop with a warning", function()
		with_conflicts(function(module, world)
			world.env.XDG_CURRENT_DESKTOP = "sway"
			helpers.assert_eq(module.open_settings(), false)
			helpers.assert_eq(world.probed, {})
			helpers.assert_eq(world.runs, {})
			helpers.assert_eq(world.logs,
				{ "warn gesture_conflicts: The current desktop exposes no supported touchpad settings command." })
		end)
	end)

	helpers.it("runs nothing when the panel is not installed", function()
		with_conflicts(function(module, world)
			world.env.XDG_CURRENT_DESKTOP, world.installed = "GNOME", false
			helpers.assert_eq(module.open_settings(), false)
			helpers.assert_eq(world.probed, { "gnome-control-center" })
			helpers.assert_eq(world.runs, {})
			helpers.assert_eq(world.logs,
				{ "error gesture_conflicts: The desktop touchpad settings executable is unavailable." })
		end)
	end)

	helpers.it("reports a panel that did not start", function()
		with_conflicts(function(module, world)
			world.env.XDG_CURRENT_DESKTOP, world.run_answer = "XFCE", false
			helpers.assert_eq(module.open_settings(), false)
			helpers.assert_eq(world.logs, { "error gesture_conflicts: The touchpad settings process could not start." })
		end)
	end)
end)

local GROUP = { key = "swipe_3", slot = "swipe_3_left" }

--- Queues the warning and runs it.
--- @param module table
--- @param world table
local function answer(module, world)
	module.show(GROUP)
	world.queued[#world.queued].fn()
end

helpers.describe("overlap warning", function()
	helpers.it("waits for the event loop and asks with the slot, settings and dismissal", function()
		with_conflicts(function(module, world)
			helpers.assert_eq(module.show(GROUP), true)
			helpers.assert_eq(world.commands, {})
			helpers.assert_eq(world.queued[1].delay, 0)
			world.queued[1].fn()
			local command = world.commands[1]
			local title = require("core.ui._generated.window_titles").compose("menu.gestures.conflict_title")
			helpers.assert_true(command:find("dialog-host --list", 1, true) == 1, command)
			helpers.assert_true(command:find(" --column=<dialog.action_picker.label>", 1, true) ~= nil, command)
			helpers.assert_true(command:find(" --title=<" .. title .. ">", 1, true) ~= nil, command)
			helpers.assert_true(command:find(" --text=<gesture.slots.swipe_3_left\ngestures.system.warning>", 1, true) ~= nil, command)
			helpers.assert_true(command:find(" -- <menu.gestures.open_settings> <gestures.system.dismiss>", 1, true) ~= nil, command)
		end)
	end)

	helpers.it("answers the loop's refusal to queue it", function()
		with_conflicts(function(module, world)
			world.defer_answer = false
			helpers.assert_eq(module.show(GROUP), false)
		end)
	end)

	helpers.it("stays silent once dismissed, even when already queued", function()
		with_conflicts(function(module, world)
			module.show(GROUP)
			world.store["gesture_conflict_dismissed.swipe_3"] = true
			world.queued[1].fn()
			helpers.assert_eq(world.commands, {})
			helpers.assert_eq(module.show(GROUP), true)
			helpers.assert_eq(#world.queued, 1)
		end)
	end)

end)

helpers.describe("overlap warning answers", function()
	helpers.it("opens the settings when they are picked", function()
		with_conflicts(function(module, world)
			world.env.XDG_CURRENT_DESKTOP = "KDE"
			world.selection = "menu.gestures.open_settings\r\n"
			answer(module, world)
			helpers.assert_eq(world.runs, { "systemsettings kcm_touchpad >/dev/null 2>&1 &" })
			helpers.assert_eq(world.store, {})
		end)
	end)

	helpers.it("remembers a dismissal", function()
		with_conflicts(function(module, world)
			world.selection = "gestures.system.dismiss\n"
			answer(module, world)
			helpers.assert_eq(world.store, { ["gesture_conflict_dismissed.swipe_3"] = true })
			helpers.assert_eq(world.runs, {})
			helpers.assert_eq(world.logs, {})
		end)
	end)

	helpers.it("reports a dismissal it could not save", function()
		with_conflicts(function(module, world)
			world.selection, world.set_answer = "gestures.system.dismiss", false
			answer(module, world)
			helpers.assert_eq(world.logs, { "error gesture_conflicts: Gesture conflict dismissal could not be saved." })
		end)
	end)

	helpers.it("does nothing when the dialog is closed", function()
		with_conflicts(function(module, world)
			world.accepted, world.selection = false, "gestures.system.dismiss"
			answer(module, world)
			helpers.assert_eq(world.store, {})
			helpers.assert_eq(world.runs, {})
		end)
	end)

	helpers.it("remembers nothing when the list is confirmed without a choice", function()
		with_conflicts(function(module, world)
			world.selection = ""
			answer(module, world)
			helpers.assert_eq(world.store, {})
			helpers.assert_eq(world.runs, {})
		end)
	end)

	helpers.it("announces the overlaps once per start", function()
		with_conflicts(function(module, world)
			local gestures = manager({ tap_3 = "enter", swipe_4_up = "enter" })
			module.notify_boot(gestures)
			module.notify_boot(gestures)
			helpers.assert_eq(#world.queued, 2)
		end)
	end)
end)

--- @param module table
--- @return table children The rows under the status row.
local function status_children(module, actions)
	local rows = module.rows(manager(actions or { tap_3 = "enter" }))
	return rows[1].items
end

helpers.describe("overlap status rows", function()
	helpers.it("lists one captioned settings row per overlapping gesture", function()
		with_conflicts(function(module, world)
			world.env.XDG_CURRENT_DESKTOP = "KDE"
			local children = status_children(module, { tap_3 = "enter", swipe_4_up = "enter" })
			helpers.assert_eq(#children, 3)
			helpers.assert_eq(children[1].label, "menu.gestures.reading_off")
			helpers.assert_eq(children[2].label, "gesture.slots.swipe_4_up — unknown")
			helpers.assert_eq(children[3].label, "gesture.slots.tap_3 — unknown")
			children[3].action()
			helpers.assert_eq(world.runs, { "systemsettings kcm_touchpad >/dev/null 2>&1 &" })
		end)
	end)

	local environments = {
		{ name = "a declared desktop", env = { XDG_CURRENT_DESKTOP = "KDE", DESKTOP_SESSION = "custom" }, rows = 1 },
		{ name = "a session name alone", env = { DESKTOP_SESSION = "gnome" }, rows = 1 },
		{ name = "an unsupported desktop", env = { XDG_CURRENT_DESKTOP = "sway" }, rows = 2 },
	}
	for _, case in ipairs(environments) do
		helpers.it("says when no settings panel is known: " .. case.name, function()
			with_conflicts(function(module, world)
				world.env = case.env
				local gestures = manager({})
				local children = module.rows(gestures)[1].items
				helpers.assert_eq(#children, case.rows)
			end)
		end)
	end

	local withdrawals = {
		{ "gesture_system_slot_linux_frame", "nil" }, { "gesture_system_slot_linux_frame", "two" },
		{ "gesture_system_linux_children", "nil" }, { "gesture_system_status_linux_frame", "nil" },
		{ "gesture_system_status_linux_frame", "two" },
	}
	for _, case in ipairs(withdrawals) do
		local section, shape = case[1], case[2]
		helpers.it("shows no status when " .. section .. " answers " .. shape, function()
			with_conflicts(function(module)
				local renderer = require("menu.engine.manifest_menu")
				local original = renderer.template_rows
				renderer.template_rows = function(key, ...)
					if key == section then
						if shape == "nil" then return nil end
						return { {}, {} }
					end
					return original(key, ...)
				end
				local ok, rows = pcall(module.rows, manager({ tap_3 = "enter" }))
				renderer.template_rows = original
				helpers.assert_eq(ok, true, tostring(rows))
				helpers.assert_eq(rows, {})
			end)
		end)
	end
end)
