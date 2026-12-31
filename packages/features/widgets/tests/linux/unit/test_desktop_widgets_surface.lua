--- tests/unit/widgets/test_desktop_widgets_surface.lua

--- The windows of the desktop widgets: what each shape paints, the level and the
--- mouse of a widget, its drag and its resize, and a machine that cannot draw.
local helpers = require("tests.helpers")
local Contract = require("tests.lua.widgets.widget_surface_contract")
local spec_of, shape_of = Contract.spec_of, Contract.shape_of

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
	local world = { calls = {}, windows = {}, menu = nil }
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
		end,
		Menu = function()
			world.menu = { items = {} }
			function world.menu:append(item) self.items[#self.items + 1] = item end
			function world.menu:show_all() end
			function world.menu:popup_at_pointer(event) self.is_shown = event == nil end
			return world.menu
		end,
		SeparatorMenuItem = function() return { label = "-" } end,
		MenuItem = function(item)
			function item:set_sensitive(is_sensitive) self.is_sensitive = is_sensitive end
			return item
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
	local module = helpers.load_module("widgets.adapters.widget_surface")
	module._set_binding_for_test(binding)
	return module, world
end

local function painted(shapes)
	local module, world = surface()
	module.paint(recorder(world), spec_of(shapes))
	return world
end

local function paints()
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
		Contract.note(helpers, function(shape) return painted({ shape }).shown.size end, 1)
	end)
end

local function stands()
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
		local at = nil
		--- Hands the window an event where the mouse went down, moved by dx and dy.
		local function send(name, dx, dy, button)
			local window = world.windows[1]
			return window[name](window, { x = at.x + dx, y = at.y + dy, x_root = dx, y_root = dy, button = button or 1 })
		end
		local moved = { x = 0, y = 0 }
		Contract.drag(helpers, module, {
			down = function(x, y)
				at = { x = x, y = y }
				helpers.assert_eq(send("on_button_press_event", 0, 0, 2), false, "another button does nothing")
				send("on_button_press_event", 0, 0)
			end,
			move = function(dx, dy)
				at = at or { x = 0, y = 0 }
				moved = { x = dx, y = dy }
				send("on_motion_notify_event", dx, dy)
			end,
			up = function() send("on_button_release_event", moved.x, moved.y) end,
			moved_to = function() return last(world, "move")[1] end,
		})
		module.show(7, spec_of({}, { locked = true }))
		helpers.assert_eq(send("on_button_press_event", 0, 0), false)
		helpers.assert_eq(send("on_button_press_event", 0, 0, 3), false, "a locked widget has no menu")
		helpers.assert_eq(world.menu, nil)
	end)

	helpers.it("opens a menu on a right click", function()
		local module, world = surface()
		local function send(name, x, y, button)
			local window = world.windows[1]
			return window[name](window, { x = x, y = y, x_root = x, y_root = y, button = button })
		end
		Contract.menu(helpers, module, {
			right = function(x, y) helpers.assert_eq(send("on_button_press_event", x, y, 3), true) end,
			move = function(dx, dy) send("on_motion_notify_event", dx, dy, 0) end,
			titles = function()
				local titles = {}
				for i, item in ipairs(world.menu.items) do titles[i] = item.label end
				return titles
			end,
			choose = function(i) world.menu.items[i].on_activate() end,
		})
		helpers.assert_eq(world.menu.is_shown, true)
		helpers.assert_eq(world.menu.items[3].is_sensitive, false)
	end)
end

local function ends()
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
end

helpers.describe("the windows of the desktop widgets", function()
	paints()
	stands()
	ends()
end)
