--- tests/support/core/ui/renderer_world.lua

--- ==============================================================================
--- MODULE: Preview Renderer World (Linux tests)
--- DESCRIPTION:
--- The real preview renderer over GTK, Pango, placement and settings doubles,
--- with rows and a style of known size: at one pixel per point and character,
--- ROWS are 40 by 22 px between the paddings, 60 by 34 with them.
--- ==============================================================================

local M = {}

local helpers = require("tests.helpers")
local Canvas = require("tests.support.core.ui.cairo_canvas")
local GtkWindow = require("tests.support.core.ui.gtk_window_double")
local RecordingLogger = require("tests.support.core.ui.recording_logger")

local RENDERER = "core.ui.adapters.graphics_renderer"
local A11Y = "core.ui.adapters.system_accessibility"
local OVERLAY = "core.ui.adapters.overlay_accessibility"
local LAYOUT = "core.ui.engine.tooltip.layout"

M.ROWS = { { text = "abcd" }, { text = "ef" } }
M.SCREEN = { x = 0, y = 0, w = 1920, h = 1080 }
M.ANCHOR = { type = "caret", x = 5, y = 6, h = 18 }

--- Records the modules this world replaces.
--- @return function restore Puts them back.
function M.keep_loaded()
	return helpers.keep_loaded({ RENDERER, "core.logger.engine.shim", A11Y, OVERLAY, LAYOUT, "lgi" })
end

--- The options of a preview of ROWS, some of its layout replaced.
--- @param layout table|nil
--- @return table
function M.options(layout)
	local style = {
		fonts = { main = "Sans" }, sizes = { main = 10, hint = 7 },
		layout = { label_gap = 8, line_spacing = 2, pad_x = 10, pad_y = 6, llm_max_content_width = 400,
			corner_radius = 4, screen_margin = 12 },
		positioning = { caret_offset_x = 1, caret_offset_y = 2, window_offset_y = 3 },
		tint = { lightness = 0.25, saturation = 0.5 },
		colors = { canvas_alpha = 1, border_white = 1, border_alpha = 0.13, bg_alpha = 0.75,
			bg = { red = 0.1, green = 0.2, blue = 0.3 } },
	}
	for key, value in pairs(layout or {}) do style.layout[key] = value end
	return { style = style, anchor = M.ANCHOR, screen = M.SCREEN }
end

--- The namespaces the renderer draws with.
--- @return table binding
--- @return table gtk See gtk_window_double.
function M.namespaces()
	local binding, gtk = GtkWindow.namespaces()
	local create = binding.cairo.ImageSurface.create
	binding.cairo.ImageSurface.create = function(...)
		local surface = create(...)
		-- Only what is drawn before the flush can be read from the image.
		function surface:flush() self.flushed_with = #self.drawn end
		return surface
	end
	binding.Pango = { FontDescription = { from_string = function()
		return { set_size = function(self, size) self.size = size end }
	end } }
	binding.PangoCairo = {
		create_layout = function()
			local layout = {}
			function layout:set_font_description(description) self.size = description.size / 1024 end
			function layout:set_text(text) self.text = text end
			function layout:get_pixel_size() return #self.text * self.size, self.size end
			return layout
		end,
		show_layout = function(cr, layout) cr:text(layout.text) end,
	}
	return binding, gtk
end

--- Loads the renderer with its collaborators replaced.
--- @param desktop table|nil The desktop's accessibility settings.
--- @return table renderer
--- @return table log { reports, started, placed, at }: `at` is the place computed next.
function M.load(desktop)
	local log = { reports = RecordingLogger.install(RENDERER), started = 0, placed = {}, at = { x = 10.5, y = 20.4 } }
	package.loaded[OVERLAY], package.loaded[A11Y] = nil, nil
	local real = require(A11Y)
	package.loaded[A11Y] = {
		ensure_started = function() log.started = log.started + 1; return true end,
		settings = function() return desktop or { screen_reader = false, high_contrast = false, text_scale = 1 } end,
		name_window = real.name_window,
	}
	package.loaded[LAYOUT] = { compute_position = function(anchor, size, screen, offsets)
		log.placed[#log.placed + 1] = { anchor = anchor, size = size, screen = screen, offsets = offsets }
		return log.at
	end }
	package.loaded[RENDERER] = nil
	return require(RENDERER), log
end

--- Loads the renderer over bound doubles.
--- @param desktop table|nil
--- @return table renderer
--- @return table gtk
--- @return table log
function M.bound(desktop)
	local renderer, log = M.load(desktop)
	local binding, gtk = M.namespaces()
	renderer._set_binding_for_test(binding)
	return renderer, gtk, log
end

--- What a drawing shows: the panel's colour and the texts on it.
--- @param drawn table From cairo_canvas.
--- @return table { panel?, texts }
function M.shown_by(drawn)
	local result = { texts = {} }
	for _, operation in ipairs(drawn) do
		if operation.op == "fill" then result.panel = result.panel or operation.colour end
		if operation.op == "text" then result.texts[#result.texts + 1] = operation.text end
	end
	return result
end

--- What a window paints when GTK asks it to.
--- @param window table
--- @return table { panel?, texts }
function M.drawn_by(window)
	local cr, drawn = Canvas.new()
	helpers.assert_eq(window.on_draw(window, cr), true, "GTK paints nothing over it")
	return M.shown_by(drawn)
end

return M
