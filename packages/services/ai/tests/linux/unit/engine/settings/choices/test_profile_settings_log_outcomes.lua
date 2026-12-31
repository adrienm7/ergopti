--- tests/unit/ai/engine/settings/choices/test_profile_settings_log_outcomes.lua

--- ==============================================================================
--- MODULE: LLM Profile Settings, What A Choice Says (Linux)
--- DESCRIPTION:
--- Every kept, refused or unreadable profile, override and preset is named in the
--- log with its cause, so that a prompt the user wrote never vanishes in silence.
--- ==============================================================================

local helpers = require("tests.helpers")
local Port = require("tests.support.ai.profile_outcome_port")
local World = require("tests.support.ai.settings_outcome_world")
local Tagged = require("tests.support.ai.local_server_tagged_log")
local Keys = require("settings._generated.keys").KEY
local Overrides = require("ai.engine.policy.app_profile_overrides")

local NAME = Port.NAME
local COUNT, AUTO = Keys.LLM_PROFILES_NUM_PREDICTIONS, Keys.LLM_PROFILES_AUTO_PROFILE_FOR_MODEL
local USERS, APPS = Keys.LLM_USER_PROFILES, Keys.LLM_APP_PROFILE_OVERRIDES
local user, registry = Port.user, Port.registry

local it = World.cases(NAME, Port.preferences)

--- Registers a call whose answer and complete log, as { level, text }, are given.
local function says(name, options, call, answer, expected)
	it(name, options, function(_, port)
		local profiles, lines = Tagged.reload(NAME)
		helpers.assert_eq(call(profiles, port), answer)
		local wanted = {}
		for index, line in ipairs(expected) do wanted[index] = { level = line[1], tag = NAME, text = line[2] } end
		helpers.assert_eq(lines, wanted)
	end)
end

local function one_user() return { stored = { [USERS] = registry(user("user_a")) } } end
local function refuse(port) port.accept = false end

helpers.describe("profile settings log: values", function()
	says("names a kept value", {}, function(profiles) return profiles.set("num_predictions", 4) end, true,
		{ { "info", "num_predictions: 4." } })

	says("names an invalid value", {}, function(profiles) return profiles.set("num_predictions", 11) end, false,
		{ { "error", "Refused invalid profile setting num_predictions=11." } })

	says("names a value the storage did not keep", {}, function(profiles, port)
		refuse(port)
		return profiles.set("num_predictions", 4)
	end, false, { { "error", "Profile setting 'num_predictions' could not be persisted; live state is unchanged." } })

	says("says a manual choice was not kept", { stored = { [AUTO] = true } }, function(profiles, port)
		refuse(port)
		return profiles.set("active", "raw", "x:0.5b")
	end, false, { { "error", "Manual profile selection could not be persisted atomically." } })

	says("names an unknown setting", {}, function(profiles) return profiles.get("nope") end, nil,
		{ { "error", "Unknown profile setting 'nope'." } })

	says("names the setting without a default", { manifest = { default_for = function() return {} end } },
		function(profiles) return profiles.get("num_predictions") end, nil,
		{ { "error", "Manifest default for '" .. COUNT .. "' is unavailable or has the wrong type." } })
end)

