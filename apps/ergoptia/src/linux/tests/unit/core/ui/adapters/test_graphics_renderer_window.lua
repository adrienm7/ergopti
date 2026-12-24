--- tests/unit/core/ui/adapters/test_graphics_renderer_window.lua

--- ==============================================================================
--- MODULE: The Preview's Window (Linux)
--- DESCRIPTION:
--- The preview appears on a keystroke, so its window must never take the focus
--- or a click, must be placed with the size it is about to have, and must be
--- owned through every refusal GTK can answer. These cases drive the renderer
--- over a window double that keeps what the window manager sees when it is
--- mapped, and an lgi double that knows GTK 3 only.
--- ==============================================================================

local h = require("tests.helpers")

local MODULE = "core.ui.adapters.graphics_renderer"
local LOGGER = "core.logger.engine.shim"
local A11Y = "core.ui.adapters.system_accessibility"
local OVERLAY = "core.ui.adapters.overlay_accessibility"
local LAYOUT = "core.ui.engine.tooltip.layout"
local restore_loaded = h.keep_loaded({ MODULE, LOGGER, A11Y, OVERLAY, LAYOUT, "lgi" })

local ROWS = { { text = "abcd" }, { text = "ef" } }
local SCREEN = { x = 0, y = 0, w = 1920, h = 1080 }
local ANCHOR = { type = "caret", x = 5, y = 6, h = 18 }

--- The options of a preview of ROWS, some of its layout replaced. At one pixel
--- per point and character, ROWS are 40 by 22 px between the paddings.
--- @param layout table|nil
--- @return table
local function options_with(layout)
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
	return { style = style, anchor = ANCHOR, screen = SCREEN }
end




-- ===================================
-- ===================================
-- ======= 1/ Doubles ================
-- ===================================
-- ===================================

