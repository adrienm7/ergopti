--- tests/unit/ai/engine/settings/choices/test_profile_refresh_outcomes.lua

--- ==============================================================================
--- MODULE: LLM Profile Refresh Outcomes (Linux)
--- DESCRIPTION:
--- What the profile owner forgets and what it keeps across refreshes, writes and
--- reloads, and the narrow candidate shapes its registry refuses.
--- ==============================================================================

local helpers = require("tests.helpers")
local Port = require("tests.support.ai.profile_outcome_port")
local World = require("tests.support.ai.settings_outcome_world")
local Keys = require("settings._generated.keys").KEY
local Overrides = require("ai.engine.policy.app_profile_overrides")
local Json = require("core.text.engine.json")

local COUNT = Keys.LLM_PROFILES_NUM_PREDICTIONS
local USERS, APPS = Keys.LLM_USER_PROFILES, Keys.LLM_APP_PROFILE_OVERRIDES
local user, registry, ids = Port.user, Port.registry, Port.ids

local it = World.cases(Port.NAME, Port.preferences)

local function filled()
	return { [USERS] = registry(user("user_a")), [APPS] = Overrides.encode({ code = "raw" }), [COUNT] = 2 }
end

helpers.describe("profile settings: what a refresh forgets", function()
	it("rereads the overrides but keeps the scalar values", { stored = filled() }, function(profiles, port)
		profiles.app_overrides(); profiles.get("num_predictions")
		port.stored[APPS], port.stored[COUNT] = Overrides.encode({ code = "basic" }), 7
		profiles.list_user(true)
		helpers.assert_eq(profiles.app_overrides(), { code = "basic" })
		helpers.assert_eq(profiles.get("num_predictions"), 2)
	end)

	it("accepts overrides again once a damaged value was removed", { stored = { [APPS] = "damaged" } },
		function(profiles, port)
			profiles.app_overrides()
			port.stored[APPS] = nil
			profiles.list_user(true)
			helpers.assert_eq(profiles.set_app_override("code", "raw"), true)
		end)

	it("accepts overrides again after a reset", { stored = filled() }, function(profiles)
		profiles._reset()
		helpers.assert_eq(profiles.set_app_override("vim", "raw"), true)
	end)

	for name, write in pairs({
		["a saved profile"] = function(profiles) return profiles.save_user_profile(user("user_b")) end,
		["a deleted profile"] = function(profiles) return profiles.delete_user_profile("user_a") end,
	}) do
		it("keeps the scalar values across " .. name, { stored = filled() }, function(profiles, port)
			profiles.get("num_predictions")
			port.during_write = function() port.stored[COUNT] = 7 end
			helpers.assert_eq(write(profiles), true)
			helpers.assert_eq(profiles.get("num_predictions"), 2)
		end)
	end

	it("forgets the scalar values after a refused deletion", { stored = filled() }, function(profiles, port)
		profiles.get("num_predictions")
		port.accept = false
		port.during_write = function() port.stored[COUNT] = 7 end
		helpers.assert_eq(profiles.delete_user_profile("user_a"), false)
		helpers.assert_eq(profiles.get("num_predictions"), 7)
	end)

	it("reads the registry during a reload, not later", { stored = filled() }, function(profiles, port)
		helpers.assert_eq(profiles.reload_configuration(), true)
		port.stored[USERS] = registry(user("user_z"))
		helpers.assert_eq(ids(profiles.list_user()), { "user_a" })
	end)

	it("resolves the shipped values again after a reset", { manifest = (function()
		local manifest = { value = 3 }
		manifest.default_for = function() return manifest.value end
		return manifest
	end)() }, function(profiles)
		helpers.assert_eq(profiles.get("num_predictions"), 3)
		require("menu.engine.manifest_reader").value = 4
		profiles._reset()
		helpers.assert_eq(profiles.get("num_predictions"), 4)
	end)
end)

helpers.describe("profile settings: the atomic manual choice", function()
	it("writes nothing for a profile that does not exist", {}, function(profiles, port)
		helpers.assert_eq(profiles.set("active", "gone", "x:0.5b"), false)
		helpers.assert_eq(#port.batches + #port.writes, 0)
	end)

	it("publishes the choice it wrote", {}, function(profiles, port)
		helpers.assert_eq(profiles.set("active", "raw", "x:0.5b"), true)
		port.stored = {}
		helpers.assert_eq(profiles.get("active"), "raw")
	end)
end)

helpers.describe("profile settings: narrow refusals", function()
	local STOPS = {
		["a text"] = "x",
		["the JSON null token"] = Json.decode_lossless("[null]")[1],
		["a named key"] = { "a", x = "b" },
		["a fractional key"] = { "a", [1.5] = "b" },
		["a zero key"] = { "a", [0] = "b" },
		["a key past a hole"] = { "a", [5] = "b" },
	}
	for name, stops in pairs(STOPS) do
		it("saves no profile whose stops are " .. name, {}, function(profiles, port)
			helpers.assert_eq(profiles.save_user_profile(user("user_a", { stop_sequences = stops })), false)
			helpers.assert_eq(#port.batches, 0)
		end)
	end

	for name, entry in pairs({
		["is not a record"] = 5,
		["holds false as its multi prompt"] = user("user_x", { system_multi = false }),
		["holds an object as its stops"] = user("user_x", { stop_sequences = Json.decode_lossless("{}") }),
	}) do
		it("does not offer a stored entry that " .. name, { stored = { [USERS] = registry(entry, user("user_ok")) } },
			function(profiles)
				helpers.assert_eq(ids(profiles.list_user()), { "user_ok" })
			end)
	end

	it("warns again when another profile turns out unreadable at the same place",
		{ stored = { [USERS] = registry(user("user_a", { extra = 1 })) } }, function(profiles, port, world)
			profiles.list_user()
			port.stored[USERS] = registry(user("user_b", { extra = 1 }))
			profiles.list_user(true)
			helpers.assert_eq(#world.warnings, 2)
		end)

	it("says that both a save and a deletion were refused over an older registry", { stored = { [USERS] = "[{}]" } },
		function(profiles, _, world)
			profiles.save_user_profile(user("user_a"))
			profiles.delete_user_profile("user_a")
			helpers.assert_eq(#world.errors, 2)
			helpers.assert_eq(world.errors[2][1], "Deleting user profile 'user_a'")
		end)

	it("names a wrong-typed override value as invalid", { stored = { [APPS] = 5 } }, function(profiles, _, world)
		profiles.app_overrides()
		helpers.assert_eq(world.errors[1][1], "invalid")
	end)

	it("fills a placeholder that opens a translated label", {}, function(profiles)
		local previous = package.loaded["core.i18n.engine.i18n"]
		package.loaded["core.i18n.engine.i18n"] = { get = function() return "{n} prediction{s}" end }
		local ok, label = pcall(profiles.menu_label, { id = "batch_advanced" }, 2)
		package.loaded["core.i18n.engine.i18n"] = previous
		helpers.assert_true(ok, tostring(label))
		helpers.assert_eq(label, "2 predictions")
	end)
end)
