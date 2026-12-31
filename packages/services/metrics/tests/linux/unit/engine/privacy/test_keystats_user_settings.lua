--- tests/unit/metrics/engine/privacy/test_keystats_user_settings.lua

--- ==============================================================================
--- MODULE: Keystats User Settings (Linux)
--- DESCRIPTION:
--- The switches and lists the user sets on the statistics: what each one stops
--- recording, what the collector answers after a change, and that a change the
--- preferences refuse to keep changes nothing.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.keystats_world")
local Preferences = require("tests.support.metrics.preferences_fixture")

local APP = "editor"

--- The four filter and consent setters, with the state field each one owns.
local SETTERS = {
	{ "set_enabled", "enabled" },
	{ "set_private_filter_enabled", "private_filter_enabled" },
	{ "set_secure_filter_enabled", "secure_filter_enabled" },
	{ "set_system_auth_filter_enabled", "system_auth_filter_enabled" },
}

helpers.describe("keystats applies only what it could keep", function()
	World.it("changes no switch and no list when the preferences refuse the write", function(w)
		Preferences.with(function()
			for _, setter in ipairs(SETTERS) do
				helpers.assert_eq(w.kl[setter[1]](false), false, setter[1])
				helpers.assert_eq(w.kl.get_privacy_state()[setter[2]], true, setter[1] .. " changed nothing")
			end
			helpers.assert_eq(w.kl.set_disabled_apps({ "bank" }), false)
			helpers.assert_eq(w.kl.get_disabled_apps(), {})
			helpers.assert_eq(w.kl.is_app_excluded("bank"), false)
		end, { writes_fail = true })
	end)

	World.it("changes nothing while another settings change owns the preferences", function(w)
		local preferences = require("metrics.engine.preferences")
		local admit = preferences.admit
		preferences.admit = function() return false end
		local ok, failure = pcall(function()
			for _, setter in ipairs(SETTERS) do
				helpers.assert_eq(w.kl[setter[1]](false), false, setter[1])
				helpers.assert_eq(w.kl.get_privacy_state()[setter[2]], true, setter[1])
			end
			helpers.assert_eq(w.kl.set_disabled_apps({ "bank" }), false)
			helpers.assert_eq(w.kl.get_disabled_apps(), {})
			helpers.assert_eq(w.kl.migrate_stored_text(), false)
		end)
		preferences.admit = admit
		if not ok then error(failure, 0) end
	end)

	World.it("starts from the user's stored choices", function(w)
		Preferences.with(function()
			w.kl.init(require("tests.support.metrics.home_fixture").options())
			local state = w.kl.get_privacy_state()
			helpers.assert_eq(state.enabled, true)
			helpers.assert_eq(state.private_filter_enabled, false)
			helpers.assert_eq(state.secure_filter_enabled, false)
			helpers.assert_eq(state.system_auth_filter_enabled, false)
			helpers.assert_eq(w.kl.get_disabled_apps(), { "Bank" })
			helpers.assert_true(w.kl.is_app_excluded("bank"))
		end, { initial = { ["metrics.enabled"] = true, ["metrics.private_filter_enabled"] = false,
			["metrics.secure_filter_enabled"] = false, ["metrics.system_auth_filter_enabled"] = false,
			["metrics.disabled_apps"] = { "Bank" } } })
	end)

	World.it("takes only true for on, so no other value turns a switch on by accident", function(w)
		for _, setter in ipairs(SETTERS) do
			helpers.assert_eq(w.kl[setter[1]]("true"), true, setter[1])
			helpers.assert_eq(w.kl.get_privacy_state()[setter[2]], false, setter[1])
		end
	end)
end)

