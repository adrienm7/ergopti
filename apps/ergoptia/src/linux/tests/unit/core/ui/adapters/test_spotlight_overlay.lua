--- tests/unit/core/ui/adapters/test_spotlight_overlay.lua

--- ==============================================================================
--- MODULE: Pointer Spotlight Overlay (Linux)
--- DESCRIPTION:
--- The overlay is pixels in click-through windows, so these cases read it from
--- the outside: a cairo double keeps the state of a real context (operator,
--- source, path, transform) and records what each fill and stroke put on the
--- surface, and a window double keeps what the window manager would see at the
--- moment it is mapped. They also pin the binding (probed once, refused without
--- a display) and the pointer read of the dismissal poll.
--- ==============================================================================

local h = require("tests.helpers")

local MODULE = "core.ui.adapters.spotlight_overlay"
local LOGGER = "core.logger.engine.shim"
local A11Y = "core.ui.adapters.system_accessibility"
local I18N = "core.i18n.engine.i18n"
local restore_loaded = h.keep_loaded({ MODULE, LOGGER, A11Y, I18N, "lgi" })

local STYLE = {
	ring_radius = 60, stroke = 6, fill_alpha = 0.4, stroke_alpha = 0.9,
	cross_arm_half = 50, cross_arm_width = 14,
	ring_color = { red = 1, green = 0.85, blue = 0.25 },
	cross_color = { red = 0.9, green = 0.1, blue = 0.05 },
}
local RING = { kind = "ring", x = 300.5, y = 200, size = 150, style = STYLE }
local CROSS = { kind = "cross", x = 900, y = 101, size = 131, style = STYLE }




-- ===================================
-- ===================================
-- ======= 1/ Doubles ================
-- ===================================
-- ===================================

