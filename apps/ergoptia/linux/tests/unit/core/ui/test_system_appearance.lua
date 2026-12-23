--- tests/unit/core/ui/test_system_appearance.lua

--- ==============================================================================
--- MODULE: Windows in the desktop's appearance (Linux)
--- DESCRIPTION:
--- On a dark desktop every window stayed light: GTK 3 does not follow the
--- settings portal, and WebKit reads GTK's setting. These cases drive the
--- adapter over a stand-in session bus: the portal's answer and its changes
--- reach GTK's setting, « no preference » gives back GTK's own, a desktop
--- without the portal keeps it, and nothing is read before a poll. The real
--- portal and WebKit are driven by tests/hardware/core/run_system_appearance.lua.
--- ==============================================================================

local h = require("tests.helpers")

local MODULE = "core.ui.adapters.system_appearance"
local restore_loaded = h.keep_loaded({ MODULE })
local Canvas = require("_generated.page_canvas")

--- A GLib.Variant stand-in of type u, v or (v).
local function number(value)
	return { get_type_string = function() return "u" end, get_uint32 = function() return value end }
end
local function boxed(inner, kind)
	return {
		get_type_string = function() return kind end,
		get_variant = function() return inner end,
		get_child_value = function() return inner end,
	}
end

--- Loads the adapter over a stand-in desktop.
--- @param own boolean GTK's initial setting.
--- @param reply table|nil The portal's answer; nil when no portal answers.
--- @return table module, table settings, function change Delivers a SettingChanged.
local function follow(own, reply)
	package.loaded[MODULE] = nil
	local module = require(MODULE)
	local settings = { gtk_application_prefer_dark_theme = own }
	local queue, on_change = {}, nil
	local bus = {
		signal_subscribe = function(_, _, _, _, _, _, _, callback) on_change = callback end,
		call = function(self, ...)
			local callback = select(select("#", ...), ...)
			queue[#queue + 1] = function() callback(self, "result") end
		end,
		call_finish = function() return reply, reply == nil and "no such interface" or nil end,
	}
	local context = {
		push_thread_default = function() end,
		pop_thread_default = function() end,
		iteration = function()
			local step = table.remove(queue, 1)
			if step then step() end
			return step ~= nil
		end,
	}
	local lgi = {
		Gtk = { Settings = { get_default = function() return settings end } },
		GLib = { MainContext = { new = function() return context end }, Variant = function() return {} end },
		Gio = {
			BusType = {}, DBusSignalFlags = {}, DBusCallFlags = {},
			bus_get = function(_, _, callback) queue[#queue + 1] = function() callback(nil, "result") end end,
			bus_get_finish = function() return bus end,
		},
	}
	-- The daemon's later turns are the test's own polls.
	local loop = { defer = function() end }
	local timings = { ms = function() return 1 end, count = function() return 5 end }
	h.assert_true(module.ensure_started(lgi, loop, timings))
	h.assert_eq(module.ensure_started(lgi, loop, timings), false, "a second start is refused")
	return module, settings, function(value, key)
		local parts = { nil, { get_string = function() return key or "color-scheme" end }, boxed(number(value), "v") }
		queue[#queue + 1] = function()
			on_change(nil, nil, nil, nil, nil, { get_child_value = function(_, index) return parts[index + 1] end })
		end
	end
end

h.describe("windows in the desktop's appearance (linux-system-appearance)", function()
	h.it("(linux-system-appearance) a dark desktop makes the windows dark, once polled", function()
		local module, settings = follow(false, boxed(boxed(boxed(number(1), "v"), "v"), "(v)"))
		h.assert_eq(settings.gtk_application_prefer_dark_theme, false, "nothing is read before a poll")
		h.assert_eq(module.canvas(), Canvas.light)
		module.poll()
		h.assert_eq(settings.gtk_application_prefer_dark_theme, true)
		h.assert_eq(module.canvas(), Canvas.dark, "the window waits in the page's dark canvas")
	end)

	h.it("(linux-system-appearance) an open window follows a change, and only that setting", function()
		local module, settings, change = follow(false, boxed(boxed(number(2), "v"), "(v)"))
		module.poll()
		change(1, "contrast")
		module.poll()
		h.assert_eq(settings.gtk_application_prefer_dark_theme, false, "another setting is not the appearance")
		change(1)
		module.poll()
		h.assert_eq(settings.gtk_application_prefer_dark_theme, true)
		change(0)
		module.poll()
		h.assert_eq(settings.gtk_application_prefer_dark_theme, false, "no preference gives back GTK's own")
	end)

	h.it("(linux-system-appearance) a desktop without the portal keeps GTK's own setting", function()
		local module, settings = follow(true, nil)
		module.poll()
		h.assert_eq(settings.gtk_application_prefer_dark_theme, true)
	end)

	h.it("(linux-system-appearance) a chosen light desktop wins over a dark GTK setting", function()
		local module, settings = follow(true, boxed(boxed(number(2), "v"), "(v)"))
		module.poll()
		h.assert_eq(settings.gtk_application_prefer_dark_theme, false)
	end)

	restore_loaded()
end)
