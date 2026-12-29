--- tests/unit/core/fs/adapters/storage/test_storage_owned_replaced_module.lua

--- ==============================================================================
--- MODULE: Owned Settings Of A Replaced Module
--- DESCRIPTION:
--- A reload leaves callers holding the previous storage module. That copy no
--- longer speaks for the settings: it captures nothing and does not read them.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.core.fs.owned_settings_fixture")

local MODULE = "core.fs.adapters.storage"

helpers.describe("Owned settings of a replaced module", function()
	helpers.it("captures nothing and reads nothing, then works again once it is back", function()
		Fixture.with_storage({ a = 1 }, function(storage, state)
			local owner = {}
			helpers.assert_eq(storage.acquire_owned(owner, { "a" }), true)
			state.reads = 0
			package.loaded[MODULE] = {}
			helpers.assert_eq(table.pack(storage.capture_owned(owner))[1], nil)
			helpers.assert_eq(state.reads, 0, "a replaced module does not read the settings")
			package.loaded[MODULE] = storage
			local receipt, cells = storage.capture_owned(owner)
			helpers.assert_eq(type(receipt), "table")
			helpers.assert_eq(cells, { a = { present = true, value = 1 } })
		end)
	end)
end)

return true
