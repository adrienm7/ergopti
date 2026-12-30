--- tests/unit/metrics/engine/capture_engine/test_policy_refusals_named.lua

--- ==============================================================================
--- MODULE: Capture Policy Refusals and Their Names
--- DESCRIPTION:
--- Without these, a filter that could not be applied fails without saying which
--- one, a refused subscriber keeps a live hold on the policy, or the log states
--- the opposite of the filter the user just chose.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.metrics.engine.capture_engine.world")

local CLOCK = "shortcuts.adapters.physical_observation_clock"
local LETTER_A = 0

--- A complete plan that keeps every filter on.
local function plan()
	return { options = {}, disabled_apps = {}, private_filter_enabled = true,
		secure_field_filter_enabled = true, system_auth_filter_enabled = true }
end

--- The message of a call that must fail.
local function failure_of(call, ...)
	local ok, failure = pcall(call, ...)
	helpers.assert_eq(ok, false)
	return tostring(failure)
end

local function assert_names(failure, fragment)
	helpers.assert_true(failure:find(fragment, 1, true) ~= nil, failure)
end

--- Runs a scenario over a clock that always moves forward.
local function with_clock(scenario)
	helpers.with_stub_scope({ CLOCK }, function()
		local at = 0
		package.loaded[CLOCK] = { now = function() at = at + 1; return at end }
		scenario()
	end)
end

--- Leaves a hold no exclusion can settle, in a context that is about to be excluded.
local function block_settlement(w)
	w.state.active_app_bundle = "com.example.vault"
	w.state.modifier_down_at = { [LETTER_A] = 5 }
end

helpers.describe("capture policy: refused plans", function()
	World.it("names the filter a plan leaves out", function(w)
		for _, key in ipairs({ "private_filter_enabled", "secure_field_filter_enabled", "system_auth_filter_enabled" }) do
			local config = plan()
			config[key] = "yes"
			assert_names(failure_of(w.engine.apply_configuration, config), "invalid metrics filter: " .. key)
		end
	end)

	World.it("names the change whose held modifiers could not be settled", function(w)
		local excluded = plan()
		excluded.disabled_apps = { { bundleID = "com.example.vault" } }
		local private, secure = function() w.state.is_private_window = true end, function() w.state.is_secure_field = true end
		local cases = {
			{ "Configuration modifier settlement remains pending",
				function() return w.engine.apply_configuration, excluded end },
			{ "Disabled apps modifier settlement remains pending",
				function() return w.engine.set_disabled_apps, excluded.disabled_apps end },
			{ "Private filter modifier settlement remains pending",
				function() private(); return w.engine.set_private_filter_enabled, true end },
			{ "Secure filter modifier settlement remains pending",
				function() secure(); return w.engine.set_secure_field_filter_enabled, true end },
			{ "System auth filter modifier settlement remains pending",
				function() secure(); return w.engine.set_system_auth_filter_enabled, true end },
		}
		for _, case in ipairs(cases) do
			block_settlement(w)
			assert_names(failure_of(case[2]()), case[1])
			helpers.assert_eq(w.engine.may_persist(), false, case[1])
			w.state.modifier_down_at, w.state.is_private_window, w.state.is_secure_field = {}, false, false
			w.engine.set_disabled_apps({})
			w.engine.set_system_auth_filter_enabled(true)
			helpers.assert_eq(w.engine.may_persist(), true, case[1])
		end
	end)

	World.it("says on or off as the user chose, and how many applications are excluded", function(w)
		local lines = {}
		package.loaded["core.logger.engine.logger"].debug = function(_, message, ...)
			lines[#lines + 1] = string.format(message, ...)
		end
		w.engine.set_disabled_apps({ { bundleID = "one" }, { bundleID = "two" } })
		for _, value in ipairs({ true, false }) do
			w.engine.set_private_filter_enabled(value)
			w.engine.set_system_auth_filter_enabled(value)
		end
		helpers.assert_eq(lines, { "Disabled apps updated (2 entry(ies)).", "Private window filter: on.",
			"System auth filter: on.", "Private window filter: off.", "System auth filter: off." })
	end)
end)

helpers.describe("capture policy: refused subscribers", function()
	World.it("names a budget that is no whole number of receipts", function(w)
		for _, budget in ipairs({ 0, -1, 1.5, 32.0, "8" }) do
			assert_names(failure_of(w.engine.bind_physical_configuration_observer, {}, budget,
				function() return true end, function() end), "Invalid physical observation budget")
		end
	end)

	World.it("refuses an unreadable list of excluded applications before it installs anyone", function(w)
		with_clock(function()
			w.engine.set_disabled_apps({ { bundleID = 42 } })
			local calls = 0
			local function receive() calls = calls + 1; return true end
			assert_names(failure_of(w.engine.bind_physical_configuration_observer, {}, 8, receive, receive),
				"Invalid physical application selector: bundleID")
			helpers.assert_eq(calls, 0)
			w.engine.set_disabled_apps({})
			helpers.assert_eq(w.engine.bind_physical_configuration_observer({}, 8, receive, receive), true)
		end)
	end)

	World.it("lets go of a subscriber that refused its first receipt", function(w)
		with_clock(function()
			local owner, token = {}, nil
			local bound, reason, scope = w.engine.bind_physical_configuration_observer(owner, 8,
				function(_, identity) token = identity; return false end, function() end)
			helpers.assert_eq({ bound, reason }, { false, "Physical configuration subscriber refused observation" })
			helpers.assert_eq({ scope.current(owner, token), scope.retired(owner, token) }, { false, true })
			helpers.assert_eq(w.engine.unbind_physical_configuration_observer(owner, token), false)
		end)
	end)
end)

helpers.describe("capture policy: subscribers that leave during a change", function()
	local SETTERS = { "set_private_filter_enabled", "set_secure_field_filter_enabled", "set_system_auth_filter_enabled" }

	World.it("are let go only once the setter has returned", function(w)
		with_clock(function()
			for _, name in ipairs(SETTERS) do
				local owner, receipts, scope, retired_inside = {}, 0, nil, nil
				local _, token
				_, token, scope = w.engine.bind_physical_configuration_observer(owner, 8, function(_, identity)
					receipts = receipts + 1
					if receipts == 2 then scope.detach(owner, identity) end
					return true
				end, function() end)
				package.loaded["core.logger.engine.logger"].debug = function()
					retired_inside = scope.retired(owner, token) end
				w.engine[name](true)
				helpers.assert_eq({ receipts, retired_inside, scope.retired(owner, token) }, { 2, false, true }, name)
			end
		end)
	end)

	World.it("are let go only once the whole plan is applied", function(w)
		local MIGRATION = "metrics.engine.privacy.text_migration"
		with_clock(function()
			helpers.with_stub_scope({ MIGRATION }, function()
				local owner, retired_inside = {}, nil
				local _, token, scope = w.engine.bind_physical_configuration_observer(owner, 8,
					function() return true end, function() end)
				package.loaded[MIGRATION] = { is_running = function()
					w.engine.unbind_physical_configuration_observer(owner, token)
					retired_inside = scope.retired(owner, token)
					return false
				end }
				helpers.assert_eq(w.engine.apply_configuration(plan()), true)
				helpers.assert_eq({ retired_inside, scope.retired(owner, token) }, { false, true })
			end)
		end)
	end)
end)
