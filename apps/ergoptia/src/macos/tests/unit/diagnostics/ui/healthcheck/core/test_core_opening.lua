--- tests/unit/diagnostics/ui/healthcheck/core/test_core_opening.lua

--- ==============================================================================
--- MODULE: Healthcheck Core Window Opening (macOS)
--- DESCRIPTION:
--- Opening the diagnostics window, its refusals, rollbacks and the windowless
--- delivery.
--- ==============================================================================

local helpers = require("tests.helpers")
local Contract = require("tests.support.diagnostics.healthcheck_core_contract")
local Fixture = require("tests.support.diagnostics.healthcheck_core_fixture")

local CORE = Contract.CORE
local with_core = Fixture.with_core
local logged = Fixture.logged
local has_log = Fixture.has_log
local native_count = Fixture.native_count

--- Asserts a refused opening: one error, a windowless delivery and no window.
local function refused(configure, message, deleted)
	with_core(function(core, w)
		configure(w)
		w.deliver_result = true
		local opts = {}
		helpers.assert_eq(core.show_window(opts), false)
		helpers.assert_nil(core.window())
		helpers.assert_eq(#w.delivered, 1)
		helpers.assert_true(w.delivered[1] == opts)
		helpers.assert_true(has_log(w, "error", message), "expected: " .. message)
		helpers.assert_eq(native_count(w, "delete"), deleted or 0)
		helpers.assert_nil(w.alert)
		if deleted then helpers.assert_eq(w.controller.released, 1) end
	end)
end





-- =====================================
-- =====================================
-- ======= 1/ The Window Opening =======
-- =====================================
-- =====================================

helpers.describe("healthcheck core: opening the window", function()
	helpers.it("builds, configures, shows and focuses one centred window", function()
		with_core(function(core, w)
			local state = {}
			helpers.assert_eq(core.show_window({ state = state }), true)
			local view = w.view
			helpers.assert_true(core.window() == view)
			helpers.assert_true(w.collected.features[1] == state)
			helpers.assert_eq(w.html_dir, "/shared/ui/healthcheck/")
			helpers.assert_eq(w.geometry_id, "healthcheck")
			helpers.assert_eq(view.frame, { x = 80, y = 60, w = 860, h = 720 })
			helpers.assert_eq(view.preferences, { developerExtrasEnabled = false })
			helpers.assert_eq(w.controller.name, "healthcheck")
			helpers.assert_true(view.controller == w.controller)
			helpers.assert_type(w.controller.callback, "function")
			helpers.assert_true(w.disarmed == view and w.bound == view and w.tracked == view)
			helpers.assert_true(w.chrome[1] == view)
			helpers.assert_eq(w.chrome[2], { style_masks = 1500 })
			helpers.assert_eq(w.native, {
				{ "allowNewWindows", false }, { "windowTitle", "title(tr:menu.debug.healthcheck)" },
				{ "allowTextEntry", true }, { "allowGestures", false }, { "html", "<page>" }, { "show" },
			})
			helpers.assert_eq(logged(w, "warn"), { "shadow() failed: no shadow." })
			helpers.assert_true(has_log(w, "success", "Diagnostics window opened."))
			helpers.assert_eq(logged(w, "start")[1], "Opening the diagnostics window…")
			helpers.assert_eq(logged(w, "error"), {})
			helpers.assert_true(w.focused[1] == view)
			helpers.assert_eq(w.focused[2], true)
			helpers.assert_eq(w.focused[3].is_current(), true)
			helpers.assert_nil(w.delivered)
			local applied = false
			for _, event in ipairs(w.events) do applied = applied or event == "level-applied" end
			helpers.assert_true(applied, "a later chrome step still runs")
		end)
	end)

	helpers.it("uses the default masks and the default screen when the natives give none", function()
		for _, mode in ipairs({ "nil", "throw", "frameless" }) do
			with_core(function(core, w)
				for key in pairs(w.masks) do w.masks[key] = nil end
				w.screen = mode
				helpers.assert_eq(core.show_window(), true)
				helpers.assert_eq(w.chrome[2], { style_masks = 15 })
				helpers.assert_eq(w.view.frame, { x = 290, y = 90, w = 860, h = 720 })
			end)
		end
	end)
end)

helpers.describe("healthcheck core: refused openings", function()
	helpers.it("delivers without a window when a step before the window fails", function()
		refused(function(w) w.build_error = true end, "The diagnostics page could not be built: no template.")
		refused(function(w) w.built = false end, "The diagnostics page could not be built: false.")
		refused(function(w) w.geometry = nil end,
			"No geometry for 'healthcheck' in apps.manifest.json — cannot open the window.")
		for _, mode in ipairs({ "nil", "throw" }) do
			refused(function(w) w.controller_mode = mode end, "The diagnostics message handler could not be created: ")
			refused(function(w) w.webview_mode = mode end, "hs.webview.new() failed: ")
		end
		refused(function(w) w.clock_error = true end, "The diagnostics could not be collected: no date.")
	end)

	helpers.it("refuses a collection that is not a snapshot", function()
		with_core(function(core, w)
			core.run = function() return "nothing" end
			helpers.assert_eq(core.show_window(), false)
			helpers.assert_eq(#w.views, 0)
			helpers.assert_true(has_log(w, "error", "The diagnostics could not be collected: nothing."))
			helpers.assert_eq(#w.delivered, 1)
		end)
	end)

	helpers.it("rolls the window back when the native policy or an owner is refused", function()
		refused(function(w) w.policy = "unacknowledged" end, "native child-window policy was not acknowledged", 1)
		refused(function(w) w.policy = "stuck" end, "native child windows remain enabled", 1)
		refused(function(w) w.disarm_error = true end, "The diagnostics native window policy was refused: ", 1)
		refused(function(w) w.callback_error = true end, "The diagnostics message handler was refused: callback refused.", 1)
		refused(function(w) w.bind_error = true end, "The diagnostics close owner was refused: bind refused.", 1)
		for _, mode in ipairs({ "throw", "nil", "false" }) do
			refused(function(w) w.html_mode = mode end, "wv:html() failed: ", 1)
			refused(function(w) w.show_mode = mode end, "wv:show() failed — window will not appear: ", 1)
		end
	end)

	helpers.it("opens despite a refused navigation callback", function()
		with_core(function(core, w)
			w.navigation_error = true
			helpers.assert_eq(core.show_window(), true)
			helpers.assert_true(has_log(w, "warn", "navigationCallback() failed: navigation refused."))
		end)
	end)

	helpers.it("keeps the shown window when focus is refused, without delivering twice", function()
		for _, mode in ipairs({ false, "throw", "yes" }) do
			with_core(function(core, w)
				w.focus = mode
				helpers.assert_eq(core.show_window(), false)
				helpers.assert_true(core.window() == w.view)
				helpers.assert_nil(w.delivered)
				helpers.assert_true(has_log(w, "error",
					"Diagnostics window presentation was refused; the current report remains open."))
				helpers.assert_eq(logged(w, "success"), { "Diagnostics collected in 0.0 ms." })
			end)
		end
	end)

	helpers.it("delivers and opens nothing while a previous close still owes cleanup", function()
		with_core(function(core, w)
			w.cleanup_pending = true
			w.deliver_result = true
			helpers.assert_eq(core.show_window(), false)
			helpers.assert_eq(#w.views, 0)
			helpers.assert_eq(#w.delivered, 1)
			helpers.assert_eq(logged(w, "start"), {})
		end)
	end)
end)

helpers.describe("healthcheck core: superseding and replacing", function()
	helpers.it("stands down, without delivering, when a newer request or module supersedes it", function()
		with_core(function(core, w)
			local nested
			w.on_log = function(_, message)
				if message == "Opening the diagnostics window…" and nested == nil then
					nested = false
					nested = core.show_window()
				end
			end
			helpers.assert_eq(core.show_window(), false)
			helpers.assert_eq(nested, true)
			helpers.assert_eq(#w.views, 1, "only the newer request opens")
			helpers.assert_eq(native_count(w, "delete"), 0, "the newer window is left alone")
			helpers.assert_nil(w.delivered)
		end)
		with_core(function(core, w)
			core.show_window()
			w.on_log = function(_, message)
				if message == "Opening the diagnostics window…" then package.loaded[CORE] = {} end
			end
			helpers.assert_eq(core.show_window(), false)
			helpers.assert_eq(#w.views, 1)
			helpers.assert_eq(native_count(w, "delete"), 0, "a replaced module closes nothing")
			helpers.assert_nil(w.delivered)
		end)
		with_core(function(core, w)
			core.show_window()
			local first = w.view
			w.delete = function(view) setmetatable(view, nil); package.loaded[CORE] = {} end
			helpers.assert_eq(core.show_window(), false)
			helpers.assert_eq(#w.views, 1)
			helpers.assert_true(w.views[1] == first)
			helpers.assert_nil(w.delivered)
		end)
	end)

	helpers.it("replaces the open window", function()
		with_core(function(core, w)
			core.show_window()
			local first_controller = w.controller
			helpers.assert_eq(core.show_window(), true)
			helpers.assert_eq(#w.views, 2)
			helpers.assert_true(core.window() == w.views[2])
			helpers.assert_eq(native_count(w, "delete"), 1)
			helpers.assert_eq(first_controller.released, 1)
			helpers.assert_true(has_log(w, "debug", "Closing existing healthcheck window before reopening."))
		end)
	end)

	helpers.it("keeps the open window when its deletion is refused", function()
		with_core(function(core, w)
			core.show_window()
			local first = w.view
			w.delete = function() return false end
			helpers.assert_eq(core.show_window(), false)
			helpers.assert_eq(#w.views, 1)
			helpers.assert_true(core.window() == first)
			helpers.assert_nil(w.delivered)
			helpers.assert_eq(w.controller.released, 0)
			helpers.assert_true(has_log(w, "error", "Healthcheck reopen did not commit; exact WebView retained: false."))
		end)
	end)
end)

helpers.describe("healthcheck core: delivering without a window", function()
	helpers.it("delivers the report, else alerts, else logs", function()
		with_core(function(core, w)
			w.webview_mode = "nil"
			w.deliver_result = "truthy-is-not-true"
			local opts = { state = {} }
			helpers.assert_eq(core.show_window(opts), false)
			helpers.assert_eq(w.alert, { "healthcheck",
				"dialog.window_unavailable.body|tr:menu.debug.healthcheck|/logs/alert.log", opts })
		end)
		with_core(function(core, w)
			w.webview_mode = "nil"
			w.deliver_error = true
			w.alert_error = true
			helpers.assert_eq(core.show_window("not a table"), false)
			helpers.assert_eq(w.delivered[1], {})
			helpers.assert_true(has_log(w, "error",
				"The diagnostics report could not be delivered without its window: disk gone"))
			helpers.assert_eq(w.alert[1], "healthcheck")
			helpers.assert_true(has_log(w, "error", "The diagnostics window failure could not be shown: no alert"))
		end)
		with_core(function(core, w)
			w.webview_mode = "nil"
			package.loaded["diagnostics.ui.healthcheck.report"] = nil
			local previous = package.preload["diagnostics.ui.healthcheck.report"]
			package.preload["diagnostics.ui.healthcheck.report"] = function() error("report broken", 0) end
			local ok, answer = pcall(core.show_window)
			package.preload["diagnostics.ui.healthcheck.report"] = previous
			helpers.assert_true(ok, tostring(answer))
			helpers.assert_eq(answer, false)
			helpers.assert_true(has_log(w, "error", "The diagnostics report module is unavailable: "))
		end)
	end)

	helpers.it("delivers the report when opening raises", function()
		with_core(function(core, w)
			w.geometry = setmetatable({}, { __index = function() error("geometry exploded", 0) end })
			w.deliver_result = true
			helpers.assert_eq(core.show_window(), false)
			helpers.assert_true(has_log(w, "error", "The diagnostics window raised while opening: geometry exploded"))
			helpers.assert_eq(#w.delivered, 1)
		end)
	end)
end)
