--- tests/unit/menu/ui/shortcuts_and_gestures/test_gestures_pause_gate.lua

--- ==============================================================================
--- MODULE: Regression — the gestures master toggle under a pause (F-MED-5, EDD-1)
--- DESCRIPTION:
--- F-MED-5: the toggle wrote the engine's feature flag with no pause guard, so a
--- swipe could fire while paused, or resume re-enabled gestures against the
--- user's intent. The first fix refused the switch while paused.
---
--- EDD-1 (maintainer decision 2026-11-12, a pause stops typing, not
--- configuration): the switch now records the choice while paused through
--- gestures.set_enabled_under_suspension(), never through enable_all() or
--- disable_all() (which act at once), and the runtime applies it on resume.
--- The switch is the command registered for the manifest's gestures_toggle row
--- (a row that opens a submenu is never clicked).
--- ==============================================================================

local helpers = require("tests.helpers")

local function with_toggle_fixture(previous, options, body)
	options = options or {}
	local names = {
		"gestures.engine", "menu.ui.builder.utils", "core.ui.engine.dialog_util",
		"core.i18n.engine.i18n", "menu.engine.manifest_menu", "shortcuts.ui.action_picker",
		"shortcuts.ui.menu.utils", "core.logger.engine.logger", "gestures.ui.menu.gestures",
	}
	local saved = {}
	for _, name in ipairs(names) do
		saved[name] = package.loaded[name]
		package.loaded[name] = nil
	end

	local runtime = {
		enabled = previous,
		calls = {},
		saves = 0,
		notifications = 0,
		updates = 0,
	}
	local function lifecycle(name, desired)
		runtime.calls[#runtime.calls + 1] = name
		local index = #runtime.calls
		local mode = index == 1 and options.apply_mode or options.rollback_mode
		mode = mode or "true"
		-- The hostile apply mutates before refusing. A hostile inverse deliberately
		-- leaves that mutation owned so the test observes retained rollback debt.
		if index == 1 or mode == "true" then runtime.enabled = desired end
		if mode == "false" then return false end
		if mode == "nil" then return nil end
		if mode == "throw" then error("synthetic gesture lifecycle refusal") end
		return true
	end
	package.loaded["gestures.engine"] = {
		DEFAULT_STATE = { gestures = false },
		enable_all = function() return lifecycle("enable", true) end,
		disable_all = function() return lifecycle("disable", false) end,
		is_suspended = function() return options.suspended == true end,
		set_enabled_under_suspension = function(desired)
			return lifecycle(desired and "record_on" or "record_off", desired)
		end,
	}
	package.loaded["menu.ui.builder.utils"] = {}
	package.loaded["core.ui.engine.dialog_util"] = {
		block_alert = function() return "button.activate" end,
	}
	package.loaded["core.i18n.engine.i18n"] = { get = function(key) return key end, section = function(key) return key end }
	-- The switch is the command registered for the manifest's gestures_toggle
	-- row, captured where the menu hands it to the renderer.
	local render_ctx = nil
	package.loaded["menu.engine.manifest_menu"] = { group_receiver = require("tests.support.declared_menu_parent_fixture").new().group_receiver, build = function(_, _, _, _, ctx)
		render_ctx = ctx
		return {}
	end }
	package.loaded["shortcuts.ui.action_picker"] = {}
	package.loaded["shortcuts.ui.menu.utils"] = {}
	package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()

	local state = { gestures = previous }
	local MenuGestures = require("gestures.ui.menu.gestures")
	local item = MenuGestures.build({
		gestures = package.loaded["gestures.engine"],
		state = state,
		paused = options.paused == true,
		save_prefs = function()
			runtime.saves = runtime.saves + 1
			if options.save_mode == "false" then return false end
			if options.save_mode == "nil" then return nil end
			if options.save_mode == "throw" then error("synthetic gesture save refusal") end
			return true
		end,
		notify_feature = function() runtime.notifications = runtime.notifications + 1 end,
		updateMenu = function() runtime.updates = runtime.updates + 1 end,
	})
	local switch = {
		parent = item,
		action = render_ctx and render_ctx.commands and render_ctx.commands["gestures_toggle"],
	}
	local ok, err = xpcall(function()
		helpers.assert_nil(item.action, "the Gestures parent opens a submenu and must carry no action")
		helpers.assert_type(switch.action, "function", "the gestures switch must be registered")
		body(switch, state, runtime)
	end, debug.traceback)
	for _, name in ipairs(names) do package.loaded[name] = saved[name] end
	if not ok then error(err, 0) end
end

helpers.describe("menu_gestures: master toggle under a pause (edd1-paused-writes)", function()
	for _, previous in ipairs({ false, true }) do
		helpers.it("records the switch while paused (gestures " .. tostring(previous) .. ")", function()
			with_toggle_fixture(previous, { paused = true, suspended = true }, function(switch, state, runtime)
				helpers.assert_eq(switch.action(), true, "the switch commits while paused")
				helpers.assert_eq(state.gestures, not previous, "the preference follows the click")
				helpers.assert_eq(runtime.calls, { previous and "record_off" or "record_on" },
					"only the suspension-safe recorder runs, never enable_all or disable_all")
				helpers.assert_eq(runtime.saves, 1, "the preference is persisted once")
				helpers.assert_eq(runtime.notifications, 1)
			end)
		end)

		helpers.it("takes the paused path from the engine's suspension too (gestures "
			.. tostring(previous) .. ")", function()
			with_toggle_fixture(previous, { paused = false, suspended = true }, function(switch, _, runtime)
				helpers.assert_eq(switch.action(), true)
				helpers.assert_eq(runtime.calls, { previous and "record_off" or "record_on" })
			end)
		end)

		for _, save_mode in ipairs({ "false", "nil", "throw" }) do
			helpers.it("restores the recorded posture when the paused save returns "
				.. save_mode .. " (gestures " .. tostring(previous) .. ")", function()
				with_toggle_fixture(previous, { paused = true, suspended = true, save_mode = save_mode },
					function(switch, state, runtime)
						helpers.assert_eq(switch.action(), false)
						helpers.assert_eq(state.gestures, previous)
						helpers.assert_eq(runtime.enabled, previous)
						helpers.assert_eq(runtime.calls, previous and { "record_off", "record_on" }
							or { "record_on", "record_off" })
						helpers.assert_eq(runtime.notifications, 0)
					end)
			end)
		end
	end

	-- A pause stops typing, not configuration (EDD-1, maintainer decision 2026-11-12).
	helpers.it("keeps the parent row reachable while paused (edd1-paused-writes)", function()
		with_toggle_fixture(true, { paused = true }, function(switch)
			helpers.assert_true(switch.parent.disabled ~= true, "the gestures row stays reachable while paused")
			helpers.assert_eq(switch.parent.checked, true, "and keep reporting the stored preference")
		end)
	end)
end)

helpers.describe("menu_gestures: master toggle publishes only exact lifecycle commits", function()
	for _, previous in ipairs({ false, true }) do
		local direction = previous and "disable" or "enable"
		for _, mode in ipairs({ "false", "nil", "throw" }) do
			helpers.it("rolls back a mutate-then-" .. mode .. " " .. direction, function()
				with_toggle_fixture(previous, { apply_mode = mode }, function(switch, state, runtime)
					helpers.assert_eq(switch.action(), false)
					helpers.assert_eq(state.gestures, previous)
					helpers.assert_eq(runtime.enabled, previous)
					helpers.assert_eq(runtime.calls,
						previous and { "disable", "enable" } or { "enable", "disable" })
					helpers.assert_eq(runtime.saves, 0)
					helpers.assert_eq(runtime.notifications, 0)
					helpers.assert_eq(runtime.updates, 0)
				end)
			end)
		end

		for _, inverse_mode in ipairs({ "false", "nil", "throw" }) do
			helpers.it("retains " .. direction .. " rollback debt on inverse "
				.. inverse_mode, function()
				with_toggle_fixture(previous, {
					apply_mode = "false", rollback_mode = inverse_mode,
				}, function(switch, state, runtime)
					helpers.assert_eq(switch.action(), false)
					helpers.assert_eq(state.gestures, previous)
					helpers.assert_eq(runtime.enabled, not previous,
						"an adverse inverse remains visible as runtime cleanup debt")
					helpers.assert_eq(#runtime.calls, 2)
					helpers.assert_eq(runtime.saves, 0)
					helpers.assert_eq(runtime.notifications, 0)
					helpers.assert_eq(runtime.updates, 0)
					helpers.assert_eq(switch.action(), false,
						"a retained rollback debt must block the next feature toggle")
					helpers.assert_eq(#runtime.calls, 3)
					helpers.assert_eq(runtime.calls[3], previous and "enable" or "disable",
						"the blocked retry must target only the exact prior posture")
					helpers.assert_eq(runtime.saves, 0)
				end)
			end)
		end

		for _, save_mode in ipairs({ "false", "nil", "throw" }) do
			helpers.it("rolls runtime back when gesture save returns " .. save_mode, function()
				with_toggle_fixture(previous, { save_mode = save_mode },
					function(switch, state, runtime)
						helpers.assert_eq(switch.action(), false)
						helpers.assert_eq(state.gestures, previous)
						helpers.assert_eq(runtime.enabled, previous)
						helpers.assert_eq(runtime.saves, 1)
						helpers.assert_eq(runtime.notifications, 0)
						helpers.assert_eq(runtime.updates, 0)
					end)
			end)

			for _, inverse_mode in ipairs({ "false", "nil", "throw" }) do
				helpers.it("retains exact debt when gesture save " .. save_mode
					.. " and inverse " .. inverse_mode, function()
					with_toggle_fixture(previous, {
						apply_mode = "true", rollback_mode = inverse_mode,
						save_mode = save_mode,
					}, function(switch, state, runtime)
						helpers.assert_eq(switch.action(), false)
						helpers.assert_eq(state.gestures, previous)
						helpers.assert_eq(runtime.enabled, not previous)
						helpers.assert_eq(runtime.saves, 1)
						helpers.assert_eq(runtime.notifications, 0)
						helpers.assert_eq(runtime.updates, 0)
						helpers.assert_eq(switch.action(), false)
						helpers.assert_eq(#runtime.calls, 3,
							"the next click retries only retained preference rollback debt")
						helpers.assert_eq(runtime.saves, 1,
							"debt settlement may not repeat the failed preference write")
					end)
				end)
			end
		end
	end
end)
