--- tests/unit/metrics/ui/wpm/test_readouts_menubar_and_shared.lua

--- ==============================================================================
--- MODULE: WPM Menu Bar Readout And Shared Helpers
--- DESCRIPTION:
--- Reads the label the menu bar shows, its style and its colour, and what the
--- helpers both readouts share answer.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_menubar = require("tests.support.metrics.wpm_menubar_fixture")

--- Runs the real menu bar over controllable stats and records each title.
local function with_readout(callback)
	with_menubar(function(menubar, state)
		local live = { wpm = 0, source = "none", preview = false, titles = {}, colors = {} }
		package.loaded["metrics.engine"].get_live_stats = function() return { wpm = live.wpm } end
		local shared = package.loaded["metrics.ui.wpm.shared"]
		shared.get_active_source = function(_, hold) live.hold = hold; return live.source end
		shared.format_mpm_label = function(wpm, padded) return { wpm, padded } end
		shared.get_source_color = function(source, alpha) return { source = source, alpha = alpha } end
		package.loaded["core.ui.ui.tooltip"].is_visible = function() return live.preview end
		hs.styledtext.new = function(label, attrs)
			live.titles[#live.titles + 1] = { label = label, attrs = attrs }
			return label
		end
		local scheduler = package.loaded["core.events.timer_scheduler"]
		local every = scheduler.every
		scheduler.every = function(seconds, run) live.interval = seconds; return every(seconds, run) end
		callback(menubar, state, live, function() state.timers[#state.timers].run() end)
	end)
end

helpers.describe("WPM menu bar readout", function()
	helpers.it("appears only while there is something to show, and leaves when idle", function()
		with_readout(function(menubar, state, live, tick)
			helpers.assert_eq(menubar.start(), true)
			helpers.assert_eq(#state.items, 0)
			live.wpm = 1
			tick()
			helpers.assert_eq(#state.items, 1)
			live.wpm = 0
			tick()
			helpers.assert_true(state.items[1].deleted)
			live.preview = true
			tick()
			helpers.assert_eq(#state.items, 2, "a preview shows the readout")
			live.preview, live.source = false, "llm"
			tick()
			helpers.assert_eq(state.items[2].deleted, false, "a held source keeps it")
			helpers.assert_eq(#state.items, 2)
		end)
	end)

	helpers.it("draws the padded speed in the canon style at the shared rate", function()
		with_readout(function(menubar, _, live, tick)
			live.wpm = 63
			helpers.assert_true(menubar.start())
			helpers.assert_eq(live.titles[1], { label = { 63, true }, attrs = {
				font = { name = ".AppleSystemUIFont", size = 16 }, color = { hex = "#ffffff", alpha = 1 } } })
			helpers.assert_eq(live.hold, 1)
			helpers.assert_eq(live.interval, 0.5)
			live.wpm, live.preview = nil, true
			tick()
			helpers.assert_eq(live.titles[2].label, { 0, true })
		end)
	end)

	helpers.it("adds the source background only while colours are on", function()
		with_readout(function(menubar, _, live, tick)
			live.wpm, live.source = 10, "rolls"
			helpers.assert_true(menubar.start())
			helpers.assert_eq(live.titles[1].attrs.backgroundColor, { source = "rolls", alpha = 0.5 })
			helpers.assert_eq(menubar.configuration_snapshot(), { running = true, colors = true })
			menubar.set_use_source_colors(false)
			tick()
			helpers.assert_nil(live.titles[2].attrs.backgroundColor)
			helpers.assert_eq(menubar.configuration_snapshot(), { running = true, colors = false })
			menubar.set_use_source_colors(nil)
			live.source = "none"
			tick()
			helpers.assert_nil(live.titles[3].attrs.backgroundColor)
		end)
	end)

	helpers.it("applies a captured configuration and forgets an owed restore", function()
		with_readout(function(menubar, _, live)
			live.wpm = 5
			helpers.assert_eq(menubar.apply_configuration({ running = true, colors = false }), true)
			helpers.assert_eq(menubar.configuration_snapshot(), { running = true, colors = false })
			helpers.assert_eq(menubar.apply_configuration({ running = false, colors = true }), true)
			helpers.assert_eq(menubar.configuration_snapshot(), { running = false, colors = true })
			local scheduler = package.loaded["core.events.timer_scheduler"]
			local every = scheduler.every
			scheduler.every = function() return nil, false end
			helpers.assert_eq(menubar.resume_after_pause(), false)
			helpers.assert_eq(menubar.is_running(), true, "the restore is still owed")
			scheduler.every = every
			helpers.assert_eq(menubar.apply_configuration({ running = false, colors = true }), true)
			helpers.assert_eq(menubar.is_running(), false)
			helpers.assert_eq(pcall(menubar.apply_configuration, { colors = true }), false)
			helpers.assert_eq(pcall(menubar.apply_configuration, { running = true }), false)
		end)
	end)

	helpers.it("drops the owed restore once a start commits", function()
		with_readout(function(menubar)
			helpers.assert_eq(menubar.resume_after_pause(), true)
			helpers.assert_eq(menubar.stop(), true)
			helpers.assert_eq(menubar.is_running(), false)
		end)
	end)
end)

--- Loads the real shared helpers over stubbed translations and group colours.
local function with_shared(read, callback)
	helpers.with_stub_scope({ "metrics.ui.wpm.shared", "core.i18n.engine.i18n", "core.logger.engine.logger",
		"hotstrings.engine.catalogue.config", "core.fs.adapters.file_system" }, function()
		local log = {}
		local logger = helpers.make_logger_stub()
		logger.error = function(_, message) log[#log + 1] = message end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.fs.adapters.file_system"] = { read = read or function(path)
			local handle = io.open(path, "r")
			if not handle then return nil end
			local text = handle:read("*a")
			handle:close()
			return text
		end }
		local groups = {}
		local config = { resolve = function(group) groups[#groups + 1] = group; return { color = "#AB0000" } end }
		package.loaded["hotstrings.engine.catalogue.config"] = config
		local shared = helpers.load_with_stubs("metrics.ui.wpm.shared",
			{ timer = { absoluteTime = function() return 5 * 1000000000 end } })
		package.loaded["core.i18n.engine.i18n"] = { get = function(key) return "<" .. key .. ">" end }
		callback(shared, log, groups, config)
	end)
end

helpers.describe("WPM shared helpers", function()
	helpers.it("labels the speed with the translated unit, padded on request", function()
		with_shared(nil, function(shared)
			helpers.assert_eq(shared.unit_label(), "<menu.metrics.wpm_unit>")
			helpers.assert_eq(shared.edit_done_label(), "<menu.metrics.wpm_widget_edit_done>")
			helpers.assert_eq(shared.format_mpm_label(72, false), "72 <menu.metrics.wpm_unit>")
			helpers.assert_eq(shared.format_mpm_label(72, true), "\u{00A0}72 <menu.metrics.wpm_unit>\u{00A0}")
		end)
	end)

	helpers.it("answers each source's colour at the asked opacity", function()
		with_shared(nil, function(shared, _, groups)
			helpers.assert_eq(shared.get_source_color("autocorrection", 0.3), { hex = "#ab0000", alpha = 0.3 })
			helpers.assert_eq(groups, { "autocorrection" })
			helpers.assert_eq(shared.get_source_color("llm"), { hex = "#7a30b0", alpha = 0.8 })
			helpers.assert_eq(shared.get_source_color(nil, "half"), { hex = "#0055cc", alpha = 0.8 })
		end)
	end)

	helpers.it("answers no group colour when the catalogue cannot resolve", function()
		with_shared(nil, function(shared, _, _, config)
			config.resolve = function() return nil end
			helpers.assert_nil(shared.resolve_group_hex("autocorrection"))
			config.resolve = nil
			helpers.assert_nil(shared.resolve_group_hex("autocorrection"))
		end)
	end)

	helpers.it("reads the held source at the given time, else at the current one", function()
		with_shared(nil, function(shared)
			local stats = { source_holds = { { variant = "autocorrection", time = 4.5 } } }
			helpers.assert_eq(shared.get_active_source(stats, 1), "autocorrection")
			helpers.assert_eq(shared.get_active_source(stats, 1, 9), "none")
		end)
	end)

	helpers.it("reads the canon once", function()
		local reads = 0
		with_shared(function(path)
			reads = reads + 1
			local handle = assert(io.open(path, "r"))
			local text = handle:read("*a")
			handle:close()
			return text
		end, function(shared)
			helpers.assert_true(rawequal(shared.canon(), shared.canon()))
			helpers.assert_eq(reads, 1)
		end)
	end)

	helpers.it("says so and colours nothing when the canon cannot be read", function()
		with_shared(function() return nil end, function(shared, log)
			helpers.assert_nil(shared.canon())
			helpers.assert_nil(shared.get_source_color("llm"))
			helpers.assert_eq(#log, 2)
		end)
	end)
end)
