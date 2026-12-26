--- tests/unit/metrics/ui/test_panel_readout_refresh.lua

--- ==============================================================================
--- MODULE: Panel Speed Readout On Screen (Linux)
--- DESCRIPTION:
--- What the panel shows as the user types, how often it changes, when it leaves
--- the panel and how a panel that refuses an update is caught up.
--- ==============================================================================

local H = require("tests.helpers")
local World = require("tests.support.metrics.module_world")
local Readout = require("tests.support.metrics.readout_world")

local readout_of, typing = Readout.readout, Readout.typing

H.describe("panel readout refresh", function()
	H.it("shows the speed in an icon, alternating two files (panel-tick)", function()
		readout_of({}, function(W, readout)
			local frame = readout.tick(typing(42, 100), 100)
			H.assert_eq(frame.number, "42")
			H.assert_contains(W.commands[1], "mkdir")
			H.assert_contains(W.commands[1], " -p '/data/tray_readout'")
			H.assert_eq(W.painted[1].path, "/data/tray_readout/wpm-a.png")
			H.assert_eq(W.updates[1].opts, { icon = "/data/tray_readout/wpm-a.png", title = frame.label, active = true })
			readout.tick(typing(50, 101), 101)
			H.assert_eq(W.painted[2].path, "/data/tray_readout/wpm-b.png")
			readout.tick(typing(60, 102), 102)
			H.assert_eq(W.painted[3].path, "/data/tray_readout/wpm-a.png")
			H.assert_eq(#W.items, 1)
		end)
	end)

	H.it("repaints only when the number or color changed, at its own pace (panel-pace)", function()
		local interval = require("core.timing.engine.timings").sec("ui", "wpm_menubar_update_ms")
		readout_of({}, function(W, readout)
			readout.tick(typing(42, 100), 100)
			H.assert_nil(readout.tick(typing(50, 100), 100 + interval / 2))
			H.assert_true(readout.tick(typing(42, 100), 100 + interval) ~= nil)
			H.assert_eq(#W.painted, 1, "same icon")
			local later = 100 + 2 * interval
			readout.tick(typing(42, later, "llm"), later)
			H.assert_eq(#W.painted, 2, "new colour")
		end)
	end)

	H.it("stays hidden while stopped and leaves the panel when typing ends (panel-hidden)", function()
		readout_of({ keep_stopped = true }, function(W, readout)
			H.assert_nil(readout.tick(typing(40, 100), 100))
			H.assert_eq(#W.painted, 0)
		end)
		readout_of({}, function(W, readout)
			H.assert_nil(readout.tick(nil, 100))
			H.assert_eq(#W.updates, 0, "nothing to hide")
			readout.tick(typing(40, 101), 101)
			H.assert_nil(readout.tick(nil, 102))
			H.assert_eq(W.updates[2].opts, { active = false })
			H.assert_eq(readout.configuration_snapshot().presentation.active, false)
			H.assert_true(readout.tick(typing(40, 103), 103) ~= nil)
			H.assert_eq(W.updates[3].opts.active, true, "the same number comes back")
		end)
	end)

	H.it("a pause hides it at once, between two refreshes (panel-pause)", function()
		readout_of({}, function(W, readout)
			readout.tick(typing(40, 100), 100)
			H.assert_nil(readout.tick(typing(40, 100), 100.01, true))
			H.assert_eq(W.updates[2].opts, { active = false })
		end)
	end)

	H.it("stays while a preview is on screen (panel-preview)", function()
		readout_of({}, function(W, readout)
			W.preview = true
			H.assert_eq(readout.tick(nil, 100).number, "0")
		end)
	end)
end)

H.describe("panel readout refresh, continued", function()
	H.it("an icon that cannot be written is said and not shown (panel-unpainted)", function()
		for _, case in ipairs({ { "no_folder", true, "Cannot create '/data/tray_readout'" },
			{ "paint", function() return false end, "could not be painted: refused" },
			{ "paint", function() return "yes" end, "could not be painted: refused" },
			{ "paint", function() error("disk full") end, "disk full" } }) do
			readout_of({}, function(W, readout, lines)
				W[case[1]] = case[2]
				H.assert_nil(readout.tick(typing(40, 100), 100))
				H.assert_eq(#W.updates, 0)
				H.assert_contains(World.said(lines, "error"), case[3])
				W[case[1]] = nil
				readout.tick(typing(40, 101), 101)
				H.assert_eq(W.painted[#W.painted].path, "/data/tray_readout/wpm-a.png", "no file was spent")
			end)
		end
	end)

	H.it("no item, no readout (panel-no-item)", function()
		readout_of({}, function(W, readout)
			W.no_item = true
			H.assert_nil(readout.tick(typing(40, 100), 100))
			H.assert_eq(#W.updates, 0)
		end)
		readout_of({ doubles = { ["metrics.engine.wpm.constants"] = { load = function()
			return nil end } }, keep_stopped = true }, function(_, readout)
			H.assert_nil(readout.tick(typing(40, 100), 100))
		end)
	end)

	H.it("a refused update is sent again before the next one (panel-pending)", function()
		for _, refusal in ipairs({ function() return false end, function() return 1 end,
			function() error("dbus") end }) do
			readout_of({}, function(W, readout)
				W.update = refusal
				H.assert_nil(readout.tick(typing(40, 100), 100))
				H.assert_nil(readout.configuration_snapshot(), "not settled")
				H.assert_nil(readout.tick(typing(50, 101), 101))
				H.assert_eq(#W.painted, 1, "no file is reused meanwhile")
				W.update = nil
				readout.tick(typing(50, 102), 102)
				H.assert_eq(W.updates[#W.updates - 1].opts.icon, "/data/tray_readout/wpm-a.png")
				H.assert_eq(W.updates[#W.updates].opts.icon, "/data/tray_readout/wpm-b.png")
			end)
		end
	end)

	H.it("a refused hide is sent again (panel-pending-hide)", function()
		readout_of({}, function(W, readout)
			readout.tick(typing(40, 100), 100)
			W.update = function() return false end
			H.assert_nil(readout.tick(nil, 101))
			H.assert_nil(readout.configuration_snapshot())
			H.assert_eq(readout.stop(), false, "not while unsettled")
			W.update = nil
			H.assert_nil(readout.tick(nil, 102))
			local state = readout.configuration_snapshot()
			H.assert_eq(state.presentation.active, false)
			H.assert_eq(state.flip, true)
			readout.tick(typing(40, 103), 103)
			H.assert_eq(W.painted[2].path, "/data/tray_readout/wpm-b.png")
		end)
	end)
end)
