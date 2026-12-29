--- tests/unit/ai/engine/settings/entries/test_api_key_migration_stop_points.lua

--- ==============================================================================
--- MODULE: API Key Migration, A Stop Between Two Steps
--- DESCRIPTION:
--- The daemon can stop between the answer of one step and the start of the next.
--- No key is stored from then on, and a key the secret service has just taken
--- does not stay there under a name no file holds.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.key_migration_world")

local case = World.case

helpers.describe("api_key_migration: a stop between two steps", function()
	case("stores no key when it comes as an unreadable lock state is told", function(migration, world)
		local reason = setmetatable({}, { __tostring = function() migration.shutdown(); return "no D-Bus" end })
		world.attempt_with_lock("unknown", reason)
		helpers.assert_eq(#world.stores, 0)
		helpers.assert_eq(world.cleared, {})
		helpers.assert_eq(#world.timers, 1, "no other attempt is planned")
		helpers.assert_eq(migration.status(), "stopped")
	end)

	case("deletes the key just taken when it comes before the next one", function(migration, world)
		local reads = 0
		local first = setmetatable({ id = "a" }, { __index = function(_, field)
			if field ~= "token" then return nil end
			reads = reads + 1
			if reads == 2 then migration.shutdown() end
			return "ka"
		end })
		world.keys = { first, { id = "b", token = "kb" } }
		world.attempt_with_lock("unlocked")
		world.answer_store("ref-a")
		helpers.assert_eq(reads, 2, "fixture: the stop comes once the key is stored")
		helpers.assert_eq(#world.stores, 1, "the next key stays where it is")
		helpers.assert_eq(world.cleared, { "ref-a" })
		helpers.assert_eq(#world.published, 0)
	end)
end)
