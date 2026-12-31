--- tests/unit/ai/engine/settings/choices/test_profile_settings_edges_outcomes.lua

--- ==============================================================================
--- MODULE: LLM Profile Settings, Edges Of The Registry (Linux)
--- DESCRIPTION:
--- What the profile owner does when its catalogue, its storage or a snapshot is
--- not quite what it expects: nothing is written twice, nothing is written over a
--- file that changed, and an empty identity never opens the registry.
--- ==============================================================================

local helpers = require("tests.helpers")
local Port = require("tests.support.ai.profile_outcome_port")
local World = require("tests.support.ai.settings_outcome_world")
local Keys = require("settings._generated.keys").KEY
local Registry = require("ai.engine.settings.profile_registry_codec")
local Overrides = require("ai.engine.policy.app_profile_overrides")

local PREFERENCES = "ai.engine.preferences"
local USERS, APPS, AUTO = Keys.LLM_USER_PROFILES, Keys.LLM_APP_PROFILE_OVERRIDES,
	Keys.LLM_PROFILES_AUTO_PROFILE_FOR_MODEL
local DAMAGED = "v1:not base64 at all"
local user, registry, ids = Port.user, Port.registry, Port.ids

local it = World.cases(Port.NAME, Port.preferences)

--- Runs a body with one field of a module replaced.
local function replaced(module_name, field, value, body)
	local owner = require(module_name)
	local previous = owner[field]
	owner[field] = value
	local ok, err = pcall(body, previous)
	owner[field] = previous
	if not ok then error(err, 0) end
end

local SELECTOR, READER = "ai.engine.settings.profile_selector", "core.fs.engine.regular_file_reader"