helpers.describe("keystats excluded applications", function()
	World.it("matches an excluded application whatever its letter case, and no other", function(w)
		helpers.assert_eq(w.kl.set_disabled_apps({ "Org.Bank.App" }), true)
		helpers.assert_true(w.kl.is_app_excluded("org.bank.app"))
		helpers.assert_true(w.kl.is_app_excluded("ORG.BANK.APP"))
		helpers.assert_true(w.kl.is_unrecorded_app("org.bank.app"))
		helpers.assert_eq(w.kl.is_app_excluded("org.bank"), false, "a part of the name is another application")
		helpers.assert_eq(w.kl.is_app_excluded(nil), false)
		helpers.assert_eq(w.kl.is_password_app("org.bank.app"), false, "excluded is not a password application")
	end)

	World.it("keeps its own copy of the list, in the user's order", function(w)
		local list = { "b", "a" }
		w.kl.set_disabled_apps(list)
		list[1] = "changed"
		local read = w.kl.get_disabled_apps()
		helpers.assert_eq(read, { "b", "a" })
		read[2] = "changed"
		helpers.assert_eq(w.kl.get_disabled_apps(), { "b", "a" })
		w.kl.set_disabled_apps({})
		helpers.assert_eq(w.kl.get_disabled_apps(), {})
		helpers.assert_eq(w.kl.is_app_excluded("a"), false)
	end)

	World.it("refuses a list holding anything but application names", function(w)
		w.kl.set_disabled_apps({ "bank" })
		for _, list in ipairs({ "bank", 4, { "" }, { "a", 4 } }) do
			helpers.assert_eq(w.kl.set_disabled_apps(list), false)
		end
		helpers.assert_eq(w.kl.get_disabled_apps(), { "bank" })
	end)

	World.it("writes nothing typed for an application excluded while it was in front", function(w)
		w.kl.observe_hold_focus("bank")
		w.kl.on_app_focus("bank", w.advance(100))
		w.kl.set_disabled_apps({ "bank" })
		w.kl.record_shortcut("bank", "caps_word")
		w.kl.record_suggestion("bank", "llm")
		w.kl.record_hotstring("bank", "a", "secret", w.advance(10), "personal")
		w.kl.record_llm_event("bank", "accepted", { prediction = "secret" })
		w.kl.record_synthetic_output("bank", "secret", "llm", w.advance(10))
		w.kl.record_clipboard_chord("bank", "copy", w.advance(10))
		w.advance(5000)
		w.kl.flush()
		helpers.assert_eq(#w.committed, 0)
		helpers.assert_nil(w.kl.hold_accounting_token(), "no key hold is measured there")
	end)
end)

helpers.describe("keystats password applications", function()
	World.it("recognizes the shared password managers and the system prompts", function(w)
		for _, app in ipairs({ "org.keepassxc.KeePassXC", "Bitwarden", "polkit-gnome-authentication-agent-1", "gpg-agent" }) do
			helpers.assert_true(w.kl.is_password_app(app), app)
		end
		helpers.assert_eq(w.kl.is_password_app("editor"), false)
		helpers.assert_eq(w.kl.is_password_app(nil), false)
		helpers.assert_eq(w.kl.is_password_app(12), false)
	end)

	World.it("lets each filter switch cover its own half", function(w)
		w.kl.set_secure_filter_enabled(false)
		helpers.assert_eq(w.kl.is_password_app("keepassxc"), false)
		helpers.assert_true(w.kl.is_password_app("sudo"))
		helpers.assert_true(w.kl.is_context_protected("keepassxc", "Vault"), "text automation stays off there")
		w.kl.set_secure_filter_enabled(true)
		w.kl.set_system_auth_filter_enabled(false)
		helpers.assert_true(w.kl.is_password_app("keepassxc"))
		helpers.assert_eq(w.kl.is_password_app("sudo"), false)
		helpers.assert_eq(w.kl.is_context_protected("sudo", "x"), false)
	end)

	World.it("protects a private window only while its filter is on", function(w)
		helpers.assert_true(w.kl.is_context_protected("firefox", "Page — Private Browsing"))
		helpers.assert_true(w.kl.is_private_window("Page — Private Browsing"))
		helpers.assert_eq(w.kl.is_private_window("Page"), false)
		helpers.assert_eq(w.kl.is_context_protected("firefox", "Page"), false)
		w.kl.set_private_filter_enabled(false)
		helpers.assert_eq(w.kl.is_context_protected("firefox", "Page — Private Browsing"), false)
	end)

	World.it("adds the applications given at start to the secure ones, once each start", function(w)
		local options = require("tests.support.metrics.home_fixture").options({ password_apps = { "MyVault" } })
		w.kl.init(options)
		w.kl.init(options)
		helpers.assert_true(w.kl.is_password_app("myvault-gui"))
		helpers.assert_true(w.kl.is_password_app("keepassxc"), "the shared list stays")
		w.kl.set_system_auth_filter_enabled(false)
		helpers.assert_true(w.kl.is_password_app("myvault"), "a custom one is a secure application")
		w.kl.set_secure_filter_enabled(false)
		helpers.assert_eq(w.kl.is_password_app("myvault"), false)
		w.kl.set_secure_filter_enabled(true)
		w.kl.init(require("tests.support.metrics.home_fixture").options({ password_apps = {} }))
		helpers.assert_eq(w.kl.is_password_app("myvault"), false, "a new start replaces the custom list")
	end)
end)

helpers.describe("keystats configuration snapshot and apply", function()
	World.it("captures the settings and restores them without writing them", function(w)
		w.kl.set_disabled_apps({ "bank" })
		local snapshot = w.kl.configuration_snapshot()
		helpers.assert_eq(snapshot, { enabled = true, private_filter_enabled = true, secure_filter_enabled = true,
			system_auth_filter_enabled = true, disabled_apps = { "bank" }, idle_minutes = 5, goal_minutes = 120 })
		local candidate = { enabled = false, private_filter_enabled = false, secure_filter_enabled = false,
			system_auth_filter_enabled = false, disabled_apps = { "Mail" }, idle_minutes = 0, goal_minutes = 45 }
		helpers.assert_eq(w.kl.apply_configuration(candidate), true)
		candidate.disabled_apps[1] = "changed"
		helpers.assert_eq(w.kl.configuration_snapshot(), { enabled = false, private_filter_enabled = false,
			secure_filter_enabled = false, system_auth_filter_enabled = false, disabled_apps = { "Mail" },
			idle_minutes = 0, goal_minutes = 45 })
		helpers.assert_true(w.kl.is_app_excluded("mail"))
		w.kl.on_keydown("z", w.advance(100), APP)
		helpers.assert_eq(w.kl.is_collecting(), false)
		helpers.assert_eq(w.kl.apply_configuration(snapshot), true)
		helpers.assert_eq(w.kl.configuration_snapshot(), snapshot)
		w.kl.flush()
		helpers.assert_eq(#w.raw("typing"), 0, "what was typed while off stays unrecorded")
	end)

	World.it("refuses a configuration with a missing or mistyped member, whole", function(w)
		local good = w.kl.configuration_snapshot()
		for _, key in ipairs({ "enabled", "private_filter_enabled", "secure_filter_enabled",
			"system_auth_filter_enabled", "disabled_apps" }) do
			local candidate = w.kl.configuration_snapshot()
			candidate[key] = "no"
			helpers.assert_eq(w.kl.apply_configuration(candidate), false, key)
		end
		local candidate = w.kl.configuration_snapshot()
		candidate.disabled_apps = { 4 }
		helpers.assert_eq(w.kl.apply_configuration(candidate), false)
		helpers.assert_eq(w.kl.apply_configuration(nil), false)
		helpers.assert_eq(w.kl.configuration_snapshot(), good)
	end)
end)
