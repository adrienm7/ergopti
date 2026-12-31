--- tests/unit/ai/engine/settings/choices/test_profile_registry_outcomes.lua

--- ==============================================================================
--- MODULE: LLM User Profile Registry Outcomes (Linux)
--- DESCRIPTION:
--- What the user registry offers, keeps and refuses, and how a profile is saved
--- or deleted against the exact source it was read from.
--- ==============================================================================

local helpers = require("tests.helpers")
local Port = require("tests.support.ai.profile_outcome_port")
local World = require("tests.support.ai.settings_outcome_world")
local Keys = require("settings._generated.keys").KEY
local Registry = require("ai.engine.settings.profile_registry_codec")
local Overrides = require("ai.engine.policy.app_profile_overrides")
local Json = require("core.text.engine.json")
local I18n = require("core.i18n.engine.i18n")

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

local UNREADABLE = {
	["an unknown field"] = user("user_x", { extra = 1 }),
	["no id"] = { label = "L", system_single = "P", batch = false }, ["a foreign id"] = user("mine"), ["a bare prefix"] = user("user_"),
	["an id with spaces"] = user("user_a b"), ["no label"] = user("user_x", { label = "  " }),
	["a numeric label"] = user("user_x", { label = 3 }), ["no prompt"] = user("user_x", { system_single = " " }),
	["a numeric prompt"] = user("user_x", { system_single = 3 }), ["no batch flag"] = user("user_x", { batch = "no" }),
	["a numeric template"] = user("user_x", { system_multi_template = 3 }),
	["a numeric multi prompt"] = user("user_x", { system_multi = 3 }),
	["a numeric raw prompt"] = user("user_x", { raw_prompt = 3 }),
	["textual stops"] = user("user_x", { stop_sequences = "x" }),
	["object stops"] = user("user_x", { stop_sequences = { a = "x" } }),
	["null stops"] = user("user_x", { stop_sequences = Json.decode_lossless("[null]")[1] }),
	["an empty stop"] = user("user_x", { stop_sequences = Json.array({ "" }) }),
	["a numeric stop"] = user("user_x", { stop_sequences = Json.array({ 1 }) }),
}

