--- tests/unit/metrics/ui/test_desktop_widgets_surface.lua

--- The windows of the desktop widgets: what each shape paints, the level and the
--- mouse of a widget, its drag and its resize, and a machine that cannot draw.
local helpers = require("tests.helpers")

-- What the stand-in measures: each letter is this share of its size, a line this one.
local LETTER = 0.5
local PANGO = 1024

--- An object whose every method is recorded and gives itself back.
local function recorder(world, answers)
	return setmetatable({}, { __index = function(_, name)
		return function(self, ...)
			world.calls[#world.calls + 1] = { name = name, ... }
			local answer = answers and answers[name]
			if answer then return answer(...) end
			return self
		end
	end })
end

--- The calls of a name, the last one first.
local function last(world, name)
	for i = #world.calls, 1, -1 do
		if world.calls[i].name == name then return world.calls[i] end
	end
	return nil
end

--- @return table surface, table world
local function surface()
	local world = { calls = {}, windows = {} }
	local function layout()
		local self = { text = "", size = 0, width = nil }
		function self:get_context() return {} end
		function self:context_changed() end
		function self:set_font_description(description) self.size = description.size end
		function self:set_text(text) self.text = text end
		function self:set_width(width) self.width = width / PANGO end
		function self:set_wrap() end
		function self:get_baseline() return self.size * PANGO end
		function self:get_pixel_extents()
			local wide, lines = #self.text * self.size * LETTER, 1
			if self.width then lines = math.max(1, math.ceil(wide / self.width)) end
			return {}, { width = wide, height = lines * self.size }
		end
		return self
	end
	local binding = {
		Gtk = { Window = function()
			local window = recorder(world, { get_visible = function() return world.is_visible end,
				get_screen = function() return recorder(world, { get_rgba_visual = function() return nil end }) end,
				get_window = function() return nil end, destroy = function() world.is_destroyed = true end })
			world.windows[#world.windows + 1] = window
			return window
		end },
		Gdk = { EventMask = { BUTTON_PRESS_MASK = 1, BUTTON_RELEASE_MASK = 2, POINTER_MOTION_MASK = 4 } },
		cairo = { FontOptions = { create = function() return { set_antialias = function() end } end },
			Region = { create = function() return "nothing" end } },
		Pango = { FontDescription = { from_string = function()
			local description = {}
			function description:set_absolute_size(size) self.size = size / PANGO end
			return description
		end } },
		PangoCairo = { create_layout = layout, context_set_font_options = function() end,
			show_layout = function(_, shown) world.shown = shown end },
	}
	local module = helpers.load_module("metrics.adapters.widget_surface")
	module._set_binding_for_test(binding)
	return module, world
end

local function spec_of(shapes, more)
	local spec = { drawing = { shapes = shapes, said = "Words: 12" }, area = { x = 100, y = 50, w = 200, h = 100 },
		colors = { ground = "#102030", ink = "#ffffff" }, ground = 80, zoom = 0.1, grip = 16, above = false, locked = false }
	for name, value in pairs(more or {}) do spec[name] = value end
	return spec
end

local function shape_of(kind, more)
	local shape = { kind = kind, color = "ink", x = 0, y = 0, w = 1000, h = 500, size = 100, text = "", align = "start",
		strong = false, points = {}, turn = 0, sweep = 0, foot = 0, least = 0, step = 5 }
	for name, value in pairs(more or {}) do shape[name] = value end
	return shape
end

local function painted(shapes)
	local module, world = surface()
	module.paint(recorder(world), spec_of(shapes))
	return world
end

helpers.describe("the windows of the desktop widgets", function()
	helpers.it("paints only the ground translucent, so no text loses its contrast", function()
		local color = last(painted({ shape_of("box", { color = "ground" }) }), "set_source_rgba")
		helpers.assert_eq(color[4], 0.8)
		helpers.assert_eq(color[1], 0x10 / 255)
		helpers.assert_eq(last(painted({ shape_of("box") }), "set_source_rgba")[4], 1)
	end)

	helpers.it("draws every kind of shape", function()
		local ring = last(painted({ shape_of("ring", { h = 1000, turn = -90, sweep = 90 }) }), "arc")
		helpers.assert_eq(ring[3], 450)
		helpers.assert_true(math.abs(ring[4] + math.pi / 2) < 0.001 and math.abs(ring[5]) < 0.001, "from the top, clockwise")
		helpers.assert_true(last(painted({ shape_of("line", { points = { 0, 0, 10, 10 } }) }), "stroke") ~= nil)
		helpers.assert_true(last(painted({ shape_of("area", { points = { 0, 0, 10, 10, 0, 10 } }) }), "close_path") ~= nil)
		helpers.assert_eq(#last(painted({ shape_of("box", { size = 0 }) }), "rectangle"), 4)
	end)

	helpers.it("makes a text smaller rather than cutting it, and puts it on its line", function()
		local fits = painted({ shape_of("text", { text = "12", foot = 300, align = "end" }) })
		helpers.assert_eq(fits.shown.size, 100)
		helpers.assert_eq(last(fits, "move_to")[1], 900)
		helpers.assert_eq(last(fits, "move_to")[2], 200)
		helpers.assert_eq(painted({ shape_of("text", { text = ("a"):rep(40) }) }).shown.size, 50)
	end)

	helpers.it("makes a note smaller until its lines and its longest word fit, down to its least size", function()
		local function size_of(text, more)
			more.text, more.least = text, 40
			return painted({ shape_of("note", more) }).shown.size
		end
		helpers.assert_eq(size_of("one two", { w = 1000, h = 100 }), 100)
		helpers.assert_true(size_of("one two three four", { w = 400, h = 150 }) < 100, "too many lines")
		helpers.assert_eq(size_of("statistics", { w = 400, h = 1000 }), 80)
		helpers.assert_eq(size_of(("a"):rep(99), { w = 400, h = 100000 }), 40)
	end)

	helpers.it("lies under the windows or above them, and lets the mouse through once locked", function()
		local module, world = surface()
		module.show(1, spec_of({}))
		helpers.assert_eq(last(world, "set_keep_below")[1], true)
		helpers.assert_eq(last(world, "set_keep_above")[1], false)
		helpers.assert_eq(last(world, "input_shape_combine_region")[1], nil)
		helpers.assert_eq(last(world, "set_accept_focus")[1], false)
		module.show(1, spec_of({}, { above = true, locked = true }))
		helpers.assert_eq(#world.windows, 1, "a widget keeps its window")
		helpers.assert_eq(last(world, "set_keep_above")[1], true)
		helpers.assert_eq(last(world, "input_shape_combine_region")[1], "nothing")
	end)

	helpers.it("follows the mouse: moved, dropped, resized by its corner", function()
		local module, world = surface()
		local told = {}
		module.listen({
			moving = function(id, x, y)
				told[#told + 1] = ("moving %d %d %d"):format(id, x, y)
				return { x = x + 1, y = y }
			end,
			dropped = function(id, x, y) told[#told + 1] = ("dropped %d %d %d"):format(id, x, y) end,
			stretched = function(id, w, h) told[#told + 1] = ("stretched %d %d %d"):format(id, w, h) end,
		})
		module.show(7, spec_of({}))
		local window = world.windows[1]
		local function event(x, y, root_x, root_y, button)
			return { x = x, y = y, x_root = root_x, y_root = root_y, button = button or 1 }
		end
		helpers.assert_eq(window.on_button_press_event(window, event(5, 5, 0, 0, 3)), false)
		window.on_button_press_event(window, event(5, 5, 0, 0))
		window.on_motion_notify_event(window, event(35, 15, 30, 10))
		helpers.assert_eq(last(world, "move")[1], 131)
		window.on_button_release_event(window, event(35, 15, 30, 10))
		window.on_button_press_event(window, event(195, 95, 0, 0))
		window.on_motion_notify_event(window, event(235, 115, 40, 20))
		window.on_button_release_event(window, event(235, 115, 40, 20))
		helpers.assert_eq(table.concat(told, ", "), "moving 7 130 60, dropped 7 130 60, stretched 7 240 120")
		module.show(7, spec_of({}, { locked = true }))
		helpers.assert_eq(window.on_button_press_event(window, event(5, 5, 0, 0)), false)
	end)

	helpers.it("ends with its widget, and nothing is left to run", function()
		local module, world = surface()
		module.show(1, spec_of({}))
		helpers.assert_true(module.is_open())
		helpers.assert_eq(world.windows[1].on_delete_event(), true, "a desktop closing every window keeps it")
		module.close(1)
		module.close(1)
		helpers.assert_true(world.is_destroyed)
		helpers.assert_eq(module.is_open(), false)
		module.pump(5)
	end)

	helpers.it("shows nothing, and fails at nothing, where it cannot draw", function()
		local module = surface()
		module._set_binding_for_test(false)
		module.show(1, spec_of({}))
		helpers.assert_eq(module.is_available(), false)
		helpers.assert_eq(module.is_open(), false)
		helpers.assert_eq(#module.screens(), 0)
	end)
end)