--- A cairo context that records the panel's fill and the texts put on it.
--- @param surface table|nil Its `drawn` receives them.
--- @return table cr, table drawn { panel, texts }
local function canvas(surface)
	local drawn, cr = { texts = {} }, { colour = nil }
	for _, name in ipairs({ "set_operator", "paint", "new_sub_path", "arc", "close_path", "set_line_width", "stroke", "move_to" }) do
		cr[name] = function() end
	end
	function cr:set_source_rgba(r, g, b, a) self.colour = { r, g, b, a } end
	function cr:fill_preserve() drawn.panel = self.colour end
	function cr:text(value) drawn.texts[#drawn.texts + 1] = value end
	if surface then surface.drawn = drawn end
	return cr, drawn
end

--- A GTK window. Like a real one it has no GDK window until it is mapped;
--- `mapped` is its state at that moment. `gtk.refuses[method]` makes a method
--- answer false, `gtk.raises[method]` makes it raise that value.
--- @param gtk table
--- @param params table The constructor's parameters.
--- @return table window
local function gtk_window(gtk, params)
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
	for _, name in ipairs({ "app_paintable", "decorated", "skip_taskbar_hint", "skip_pager_hint",
		"keep_above", "accept_focus", "focus_on_map" }) do
		method("set_" .. name, function(_, value) seen[name] = value end)
	end
	method("set_visual", function(_, visual) seen.visual = visual or "none" end)
	method("get_screen", function() return { get_rgba_visual = function() return gtk.visual end } end)
	method("resize", function(_, w, height) seen.size = { w, height } end)
	method("move", function(_, x, y) seen.position = { x, y } end)
	method("get_accessible", function()
		return { set_role = function(_, role) seen.role = role end, set_name = function(_, name) seen.name = name end }
	end)
	method("realize", function() end)
	method("show_all", function(self)
		self.mapped = {}
		for key, value in pairs(seen) do self.mapped[key] = value end
		gtk.visible = true
	end)
	method("hide", function() gtk.visible = false end)
	method("queue_draw", function() end)
	method("destroy", function() end)
	window.get_visible = function() return gtk.visible end
	method("get_window", function(self)
		if not self.mapped then return nil end
		return { input_shape_combine_region = function(_, region, x, y) self.input_region = { region, x, y } end }
	end)
	return window
end

--- The namespaces over the doubles above.
--- @return table binding, table gtk { windows, surfaces, refuses, raises, visible, visual }
local function namespaces()
	local gtk = { windows = {}, surfaces = {}, refuses = {}, raises = {}, visible = false }
	return {
		Gtk = { Window = function(params)
			gtk.windows[#gtk.windows + 1] = gtk_window(gtk, params)
			return gtk.windows[#gtk.windows]
		end },
		Atk = { Role = { NOTIFICATION = "notification", TOOL_TIP = "tool-tip" } },
		cairo = {
			Region = { create = function() return { empty = true } end },
			ImageSurface = { create = function(format, w, height)
				local surface = { format = format, w = w, h = height }
				function surface:flush() self.flushed_with = self.drawn and #self.drawn.texts end
				gtk.surfaces[#gtk.surfaces + 1] = surface
				return surface
			end },
			Context = { create = function(surface)
				assert(type(surface) == "table", "cairo needs a surface")
				return (canvas(surface))
			end },
		},
		Pango = { FontDescription = { from_string = function()
			return { set_size = function(self, size) self.size = size end }
		end } },
		PangoCairo = {
			create_layout = function()
				local layout = {}
				function layout:set_font_description(description) self.size = description.size / 1024 end
				function layout:set_text(text) self.text = text end
				function layout:get_pixel_size() return #self.text * self.size, self.size end
				return layout
			end,
			show_layout = function(cr, layout) cr:text(layout.text) end,
		},
	}, gtk
end

--- Loads the renderer with its collaborators replaced.
--- @param desktop table|nil The desktop's accessibility settings.
--- @return table renderer, table log { reports, started, placed, at }
local function load_renderer(desktop)
	local log = { reports = {}, started = 0, placed = {}, at = { x = 10.5, y = 20.4 } }
	local logger = h.make_logger_stub()
	for _, level in ipairs({ "debug", "info", "warn", "error" }) do
		logger[level] = function(source, message, ...)
			h.assert_eq(source, MODULE, "the log names its module")
			log.reports[#log.reports + 1] = { level = level, text = message:format(...) }
		end
	end
	package.loaded[LOGGER] = logger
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
	package.loaded[MODULE] = nil
	return require(MODULE), log
end

--- Loads the renderer over bound doubles.
--- @param desktop table|nil
--- @return table renderer, table gtk, table log
local function bound(desktop)
	local renderer, log = load_renderer(desktop)
	local binding, gtk = namespaces()
	renderer._set_binding_for_test(binding)
	return renderer, gtk, log
end

--- The number of reports of one level.
local function reported(log, level)
	local count = 0
	for _, report in ipairs(log.reports) do if report.level == level then count = count + 1 end end
	return count
end

--- What a window paints when GTK asks it to.
--- @param window table
--- @return table drawn
local function drawn_by(window)
	local cr, drawn = canvas()
	h.assert_eq(window.on_draw(window, cr), true, "GTK paints nothing over it")
	return drawn
end




-- ===================================
-- ===================================
-- ======= 2/ Binding ================
-- ===================================
-- ===================================

--- Installs an lgi double that knows GTK 3 only.
--- @param options table { missing = { [namespace] = error }, displays = answers of get_default in turn }
--- @return table asked Every namespace required, by name.
--- @return table gtk
local function install_lgi(options)
	local binding, gtk = namespaces()
	local asked, versions, looks = {}, { Gtk = "3.0", Gdk = "3.0" }, 0
	binding.Gdk = { Display = { get_default = function()
		looks = looks + 1
		if options.displays and not options.displays[looks] then return nil end
		return "display"
	end } }
	package.loaded["lgi"] = { cairo = binding.cairo, require = function(name, version)
		asked[name] = (asked[name] or 0) + 1
		local refusal = (options.missing or {})[name]
		if refusal then error(refusal, 0) end
		if versions[name] ~= version then error(name .. " has no version " .. tostring(version)) end
		return assert(binding[name], "unknown namespace " .. name)
	end }
	return asked, gtk
end

h.describe("the preview binds GTK 3 once", function()
	h.it("(preview-window) draws and follows the accessibility settings once GTK is bound", function()
		local renderer, log = load_renderer({ screen_reader = true, text_scale = 1 })
		local asked, gtk = install_lgi({})
		h.assert_eq(renderer.is_available(), true)
		h.assert_eq(renderer.show(ROWS, options_with()), true)
		h.assert_eq(gtk.windows[1].mapped.role, "notification", "Atk is bound with GTK")
		h.assert_eq({ asked.Gtk, asked.Pango, asked.Atk, log.started }, { 1, 1, 1, 1 }, "a second call binds nothing")
		h.assert_eq({ reported(log, "debug"), #log.reports }, { 1, 1 }, "the binding is noted")
	end)

	h.it("(preview-window) draws unnamed on a machine without Atk's introspection data", function()
		local renderer, log = load_renderer()
		local _, gtk = install_lgi({ missing = { Atk = "no typelib" } })
		h.assert_eq(renderer.show(ROWS, options_with()), true)
		h.assert_nil(gtk.windows[1].mapped.name)
		h.assert_eq({ reported(log, "info"), reported(log, "warn") }, { 0, 0 })
	end)

	h.it("(preview-window) a refusal is reported once and every call answers without drawing", function()
		-- lgi raises a GLib error record for some refusals, not a string.
		local refusals = {
			["no display"] = { displays = {} },
			["a display lost while binding"] = { displays = { true } },
			["no GTK 3"] = { missing = { Gtk = "no typelib" } },
			["an error record"] = { missing = { Gdk = { code = 1 } } },
			["no Pango"] = { missing = { Pango = "no typelib" } },
		}
		for name, options in pairs(refusals) do
			local renderer, log = load_renderer()
			local asked, gtk = install_lgi(options)
			h.assert_eq(renderer.is_available(), false, name)
			local probes = asked.Gtk
			h.assert_eq(renderer.is_available(), false, name .. ": still refused")
			h.assert_eq(renderer.show(ROWS, options_with()), false, name)
			h.assert_nil(renderer.paint_offscreen(ROWS, options_with()), name)
			renderer.realize_window()
			h.assert_eq(asked.Gtk, probes, name .. ": GTK aborts on a second try, so none is made")
			h.assert_eq({ #gtk.windows, #gtk.surfaces, log.started, #log.reports }, { 0, 0, 0, 1 }, name)
			if name == "no display" then h.assert_nil(asked.Pango, "nothing more is loaded without a display") end
		end
	end)

	h.it("(preview-window) a machine without lgi is told once, whatever the refusal", function()
		local preload = package.preload["lgi"]
		local ok, err = pcall(function()
			for name, loader in pairs({
				["not installed"] = function() error("module 'lgi' not found", 0) end,
				["a failed load"] = function() error({ code = 1 }) end,
				["another module"] = function() return true end,
			}) do
				local renderer, log = load_renderer()
				package.loaded["lgi"], package.preload["lgi"] = nil, loader
				h.assert_eq(renderer.is_available(), false, name)
				h.assert_eq({ #log.reports, log.reports[1].level }, { 1, "info" }, name .. ": a choice, not a fault")
			end
		end)
		package.preload["lgi"] = preload
		if not ok then error(err, 0) end
	end)
end)




-- ===================================
-- ===================================
-- ======= 3/ Showing ================
-- ===================================
-- ===================================

h.describe("the preview is shown", function()
	h.it("(preview-window) in a bare popup that never takes the focus or a click, named before it is mapped", function()
		for _, case in ipairs({ { role = "tool-tip", reader = false }, { role = "notification", reader = true } }) do
			local renderer, gtk, log = bound({ screen_reader = case.reader, text_scale = 1 })
			gtk.visual = "argb"
			h.assert_eq(renderer.show(ROWS, options_with()), true)
			local window = gtk.windows[1]
			h.assert_eq(window.mapped, { type = 1, app_paintable = true, decorated = false, skip_taskbar_hint = true,
				skip_pager_hint = true, keep_above = true, accept_focus = false, focus_on_map = false, visual = "argb",
				size = { 60, 34 }, position = { 11, 20 }, role = case.role, name = "abcd; ef" })
			h.assert_eq(window.input_region, { { empty = true }, 0, 0 }, "every click goes through")
			h.assert_eq(window.calls.queue_draw, 1)
			h.assert_eq(renderer.is_visible(), true)
			h.assert_eq(#log.reports, 0)
		end
	end)

	h.it("(preview-window) at the place computed for its own size, frame and offsets", function()
		local renderer, gtk, log = bound()
		renderer.show(ROWS, options_with())
		h.assert_eq(log.placed, { { anchor = ANCHOR, size = { w = 60, h = 34 }, screen = SCREEN,
			offsets = { caret_offset_x = 1, caret_offset_y = 2, window_offset_y = 3, screen_margin = 12 } } })
		h.assert_nil(gtk.windows[1].mapped.visual, "a screen without an alpha visual keeps its own")
		local position = renderer.position()
		h.assert_eq(position, { x = 11, y = 20 })
		position.x = 0
		h.assert_eq(renderer.position(), { x = 11, y = 20 }, "the caller gets its own copy")
	end)

	h.it("(preview-window) in one window, painted from the last rows", function()
		local renderer, gtk = bound()
		h.assert_nil(renderer.position(), "nowhere before the first preview")
		renderer.realize_window()
		h.assert_eq({ #gtk.windows, gtk.windows[1].calls.realize, gtk.windows[1].mapped == nil }, { 1, 1, true })
		h.assert_eq(drawn_by(gtk.windows[1]), { texts = {} }, "an early paint draws nothing")
		renderer.show(ROWS, options_with())
		h.assert_eq(drawn_by(gtk.windows[1]).texts, { "abcd", "ef" })
		renderer.show({ { text = "new" } }, options_with())
		h.assert_eq(drawn_by(gtk.windows[1]).texts, { "new" })
		h.assert_eq(#gtk.windows, 1)
	end)

	h.it("(preview-window) in its category's tint, opaque under high contrast, at the desktop's text scale", function()
		local neutral, tinted = { 0.1, 0.2, 0.3, 0.75 }, { 0.375, 0.125, 0.125, 0.75 }
		local renderer, gtk = bound()
		renderer.show(ROWS, options_with())
		h.assert_eq(drawn_by(gtk.windows[1]).panel, neutral)
		local options = options_with()
		options.accent = { red = 1, green = 0, blue = 0 }
		renderer.show(ROWS, options)
		h.assert_eq(drawn_by(gtk.windows[1]).panel, tinted)

		renderer, gtk = bound({ high_contrast = true, text_scale = 2 })
		renderer.show(ROWS, options)
		h.assert_eq(drawn_by(gtk.windows[1]).panel, { 0.375, 0.125, 0.125, 1 })
		h.assert_eq(gtk.windows[1].mapped.size, { 100, 54 })
	end)

	h.it("(preview-window) not at all without rows", function()
		local renderer, gtk = bound()
		for _, rows in ipairs({ {}, "abcd", 7 }) do h.assert_eq(renderer.show(rows, options_with()), false) end
		h.assert_eq(#gtk.windows, 0)
	end)

	h.it("(preview-window) or refused at the first step GTK refuses", function()
		-- Each refusal, and the step that must not follow it.
		for method, next_step in pairs({ resize = "move", move = "show_all", show_all = "get_window", queue_draw = "none" }) do
			local renderer, gtk = bound()
			gtk.refuses[method] = true
			h.assert_eq(renderer.show(ROWS, options_with()), false, method)
			h.assert_nil(gtk.windows[1].calls[next_step], method .. " stops the preview")
			gtk.refuses[method] = nil
			h.assert_eq(renderer.show(ROWS, options_with()), true, method .. ": the next one is drawn")
		end
	end)

	h.it("(preview-window) even when the pointer cannot be let through, which is noted", function()
		local renderer, gtk, log = bound()
		gtk.raises.get_window = "no GDK window"
		h.assert_eq(renderer.show(ROWS, options_with()), true)
		h.assert_eq({ #log.reports, log.reports[1].level }, { 1, "debug" })
	end)

	h.it("(preview-window) and a failure reaches the caller as it was raised", function()
		local renderer, gtk = bound()
		local failure = { code = 7 }
		gtk.raises.show_all = failure
		local called, raised = pcall(renderer.show, ROWS, options_with())
		h.assert_eq({ called, rawequal(raised, failure) }, { false, true })
		gtk.raises.show_all = "GTK refusal"
		h.assert_eq({ pcall(renderer.show, ROWS, options_with()) }, { false, "GTK refusal" })
	end)
end)

h.describe("the preview off screen", function()
	h.it("(preview-window) is the image of the panel, rounded to whole pixels", function()
		-- Half a pixel goes up, a quarter down, in both directions.
		for _, case in ipairs({ { 0.25, 61, 35, 60.5, 34.5 }, { 0.125, 60, 34, 60.25, 34.25 } }) do
			local renderer, gtk = bound()
			local options = options_with({ pad_x = 10 + case[1], pad_y = 6 + case[1] })
			local result = renderer.paint_offscreen(ROWS, options)
			h.assert_eq({ result.image.format, result.image.w, result.image.h }, { "ARGB32", case[2], case[3] })
			h.assert_eq(result.image.drawn, { panel = { 0.1, 0.2, 0.3, 0.75 }, texts = { "abcd", "ef" } })
			h.assert_eq(result.image.flushed_with, 2, "the pixels are ready to be read")
			h.assert_eq(result.size, { w = case[4], h = case[5] })
			h.assert_eq({ #result.metrics, result.metrics[1].text_w }, { 2, 40 })
			h.assert_eq(result.background, { red = 0.1, green = 0.2, blue = 0.3, alpha = 0.75 })
			h.assert_true(rawequal(result.style, options.style))
			h.assert_eq({ gtk.surfaces[1].format, gtk.surfaces[1].w, gtk.surfaces[1].h }, { "ARGB32", 1, 1 }, "measured on one pixel")
			h.assert_eq(#gtk.windows, 0)
			local rounded = renderer.show(ROWS, options) and gtk.windows[1].mapped.size
			h.assert_eq(rounded, { case[2], case[3] }, "the window has the same size")
		end
	end)

	h.it("(preview-window) needs rows, and blames its caller", function()
		local renderer = bound()
		for _, rows in ipairs({ {}, "abcd" }) do
			local called, err = pcall(function()
				local image = renderer.paint_offscreen(rows, options_with())
				return image
			end)
			h.assert_eq(called, false)
			h.assert_true(tostring(err):find("test_graphics_renderer_window", 1, true) ~= nil, tostring(err))
		end
	end)
end)





-- =====================================
-- =====================================
-- ======= 4/ Moving and closing =======
-- =====================================
-- =====================================

h.describe("the shown preview", function()
	h.it("(preview-window) follows the caret in the size and frame it was drawn with", function()
		local renderer, gtk, log = bound()
		h.assert_eq(renderer.move(ANCHOR), false, "nothing is on screen yet")
		renderer.realize_window()
		gtk.visible = true
		h.assert_eq(renderer.move(ANCHOR), false, "a window without rows has no size to place")
		h.assert_eq({ #log.placed, #log.reports }, { 0, 0 }, "neither is a failure")

		renderer.show(ROWS, options_with())
		local caret = { type = "caret", x = 90, y = 7, h = 18 }
		log.at = { x = 99.4, y = 30.5 }
		h.assert_eq(renderer.move(caret), true)
		h.assert_eq({ renderer.position(), gtk.windows[1].calls.show_all }, { { x = 99, y = 31 }, 1 }, "moved, not drawn again")
		h.assert_eq({ log.placed[2].anchor, log.placed[2].size, log.placed[2].screen }, { caret, { w = 60, h = 34 }, SCREEN })

		log.at = { x = 1, y = 1 }
		gtk.refuses.move = true
		h.assert_eq(renderer.move(caret), false)
		gtk.refuses.move, gtk.raises.move = nil, "GTK refusal"
		h.assert_eq(renderer.move(caret), false)
		h.assert_eq({ renderer.position(), reported(log, "error") }, { { x = 99, y = 31 }, 2 }, "it is still where it was")
		gtk.raises.move = nil
		renderer.hide()
		h.assert_eq(renderer.move(caret), false, "a hidden preview follows nothing")
	end)

	h.it("(preview-window) is hidden once GTK says it is, and stays owned otherwise", function()
		local renderer, gtk, log = bound()
		h.assert_eq({ renderer.hide(), renderer.is_visible() }, { true, false }, "there is nothing to hide")
		renderer.show(ROWS, options_with())
		h.assert_eq(renderer.hide(), true)
		h.assert_eq({ renderer.is_visible(), #log.reports }, { false, 0 })
		renderer.show(ROWS, options_with())
		gtk.refuses.hide = true
		h.assert_eq(renderer.hide(), false)
		gtk.refuses.hide, gtk.raises.hide = nil, "GTK refusal"
		h.assert_eq(renderer.hide(), false)
		h.assert_eq({ renderer.is_visible(), reported(log, "error") }, { true, 2 })
		gtk.raises.hide = nil
		h.assert_eq({ renderer.hide(), #gtk.windows }, { true, 1 })
	end)

	h.it("(preview-window) is on screen only when GTK plainly says so", function()
		local renderer, gtk = bound()
		renderer.show(ROWS, options_with())
		gtk.visible = 1
		h.assert_eq(renderer.is_visible(), false)
		gtk.windows[1].get_visible = function() error("a dead window") end
		h.assert_eq(renderer.is_visible(), false)
	end)

	h.it("(preview-window) is destroyed once, and a new one is built for the next preview", function()
		local renderer, gtk = bound()
		h.assert_eq(renderer.destroy(), true, "there is nothing to destroy")
		renderer.show(ROWS, options_with())
		gtk.refuses.destroy = true
		h.assert_eq(renderer.destroy(), false)
		gtk.refuses.destroy, gtk.raises.destroy = nil, "GTK refusal"
		h.assert_eq(renderer.destroy(), false)
		gtk.raises.destroy = nil
		h.assert_eq(renderer.is_visible(), true, "a window GTK kept is still owned")
		h.assert_eq(renderer.destroy(), true)
		h.assert_eq({ renderer.is_visible(), renderer.destroy(), gtk.windows[1].calls.destroy }, { false, true, 3 })
		h.assert_eq(drawn_by(gtk.windows[1]).texts, {}, "a late paint of the old window draws nothing")
		h.assert_eq(renderer.show(ROWS, options_with()), true)
		h.assert_eq(#gtk.windows, 2)
	end)

	h.it("(preview-window) refuses a call made while GTK runs another one", function()
		local renderer, gtk, log = bound()
		renderer.show(ROWS, options_with())
		local window, answers = gtk.windows[1], nil
		for _, method in ipairs({ "show_all", "hide", "destroy" }) do
			local original = window[method]
			window[method] = function(...)
				local placed = #log.placed
				answers = { renderer.show(ROWS, options_with()), renderer.move(ANCHOR), renderer.hide(), renderer.destroy(),
					#log.placed - placed }
				return original(...)
			end
			gtk.visible = true
			local outer = { show_all = "show", hide = "hide", destroy = "destroy" }
			h.assert_eq(renderer[outer[method]](ROWS, options_with()), true, method)
			h.assert_eq(answers, { false, false, false, false, 0 }, method)
			window[method] = original
		end
	end)
end)

restore_loaded()
