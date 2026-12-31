--- tests/unit/menu/ui/metrics_and_about/test_metrics_lifecycle_commit.lua

--- ==============================================================================
--- MODULE: Metrics menu lifecycle commitment
--- DESCRIPTION:
--- Drives the real top-level Metrics action with a keystats whose strict start
--- returns false. The click must compensate the already-persisted ON preference,
--- keep WPM producers stopped, and repaint an unchecked menu. A toggle whose
--- hardware UUID read is still pending starts the engine only once it settles.
--- ==============================================================================

local helpers = require("tests.helpers")

local function load_menu(start_result, prepare_start)
	local ctx = { saves = 0, updates = 0, menubar_starts = 0, widget_starts = 0, alerts = {},
		starts = 0 }
	local hs_stub = require("tests.stubs.hs")
	hs_stub.__reset()
	_G.hs = hs_stub
	package.loaded["hs"] = hs_stub
	package.loaded["hs.fs"] = hs_stub.fs

	local defaults = {
		keystats_enabled = false, keystats_disabled_apps = {},
		keystats_menubar_wpm = true, keystats_menubar_colors = false,
		keystats_float_wpm = true, keystats_float_graph = false,
		keystats_float_colors = false, keystats_private_filter_enabled = true,
		keystats_secure_filter_enabled = true, keystats_system_auth_filter_enabled = true,
	}
	package.loaded["metrics.engine"] = setmetatable({
		DEFAULT_STATE = defaults,
		start = function() ctx.starts = ctx.starts + 1; return start_result end,
		prepare_start = prepare_start,
		set_options = function() return true end,
		set_disabled_apps = function() end,
	}, { __index = function() return function() end end })
	package.loaded["apps.engine.picker"] = { build_menu = function() return {} end }
	package.loaded["core.ui.engine.dialog_util"] = {
		block_alert = function(_, body) ctx.alerts[#ctx.alerts + 1] = body; return "button.activate" end,
	}
	package.loaded["core.i18n.engine.i18n"] = nil
	local renderer_i18n = require("core.i18n.engine.i18n")
	package.loaded["core.i18n.engine.i18n"] = { get = function(key) return key end }
	-- The switch is the command registered for the manifest's metrics_toggle
	-- row, captured where the menu hands it to the renderer.
	local renderer = assert(require("menu.engine.renderer").new({
		platform = "hs",
		manifest_path = function()
			return helpers.driver_root() .. "../common/menu/_generated/menu_manifest.json"
		end,
		json_decode = require("core.fs.adapters.json_codec").decode,
		i18n = renderer_i18n,
		logger = helpers.make_logger_stub(),
	}))
	local capture = function(_, _, _, _, render_ctx)
			ctx.commands = render_ctx.commands
			ctx.getters = render_ctx.state_getters
			return {}
		end
	renderer.build = capture
	package.loaded["menu.engine.manifest_menu"] = renderer
	package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
	package.loaded["metrics.ui.wpm.menubar"] = {
		start = function() ctx.menubar_starts = ctx.menubar_starts + 1; return true end,
		stop = function() end, set_use_source_colors = function() end,
	}
	package.loaded["metrics.ui.wpm.widget"] = {
		start = function() ctx.widget_starts = ctx.widget_starts + 1; return true end,
		stop = function() end, set_use_source_colors = function() end,
	}
	package.loaded["metrics.ui.menu.metrics"] = nil
	local MenuMetrics = require("metrics.ui.menu.metrics")

	ctx.state = {}
	for key, value in pairs(defaults) do ctx.state[key] = value end
	ctx.item = MenuMetrics.build({
		state = ctx.state,
		save_prefs = function() ctx.saves = ctx.saves + 1; return true end,
		updateMenu = function() ctx.updates = ctx.updates + 1 end,
		script_control = { is_paused = function() return false end },
	})
	helpers.assert_nil(ctx.item.action, "the Metrics parent opens a submenu and must carry no action")
	ctx.toggle = ctx.commands and ctx.commands["metrics_toggle"]
	helpers.assert_type(ctx.toggle, "function")
	return ctx
end

helpers.describe("menu_metrics: strict keystats lifecycle reaches the checkmark", function()
	helpers.it("compensates a rejected activation before reporting Metrics enabled", function()
		local ctx = load_menu(false)
		local result = ctx.toggle()

		helpers.assert_eq(false, result,
			"the click must report that runtime activation did not commit")
		helpers.assert_eq(false, ctx.state.keystats_enabled,
			"the rendered and persisted switch must roll back to disabled")
		helpers.assert_eq(2, ctx.saves,
			"the initial ON publication needs one compensating OFF publication")
		helpers.assert_eq(1, ctx.updates,
			"the menu must repaint the compensating unchecked state")
		helpers.assert_eq(0, ctx.menubar_starts,
			"WPM menubar cannot start when the keystats security watcher failed")
		helpers.assert_eq(0, ctx.widget_starts,
			"WPM widget cannot start when the keystats security watcher failed")
	end)
end)

helpers.describe("menu_metrics: the toggle reads the hardware UUID off the main thread", function()
	local function pending_prepare()
		local probe = { calls = 0 }
		probe.prepare = function(on_ready)
			probe.calls = probe.calls + 1
			probe.resume = on_ready
			return false
		end
		return probe
	end

	helpers.it("starts the engine only once the pending read settles", function()
		local probe = pending_prepare()
		local ctx = load_menu(true, probe.prepare)
		helpers.assert_true(ctx.toggle(), "the ON preference is committed while the read runs")
		helpers.assert_eq(probe.calls, 1)
		helpers.assert_eq(ctx.starts, 0, "a start now would read the UUID synchronously on the run loop")
		helpers.assert_true(ctx.state.keystats_enabled)
		helpers.assert_eq(ctx.menubar_starts, 0)
		probe.resume()
		helpers.assert_eq(ctx.starts, 1)
		helpers.assert_eq(ctx.menubar_starts, 1)
		helpers.assert_eq(ctx.widget_starts, 1)
		probe.resume()
		helpers.assert_eq(ctx.starts, 1, "a repeated settle cannot start the engine twice")
	end)

	helpers.it("compensates a deferred refusal like a synchronous one", function()
		local probe = pending_prepare()
		local ctx = load_menu(false, probe.prepare)
		helpers.assert_true(ctx.toggle())
		probe.resume()
		helpers.assert_eq(ctx.starts, 1)
		helpers.assert_eq(ctx.state.keystats_enabled, false)
		helpers.assert_eq(ctx.saves, 2)
		helpers.assert_eq(ctx.menubar_starts, 0)
	end)

	helpers.it("never starts when Metrics was switched off before the read settled", function()
		local probe = pending_prepare()
		local ctx = load_menu(true, probe.prepare)
		helpers.assert_true(ctx.toggle())
		ctx.toggle()
		helpers.assert_eq(ctx.state.keystats_enabled, false)
		probe.resume()
		helpers.assert_eq(ctx.starts, 0)
	end)

	helpers.it("starts at once when the value is already known", function()
		local ctx = load_menu(true, function() return true end)
		helpers.assert_true(ctx.toggle())
		helpers.assert_eq(ctx.starts, 1)
	end)
end)
