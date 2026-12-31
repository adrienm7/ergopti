--- tests/unit/metrics/ui/test_widget_edges.lua

--- ==============================================================================
--- MODULE: Speed Readouts On Unusual Desktops (Linux)
--- DESCRIPTION:
--- The floating speed widget and the panel readout beside a toolkit that fails
--- in its own way, and across a stop: nothing of before comes back, and each
--- complaint in the log names the part that failed.
--- ==============================================================================

local H = require("tests.helpers")
local World = require("tests.support.metrics.module_world")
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

	H.it("still refreshes its window in a Lua without a compiler (screen-pump-plain)", function()
		local compiler = rawget(_G, "jit")
		rawset(_G, "jit", nil)
		local ok, failure = pcall(Screen.with, {}, function(W, surface)
			local waiting = 2
			W.loop = { pending = function() return waiting > 0 end, iteration = function() waiting = waiting - 1 end }
			H.assert_eq(surface.draw(FRAME, 0, 0), true)
			H.assert_eq(surface.pump(), 2)
		end)
		rawset(_G, "jit", compiler)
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

H.describe("panel readout after an unusual change", function()
	H.it("shows the same speed again after a damaged state was refused (panel-damaged-state)", function()
		for _, settled in ipairs({ true, false }) do
			Readout.readout({}, function(W, readout)
				if not settled then W.update = function() return false end end
				readout.tick(typing(40, 100), 100)
				W.update = nil
				-- A state that holds itself cannot be copied
				local damaged = { running = true, use_colors = true }
				damaged.itself = damaged
				H.assert_eq((pcall(readout.apply_configuration, damaged)), false)
				H.assert_eq(W.removed, { 1 })
				H.assert_nil(readout.configuration_snapshot().presentation, "nothing is on the panel")
				H.assert_true(readout.tick(typing(40, 200), 200) ~= nil)
				local last = W.updates[#W.updates]
				H.assert_eq({ last.index, last.opts.active }, { 2, true }, "the speed is on the panel")
			end)
		end
	end)

	H.it("sends the speed again after the color row was used, though it did not change (panel-color-row)", function()
		Readout.readout({}, function(W, readout)
			readout.tick(typing(40, 100), 100)
			readout.tick(typing(40, 101), 101)
			H.assert_eq(#W.updates, 1)
			H.assert_eq(readout.set_use_source_colors(false), true)
			readout.tick(typing(40, 102), 102)
			H.assert_eq(#W.updates, 2)
			H.assert_eq(W.updates[2].opts.title, W.updates[1].opts.title)
		end)
	end)
end)

H.describe("speed widget over an unusual design file", function()
	local Constants = require("metrics.engine.wpm.constants")

	--- The design file's reader: `answers` says for each next reading whether it
	--- succeeds, every reading after them does; `change` edits the design.
	local function design(answers, change)
		local canon = require("core.text.engine.table_util").deep_copy(Constants.load())
		if change then change(canon) end
		return { ledger = Constants.ledger, load = function()
			if table.remove(answers, 1) == false then return nil end
			return canon
		end }
	end

	H.it("starts no larger than the largest size it allows (widget-design-size)", function()
		local small = design({}, function(canon) canon.edit.min_scale, canon.edit.max_scale = 0.25, 0.5 end)
		Readout.widget({ doubles = { ["metrics.engine.wpm.constants"] = small } }, function(W, widget)
			local frame = widget.tick(typing(40, 100), 100)
			local half = Constants.load().graph.width / 2
			H.assert_eq({ frame.scale, frame.width, W.drawn[1].frame.width }, { 0.5, half, half })
		end)
	end)

	H.it("says that a drop was not saved when the file is gone by then (widget-design-drop)", function()
		local answers = {}
		Readout.widget({ doubles = { ["metrics.engine.wpm.constants"] = design(answers) } }, function(W, widget, lines)
			widget.tick(typing(40, 100), 100)
			answers[1], answers[2], answers[3] = true, false, false
			W.moved(300, 200)
			H.assert_eq(W.stored, {})
			H.assert_contains(World.said(lines, "error"), "new place could not be saved")
		end)
	end)

	H.it("keeps its place when the file cannot be read for a reset (widget-design-reset)", function()
		for _, readings in ipairs({ { false, true }, { true, false } }) do
			local answers = {}
			Readout.widget({ place = { ["wpm_widget.pos_x"] = 300, ["wpm_widget.pos_y"] = 200 },
				doubles = { ["metrics.engine.wpm.constants"] = design(answers) } }, function(W, widget, lines)
				answers[1], answers[2] = readings[1], readings[2]
				H.assert_eq(widget.reset_position(), false)
				H.assert_eq(W.stored, { ["wpm_widget.pos_x"] = 300, ["wpm_widget.pos_y"] = 200 })
				H.assert_contains(World.said(lines, "error"), "could not be cleared")
			end)
		end
	end)

	H.it("knows no color for a hotstring group without a catalog or a dictionary (widget-no-catalog)", function()
		local CATALOG = "hotstrings.engine.catalogue.config"
		local colored = { resolve = function() return { color = "#112233" } end }
		local lost = { ledger = function() return nil end, load = Constants.load }
		for name, doubles in pairs({ text = { [CATALOG] = "unreadable" }, flag = { [CATALOG] = true },
			empty = { [CATALOG] = {} }, dictionary = { [CATALOG] = colored, ["metrics.engine.wpm.constants"] = lost } }) do
			Readout.widget({ doubles = doubles }, function(_, widget)
				H.assert_nil(widget.frame_options(100, true).resolve("magic"), name)
			end)
		end
		Readout.widget({ doubles = { [CATALOG] = colored } }, function(_, widget)
			H.assert_eq(widget.frame_options(100, true).resolve("magic"), "#112233")
		end)
	end)
end)