--- A cairo context that records what each drawing operation leaves on its
--- surface, with the state a real context would use for it.
--- @return table cr, table drawn Array of { op, operator, colour, width?, path }.
local function canvas()
	local cr, drawn = {}, {}
	local state = { operator = "OVER", x = 0, y = 0, angle = 0, path = {} }

	--- Records one operation, with its path when it uses one.
	local function record(op, path)
		drawn[#drawn + 1] = { op = op, operator = state.operator, colour = state.colour,
			width = op == "stroke" and state.width or nil, path = path }
	end
	--- Adds one figure to the path, where the transform puts it.
	local function add(figure)
		figure.at = { state.x, state.y, state.angle }
		state.path[#state.path + 1] = figure
	end

	function cr:set_operator(operator) state.operator = operator end
	function cr:set_source_rgba(r, g, b, a) state.colour = { r, g, b, a } end
	function cr:set_line_width(width) state.width = width end
	function cr:translate(x, y) state.x, state.y = state.x + x, state.y + y end
	function cr:rotate(angle) state.angle = state.angle + angle end
	function cr:arc(x, y, radius, from, to) add({ "arc", x, y, radius, from, to }) end
	function cr:rectangle(x, y, w, height) add({ "rectangle", x, y, w, height }) end
	function cr:paint() record("paint") end
	function cr:fill_preserve() record("fill", state.path) end
	function cr:stroke() record("stroke", state.path); state.path = {} end
	return cr, drawn
end

--- A GTK window. Like a real one it has no GDK window until it is mapped, and
--- `mapped` is its state at that moment, what the window manager acts on.
--- @param options table { visual?, composited? }
--- @param params table The constructor's parameters.
--- @return table window
local function gtk_window(options, params)
	local seen = { type = params.type }
	local window = { seen = seen, destroyed = 0, redraws = 0 }
	for _, name in ipairs({ "app_paintable", "decorated", "skip_taskbar_hint", "skip_pager_hint",
		"keep_above", "accept_focus", "focus_on_map" }) do
		window["set_" .. name] = function(_, value) seen[name] = value end
	end
	function window:set_visual(visual) seen.visual = visual or "none" end
	function window:get_screen()
		return {
			get_rgba_visual = function() return options.visual end,
			is_composited = function() return options.composited end,
		}
	end
	function window:resize(w, height) seen.size = { w, height } end
	function window:move(x, y) seen.position = { x, y } end
	function window:get_accessible()
		return {
			set_role = function(_, role) seen.role = role end,
			set_name = function(_, name) seen.name = name end,
		}
	end
	function window:show_all()
		self.mapped = {}
		for key, value in pairs(seen) do self.mapped[key] = value end
	end
	function window:get_window()
		if not self.mapped then return nil end
		return {
			input_shape_combine_region = function(_, region, x, y) self.input_region = { region, x, y } end,
			shape_combine_region = function(_, region, x, y) self.shape_region = { region, x, y } end,
		}
	end
	function window:queue_draw() self.redraws = self.redraws + 1 end
	function window:destroy()
		self.destroyed = self.destroyed + 1
		if options.destroy_fails then error("already gone") end
	end
	return window
end

--- The GTK, GDK, cairo and Atk namespaces over the doubles above.
--- @param options table { visual?, composited?, destroy_fails?, fail_at?, pointer? }
--- @return table binding, table windows Every window opened, in order.
local function namespaces(options)
	local windows = {}
	local seat = { get_pointer = function()
		return { get_position = function()
			if not options.pointer then error("no pointer device") end
			return "screen", options.pointer[1], options.pointer[2]
		end }
	end }
	return {
		Gtk = { Window = function(params)
			if options.fail_at == #windows + 1 then error("GTK refused the window") end
			windows[#windows + 1] = gtk_window(options, params)
			return windows[#windows]
		end },
		Gdk = {
			Display = { get_default = function()
				if options.no_display then return nil end
				return { get_default_seat = function() return seat end }
			end },
			cairo_region_create_from_surface = function(surface) return { of = surface } end,
		},
		cairo = {
			Region = { create = function() return { empty = true } end },
			ImageSurface = { create = function(format, w, height) return { format = format, w = w, h = height } end },
			Context = { create = function(surface)
				local cr, drawn = canvas()
				surface.drawn = drawn
				return cr
			end },
		},
		Atk = { Role = { NOTIFICATION = "notification" } },
	}, windows
end

--- Loads the overlay with its collaborators replaced.
--- @param options table|nil { reader? } whether the desktop's screen reader is on.
--- @return table overlay, table log { started, reports }
local function load_overlay(options)
	options = options or {}
	local log = { started = 0, reports = {} }
	local logger = h.make_logger_stub()
	for _, level in ipairs({ "warn", "error" }) do
		logger[level] = function(source, message, ...)
			log.reports[#log.reports + 1] = { level = level, source = source, text = message:format(...) }
		end
	end
	package.loaded[LOGGER] = logger
	package.loaded[I18N] = { get = function(key) return "<" .. key .. ">" end }
	package.loaded[A11Y] = nil
	local real = require(A11Y)
	package.loaded[A11Y] = {
		ensure_started = function() log.started = log.started + 1; return true end,
		settings = function() return { screen_reader = options.reader == true } end,
		name_window = real.name_window,
	}
	package.loaded[MODULE] = nil
	return require(MODULE), log
end

--- An lgi double that knows GTK 3 only, and refuses what `missing` names.
--- @param options table As for namespaces, plus missing = { [namespace] = error }.
--- @return table asked Every namespace required, by name.
--- @return table windows
local function install_lgi(options)
	local binding, windows = namespaces(options)
	local asked, versions = {}, { Gtk = "3.0", Gdk = "3.0" }
	package.loaded["lgi"] = {
		cairo = binding.cairo,
		require = function(name, version)
			asked[name] = (asked[name] or 0) + 1
			local refusal = (options.missing or {})[name]
			if refusal then error(refusal, 0) end
			if versions[name] ~= version then error(name .. " has no version " .. tostring(version)) end
			return assert(binding[name], "unknown namespace " .. name)
		end,
	}
	return asked, windows
end




-- ===================================
-- ===================================
-- ======= 2/ Binding ================
-- ===================================
-- ===================================

h.describe("the spotlight overlay binds GTK 3 once", function()
	h.it("(spotlight-overlay) draws and follows the accessibility settings once GTK is bound", function()
		local overlay, log = load_overlay({ reader = true })
		local asked, windows = install_lgi({ composited = true })
		h.assert_eq(overlay.is_available(), true)
		h.assert_eq(overlay.show({ RING }), true)
		h.assert_eq(windows[1].mapped.role, "notification", "Atk is bound with GTK")
		h.assert_eq({ asked.Gtk, asked.Atk, log.started, #log.reports }, { 1, 1, 1, 0 }, "a second call binds nothing")
		overlay.hide()
	end)

	h.it("(spotlight-overlay) draws unnamed on a machine without Atk's introspection data", function()
		local overlay, log = load_overlay({ reader = true })
		local _, windows = install_lgi({ composited = true, missing = { Atk = "no typelib" } })
		h.assert_eq(overlay.show({ RING }), true)
		h.assert_nil(windows[1].mapped.name)
		h.assert_eq(#log.reports, 0, "nothing the user must be told")
		overlay.hide()
	end)

	h.it("(spotlight-overlay) a refusal is reported once and every call answers without drawing", function()
		local refusals = {
			["no display"] = { no_display = true },
			["no GTK 3"] = { missing = { Gtk = "no typelib" } },
			-- lgi raises a GLib error record for some refusals, not a string.
			["an error record"] = { missing = { Gdk = { code = 1 } } },
		}
		for name, options in pairs(refusals) do
			local overlay, log = load_overlay()
			local asked, windows = install_lgi(options)
			h.assert_eq(overlay.is_available(), false, name)
			local probes = asked.Gdk
			h.assert_eq(overlay.is_available(), false, name .. ": still refused")
			h.assert_eq(overlay.show({ RING }), false, name)
			h.assert_eq({ select("#", overlay.pointer()), (overlay.pointer()) }, { 2, nil }, name)
			h.assert_eq(asked.Gdk, probes, name .. ": GTK aborts on a second try, so none is made")
			h.assert_eq({ #windows, log.started, #log.reports }, { 0, 0, 1 }, name)
			h.assert_eq({ log.reports[1].level, log.reports[1].source }, { "warn", MODULE }, name)
		end
	end)
end)




-- ===================================
-- ===================================
-- ======= 3/ Drawing ================
-- ===================================
-- ===================================

--- What a shape leaves on its surface: a cleared background, then the same
--- path filled and outlined.
--- @param colour table { r, g, b }
--- @param path table
--- @return table
local function expected_drawing(colour, path)
	local r, g, b = colour[1], colour[2], colour[3]
	return {
		{ op = "paint", operator = "SOURCE", colour = { 0, 0, 0, 0 } },
		{ op = "fill", operator = "OVER", colour = { r, g, b, 0.4 }, path = path },
		{ op = "stroke", operator = "OVER", colour = { r, g, b, 0.9 }, width = 6, path = path },
	}
end

local RING_DRAWING = expected_drawing({ 1, 0.85, 0.25 },
	{ { "arc", 75, 75, 60, 0, 2 * math.pi, at = { 0, 0, 0 } } })
local EIGHTH_TURN = math.pi / 4
local CROSS_DRAWING = expected_drawing({ 0.9, 0.1, 0.05 }, {
	{ "rectangle", -50, -7, 100, 14, at = { 65.5, 65.5, EIGHTH_TURN } },
	{ "rectangle", -7, -50, 14, 100, at = { 65.5, 65.5, EIGHTH_TURN } },
})

--- Shows shapes over doubles.
--- @param shapes table
--- @param options table As for namespaces.
--- @return table overlay, table windows, table log
local function shown(shapes, options)
	local overlay, log = load_overlay()
	local binding, windows = namespaces(options)
	overlay._set_binding_for_test(binding)
	h.assert_eq(overlay.show(shapes), true)
	return overlay, windows, log
end

h.describe("the spotlight overlay draws its shapes", function()
	h.it("(spotlight-overlay) a yellow ring and a red cross, each centred in its own window", function()
		local overlay, windows = shown({ RING, CROSS }, { composited = true })
		for index, expected in ipairs({ RING_DRAWING, CROSS_DRAWING }) do
			local cr, drawn = canvas()
			h.assert_eq(windows[index].on_draw(windows[index], cr), true, "GTK paints nothing over it")
			h.assert_eq(drawn, expected)
			h.assert_eq(windows[index].redraws, 1, "a first paint is asked for")
		end
		overlay.hide()
	end)

	h.it("(spotlight-overlay) the windows are bare popups that never take the focus or a click", function()
		local overlay, windows = shown({ RING, CROSS }, { composited = true, visual = "argb" })
		local function popup(position, size)
			return { type = 1, app_paintable = true, decorated = false, skip_taskbar_hint = true,
				skip_pager_hint = true, keep_above = true, accept_focus = false, focus_on_map = false,
				visual = "argb", position = position, size = size }
		end
		h.assert_eq(windows[1].mapped, popup({ 225, 125 }, { 150, 150 }), "mapped as asked, the corner on a whole pixel")
		h.assert_eq(windows[2].mapped, popup({ 834, 35 }, { 131, 131 }))
		for _, window in ipairs(windows) do
			h.assert_eq(window.input_region, { { empty = true }, 0, 0 }, "every click goes through")
			h.assert_nil(window.shape_region, "a compositor draws the transparency")
		end
		overlay.hide()
	end)

	h.it("(spotlight-overlay) without a compositor the window is cut to the drawn pixels", function()
		local overlay, windows = shown({ RING, CROSS }, { composited = false })
		h.assert_eq(windows[1].shape_region,
			{ { of = { format = "ARGB32", w = 150, h = 150, drawn = RING_DRAWING } }, 0, 0 })
		h.assert_eq(windows[2].shape_region,
			{ { of = { format = "ARGB32", w = 131, h = 131, drawn = CROSS_DRAWING } }, 0, 0 })
		h.assert_eq(windows[1].input_region, { { empty = true }, 0, 0 })
		h.assert_nil(windows[1].mapped.visual, "a screen without an alpha visual keeps its own")
		overlay.hide()
	end)
end)

h.describe("the spotlight overlay replaces and removes its shapes", function()
	h.it("(spotlight-overlay) a new spotlight takes the first one off, hiding takes off the rest", function()
		local overlay, windows = shown({ RING, CROSS }, { composited = true })
		h.assert_eq(overlay.show({ RING }), true)
		h.assert_eq({ windows[1].destroyed, windows[2].destroyed, windows[3].destroyed }, { 1, 1, 0 })
		overlay.hide()
		overlay.hide()
		h.assert_eq({ windows[1].destroyed, windows[2].destroyed, windows[3].destroyed }, { 1, 1, 1 },
			"a window is destroyed once")
	end)

	h.it("(spotlight-overlay) a window that refuses to go does not keep the others up", function()
		local overlay, windows = shown({ RING, CROSS }, { composited = true, destroy_fails = true })
		overlay.hide()
		h.assert_eq({ windows[1].destroyed, windows[2].destroyed }, { 1, 1 })
	end)

	h.it("(spotlight-overlay) a shape that cannot be drawn takes the drawn ones back", function()
		local overlay, log = load_overlay()
		local binding, windows = namespaces({ composited = true, fail_at = 2 })
		overlay._set_binding_for_test(binding)
		h.assert_eq(overlay.show({ RING, CROSS }), false)
		h.assert_eq({ #windows, windows[1].destroyed }, { 1, 1 }, "no half of a spotlight stays")
		h.assert_eq({ #log.reports, log.reports[1].level }, { 1, "error" })
		h.assert_true(log.reports[1].text:find("GTK refused the window", 1, true) ~= nil, "the report says why")
	end)
end)

h.describe("the spotlight overlay reads the pointer", function()
	h.it("(spotlight-overlay) answers the seat's coordinates, or nothing when the seat has no pointer", function()
		local overlay = load_overlay()
		overlay._set_binding_for_test((namespaces({ pointer = { 12, 34 } })))
		h.assert_eq({ overlay.pointer() }, { 12, 34 })
		overlay._set_binding_for_test((namespaces({})))
		h.assert_eq({ select("#", overlay.pointer()), (overlay.pointer()) }, { 2, nil }, "neither coordinate")
	end)
end)

restore_loaded()
