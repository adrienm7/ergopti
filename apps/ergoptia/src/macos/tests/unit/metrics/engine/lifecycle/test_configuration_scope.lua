--- tests/unit/metrics/engine/lifecycle/test_configuration_scope.lua

local helpers = require("tests.helpers")

local function fixture()
	local migrating, conversions = false, 0
	package.loaded["metrics.engine.privacy.text_cipher"] = {
		vault_state = function() return "absent" end,
		is_enabled = function() return false end,
		is_waiting = function() return false end,
		is_sealing = function() return false end,
		set_never_clear = function() end,
	}
	package.loaded["metrics.engine.privacy.text_migration"] = {
		is_running = function() return migrating end,
		start = function() conversions = conversions + 1 end,
	}
	package.loaded["metrics.adapters.kc_bridge"] = { init = function() return true end }
	local core = helpers.load_with_stubs("metrics.engine")
	return core, function() return conversions end, function(value) migrating = value end
end

helpers.describe("metrics scope native configuration", function()
	helpers.it("captures detached native values and changes future policy without converting existing records", function()
		local core, conversions = fixture()
		core.set_options({ float = true })
		local prior = conversions()
		core.set_disabled_apps({ { bundleID = "private.app" } })
		local snapshot = core.configuration_snapshot()
		helpers.assert_eq(snapshot.enabled, false)
		snapshot.disabled_apps[1].bundleID = "copy.only"
		helpers.assert_eq(core.configuration_snapshot().disabled_apps[1].bundleID, "private.app")
		local candidate = core.configuration_snapshot()
		candidate.options.float = false
		candidate.private_filter_enabled = false
		helpers.assert_eq(core.apply_configuration(candidate), true)
		helpers.assert_eq(core.configuration_snapshot().options.float, false)
		helpers.assert_eq(core.configuration_snapshot().private_filter_enabled, false)
		helpers.assert_eq(conversions(), prior, "scope cannot launch/resume historical conversion")
	end)
	helpers.it("refuses conversion races without publishing native preferences", function()
		local core, _, migration = fixture()
		local candidate = core.configuration_snapshot()
		candidate.options.float = false
		candidate.private_filter_enabled = false
		migration(true)
		helpers.assert_eq(core.apply_configuration(candidate), false)
		helpers.assert_eq(core.configuration_snapshot(), nil, "an active data conversion is outside scope admission")
		migration(false)
		helpers.assert_eq(core.configuration_snapshot().private_filter_enabled, true)
	end)
end)