helpers.describe("profile settings: the user registry", function()
	it("offers readable entries with their normalized shape", { stored = { [USERS] = registry(
		user(" user_a ", { label = " A ", system_single = " S ", raw_prompt = "R",
			stop_sequences = Json.array({ "x", "y" }), system_multi = "M" }),
		user("user_b", { batch = true })) } }, function(profiles)
		local list = profiles.list_user()
		helpers.assert_eq(list[1], { id = "user_a", label = "A", system_single = "S", system_multi = "M",
			system_multi_template = "", batch = false, raw_prompt = "R", stop_sequences = { "x", "y" } })
		helpers.assert_eq(list[2].system_multi, "")
		local template
		for _, built_in in ipairs(profiles.list_built_in()) do
			if built_in.batch then template = built_in.system_multi_template end
		end
		helpers.assert_eq(list[2].system_multi_template, template)
		helpers.assert_eq(list[2].batch, true)
	end)

	for name, entry in pairs(UNREADABLE) do
		it("keeps but does not offer an entry with " .. name,
			{ stored = { [USERS] = registry(entry, user("user_ok")), [AUTO] = false } },
			function(profiles, port, world)
				helpers.assert_eq(ids(profiles.list_user()), { "user_ok" })
				helpers.assert_eq(#world.warnings, 1)
				helpers.assert_eq(world.warnings[1][1], 1)
				helpers.assert_eq(profiles.save_user_profile(user("user_new")), true)
				local written = Registry.decode(port.stored[USERS])
				helpers.assert_eq(#written, 3)
				helpers.assert_eq(written[3], Registry.decode(registry(entry))[1])
			end)
	end

	it("names a taken or built-in id once per process", { stored = {
		[USERS] = registry(user("user_a"), user("user_a", { label = "second" })),
	} }, function(profiles, _, world)
		helpers.assert_eq(ids(profiles.list_user()), { "user_a" })
		helpers.assert_eq(profiles.list_user()[1].label, "L user_a")
		helpers.assert_eq(world.warnings[1][2], "its id is already taken")
		profiles.list_user(true)
		helpers.assert_eq(#world.warnings, 1)
		profiles._reset()
		profiles.list_user()
		helpers.assert_eq(#world.warnings, 2)
	end)

	it("hands out detached copies", { stored = { [USERS] = registry(
		user("user_a", { stop_sequences = Json.array({ "x" }) })) } }, function(profiles)
		local first = profiles.list_user()[1]
		first.label, first.stop_sequences[1] = "changed", "changed"
		local again = profiles.list_user()[1]
		helpers.assert_eq(again.label, "L user_a")
		helpers.assert_eq(again.stop_sequences, { "x" })
		helpers.assert_eq(Json.is_array(again.stop_sequences), true)
		local by_id = profiles.resolve_id("user_a")
		by_id.label = "changed"
		helpers.assert_eq(profiles.resolve_id("user_a").label, "L user_a")
		local built_in = profiles.list_built_in()
		built_in[1].id = "changed"
		helpers.assert_eq(profiles.list_built_in()[1].id, "raw")
		profiles.list()[1].id = "changed"
		helpers.assert_eq(profiles.list()[1].id, "raw")
	end)

	it("merges built-ins and user profiles and tells them apart", { stored = { [USERS] = registry(user("user_a")) } },
		function(profiles)
			local all, built = ids(profiles.list()), ids(profiles.list_built_in())
			helpers.assert_eq(#all, #built + 1)
			helpers.assert_eq(all[#all], "user_a")
			helpers.assert_eq(profiles.is_user_profile("user_a"), true)
			helpers.assert_eq(profiles.is_user_profile("basic"), false)
			helpers.assert_nil(profiles.resolve_id("gone"))
			helpers.assert_nil(profiles.resolve_id(""))
			helpers.assert_nil(profiles.resolve_id(3))
			helpers.assert_eq(profiles.resolve_id("basic").id, "basic")
		end)
end)

helpers.describe("profile settings: the user registry (2)", function()
	it("labels built-ins from the catalogue and users by their own text", { stored = {
		[USERS] = registry(user("user_a", { label = "{n} 100%" })), [COUNT] = 2,
	} }, function(profiles)
		local raw = I18n.get("llm.profile.batch_advanced.label")
		local function filled(count, plural)
			return (raw:gsub("{n}", tostring(count)):gsub("{s}", plural))
		end
		helpers.assert_eq(profiles.menu_label({ id = "batch_advanced" }, 1), filled(1, ""))
		helpers.assert_eq(profiles.menu_label({ id = "batch_advanced" }, 3), filled(3, "s"))
		helpers.assert_eq(profiles.menu_label(profiles.list_user()[1], 3), "{n} 100%")
		local choices = profiles.choices()
		helpers.assert_eq(#choices, #profiles.list())
		for index, profile in ipairs(profiles.list()) do helpers.assert_eq(choices[index].value, profile.id) end
		helpers.assert_eq(choices[4].label, filled(2, "s"))
		helpers.assert_eq(choices[#choices].label, "{n} 100%")
	end)

	it("allocates identities that are not taken", {}, function(profiles, port)
		local time = os.time
		os.time = function() return 100 end
		local ok, err = pcall(function()
			port.stored[USERS] = registry(user("user_100_2"))
			helpers.assert_eq(profiles.next_user_profile_id(), "user_100_1")
			helpers.assert_eq(profiles.next_user_profile_id(), "user_100_3")
			profiles._reset()
			helpers.assert_eq(profiles.next_user_profile_id(), "user_100_1")
		end)
		os.time = time
		if not ok then error(err, 0) end
	end)

	it("rereads the registry only when asked to refresh", { stored = { [USERS] = registry(user("user_a")) } },
		function(profiles, port)
			profiles.list_user()
			port.stored[USERS] = registry(user("user_b"))
			helpers.assert_eq(ids(profiles.list_user()), { "user_a" })
			helpers.assert_eq(ids(profiles.list_user(true)), { "user_b" })
		end)

	for name, value in pairs({ ["an unversioned text"] = "[{}]", ["a value that is not text"] = 5 }) do
		it("refuses every write over " .. name, { stored = { [USERS] = value } }, function(profiles, port, world)
			helpers.assert_eq(profiles.list_user(), {})
			helpers.assert_eq(world.reports, { { USERS, "refused" } })
			helpers.assert_eq(profiles.save_user_profile(user("user_a")), false)
			helpers.assert_eq(profiles.delete_user_profile("user_a"), false)
			helpers.assert_eq(#port.batches, 0)
		end)
	end

	it("refuses a source it cannot snapshot", {}, function(profiles, port)
		port.get_many = function() return {} end
		local ok, err = pcall(profiles.list_user)
		helpers.assert_eq(ok, false)
		helpers.assert_true(tostring(err):find("exact source snapshot", 1, true) ~= nil, tostring(err))
		ok, err = pcall(profiles.app_overrides)
		helpers.assert_eq(ok, false)
		helpers.assert_true(tostring(err):find("exact source snapshot", 1, true) ~= nil, tostring(err))
	end)
end)

helpers.describe("profile settings: saving and deleting", function()
	it("creates against the source it read, then rereads", { stored = { [USERS] = registry(user("user_a")) } },
		function(profiles, port)
			profiles.list_user()
			local read = port.source()
			helpers.assert_eq(profiles.save_user_profile(user("user_b"), false, false, admitted), true)
			local batch = port.batches[1]
			helpers.assert_eq(batch.source, read)
			helpers.assert_true(batch.admission == admitted)
			helpers.assert_eq(ids(Registry.decode(batch.values[USERS])), { "user_a", "user_b" })
			helpers.assert_nil(batch.values[ACTIVE])
			helpers.assert_eq(ids(profiles.list_user()), { "user_a", "user_b" })
			helpers.assert_eq(profiles.get("active"), "basic")
		end)

	it("edits in place and can activate the profile", { stored = {
		[USERS] = registry(user("user_a"), user("user_b")) } }, function(profiles, port)
		helpers.assert_eq(profiles.save_user_profile(user("user_a", { label = "new" }), true, true), true)
		local batch = port.batches[1]
		helpers.assert_eq(batch.values[ACTIVE], "user_a")
		helpers.assert_eq(batch.values[AUTO], false)
		helpers.assert_eq(ids(Registry.decode(batch.values[USERS])), { "user_a", "user_b" })
		helpers.assert_eq(profiles.list_user()[1].label, "new")
		port.stored = {}
		helpers.assert_eq(profiles.get("active"), "user_a")
		helpers.assert_eq(profiles.get("auto_profile_for_model"), false)
	end)

	it("refuses an identity that changed under the editor", { stored = { [USERS] = registry(user("user_a")) } },
		function(profiles, port)
			helpers.assert_eq(profiles.save_user_profile(user("user_a"), false, false), false)
			helpers.assert_eq(profiles.save_user_profile(user("user_b"), false, true), false)
			helpers.assert_eq(#port.batches, 0)
		end)

	it("refuses an invalid candidate, a lost admission and a missing writer", {}, function(profiles, port)
		helpers.assert_eq(profiles.save_user_profile(user("basic")), false)
		helpers.assert_eq(profiles.save_user_profile(user("user_a", { batch = 1 })), false)
		helpers.assert_eq(profiles.save_user_profile(user("user_a"), false, nil, refused), false)
		helpers.assert_eq(profiles.save_user_profile(user("user_a"), false, nil, true), false)
		helpers.assert_eq(#port.batches, 0)
		port.set_many = nil
		helpers.assert_eq(profiles.save_user_profile(user("user_a")), false)
	end)

	it("accepts a candidate whose stops are a plain list", {}, function(profiles, port)
		helpers.assert_eq(profiles.save_user_profile(user("user_a", { stop_sequences = { "x" } })), true)
		helpers.assert_eq(Registry.decode(port.stored[USERS])[1].stop_sequences, { "x" })
		helpers.assert_eq(profiles.save_user_profile(user("user_b", { stop_sequences = { nil, "x" } })), false)
	end)

	it("forgets what it read when the write is refused", { stored = { [USERS] = registry(user("user_a")), [COUNT] = 2 } },
		function(profiles, port)
			profiles.list_user(); profiles.get("num_predictions")
			port.accept = false
			port.stored = { [USERS] = registry(user("user_z")), [COUNT] = 7 }
			helpers.assert_eq(profiles.save_user_profile(user("user_b"), true), false)
			helpers.assert_eq(ids(profiles.list_user()), { "user_z" })
			helpers.assert_eq(profiles.get("num_predictions"), 7)
			helpers.assert_eq(profiles.get("active"), "basic")
		end)

	it("deletes the active profile and falls back to the basic one", { stored = {
		[USERS] = registry(user("user_a"), user("user_b")), [ACTIVE] = "user_a",
	} }, function(profiles, port)
		helpers.assert_eq(profiles.delete_user_profile("user_a", admitted), true)
		local batch = port.batches[1]
		helpers.assert_eq(ids(Registry.decode(batch.values[USERS])), { "user_b" })
		helpers.assert_eq(batch.values[ACTIVE], "basic")
		helpers.assert_nil(batch.values[APPS])
		helpers.assert_true(batch.admission == admitted)
		helpers.assert_true(batch.source ~= nil)
		port.stored = {}
		helpers.assert_eq(profiles.get("active"), "basic")
		helpers.assert_eq(ids(profiles.list_user()), {})
	end)
end)

helpers.describe("profile settings: saving and deleting (2)", function()
	it("keeps another active profile and drops the mappings to the deleted one", { stored = {
		[USERS] = registry(user("user_a"), user("user_b")), [ACTIVE] = "user_b",
		[APPS] = Overrides.encode({ code = "user_a", kitty = "user_b" }),
	} }, function(profiles, port)
		helpers.assert_eq(profiles.delete_user_profile("user_a"), true)
		helpers.assert_nil(port.batches[1].values[ACTIVE])
		helpers.assert_eq(Overrides.decode(port.batches[1].values[APPS]), { kitty = "user_b" })
		helpers.assert_eq(profiles.get("active"), "user_b")
	end)

	it("leaves unreadable overrides alone while deleting", { stored = {
		[USERS] = registry(user("user_a")), [APPS] = "damaged",
	} }, function(profiles, port)
		helpers.assert_eq(profiles.delete_user_profile("user_a"), true)
		helpers.assert_nil(port.batches[1].values[APPS])
	end)

	it("refuses a deletion when the file changed between the two reads", {
		stored = { [USERS] = registry(user("user_a")), [COUNT] = 2 } }, function(profiles, port)
		profiles.list_user()
		profiles.get("num_predictions")
		port.revision, port.stored[COUNT] = 2, 7
		helpers.assert_eq(profiles.delete_user_profile("user_a"), false)
		helpers.assert_eq(#port.batches, 0)
		helpers.assert_eq(profiles.get("num_predictions"), 7)
		helpers.assert_eq(profiles.delete_user_profile("user_a"), true)
	end)

	it("refuses an unknown profile, a lost admission and a missing writer",
		{ stored = { [USERS] = registry(user("user_a")) } }, function(profiles, port)
			for _, value in ipairs({ "user_z", "", 3 }) do helpers.assert_eq(profiles.delete_user_profile(value), false) end
			helpers.assert_eq(profiles.delete_user_profile("user_a", refused), false)
			helpers.assert_eq(profiles.delete_user_profile("user_a", true), false)
			helpers.assert_eq(#port.batches, 0)
			port.set_many = nil
			helpers.assert_eq(profiles.delete_user_profile("user_a"), false)
		end)

	it("forgets what it read when the deletion is refused", { stored = { [USERS] = registry(user("user_a")) } },
		function(profiles, port)
			port.accept = false
			port.during_write = function() port.stored[USERS] = registry(user("user_a"), user("user_c")) end
			helpers.assert_eq(profiles.delete_user_profile("user_a"), false)
			helpers.assert_eq(ids(profiles.list_user()), { "user_a", "user_c" })
		end)
end)
