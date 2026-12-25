--- tests/support/core/ui/gtk_window_double.lua

--- ==============================================================================
--- MODULE: GTK Popup Window Double (Linux tests)
--- DESCRIPTION:
--- The GTK, cairo and Atk namespaces the drawn overlays use, over a window that
--- behaves like a real one where it matters: it has no GDK window until it is
--- mapped, and `mapped` keeps its state at that moment, what the window manager
--- acts on. An lgi double serves them and knows GTK 3 only.
--- ==============================================================================

local M = {}

local Canvas = require("tests.support.core.ui.cairo_canvas")

-- The setters whose last value is all a window manager sees.
local PLAIN_SETTERS = { "app_paintable", "decorated", "skip_taskbar_hint", "skip_pager_hint",
	"keep_above", "accept_focus", "focus_on_map" }

--- Adds the methods that say what the window looks like once mapped.
--- @param method function Defines one method.
--- @param seen table
--- @param gtk table
local function add_appearance(method, seen, gtk)
	for _, name in ipairs(PLAIN_SETTERS) do
		method("set_" .. name, function(_, value) seen[name] = value end)
	end
	method("set_visual", function(_, visual) seen.visual = visual or "none" end)
	method("resize", function(_, w, height) seen.size = { w, height } end)
	method("move", function(_, x, y) seen.position = { x, y } end)
	method("get_screen", function()
		return {
			get_rgba_visual = function() return gtk.visual end,
			is_composited = function() return gtk.composited end,
		}
	end)
	method("get_accessible", function()
		return { set_role = function(_, role) seen.role = role end, set_name = function(_, name) seen.name = name end }
	end)
end

--- One GTK window. `gtk.refuses[method]` makes a method answer false,
--- `gtk.raises[method]` makes it raise that value.
--- @param gtk table
--- @param params table The constructor's parameters.
--- @return table window
local function new_window(gtk, params)
	local seen, calls = { type = params.type }, {}
	local window = { calls = calls }
	--- Defines one method, with the refusals a case asks for.
	local function method(name, body)
		window[name] = function(self, ...)
			calls[name] = (calls[name] or 0) + 1
			if gtk.raises[name] then error(gtk.raises[name], 0) end
			if gtk.refuses[name] then return false end
			return body(self, ...)
		end
	end
	add_appearance(method, seen, gtk)
	for _, name in ipairs({ "realize", "queue_draw", "destroy" }) do method(name, function() end) end
	method("show_all", function(self)
		self.mapped = {}
		for key, value in pairs(seen) do self.mapped[key] = value end
		gtk.visible = true
	end)
	method("hide", function() gtk.visible = false end)
	window.get_visible = function() return gtk.visible end
	method("get_window", function(self)
		if not self.mapped then return nil end
		return {
			input_shape_combine_region = function(_, region, x, y) self.input_region = { region, x, y } end,
			shape_combine_region = function(_, region, x, y) self.shape_region = { region, x, y } end,
		}
	end)
	return window
end

--- The Gtk, Atk and cairo namespaces over recording doubles.
--- @param options table|nil { visual?, composited?, raises? }
--- @return table binding
--- @return table gtk { windows, surfaces, refuses, raises, visible, visual, composited }
function M.namespaces(options)
	options = options or {}
	local gtk = { windows = {}, surfaces = {}, refuses = {}, raises = options.raises or {}, visible = false,
		visual = options.visual, composited = options.composited }
	return {
		Gtk = { Window = function(params)
			gtk.windows[#gtk.windows + 1] = new_window(gtk, params)
			return gtk.windows[#gtk.windows]
		end },
		Atk = { Role = { NOTIFICATION = "notification", TOOL_TIP = "tool-tip" } },
		cairo = {
			Region = { create = function() return { empty = true } end },
			ImageSurface = { create = function(format, w, height)
				local surface = { format = format, w = w, h = height }
				gtk.surfaces[#gtk.surfaces + 1] = surface
				return surface
			end },
			Context = { create = function(surface)
				assert(type(surface) == "table", "cairo needs a surface")
				return (Canvas.new(surface))
			end },
		},
	}, gtk
end

--- Serves a binding as the lgi module, GTK 3 and GDK 3 only.
--- @param binding table
--- @param missing table|nil { [namespace] = the error its require raises }
--- @return table asked How often each namespace was required.
function M.install_lgi(binding, missing)
	local asked, versions = {}, { Gtk = "3.0", Gdk = "3.0" }
	package.loaded["lgi"] = { cairo = binding.cairo, require = function(name, version)
		asked[name] = (asked[name] or 0) + 1
		local refusal = (missing or {})[name]
		if refusal then error(refusal, 0) end
		if versions[name] ~= version then error(name .. " has no version " .. tostring(version)) end
		return assert(binding[name], "unknown namespace " .. name)
	end }
	return asked
end

return M
