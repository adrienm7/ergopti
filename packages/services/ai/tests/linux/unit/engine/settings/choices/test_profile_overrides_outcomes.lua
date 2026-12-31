--- tests/unit/ai/engine/settings/choices/test_profile_overrides_outcomes.lua

--- ==============================================================================
--- MODULE: LLM Profile Override Outcomes (Linux)
--- DESCRIPTION:
--- The per-application profile overrides and the configuration transaction ports
--- of the profile owner.
--- ==============================================================================

local helpers = require("tests.helpers")
local Port = require("tests.support.ai.profile_outcome_port")
local World = require("tests.support.ai.settings_outcome_world")
local Keys = require("settings._generated.keys").KEY
local Registry = require("ai.engine.settings.profile_registry_codec")
local Overrides = require("ai.engine.policy.app_profile_overrides")
local Codec = require("core.text.engine.toml_codec")

local ACTIVE = Keys.LLM_PROFILES_ACTIVE
local COUNT = Keys.LLM_PROFILES_NUM_PREDICTIONS
local AUTO = Keys.LLM_PROFILES_AUTO_PROFILE_FOR_MODEL
local USERS = Keys.LLM_USER_PROFILES
local APPS = Keys.LLM_APP_PROFILE_OVERRIDES
local user = Port.user
local registry = Port.registry
local ids = Port.ids
local admitted = Port.admitted
local refused = Port.refused

local it = World.cases(Port.NAME, Port.preferences)

local function stored(map) return { [APPS] = Overrides.encode(map), [USERS] = registry(user("user_a")) } end

