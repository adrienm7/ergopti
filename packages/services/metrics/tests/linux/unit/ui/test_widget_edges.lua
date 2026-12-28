--- tests/unit/metrics/ui/test_widget_edges.lua

--- ==============================================================================
--- MODULE: Speed Readouts On Unusual Desktops (Linux)
--- DESCRIPTION:
--- The floating speed widget and the panel readout beside a toolkit that fails
--- in its own way, and across a stop: nothing of before comes back, and each
--- complaint in the log names the part that failed.
--- ==============================================================================

local H = require("tests.helpers")
local Screen = require("tests.support.metrics.surface_world")
local Readout = require("tests.support.metrics.readout_world")
local logged = require("tests.support.logger_capture")

local typing = Readout.typing
local SURFACE, WIDGET, TRAY = "metrics.adapters.wpm_surface", "metrics.ui.wpm.widget", "metrics.ui.wpm.tray_readout"
local FRAME = { width = 80, height = 68 }

--- Loads a module anew over the real logger and returns what the body logs.
local function lines_of(module, body)
	local restore = H.keep_loaded({ module })
	package.loaded[module] = nil
	local ok, lines = pcall(function()
		local loaded = require(module)
		return logged(function() body(loaded) end)
	end)
	restore()
	if not ok then error(lines, 0) end
	return lines
end

H.describe("speed readouts name themselves in the log", function()
	H.it("the window, when there is no toolkit to draw it (window-named)", function()
		local lines = lines_of(SURFACE, function(surface)
			local restore = H.keep_loaded({ "lgi" })
			package.loaded.lgi = "not a library"
			local ok, available = pcall(surface.is_available)
			restore()
			H.assert_eq({ ok, available }, { true, false })
		end)
		H.assert_eq(#lines, 1)
		H.assert_contains(lines[1], "info " .. SURFACE .. " ")
	end)

	H.it("the widget and the panel readout, when a choice cannot be saved (readout-named)", function()
		local Preferences = require("metrics.engine.preferences")
		local admit, set = Preferences.admit, Preferences.set
		Preferences.admit, Preferences.set = function() return true end, function() return false end
		local ok, failure = pcall(function()
			for _, module in ipairs({ WIDGET, TRAY }) do
				local lines = lines_of(module, function(readout)
					H.assert_eq(readout.set_use_source_colors(false), false)
				end)
				H.assert_eq(#lines, 1, module)
				H.assert_contains(lines[1], "error " .. module .. " ")
			end
		end)
		Preferences.admit, Preferences.set = admit, set
		if not ok then error(failure, 0) end
	end)
end)

H.describe("speed widget window beside a failing toolkit", function()
	--- A failure as the bindings raise some of them: an object, not a text.
	local function raise() error({ code = 3, message = "no display" }) end

	H.it("is unavailable when GTK fails with an error object (toolkit-error-object)", function()
		Screen.with({ keep_binding = true, doubles = { lgi = { require = raise } } }, function(_, surface)
			H.assert_eq(surface.is_available(), false)
			H.assert_eq(surface.draw(FRAME, 0, 0), false)
		end)
	end)

	H.it("knows no monitor when the display fails with an error object (screen-error-object)", function()
		Screen.with({}, function(W, surface)
			W.binding.Gdk.Display.get_default = raise
			H.assert_eq(surface.monitor_frames(), {})
			H.assert_nil(surface.screen_frame())
			H.assert_nil(surface.work_area())
		end)
	end)

	H.it("keeps its event pump out of the compiler, which a GTK callback would abort (screen-pump-jit)", function()
		local off, kept = jit.off, {}
		jit.off = function(fn, ...)
			if fn ~= nil then kept[fn] = true end
			return off(fn, ...)
		end
		local ok, failure = pcall(Screen.with, {}, function(_, surface) H.assert_true(kept[surface.pump] == true) end)
		jit.off = off
		if not ok then error(failure, 0) end
	end)

	H.it("names a speed again when the reader refused it (reader-refused)", function()
		Screen.with({}, function(W, surface)
			W.reader, W.refuse_name = true, true
			local frame = { width = 80, height = 68, label = "72 WPM" }
			surface.draw(frame, 0, 0)
			W.refuse_name = false
			surface.draw(frame, 0, 0)
			surface.draw(frame, 0, 0)
			H.assert_eq(#W.named, 2, "asked until it is taken, then once")
		end)
	end)
end)

H.describe("panel readout across a stop", function()
	H.it("comes back for the same speed with a new item (panel-restart)", function()
		Readout.readout({}, function(W, readout)
			H.assert_true(readout.tick(typing(40, 100), 100) ~= nil)
			H.assert_eq(readout.stop(), true)
			H.assert_eq(W.removed, { 1 })
			H.assert_nil(readout.configuration_snapshot().presentation, "nothing is on the panel")
			H.assert_eq(readout.start(), true)
			H.assert_true(readout.tick(typing(40, 200), 200) ~= nil)
			H.assert_eq(#W.items, 2, "the panel shows it again")
			H.assert_eq(W.updates[#W.updates].index, 2)
		end)
	end)

	H.it("forgets at a stop what the panel had refused (panel-stop-pending)", function()
		Readout.readout({}, function(W, readout)
			W.update = function() return false end
			readout.tick(typing(40, 100), 100)
			W.update = nil
			H.assert_eq(readout.stop(), true)
			local sent = #W.updates
			H.assert_eq(readout.start(), true)
			H.assert_nil(readout.tick(nil, 200))
			H.assert_eq(#W.updates, sent, "no speed of before the stop comes back")
		end)
	end)
end)
