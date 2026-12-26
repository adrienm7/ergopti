--- tests/unit/metrics/engine/capture_engine/test_configuration_policy.lua

--- ==============================================================================
--- MODULE: Capture Policy Configuration Tests
--- DESCRIPTION:
--- A captured or planned configuration restores exactly what is excluded from
--- capture, detached from the caller, and the pause closes the app interval.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.metrics.engine.capture_engine.world")

--- A complete configuration plan.
local function plan()
	return { options = { encrypt = false }, disabled_apps = { { bundleID = "com.example.vault" } },
		private_filter_enabled = false, secure_field_filter_enabled = false,
		system_auth_filter_enabled = false }
end

helpers.describe("capture policy: configuration", function()
	World.it("applies every filter and reports them back, detached", function(w)
		local config = plan()
		helpers.assert_eq(w.engine.apply_configuration(config), true)
		config.disabled_apps[1].bundleID = "changed"
		local snapshot = w.engine.configuration_snapshot()
		local expected = plan()
		expected.enabled = true
		helpers.assert_eq(snapshot, expected)
		snapshot.disabled_apps[1].bundleID = "changed"
		w.state.active_app_bundle = "com.example.vault"
		w.type("a")
		helpers.assert_eq(w.stored(), {}, "the excluded app stays excluded")
		w.state.active_app_bundle = "com.example.other"
		w.state.is_private_window, w.state.is_secure_field = true, true
		w.type("b")
		helpers.assert_eq(w.stored(), { "b" }, "the two filters are off")
	end)

	World.it("refuses a plan missing a filter or a table, changing nothing", function(w)
		for _, key in ipairs({ "options", "disabled_apps", "private_filter_enabled",
			"secure_field_filter_enabled", "system_auth_filter_enabled" }) do
			local config = plan()
			config[key] = nil
			helpers.assert_eq(pcall(w.engine.apply_configuration, config), false, key)
		end
		w.state.is_secure_field = true
		helpers.assert_eq(w.engine.may_persist(), false)
	end)

	World.it("waits for a running historical conversion", function(w)
		local real = package.loaded["metrics.engine.privacy.text_migration"]
		package.loaded["metrics.engine.privacy.text_migration"] = { is_running = function() return true end }
		local applied = w.engine.apply_configuration(plan())
		local snapshot = w.engine.configuration_snapshot()
		package.loaded["metrics.engine.privacy.text_migration"] = real
		helpers.assert_eq({ applied, snapshot }, { false })
		w.state.is_secure_field = true
		helpers.assert_eq(w.engine.may_persist(), false)
	end)

	World.it("treats a disabled-app list of the wrong type as empty", function(w)
		w.engine.set_disabled_apps({ { bundleID = "com.example.vault" } })
		w.engine.set_disabled_apps(nil)
		w.state.active_app_bundle = "com.example.vault"
		w.type("a")
		helpers.assert_eq(w.stored(), { "a" })
	end)

	World.it("closes the foreground interval at pause, whatever the close answers", function(w)
		local tracker = package.loaded["metrics.engine.context_tracker"]
		local closed = 0
		tracker.close_active_app = function() closed = closed + 1; error("refused") end
		helpers.assert_eq(w.engine.close_app_interval_for_pause(), true)
		helpers.assert_eq(closed, 1)
		tracker.close_active_app = nil
		helpers.assert_eq(w.engine.close_app_interval_for_pause(), true)
	end)
end)