helpers.describe("profile settings log: user profiles", function()
	local KEPT = "Stored user profile at index %d is outdated (%s); it is kept but not offered."

	says("names each stored profile it does not offer, and why", { stored = { [USERS] = registry(
		user("user_a", { extra = 1 }), user("user_b"), user("user_b")) } },
		function(profiles) return #profiles.list_user() end, 1, {
			{ "warn", KEPT:format(1, "a field this build does not read, or one it needs is missing") },
			{ "warn", KEPT:format(3, "its id is already taken") },
		})

	it("says that a stored profile now has a built-in's id", one_user(), function()
		local selector = require("ai.engine.settings.profile_selector")
		local load = selector.load_built_in_profiles
		selector.load_built_in_profiles = function() return { user("user_a") } end
		local ok, err = pcall(function()
			local profiles, lines = Tagged.reload(NAME)
			helpers.assert_eq(profiles.list_user(), {})
			helpers.assert_eq(lines, { { level = "warn", tag = NAME,
				text = KEPT:format(1, "its id is now a built-in profile's") } })
		end)
		selector.load_built_in_profiles = load
		if not ok then error(err, 0) end
	end)

	says("tells a created profile from an updated one", one_user(), function(profiles)
		return profiles.save_user_profile(user("user_b")) and profiles.save_user_profile(user("user_a"))
	end, true, { { "info", "User profile 'user_b' created." }, { "info", "User profile 'user_a' updated." } })

	says("says a candidate is invalid", {}, function(profiles) return profiles.save_user_profile(user("mine")) end,
		false, { { "error", "Refused invalid user-profile candidate." } })

	says("names a profile that changed under its editor", one_user(), function(profiles)
		return profiles.save_user_profile(user("user_b"), false, true)
	end, false, { { "error", "User profile 'user_b' changed identity before persistence." } })

	says("names a profile the storage did not keep", {}, function(profiles, port)
		refuse(port)
		return profiles.save_user_profile(user("user_b"))
	end, false, { { "error", "User profile 'user_b' could not be persisted; live registry is unchanged." } })

	says("names a deleted profile", one_user(), function(profiles) return profiles.delete_user_profile("user_a") end,
		true, { { "info", "User profile 'user_a' deleted." } })

	says("names a profile the storage did not delete", one_user(), function(profiles, port)
		refuse(port)
		return profiles.delete_user_profile("user_a")
	end, false, { { "error", "User profile 'user_a' could not be deleted; live registry is unchanged." } })

	says("says the file changed before a deletion", one_user(), function(profiles, port)
		profiles.list_user()
		port.revision = port.revision + 1
		return profiles.delete_user_profile("user_a")
	end, false, { { "error", "Application profile overrides changed before profile deletion; retry required." } })

	local OLDER = " refused: config.toml llm.user_profiles holds an older build's profile registry this build "
		.. "cannot read, and writing would erase it; remove it with the config cleanup first."
	says("says what an older registry prevents", { stored = { [USERS] = "[{}]" } }, function(profiles)
		return profiles.save_user_profile(user("user_a")) or profiles.delete_user_profile("user_a")
	end, false, { { "error", "Saving user profile 'user_a'" .. OLDER },
		{ "error", "Deleting user profile 'user_a'" .. OLDER } })
end)

helpers.describe("profile settings log: per-application overrides", function()
	local BLOCKED = "Application profile overrides refused: the stored value is unreadable and would be erased; "
		.. "remove it with the config cleanup first."

	says("counts the overrides in force, then says one is gone", { stored = { [APPS] = Overrides.encode({ code = "raw" }) } },
		function(profiles) return profiles.set_app_override("kitty", "raw") and profiles.clear_app_override("code") end,
		true, { { "info", "Application profile override set (2 in force)." },
			{ "info", "Application profile override removed." } })

	says("says the profile is unknown", {}, function(profiles) return profiles.set_app_override("code", "gone") end,
		false, { { "error", "Refused an application override naming an unknown profile." } })

	says("says why an application is refused", {}, function(profiles) return profiles.set_app_override("", "raw") end,
		false, { { "error", "Refused an application override: the application identifier is empty or unusable." } })

	says("says an override was not kept", {}, function(profiles, port)
		refuse(port)
		return profiles.set_app_override("code", "raw")
	end, false, { { "error", "Application profile overrides could not be persisted; reload required." } })

	says("says the mapped profile is gone", { stored = { [APPS] = Overrides.encode({ code = "user_gone" }) } },
		function(profiles) return profiles.resolve_for_app("code") end, nil,
		{ { "warn", "A profile mapped to an application no longer exists; the menu's profile applies there." } })

	says("says a stored value of the wrong type blocks every write", { stored = { [APPS] = 5 } },
		function(profiles) return profiles.set_app_override("code", "raw") end, false, {
			{ "error", "Stored application profile overrides are unreadable (invalid: the stored value is not a string); "
				.. "none apply and none is written." },
			{ "error", BLOCKED },
		})

	it("says why the overrides cannot be stored", {}, function()
		local encode = Overrides.encode
		Overrides.encode = function() return nil, "too large" end
		local ok, err = pcall(function()
			local profiles, lines = Tagged.reload(NAME)
			helpers.assert_eq(profiles.set_app_override("code", "raw"), false)
			helpers.assert_eq(lines, { { level = "error", tag = NAME,
				text = "Application profile overrides are not storable: too large." } })
		end)
		Overrides.encode = encode
		if not ok then error(err, 0) end
	end)
end)
