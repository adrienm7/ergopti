--- tests/unit/metrics/ui/test_panel_readout_choices.lua

--- ==============================================================================
--- MODULE: Panel Speed Readout Choices (Linux)
--- DESCRIPTION:
--- What turning the panel readout on or off and its color row keep, what a
--- refused save or a refusing panel leaves, and what the log says.
--- ==============================================================================

local H = require("tests.helpers")
local World = require("tests.support.metrics.module_world")
local Readout = require("tests.support.metrics.readout_world")

local readout_of, PATHS, typing = Readout.readout, Readout.PATHS, Readout.typing

H.describe("panel readout on and off", function()
	H.it("starting saves it as visible (panel-start)", function()
		readout_of({ keep_stopped = true }, function(W, readout, lines)
			H.assert_eq(readout.is_running(), false)
			H.assert_eq(readout.start(), true)
			H.assert_eq(readout.is_running(), true)
			H.assert_eq(W.settings[PATHS.tray_visible], true)
			H.assert_contains(World.said(lines, "info"), "readout started")
			W.settings[PATHS.tray_visible] = false
			H.assert_eq(readout.start(), true)
			H.assert_eq(W.settings[PATHS.tray_visible], false, "a running readout writes nothing")
		end)
	end)

	H.it("a refused save, held settings or no design keep it off (panel-start-refused)", function()
		readout_of({ keep_stopped = true }, function(W, readout, lines)
			W.refuse_save = true
			H.assert_eq(readout.start(), false)
			H.assert_contains(World.said(lines, "error"), "visible state could not be persisted")
			W.refuse_save, W.held = false, true
			H.assert_eq(readout.start(), false)
			H.assert_eq(readout.restore(), false)
			H.assert_eq(readout.is_running(), false)
		end)
		readout_of({ keep_stopped = true, doubles = { ["metrics.engine.wpm.constants"] = {
			load = function() return nil end } } }, function(_, readout, lines)
			H.assert_eq(readout.start(), false)
			H.assert_contains(World.said(lines, "error"), "canon could not be read")
		end)
	end)

	H.it("a restart takes the saved choices back (panel-restore)", function()
		readout_of({ keep_stopped = true, settings = { tray_visible = true, tray_colors = false } },
			function(_, readout)
				H.assert_eq(readout.restore(), true)
				H.assert_eq(readout.is_running(), true)
				H.assert_eq(readout.uses_source_colors(), false)
			end)
		readout_of({ keep_stopped = true, settings = { tray_visible = false } }, function(_, readout)
			H.assert_eq(readout.restore(), false)
			H.assert_eq(readout.is_running(), false)
		end)
	end)

	H.it("stopping removes the item and saves it as hidden (panel-stop)", function()
		readout_of({}, function(W, readout, lines)
			H.assert_true(readout.tick(typing(40, 100), 100) ~= nil)
			H.assert_eq(readout.stop(), true)
			H.assert_eq(W.removed, { 1 })
			H.assert_eq(readout.is_running(), false)
			H.assert_eq(W.settings[PATHS.tray_visible], false)
			H.assert_contains(World.said(lines, "info"), "readout stopped")
			H.assert_eq(readout.stop(), true)
			H.assert_eq(#W.removed, 1)
			readout.start()
			readout.tick(typing(77, 200), 200)
			H.assert_eq(#W.items, 2, "a fresh item after the removed one")
		end)
	end)
end)

H.describe("panel readout on and off, continued", function()
	H.it("a refused stop puts the readout back (panel-stop-refused)", function()
		readout_of({}, function(W, readout, lines)
			readout.tick(typing(40, 100), 100)
			W.refuse_save = true
			H.assert_eq(readout.stop(), false)
			H.assert_eq(readout.is_running(), true)
			H.assert_contains(World.said(lines, "error"), "stop was refused")
			H.assert_eq(W.updates[#W.updates].opts.active, true, "shown again")
			W.refuse_save = false
			H.assert_eq(readout.stop(), true)
		end)
		for _, refusal in ipairs({ function() return false end, function() error("dbus") end }) do
			readout_of({}, function(W, readout)
				readout.tick(typing(40, 100), 100)
				W.remove = refusal
				H.assert_eq(readout.stop(), false)
				H.assert_eq(readout.is_running(), true)
				H.assert_eq(W.settings[PATHS.tray_visible], true)
			end)
		end
	end)

	H.it("a stop that cannot be undone yet blocks every change until it can (panel-debt)", function()
		readout_of({}, function(W, readout)
			readout.tick(typing(40, 100), 100)
			W.remove = function() return false end
			W.update = function() return false end
			H.assert_eq(readout.stop(), false)
			H.assert_nil(readout.configuration_snapshot())
			H.assert_eq(readout.start(), false)
			H.assert_eq(readout.restore(), false)
			H.assert_eq(readout.stop(), false)
			H.assert_eq(readout.set_use_source_colors(false), false)
			H.assert_nil(readout.tick(typing(90, 200), 200))
			H.assert_eq(readout.retry_configuration_restore(), false)
			W.update, W.remove = nil, nil
			H.assert_eq(readout.retry_configuration_restore(), true)
			H.assert_eq(readout.retry_configuration_restore(), true)
			H.assert_eq(readout.set_use_source_colors(false), true)
		end)
	end)

	H.it("the color choice is saved and repaints (panel-colors)", function()
		readout_of({}, function(W, readout, lines)
			readout.tick(typing(40, 100, "llm"), 100)
			H.assert_true(W.painted[1].frame.background ~= nil)
			H.assert_eq(readout.set_use_source_colors(false), true)
			H.assert_eq(W.settings[PATHS.tray_colors], false)
			H.assert_eq(readout.uses_source_colors(), false)
			readout.tick(typing(40, 101, "llm"), 101)
			H.assert_nil(W.painted[2].frame.background)
			H.assert_eq(readout.set_use_source_colors(1), true)
			H.assert_eq(W.settings[PATHS.tray_colors], true)
			H.assert_eq(readout.set_use_source_colors(nil), true)
			H.assert_eq(W.settings[PATHS.tray_colors], false)
			W.refuse_save = true
			H.assert_eq(readout.set_use_source_colors(true), false)
			H.assert_eq(readout.uses_source_colors(), false)
			H.assert_contains(World.said(lines, "error"), "state could not be persisted")
			W.refuse_save, W.held = false, true
			H.assert_eq(readout.set_use_source_colors(true), false)
			H.assert_eq(readout.stop(), false)
			H.assert_nil(readout.tick(typing(90, 200), 200))
		end)
	end)
end)

H.describe("panel readout on and off, continued (2)", function()
	H.it("the menu reads the shipped answers, and tests can start over (panel-defaults)", function()
		readout_of({ settings = { tray_colors = false }, keep_stopped = true }, function(W, readout)
			H.assert_eq(readout._defaults(), { visible = false, colors = true })
			readout._defaults().colors = false
			H.assert_eq(readout._defaults().colors, true)
			readout.restore()
			readout.start()
			readout.tick(typing(40, 100), 100)
			readout._reset()
			H.assert_eq(readout.configuration_snapshot(), { running = false, use_colors = true, flip = false })
			H.assert_true(#W.items == 1)
		end)
	end)
end)

H.describe("panel readout restore", function()
	H.it("refuses a state that cannot be applied (panel-apply-shape)", function()
		readout_of({}, function(W, readout)
			readout.tick(typing(40, 100), 100)
			local good = readout.configuration_snapshot()
			for _, change in ipairs({ { "running", "x" }, { "use_colors", 1 } }) do
				local state = readout.configuration_snapshot()
				state[change[1]] = change[2]
				H.assert_eq(readout.apply_configuration(state), false, change[1])
			end
			H.assert_eq(readout.apply_configuration(3), false)
			for _, change in ipairs({ { "icon", 1 }, { "title", false }, { "active", "yes" } }) do
				local state = readout.configuration_snapshot()
				state.presentation[change[1]] = change[2]
				H.assert_eq(readout.apply_configuration(state), false, change[1])
			end
			local state = readout.configuration_snapshot()
			state.running = false
			H.assert_eq(readout.apply_configuration(state), false, "shown but stopped")
			state = readout.configuration_snapshot()
			state.presentation = "icon"
			H.assert_eq(readout.apply_configuration(state), false)
			H.assert_eq(readout.configuration_snapshot(), good)
			H.assert_eq(#W.updates, 1)
		end)
	end)

	H.it("shows the given presentation on the same item and keeps a copy (panel-apply)", function()
		readout_of({}, function(W, readout)
			readout.tick(typing(40, 100), 100)
			local state = readout.configuration_snapshot()
			state.presentation.title = "other"
			H.assert_eq(readout.apply_configuration(state), true)
			H.assert_eq(#W.items, 1)
			H.assert_eq(W.updates[2].opts.title, "other")
			state.presentation.title = "mutated"
			H.assert_eq(readout.configuration_snapshot().presentation.title, "other")
			for _, refusal in ipairs({ function() return false end, function() return 1 end,
				function() error("dbus") end }) do
				W.update = refusal
				H.assert_eq(readout.apply_configuration(state), false)
			end
			W.update = nil
			state.presentation = nil
			H.assert_eq(readout.apply_configuration(state), true)
			H.assert_eq(W.removed, { 1 })
		end)
	end)

	H.it("creates the item when the state shows one and none exists (panel-apply-new)", function()
		readout_of({ keep_stopped = true }, function(W, readout)
			local state = { running = true, use_colors = true,
				presentation = { icon = "/i.png", title = "1 MPM", active = true } }
			H.assert_eq(readout.apply_configuration(state), true)
			H.assert_true(W.items[1].id:match("%-wpm$") ~= nil, "its own item")
			H.assert_eq({ W.items[1].icon, W.items[1].items }, { "/i.png", {} })
		end)
		for _, spec in ipairs({ { without = { "new_item" } }, { keep_stopped = true } }) do
			spec.keep_stopped = true
			readout_of(spec, function(W, readout)
				W.no_item = true
				local state = { running = true, use_colors = true,
					presentation = { icon = "/i.png", title = "t", active = true } }
				H.assert_eq(readout.apply_configuration(state), false)
				H.assert_eq(#W.updates, 0)
			end)
		end
	end)
end)

H.describe("panel readout restore, continued", function()
	H.it("without a panel there is nothing to show or remove (panel-no-tray)", function()
		World.with({ ["tray.adapters.appindicator"] = 5 }, {}, function()
			readout_of({ keep_stopped = true }, function(_, readout)
				readout._set_tray(nil)
				H.assert_eq(readout.apply_configuration({ running = false, use_colors = true }), true)
				H.assert_eq(readout.apply_configuration({ running = true, use_colors = true,
					presentation = { icon = "i", title = "t", active = true } }), false)
				readout.start()
				H.assert_nil(readout.tick(typing(40, 100), 100))
			end)
		end)
	end)

	H.it("uses the daemon's own panel when none is injected (panel-default-tray)", function()
		local made = 0
		World.with({ ["tray.adapters.appindicator"] = { new_item = function() made = made + 1; return {} end,
			update_item = function() return true end } }, {}, function()
			readout_of({ keep_stopped = true }, function(_, readout)
				readout._set_tray(nil)
				readout.start()
				H.assert_true(readout.tick(typing(40, 100), 100) ~= nil)
				H.assert_eq(made, 1)
			end)
		end)
	end)

	H.it("a shown item cannot be removed without its panel (panel-lost-tray)", function()
		World.with({ ["tray.adapters.appindicator"] = 5 }, {}, function()
			readout_of({}, function(_, readout)
				readout.tick(typing(40, 100), 100)
				readout._set_tray(nil)
				H.assert_eq(readout.apply_configuration({ running = false, use_colors = true }), false)
				H.assert_eq(readout.stop(), false)
				H.assert_nil(readout.tick(nil, 200))
			end)
		end)
	end)
end)

H.describe("panel readout given a state that cannot be copied", function()
	H.it("touches nothing for a state it cannot copy (panel-apply-endless)", function()
		readout_of({}, function(W, readout)
			readout.tick(typing(40, 100), 100)
			local endless = readout.configuration_snapshot()
			endless.presentation, endless.extra = nil, {}
			endless.extra.itself = endless.extra
			H.assert_eq(pcall(readout.apply_configuration, endless), false)
			H.assert_eq(W.removed or {}, {}, "the item stays on the panel")
			H.assert_eq(readout.configuration_snapshot().running, true)
		end)
	end)
end)
