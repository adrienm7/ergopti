--- tests/unit/metrics/ui/test_panel_readout_recovery.lua

--- ==============================================================================
--- MODULE: Panel Speed Readout Recovery (Linux)
--- DESCRIPTION:
--- The panel readout after a restart, a lost panel or a refusing one, and what
--- a fresh start forgets.
--- ==============================================================================

local H = require("tests.helpers")
local World = require("tests.support.metrics.module_world")
local Readout = require("tests.support.metrics.readout_world")

local readout_of, typing, PATHS = Readout.readout, Readout.typing, Readout.PATHS

H.describe("panel readout recovery", function()
	H.it("a restart writes nothing back (panel-restore-silent)", function()
		readout_of({ keep_stopped = true, settings = { tray_visible = true } }, function(W, readout)
			W.refuse_save = true
			H.assert_eq(readout.restore(), true)
		end)
	end)

	H.it("stopping a stopped readout writes nothing (panel-stop-stopped)", function()
		readout_of({ keep_stopped = true, settings = { tray_visible = true } }, function(W, readout)
			H.assert_eq(readout.stop(), true)
			H.assert_eq(W.settings[PATHS.tray_visible], true)
		end)
	end)

	H.it("starting again draws at once (panel-restart)", function()
		readout_of({}, function(W, readout)
			readout.tick(typing(40, 100), 100)
			readout.stop()
			readout.start()
			H.assert_true(readout.tick(typing(77, 100.01), 100.01) ~= nil)
		end)
	end)

	H.it("the saved state holds no native handle (panel-no-handle)", function()
		readout_of({}, function(_, readout)
			readout.tick(typing(40, 100), 100)
			H.assert_nil(readout.configuration_snapshot().handle)
		end)
	end)

	H.it("an unsettled update waits for the panel to come back (panel-pending-lost)", function()
		World.with({ ["tray.adapters.appindicator"] = 5 }, {}, function()
			readout_of({}, function(W, readout)
				W.update = function() return false end
				readout.tick(typing(40, 100), 100)
				readout._set_tray(nil)
				H.assert_nil(readout.tick(typing(50, 101), 101))
				H.assert_eq(#W.painted, 1)
				H.assert_eq(readout.stop(), false)
				H.assert_eq(readout.is_running(), true)
			end)
		end)
	end)

	H.it("a refused hide is resent as hidden (panel-hide-resent)", function()
		readout_of({}, function(W, readout)
			readout.tick(typing(40, 100), 100)
			W.update = function() return false end
			readout.tick(nil, 101)
			W.update = nil
			local sent = #W.updates
			readout.tick(typing(40, 102), 102)
			H.assert_eq(W.updates[sent + 1].opts.active, false)
			H.assert_eq(W.updates[sent + 1].opts.title, W.updates[1].opts.title)
		end)
	end)

	H.it("an item that never took a presentation can still be hidden (panel-hide-blank)", function()
		readout_of({ keep_stopped = true }, function(W, readout)
			W.update = function() return false end
			H.assert_eq(readout.apply_configuration({ running = true, use_colors = true,
				presentation = { icon = "i", title = "t", active = true } }), false)
			W.update = nil
			readout.start()
			H.assert_nil(readout.tick(nil, 100))
			H.assert_eq(W.updates[#W.updates].opts, { active = false })
		end)
	end)
end)

H.describe("panel readout recovery, continued", function()
	H.it("an item without a panel is not updated (panel-item-without-tray)", function()
		World.with({ ["tray.adapters.appindicator"] = 5 }, {}, function()
			readout_of({ keep_stopped = true }, function(W, readout)
				W.no_item = true
				readout.start()
				H.assert_nil(readout.tick(nil, 100))
				H.assert_nil(readout.tick(typing(40, 101), 101))
				H.assert_eq(#W.updates, 0)
			end)
		end)
	end)

	H.it("a fresh start forgets the debt, the item and the stand-ins (panel-fresh)", function()
		local made = 0
		World.with({ ["tray.adapters.appindicator"] = { new_item = function() made = made + 1; return {} end,
			update_item = function() return true end, remove_item = function() return true end } }, {}, function()
			readout_of({}, function(W, readout)
				readout.tick(typing(40, 100), 100)
				W.remove = function() return false end
				W.update = function() return false end
				readout.stop()
				readout._reset()
				H.assert_true(readout.configuration_snapshot() ~= nil, "no debt left")
				readout.start()
				H.assert_nil(readout.tick(typing(40, 101), 101), "the real painter has no library here")
				H.assert_eq(#W.painted, 1)
				readout._set_painter(function() return true end)
				readout.tick(typing(40, 102), 102)
				H.assert_eq(made, 1, "the daemon's own panel")
			end)
		end)
	end)

	H.it("a fresh start forgets an unsettled update (panel-fresh-pending)", function()
		readout_of({}, function(W, readout)
			W.update = function() return false end
			readout.tick(typing(40, 100), 100)
			readout._reset()
			H.assert_true(readout.configuration_snapshot() ~= nil)
		end)
	end)

	H.it("a default that is no boolean refuses to load (panel-manifest)", function()
		local manifest = { default_for = function() return "yes" end }
		for module, setting in pairs({ ["metrics.ui.wpm.tray_readout"] = "wpm_menubar_visible",
			["metrics.ui.wpm.widget"] = "wpm_widget_visible" }) do
			local doubles = { ["menu.engine.manifest_reader"] = manifest }
			-- The panel readout loads the widget, which would refuse first.
			if module ~= "metrics.ui.wpm.widget" then doubles["metrics.ui.wpm.widget"] = {} end
			World.with(doubles, { module }, function()
				local ok, why = pcall(require, module)
				H.assert_eq(ok, false, module)
				H.assert_contains(tostring(why), "no boolean manifest default for metrics." .. setting)
			end)
		end
	end)
end)
