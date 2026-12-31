--- tests/unit/ai/engine/settings/entries/test_api_key_migration_no_keyring.lua

--- ==============================================================================
--- MODULE: API Key Migration Without A Keyring
--- DESCRIPTION:
--- A session that has no default keyring yet is asked again at the same pace, as
--- a locked one is: nothing failed, and the keys move soon after it exists.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.key_migration_world")

local REASON = "this session has no default keyring yet"

helpers.describe("api_key_migration: a session without a keyring", function()
	World.case("is asked again at the same pace, and its keys stay where they are", function(migration, world)
		for index = 1, 3 do
			world.attempt()
			world.probes[#world.probes].answer("none", REASON)
			helpers.assert_eq(world.timers[index + 1].delay_s, 60)
			helpers.assert_eq(migration.status(), "waiting")
		end
		helpers.assert_eq(#world.stores, 0, "no window asks for a new keyring's password")
		helpers.assert_eq(world.logged("warn", "(" .. REASON .. "); next attempt in 60 s."), 3)
	end)
end)
