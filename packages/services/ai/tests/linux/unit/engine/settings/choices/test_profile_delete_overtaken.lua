--- tests/unit/ai/engine/settings/choices/test_profile_delete_overtaken.lua

--- ==============================================================================
--- MODULE: LLM Profile Settings, A Deletion Overtaken (Linux)
--- DESCRIPTION:
--- Something else drops the prompt registry while a deletion reads the
--- per-application prompts. The deletion was prepared from a registry nobody
--- holds any more: it writes nothing, and works when asked again.
--- ==============================================================================

local helpers = require("tests.helpers")
local Port = require("tests.support.ai.profile_outcome_port")
local World = require("tests.support.ai.settings_outcome_world")
local Keys = require("settings._generated.keys").KEY
local Registry = require("ai.engine.settings.profile_registry_codec")

local USERS, APPS = Keys.LLM_USER_PROFILES, Keys.LLM_APP_PROFILE_OVERRIDES

local it = World.cases(Port.NAME, Port.preferences)

--- What drops the registry while the file itself stays the same.
local OVERTAKEN_BY = {
	["a save the storage refuses"] = function(profiles, port)
		port.accept = false
		helpers.assert_eq(profiles.save_user_profile(Port.user("user_b")), false)
		port.accept = true
	end,
	["a reset"] = function(profiles) profiles._reset() end,
}

--- Runs an action once, just before the per-application prompts are read.
local function before_overrides(port, action)
	local get_many = port.get_many
	port.get_many = function(keys)
		if keys[1] == APPS then
			port.get_many = get_many
			action()
		end
		return get_many(keys)
	end
end

helpers.describe("profile settings: a deletion overtaken", function()
	for name, overtake in pairs(OVERTAKEN_BY) do
		it("writes nothing after " .. name, { stored = { [USERS] = Port.registry(Port.user("user_a"), Port.user("user_c")) } },
			function(profiles, port, world)
				profiles.list_user()
				before_overrides(port, function() overtake(profiles, port) end)
				helpers.assert_eq(profiles.delete_user_profile("user_a"), false)
				helpers.assert_eq(Port.ids(Registry.decode(port.stored[USERS])), { "user_a", "user_c" })
				helpers.assert_contains(world.errors[#world.errors].message, "changed before profile deletion; retry required")
				helpers.assert_eq(profiles.delete_user_profile("user_a"), true, "asked again")
				helpers.assert_eq(Port.ids(Registry.decode(port.stored[USERS])), { "user_c" })
			end)
	end
end)