helpers.describe("profile settings: the built-in catalogue", function()
	it("is read once, and again after a reset", {}, function(profiles)
		local reads, load = 0, require(SELECTOR).load_built_in_profiles
		replaced(SELECTOR, "load_built_in_profiles", function() reads = reads + 1; return load() end, function()
			profiles.list_built_in(); profiles.list_built_in()
			helpers.assert_eq(reads, 1)
			profiles._reset()
			profiles.list_built_in()
			helpers.assert_eq(reads, 2)
		end)
	end)

	it("gives a batch profile the first usable batch template", {}, function(profiles)
		replaced(SELECTOR, "load_built_in_profiles", function()
			return { user("one", { system_multi_template = "not a batch" }),
				user("two", { batch = true, system_multi_template = "" }),
				user("three", { batch = true, system_multi_template = "usable" }) }
		end, function()
			helpers.assert_eq(profiles.save_user_profile(user("user_a", { batch = true })), true)
			helpers.assert_eq(profiles.list_user()[1].system_multi_template, "usable")
		end)
	end)

	it("saves no batch profile when it has no batch template to give", {}, function(profiles, port)
		replaced(SELECTOR, "load_built_in_profiles", function() return { user("one") } end, function()
			helpers.assert_eq(profiles.save_user_profile(user("user_a", { batch = true })), false)
			helpers.assert_eq(#port.batches, 0)
		end)
	end)

	it("reads the model catalogue again after a reset", {}, function(profiles)
		local opened = 0
		profiles._reset()
		replaced(READER, "open_source", nil, function(open)
			require(READER).open_source = function(...) opened = opened + 1; return open(...) end
			profiles.effective_profile("x:0.5b")
			local first = opened
			helpers.assert_true(first > 0, "fixture: the model catalogue is read")
			profiles.effective_profile("x:0.5b")
			helpers.assert_eq(opened, first)
			profiles._reset()
			profiles.effective_profile("x:0.5b")
			helpers.assert_eq(opened, 2 * first)
		end)
	end)
end)

helpers.describe("profile settings: unreadable entries", function()
	it("are written back once after a snapshot taken before the first read",
		{ stored = { [USERS] = registry(user("user_x", { extra = 1 })) } }, function(profiles, port)
			local snapshot = profiles.configuration_snapshot()
			profiles.list_user()
			profiles.restore_configuration(snapshot)
			helpers.assert_eq(profiles.save_user_profile(user("user_a")), true)
			helpers.assert_eq(ids(Registry.decode(port.stored[USERS])), { "user_a", "user_x" })
		end)

	it("are each named when their place and identity read alike", {}, function(profiles, port, world)
		local entries = { user("1a") }
		for index = 2, 10 do entries[index] = user("user_" .. index) end
		entries[11] = user("a")
		port.stored[USERS] = Registry.encode(entries)
		helpers.assert_eq(#profiles.list_user(), 9)
		helpers.assert_eq({ world.warnings[1][1], world.warnings[2][1] }, { 1, 11 })
	end)
end)

helpers.describe("profile settings: a damaged registry", function()
	it("is not opened for an identity that names nothing", { stored = { [USERS] = DAMAGED } },
		function(profiles, port)
			helpers.assert_eq(pcall(profiles.list_user), false, "fixture: reading it raises")
			for _, id in ipairs({ "", 3 }) do
				helpers.assert_eq(profiles.set_app_override("code", id), false)
				helpers.assert_nil(profiles.resolve_id(id))
				helpers.assert_eq(profiles.delete_user_profile(id), false)
			end
			helpers.assert_eq(#port.batches, 0)
		end)

	it("stops a reload even when a preset has no shipped value", { stored = { [USERS] = DAMAGED },
		manifest = { default_for = function(key)
			if key == USERS or key == APPS then return "" end
			error("no default")
		end } }, function(profiles)
		local ok, reason = pcall(profiles.reload_configuration)
		helpers.assert_eq(ok, false)
		helpers.assert_contains(tostring(reason), "base64")
	end)
end)

helpers.describe("profile settings: application overrides read from an odd source", function()
	it("are empty and can be written when the reader has no value for them", {}, function(profiles, port, world)
		port.get_many = function() return {}, port.source() end
		helpers.assert_eq(profiles.app_overrides(), {})
		helpers.assert_eq(#world.reports, 0, "nothing stored is not a damaged entry")
		port.get_many = Port.preferences(port.stored).get_many
		profiles.list_user()
		helpers.assert_eq(profiles.set_app_override("code", "raw"), true)
	end)

	it("are empty when the text of the file cannot be parsed", {}, function(profiles, port)
		port.content = "[llm\n"
		helpers.assert_nil(require("core.text.engine.toml_codec").decode(port.content), "fixture")
		helpers.assert_eq(profiles.app_overrides(), {})
	end)
end)

helpers.describe("profile settings: writes that meet a change", function()
	it("does not store the choice of a profile that is gone when the write comes", {
		stored = { [USERS] = registry(user("user_a")), [AUTO] = false } }, function(profiles, port)
		local get = port.get
		port.get = function(key)
			if key == AUTO then
				port.stored[USERS] = nil
				profiles.list_user(true)
			end
			return get(key)
		end
		helpers.assert_eq(profiles.set("active", "user_a"), false)
		helpers.assert_eq(#port.writes + #port.batches, 0)
	end)

	it("deletes nothing when only the state of the file changed", { stored = { [USERS] = registry(user("user_a")) } },
		function(profiles, port)
			profiles.list_user()
			local get_many = port.get_many
			port.get_many = function(keys)
				local values, source = get_many(keys)
				source.status = "absent"
				return values, source
			end
			helpers.assert_eq(profiles.delete_user_profile("user_a"), false)
			helpers.assert_eq(#port.batches, 0)
		end)

	it("deletes nothing when the overrides came back without their source", {
		stored = { [USERS] = registry(user("user_a")), [APPS] = Overrides.encode({ code = "raw" }) },
	}, function(profiles, port)
		profiles.list_user(); profiles.app_overrides()
		local snapshot = profiles.configuration_snapshot()
		snapshot.overrides_source = nil
		profiles.restore_configuration(snapshot)
		helpers.assert_eq(profiles.delete_user_profile("user_a"), false)
		helpers.assert_eq(#port.batches, 0)
	end)

	it("writes nothing through what a storage that failed to load raised",
		{ stored = { [USERS] = registry(user("user_a")) } }, function(profiles)
			local writes = 0
			local raised = { set_many = function() writes = writes + 1; return true end }
			profiles.list_user(); profiles.app_overrides()
			profiles.get("active"); profiles.get("auto_profile_for_model")
			for _, write in ipairs({
				function() return profiles.set("active", "raw", "x:0.5b") end,
				function() return profiles.save_user_profile(user("user_b")) end,
				function() return profiles.delete_user_profile("user_a") end,
			}) do
				package.loaded[PREFERENCES] = nil
				package.preload[PREFERENCES] = function() error(raised, 0) end
				helpers.assert_eq(write(), false)
			end
			helpers.assert_eq(writes, 0)
		end)
end)
