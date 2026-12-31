--- tests/unit/ai/engine/settings/choices/test_profile_delete_keeps_unreadable.lua

--- ==============================================================================
--- MODULE: LLM Profile Settings, A Deletion Keeps What It Cannot Read (Linux)
--- DESCRIPTION:
--- A stored prompt this build cannot read stays in the registry when another
--- one is deleted, even when the registry is dropped then read again by calls
--- that come back while the deletion reads its settings.
--- ==============================================================================

local helpers = require("tests.helpers")
local Port = require("tests.support.ai.profile_outcome_port")
local World = require("tests.support.ai.settings_outcome_world")
local Keys = require("settings._generated.keys").KEY
local Registry = require("ai.engine.settings.profile_registry_codec")

local USERS, APPS, ACTIVE = Keys.LLM_USER_PROFILES, Keys.LLM_APP_PROFILE_OVERRIDES, Keys.LLM_PROFILES_ACTIVE

local it = World.cases(Port.NAME, Port.preferences)

--- Runs an action once, just before a method of the port answers for a key.
local function once_before(port, method, wanted, action)
	local original = port[method]
	port[method] = function(asked)
		if asked == wanted or type(asked) == "table" and asked[1] == wanted then
			port[method] = original
			action()
		end
		return original(asked)
	end
end

helpers.describe("profile settings: a deletion beside an unreadable prompt", function()
	it("keeps that prompt when the registry is dropped then read again meanwhile",
		{ stored = { [USERS] = Port.registry(Port.user("user_a"), Port.user("user_x", { extra = 1 })) } },
		function(profiles, port)
			profiles.list_user()
			once_before(port, "get", ACTIVE, function()
				port.accept = false
				helpers.assert_eq(profiles.save_user_profile(Port.user("user_b")), false)
				port.accept = true
			end)
			once_before(port, "get_many", APPS, function() profiles.list_user() end)
			helpers.assert_eq(profiles.delete_user_profile("user_a"), true)
			local left = Registry.decode(port.stored[USERS])
			helpers.assert_eq(Port.ids(left), { "user_x" })
			helpers.assert_eq(left[1].extra, 1, "kept as it was found")
		end)
end)
