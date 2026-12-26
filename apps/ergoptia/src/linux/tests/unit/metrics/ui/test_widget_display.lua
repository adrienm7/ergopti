--- tests/unit/metrics/ui/test_widget_display.lua

--- ==============================================================================
--- MODULE: The Display Behind The Speed Widget (Linux)
--- DESCRIPTION:
--- What the widget learns of the toolkit, the monitors, the pointer and the
--- event loop, and what a desktop without them leaves.
--- ==============================================================================

local H = require("tests.helpers")
local World = require("tests.support.metrics.module_world")
local Screen = require("tests.support.metrics.surface_world")

--- An lgi that hands out the given namespaces.
local function lgi(spec)
	local asked = {}
	return {
		cairo = "cairo", GLib = "glib", asked = asked,
		require = function(name, version)
			asked[#asked + 1] = { name, version }
			local known = { Gtk = true, Gdk = true, Pango = true, PangoCairo = true, Atk = true }
			assert(known[name], "Namespace not found: " .. name)
			if spec[name] == false then error("no " .. name) end
			return name
		end,
	}
end

H.describe("speed widget toolkit", function()
	H.it("binds GTK 3 once and starts accessibility (toolkit-bind)", function()
		local fake = lgi({})
		World.with({ lgi = fake }, {}, function()
			Screen.with({ keep_binding = true }, function(W, surface)
				H.assert_eq(surface.is_available(), true)
				H.assert_eq(surface.is_available(), true)
				H.assert_eq(W.accessibility_started, 1)
				H.assert_eq({ fake.asked[1], fake.asked[2] }, { { "Gtk", "3.0" }, { "Gdk", "3.0" } })
				H.assert_eq(#fake.asked, 5)
				W.reader = true
				local window = { set_app_paintable = function() end }
				setmetatable(window, { __index = function() return function() end end })
				window.get_screen = function() return { get_rgba_visual = function() end } end
				window.get_visible = function() return true end
				-- The toolkit is the bound one; only its window is a stand-in here.
				fake.require = nil
				W.options = nil
			end)
		end)
	end)

	H.it("names its window through the accessibility library it bound (toolkit-atk)", function()
		local window = setmetatable({ get_screen = function()
			return { get_rgba_visual = function() return nil end }
		end, get_visible = function() return true end }, { __index = function() return function() end end })
		local namespaces = { Gtk = { Window = function() return window end },
			Gdk = { EventMask = { BUTTON_PRESS_MASK = 1, BUTTON_RELEASE_MASK = 2, POINTER_MOTION_MASK = 4 } },
			Atk = "accessibility", Pango = {}, PangoCairo = {} }
		World.with({ lgi = { require = function(name) return assert(namespaces[name], name) end } }, {}, function()
			Screen.with({ keep_binding = true }, function(W, surface)
				W.reader = true
				H.assert_eq(surface.draw({ width = 1, height = 1, label = "5 MPM" }, 0, 0), true)
				H.assert_eq(W.named[1][1], "accessibility")
			end)
		end)
	end)

	H.it("draws without the accessibility library (toolkit-no-atk)", function()
		World.with({ lgi = lgi({ Atk = false }) }, {}, function()
			Screen.with({ keep_binding = true }, function(_, surface)
				H.assert_eq(surface.is_available(), true)
			end)
		end)
	end)

	for _, case in ipairs({
		{ "no lgi", 5, "info", "lgi is not installed" },
		{ "no GTK", lgi({ Gtk = false }), "warn", "could not be bound" },
		{ "no display", lgi({}), "info", "no display to draw on", true },
	}) do
		H.it("is unavailable, and says why once, with " .. case[1] .. " (toolkit-missing)", function()
			World.with({ lgi = case[2] }, {}, function()
				Screen.with({ keep_binding = true }, function(W, surface, lines)
					W.no_display = case[5]
					H.assert_eq(surface.is_available(), false)
					H.assert_eq(surface.is_available(), false)
					local _, count = World.said(lines, case[3]):gsub(case[4], "")
					H.assert_eq(count, 1)
					H.assert_nil(W.accessibility_started)
				end)
			end)
		end)
	end
end)

H.describe("speed widget monitors", function()
	H.it("reports the primary monitor and its work area (screen-primary)", function()
		Screen.with({}, function(W, surface)
			W.monitors = { Screen.monitor(100, 0, 800, 600), Screen.monitor(1, 2, 300, 400, { 3, 4, 290, 380 }) }
			W.primary = W.monitors[2]
			H.assert_eq(surface.screen_frame(), { x = 1, y = 2, w = 300, h = 400 })
			H.assert_eq(surface.work_area(), { x = 3, y = 4, w = 290, h = 380 })
			H.assert_eq(surface.monitor_frames(), { { x = 1, y = 2, w = 300, h = 400 }, { x = 100, y = 0, w = 800, h = 600 } })
		end)
	end)

	H.it("takes the first monitor when none is primary (screen-first)", function()
		Screen.with({}, function(W, surface)
			W.monitors = { Screen.monitor(0, 0, 10, 20, { 1, 1, 8, 18 }), Screen.monitor(10, 0, 30, 40) }
			H.assert_eq(surface.screen_frame(), { x = 0, y = 0, w = 10, h = 20 })
			H.assert_eq(surface.work_area(), { x = 1, y = 1, w = 8, h = 18 })
			H.assert_eq(surface.monitor_frames(), { { x = 0, y = 0, w = 10, h = 20 }, { x = 10, y = 0, w = 30, h = 40 } })
		end)
	end)

	H.it("says nothing it cannot know (screen-none)", function()
		Screen.with({}, function(W, surface)
			H.assert_nil(surface.screen_frame())
			H.assert_nil(surface.work_area())
			H.assert_eq(surface.monitor_frames(), {})
			W.monitors = { { get_geometry = function() return nil end, get_workarea = function() return nil end } }
			H.assert_nil(surface.screen_frame())
			H.assert_nil(surface.work_area())
			H.assert_nil(surface.pointer_position())
			W.monitors = {}
			W.binding.Gdk.Display.get_default = function() error("no display") end
			H.assert_eq(surface.monitor_frames(), {})
			H.assert_nil(surface.screen_frame())
			surface._set_binding_for_test(false)
			H.assert_nil(surface.screen_frame())
			H.assert_nil(surface.work_area())
			H.assert_eq(surface.monitor_frames(), {})
			H.assert_nil(surface.pointer_position())
		end)
	end)

	H.it("reports where the pointer is (screen-pointer)", function()
		Screen.with({}, function(W, surface)
			W.seat = { get_pointer = function() return { get_position = function() return "screen", 5, 6 end } end }
			H.assert_eq({ surface.pointer_position() }, { 5, 6 })
		end)
	end)

	H.it("runs the pending events of its window, never blocking, up to a budget (screen-pump)", function()
		Screen.with({}, function(W, surface)
			local pending = 100
			W.loop = { pending = function() return pending > 0 end, iteration = function(_, blocking)
				H.assert_eq(blocking, false)
				pending = pending - 1
			end }
			H.assert_eq(surface.pump(), 0, "no window, nothing to drain")
			surface.draw({ width = 1, height = 1 }, 0, 0)
			H.assert_eq(surface.pump(), 32)
			H.assert_eq(surface.pump(3), 3)
			pending = 2
			H.assert_eq(surface.pump(), 2)
			surface._set_binding_for_test(false)
			pending = 5
			H.assert_eq(surface.pump(), 0)
		end)
	end)
end)
