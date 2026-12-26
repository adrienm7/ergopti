--- tests/unit/metrics/engine/privacy/test_context_policy.lua

--- ==============================================================================
--- MODULE: Which Contexts May Be Recorded (macOS)
--- DESCRIPTION:
--- Pins the privacy verdict for a context: each filter refuses on its own and
--- only while it is on, excluded applications are matched by bundle or path,
--- and a stale foreground is never recorded.
--- ==============================================================================

local helpers = require("tests.helpers")
local Context = require("metrics.engine.privacy.context")

--- A recordable context with every filter on.
local function state(changes)
	local result = { private_filter_enabled = true, secure_field_filter_enabled = true,
		system_auth_filter_enabled = true, is_private_window = false, is_secure_field = false,
		active_app_bundle = "com.example.notes", active_app_path = "/Applications/Notes.app" }
	for key, value in pairs(changes or {}) do result[key] = value end
	return result
end

helpers.describe("the recording verdict", function()
	local cases = {
		{ "an ordinary context", {}, true },
		{ "a context whose refresh is pending", { foreground_refresh_pending = true }, false },
		{ "a private window", { is_private_window = true }, false },
		{ "a private window with its filter off", { is_private_window = true, private_filter_enabled = false }, true },
		{ "a password field", { is_secure_field = true }, false },
		{ "a password field with its filter off", { is_secure_field = true, secure_field_filter_enabled = false }, true },
		{ "the system password prompt", { active_app_bundle = "com.apple.SecurityAgent" }, false },
		{ "the system unlock prompt", { active_app_bundle = "com.apple.CoreAuthUI" }, false },
		{ "a password prompt with its filter off",
			{ active_app_bundle = "com.apple.SecurityAgent", system_auth_filter_enabled = false }, true },
		{ "an empty exclusion list", { disabled_apps = {} }, true },
		{ "another excluded application",
			{ disabled_apps = { { bundleID = "com.example.other", appPath = "/Other.app" } } }, true },
		{ "an application excluded by bundle", { disabled_apps = { { bundleID = "com.example.notes" } } }, false },
		{ "an application excluded by path", { disabled_apps = { { appPath = "/Applications/Notes.app" } } }, false },
		{ "the second excluded application",
			{ disabled_apps = { { bundleID = "x" }, { bundleID = "com.example.notes" } } }, false },
	}
	for _, case in ipairs(cases) do
		helpers.it((case[3] and "records " or "refuses ") .. case[1], function()
			helpers.assert_eq(Context.allows_logging(state(case[2])), case[3])
		end)
	end

	helpers.it("never matches an identity the exclusion and the application both lack", function()
		local without_bundle = state({ disabled_apps = { { appPath = "/Other.app" } } })
		without_bundle.active_app_bundle = nil
		helpers.assert_eq(Context.allows_logging(without_bundle), true)
		local without_path = state({ disabled_apps = { { bundleID = "other" } } })
		without_path.active_app_path = nil
		helpers.assert_eq(Context.allows_logging(without_path), true)
		without_path.active_app_bundle = nil
		helpers.assert_eq(Context.allows_logging(without_path), true)
	end)
end)
