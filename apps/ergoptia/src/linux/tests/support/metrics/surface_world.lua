--- tests/support/metrics/surface_world.lua

--- ==============================================================================
--- MODULE: Speed Widget Window World
--- DESCRIPTION:
--- A display, a window toolkit and a drawing context that keep what reaches the
--- screen: every filled or stroked shape, every text, every window request.
--- ==============================================================================

local M = {}

local World = require("tests.support.metrics.module_world")

local function colour(source)
	return source and string.format("%.3f,%.3f,%.3f,%.3f", source[1], source[2], source[3], source[4])
end

--- "#rrggbb" and an opacity as the drawing keeps them.
function M.colour(hex, alpha)
	local r, g, b = hex:match("^#(%x%x)(%x%x)(%x%x)$")
	return colour({ tonumber(r, 16) / 255, tonumber(g, 16) / 255, tonumber(b, 16) / 255, alpha })
end

local function round(value) return math.floor(value * 1000 + 0.5) / 1000 end

--- A drawing context. `ink` receives one entry per thing that becomes visible.
function M.context()
	local ink, state, stack, path = {}, { x = 0, y = 0 }, {}, {}
	-- Where the pen is: it outlives a text, so an arc would draw a line from it.
	local pen = nil
	local function point(x, y)
		pen = { round(x + state.x), round(y + state.y) }
		path[#path + 1] = pen
	end
	local function emit(kind, extra)
		local entry = { kind = kind, colour = colour(state.source), path = path, operator = state.operator,
			clip = state.clip, width = state.width }
		for key, value in pairs(extra or {}) do entry[key] = value end
		ink[#ink + 1] = entry
	end
	local cr = { ink = ink, state = state }
	function cr:depth() return #stack end
	function cr:set_operator(name) state.operator = name end
	function cr:set_source_rgba(r, g, b, a) state.source = { r, g, b, a } end
	function cr:set_line_width(width) state.width = width end
	function cr:set_antialias() end
	function cr:new_sub_path() pen = nil end
	function cr:arc(x, y, radius, from, to)
		if pen and #path == 0 then path[1] = pen end
		point(x + radius * math.cos(from), y + radius * math.sin(from))
		point(x + radius * math.cos(to), y + radius * math.sin(to))
	end
	function cr:move_to(x, y)
		if #path > 0 then path[#path + 1] = "lift" end
		point(x, y)
	end
	function cr:line_to(x, y) point(x, y) end
	function cr:rectangle(x, y, w, h) point(x, y); point(x + w, y + h) end
	function cr:close_path() path[#path + 1] = "closed" end
	function cr:clip() state.clip = path; path, pen = {}, nil end
	function cr:paint() emit("paint") end
	function cr:fill() emit("fill"); path, pen = {}, nil end
	function cr:fill_preserve() emit("fill") end
	function cr:stroke() emit("stroke"); path, pen = {}, nil end
	function cr:save()
		local copy = {}
		for key, value in pairs(state) do copy[key] = value end
		stack[#stack + 1] = copy
	end
	function cr:restore()
		local copy = table.remove(stack)
		for key in pairs(state) do state[key] = nil end
		for key, value in pairs(copy) do state[key] = value end
	end
	function cr:translate(x, y) state.x, state.y = state.x + x, state.y + y end
	function cr:show(layout)
		local at = pen
		emit("text", { text = layout.text, font = layout.font, px = layout.px, antialias = layout.antialias,
			x = at[1], y = at[2] })
		path = {}
	end
	return cr
end

--- The text engine over a context: a glyph is half as wide as the font is tall.
local function toolkit()
	return {
		cairo = { FontOptions = { create = function()
			local options = {}
			function options:set_antialias(mode) options.mode = mode end
			return options
		end } },
		Pango = { FontDescription = { from_string = function(family)
			return { family = family, set_absolute_size = function(self, size) self.size = size end }
		end } },
		PangoCairo = {
			create_layout = function(cr)
				local layout = { cr = cr }
				function layout:get_context() return self end
				function layout:context_changed() self.changed = true end
				function layout:set_font_description(description)
					self.font, self.px = description.family, description.size / 1024
				end
				function layout:set_text(text, length)
					self.text = length >= 0 and text:sub(1, length) or text
				end
				function layout:get_pixel_extents() return nil, { width = #self.text * self.px / 2, height = self.px } end
				return layout
			end,
			context_set_font_options = function(context, options) context.antialias = options.mode end,
			show_layout = function(cr, layout)
				assert(layout.changed, "the font options reach the layout")
				cr:show(layout)
			end,
		},
	}
end

local function window(world)
	local self = { visible = false, x = 0, y = 0 }
	local function asked(name, ...)
		world.asked[#world.asked + 1] = { name, ... }
		local answer = world.answers[name]
		if answer then return answer(self, ...) end
		return nil, false
	end
	local function request(name, effect)
		self[name] = function(_, ...)
			local result, handled = asked(name, ...)
			if handled ~= false then return result end
			if effect then effect(...) end
		end
	end
	for _, name in ipairs({ "set_app_paintable", "set_decorated", "set_skip_taskbar_hint", "set_skip_pager_hint",
		"set_keep_above", "set_accept_focus", "set_focus_on_map", "set_visual", "add_events", "resize",
		"queue_draw", "destroy" }) do request(name) end
	request("move", function(x, y) self.x, self.y = x, y end)
	request("show_all", function() self.visible = true end)
	request("hide", function() self.visible = false end)
	self.get_visible = function() return self.visible end
	self.get_position = function() return self.x, self.y end
	self.get_screen = function() return { get_rgba_visual = function() return world.visual end } end
	return self
end

--- Runs body over a fresh surface bound to the fake toolkit.
--- @param spec table { doubles, keep_binding }
--- @param body function body(world, surface, lines)
function M.with(spec, body)
	local world = { asked = {}, answers = {}, windows = {}, reader = false, named = {}, monitors = {} }
	--- Answers false once the request has had its effect.
	world.refuse_after = function(name, effect)
		world.answers[name] = function(made)
			effect(made)
			return false
		end
	end
	local binding = toolkit()
	binding.Gtk = { Window = function(options)
		world.options = options
		local made = window(world)
		world.windows[#world.windows + 1] = made
		world.window = made
		return made
	end }
	binding.Atk = "atk"
	binding.Gdk = { EventMask = { BUTTON_PRESS_MASK = 1, BUTTON_RELEASE_MASK = 2, POINTER_MOTION_MASK = 4 },
		Display = { get_default = function()
			return {
				get_primary_monitor = function() return world.primary end,
				get_monitor = function(_, index) return world.monitors[index + 1] end,
				get_n_monitors = function() return #world.monitors end,
				get_default_seat = function() return world.seat end,
			}
		end } }
	binding.GLib = { MainContext = { default = function() return world.loop end } }
	world.binding = binding
	local doubles = {
		["core.ui.adapters.system_accessibility"] = {
			settings = function() return { screen_reader = world.reader } end,
			ensure_started = function() world.accessibility_started = (world.accessibility_started or 0) + 1 end,
			name_window = function(_, atk, role, text)
				world.named[#world.named + 1] = { atk, role, text }
				return world.refuse_name ~= true
			end,
		},
		["core.ui.engine.gui_stack"] = { display_absent = function() return world.no_display == true end },
	}
	for name, value in pairs(spec.doubles or {}) do doubles[name] = value end
	World.with(doubles, { "metrics.adapters.wpm_surface" }, function(lines)
		local surface = require("metrics.adapters.wpm_surface")
		if not spec.keep_binding then surface._set_binding_for_test(binding) end
		body(world, surface, lines)
	end)
end

--- A monitor at the given geometry, with its work area.
function M.monitor(x, y, w, h, work)
	return {
		get_geometry = function() return { x = x, y = y, width = w, height = h } end,
		get_workarea = function() return work and { x = work[1], y = work[2], width = work[3], height = work[4] } end,
	}
end

return M
