--- tests/unit/core/ui/adapters/test_graphics_renderer_binding.lua

--- ==============================================================================
--- MODULE: Binding the Preview to GTK 3 (Linux)
--- DESCRIPTION:
--- GTK aborts the daemon on a window without a display, and on a second try after
--- a refused one. These cases drive the renderer's binding over an lgi double
--- that knows GTK 3 only: what is probed, how often, and what a refusal leaves.
--- ==============================================================================

local h = require("tests.helpers")
local GtkWindow = require("tests.support.core.ui.gtk_window_double")
local RecordingLogger = require("tests.support.core.ui.recording_logger")
local World = require("tests.support.core.ui.renderer_world")

local restore_loaded = World.keep_loaded()

--- Installs an lgi double whose GDK has the displays a case gives it.
--- @param options table { missing = { [namespace] = error }, displays = answers of get_default in turn }
--- @return table asked Every namespace required, by name.
--- @return table gtk
local function install_lgi(options)
	local binding, gtk = World.namespaces()
	local looks = 0
	binding.Gdk = { Display = { get_default = function()
		looks = looks + 1
		if options.displays and not options.displays[looks] then return nil end
		return "display"
	end } }
	return GtkWindow.install_lgi(binding, options.missing), gtk
end

h.describe("the preview binds GTK 3 once", function()
	h.it("(preview-window) draws and follows the accessibility settings once GTK is bound", function()
		local renderer, log = World.load({ screen_reader = true, text_scale = 1 })
		local asked, gtk = install_lgi({})
		h.assert_eq(renderer.is_available(), true)
		h.assert_eq(renderer.show(World.ROWS, World.options()), true)
		h.assert_eq(gtk.windows[1].mapped.role, "notification", "Atk is bound with GTK")
		h.assert_eq({ asked.Gtk, asked.Pango, asked.Atk, log.started }, { 1, 1, 1, 1 }, "a second call binds nothing")
		h.assert_eq({ (RecordingLogger.of_level(log.reports, "debug")), #log.reports }, { 1, 1 }, "the binding is noted")
	end)

	h.it("(preview-window) draws unnamed on a machine without Atk's introspection data", function()
		local renderer, log = World.load()
		local _, gtk = install_lgi({ missing = { Atk = "no typelib" } })
		h.assert_eq(renderer.show(World.ROWS, World.options()), true)
		h.assert_nil(gtk.windows[1].mapped.name)
		h.assert_eq({ (RecordingLogger.of_level(log.reports, "info")), RecordingLogger.of_level(log.reports, "warn") }, { 0, 0 })
	end)

	h.it("(preview-window) a refusal is reported once and every call answers without drawing", function()
		-- lgi raises a GLib error record for some refusals, not a string.
		local refusals = {
			["no display"] = { displays = {}, why = "no display" },
			["a display lost while binding"] = { displays = { true } },
			["no GTK 3"] = { missing = { Gtk = "no typelib" }, why = "no typelib" },
			["an error record"] = { missing = { Gdk = { code = 1 } } },
			["no Pango"] = { missing = { Pango = "no typelib" } },
		}
		for name, options in pairs(refusals) do
			local renderer, log = World.load()
			local asked, gtk = install_lgi(options)
			h.assert_eq(renderer.is_available(), false, name)
			local probes = asked.Gtk
			h.assert_eq(renderer.is_available(), false, name .. ": still refused")
			h.assert_eq(renderer.show(World.ROWS, World.options()), false, name)
			h.assert_nil(renderer.paint_offscreen(World.ROWS, World.options()), name)
			renderer.realize_window()
			h.assert_eq(asked.Gtk, probes, name .. ": GTK aborts on a second try, so none is made")
			h.assert_eq({ #gtk.windows, #gtk.surfaces, log.started, #log.reports }, { 0, 0, 0, 1 }, name)
			if name == "no display" then h.assert_nil(asked.Pango, "nothing more is loaded without a display") end
			if options.why then h.assert_true(log.reports[1].text:find(options.why, 1, true) ~= nil, log.reports[1].text) end
		end
	end)
end)

h.describe("the preview on a machine without lgi", function()
	h.it("(preview-window) a machine without lgi is told once, whatever the refusal", function()
		local preload = package.preload["lgi"]
		local ok, err = pcall(function()
			for name, loader in pairs({
				["not installed"] = function() error("module 'lgi' not found", 0) end,
				["a failed load"] = function() error({ code = 1 }) end,
				["another module"] = function() return true end,
			}) do
				local renderer, log = World.load()
				package.loaded["lgi"], package.preload["lgi"] = nil, loader
				h.assert_eq(renderer.is_available(), false, name)
				h.assert_eq({ #log.reports, log.reports[1].level }, { 1, "info" }, name .. ": a choice, not a fault")
			end
		end)
		package.preload["lgi"] = preload
		if not ok then error(err, 0) end
	end)
end)

restore_loaded()