helpers.describe("profile settings: per-application overrides", function()
	it("returns a detached copy read once", { stored = stored({ code = "raw" }) }, function(profiles, port)
		local copy = profiles.app_overrides()
		helpers.assert_eq(copy, { code = "raw" })
		copy.code = "changed"
		port.stored[APPS] = Overrides.encode({ code = "basic" })
		helpers.assert_eq(profiles.app_overrides(), { code = "raw" })
	end)

	it("resolves an application's profile and warns once for a missing one",
		{ stored = stored({ code = "user_a", kitty = "user_gone" }) }, function(profiles, _, world)
			helpers.assert_eq(profiles.resolve_for_app("Code").id, "user_a")
			helpers.assert_nil(profiles.resolve_for_app("firefox"))
			helpers.assert_eq(#world.warnings, 0)
			helpers.assert_nil(profiles.resolve_for_app("kitty"))
			helpers.assert_nil(profiles.resolve_for_app("kitty"))
			helpers.assert_eq(#world.warnings, 1)
			profiles._reset()
			profiles.resolve_for_app("kitty")
			helpers.assert_eq(#world.warnings, 2)
		end)

	for name, value in pairs({ ["damaged text"] = "damaged", ["a value that is not text"] = 5 }) do
		it("applies and writes nothing over " .. name, { stored = { [APPS] = value } }, function(profiles, port, world)
			helpers.assert_eq(profiles.app_overrides(), {})
			helpers.assert_eq(world.reports, { { APPS, "refused" } })
			helpers.assert_eq(world.errors[1][2], type(value) == "number" and ": the stored value is not a string" or "")
			helpers.assert_eq(profiles.set_app_override("code", "raw"), false)
			helpers.assert_eq(#port.batches, 0)
		end)
	end

	it("applies nothing when the llm section is not a table", {}, function(profiles, port, world)
		port.content = "llm = 5\n"
		helpers.assert_eq(type(Codec.decode(port.content).llm), "number", "fixture")
		helpers.assert_eq(profiles.app_overrides(), {})
		helpers.assert_eq(profiles.set_app_override("code", "raw"), false)
		helpers.assert_eq(world.reports[1], { APPS, "refused" })
	end)

	it("maps an application against the source it read and rereads it", { stored = stored({ code = "raw" }) },
		function(profiles, port)
			local read = port.source()
			helpers.assert_eq(profiles.set_app_override("Kitty", "user_a", admitted), true)
			local batch = port.batches[1]
			helpers.assert_eq(batch.source, read)
			helpers.assert_true(batch.admission == admitted)
			helpers.assert_eq(Overrides.decode(batch.values[APPS]), { code = "raw", kitty = "user_a" })
			helpers.assert_eq(profiles.app_overrides(), { code = "raw", kitty = "user_a" })
			helpers.assert_eq(profiles.set_app_override("vim", "raw"), true, "the new source is used")
		end)

	it("refuses an unknown profile, an unusable application and a lost admission", { stored = stored({}) },
		function(profiles, port)
			helpers.assert_eq(profiles.set_app_override("code", "gone"), false)
			helpers.assert_eq(profiles.set_app_override("", "raw"), false)
			helpers.assert_eq(profiles.set_app_override("code", "raw", refused), false)
			helpers.assert_eq(profiles.set_app_override("code", "raw", true), false)
			helpers.assert_eq(#port.batches, 0)
		end)

	it("refuses a map the codec cannot store", {}, function(profiles, port)
		local original = Overrides.encode
		Overrides.encode = function() return nil, "too large" end
		local ok, err = pcall(function() helpers.assert_eq(profiles.set_app_override("code", "raw"), false) end)
		Overrides.encode = original
		if not ok then error(err, 0) end
		helpers.assert_eq(#port.batches, 0)
	end)
end)

helpers.describe("profile settings: per-application overrides (2)", function()
	it("aborts a deletion whose remaining overrides cannot be stored",
		{ stored = stored({ code = "user_a" }) }, function(profiles, port)
			local original = Overrides.encode
			Overrides.encode = function() return nil, "too large" end
			local ok, err = pcall(function() helpers.assert_eq(profiles.delete_user_profile("user_a"), false) end)
			Overrides.encode = original
			if not ok then error(err, 0) end
			helpers.assert_eq(#port.batches, 0)
		end)

	it("rereads after a refused write", { stored = stored({ code = "raw" }) }, function(profiles, port)
		port.accept = false
		port.during_write = function() port.stored[APPS] = Overrides.encode({ code = "basic" }) end
		helpers.assert_eq(profiles.set_app_override("kitty", "raw"), false)
		helpers.assert_eq(profiles.app_overrides(), { code = "basic" })
	end)

	it("removes one override and nothing for an unmapped application", { stored = stored({ code = "raw", kitty = "basic" }) },
		function(profiles, port)
			helpers.assert_eq(profiles.clear_app_override("vim"), false)
			helpers.assert_eq(profiles.clear_app_override(""), false)
			helpers.assert_eq(#port.batches, 0)
			helpers.assert_eq(profiles.clear_app_override("Code", refused), false)
			helpers.assert_eq(profiles.clear_app_override("Code", admitted), true)
			helpers.assert_eq(Overrides.decode(port.batches[1].values[APPS]), { kitty = "basic" })
			helpers.assert_eq(profiles.app_overrides(), { kitty = "basic" })
		end)

	it("reports a refused removal", { stored = stored({ code = "raw" }) }, function(profiles, port)
		port.accept = false
		helpers.assert_eq(profiles.clear_app_override("code"), false)
	end)
end)

helpers.describe("profile settings: configuration ports", function()
	it("marks only what its readers accept", {}, function(profiles)
		local function marked(document)
			local out = {}
			profiles.mark_config_reads(document, function(key) out[key] = true end)
			return out
		end
		helpers.assert_eq(marked({ [USERS] = registry(user("user_a")), [APPS] = Overrides.encode({ a = "raw" }),
			[ACTIVE] = "raw", [COUNT] = 2, [AUTO] = true }),
			{ [USERS] = true, [APPS] = true, [ACTIVE] = true, [COUNT] = true, [AUTO] = true })
		helpers.assert_eq(marked({ [USERS] = "[{}]", [APPS] = "damaged", [ACTIVE] = "gone", [COUNT] = 0 }), {})
	end)

	it("reloads the registry and every value", { stored = { [USERS] = registry(user("user_a")), [ACTIVE] = "user_a" } },
		function(profiles, port)
			helpers.assert_eq(profiles.get("active"), "user_a")
			port.stored = { [USERS] = registry(user("user_b")), [ACTIVE] = "user_b" }
			helpers.assert_eq(profiles.reload_configuration(), true)
			helpers.assert_eq(profiles.get("active"), "user_b")
		end)

	it("refuses a reload without a shipped value", { manifest = { default_for = function(key)
		if key == USERS or key == APPS then return "" end
		error("no default")
	end } }, function(profiles)
		helpers.assert_eq(profiles.reload_configuration(), false)
	end)

	it("restores the captured registry, values and overrides", { stored = {
		[USERS] = registry(user("user_a"), user("user_x", { extra = 1 })), [COUNT] = 2,
		[APPS] = Overrides.encode({ code = "raw" }),
	} }, function(profiles, port)
		profiles.list_user(); profiles.get("num_predictions"); profiles.app_overrides()
		local read = port.source()
		local snapshot = profiles.configuration_snapshot()
		port.stored = {}
		profiles.reload_configuration()
		profiles.app_overrides()
		helpers.assert_eq(profiles.restore_configuration(snapshot), true)
		helpers.assert_eq(ids(profiles.list_user()), { "user_a" })
		helpers.assert_eq(profiles.get("num_predictions"), 2)
		helpers.assert_eq(profiles.app_overrides(), { code = "raw" })
		port.accept = false
		profiles.set_app_override("kitty", "raw")
		helpers.assert_eq(port.batches[1].source, read, "the captured override source returns too")
		profiles.restore_configuration(snapshot)
		profiles.save_user_profile(user("user_b"))
		helpers.assert_eq(port.batches[2].source, read)
		helpers.assert_eq(#Registry.decode(port.batches[2].values[USERS]), 3, "unreadable entries return too")
	end)

	it("restores a refused registry and refused overrides", { stored = { [USERS] = "[{}]", [APPS] = "damaged" } },
		function(profiles, port)
			profiles.list_user(); profiles.app_overrides()
			local snapshot = profiles.configuration_snapshot()
			profiles._reset()
			helpers.assert_eq(profiles.restore_configuration(snapshot), true)
			helpers.assert_eq(profiles.save_user_profile(user("user_a")), false)
			helpers.assert_eq(profiles.set_app_override("code", "raw"), false)
			helpers.assert_eq(#port.batches, 0)
		end)

	it("forgets registry, overrides and cached values on reset", { stored = {
		[USERS] = registry(user("user_a")), [APPS] = Overrides.encode({ code = "raw" }), [COUNT] = 2,
	} }, function(profiles, port)
		profiles.list_user(); profiles.app_overrides(); profiles.get("num_predictions")
		port.stored = {}
		profiles._reset()
		helpers.assert_eq(profiles.list_user(), {})
		helpers.assert_eq(profiles.app_overrides(), {})
		helpers.assert_eq(profiles.get("num_predictions"), 3)
	end)
end)
