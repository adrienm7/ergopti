--- tests/unit/core/fs/adapters/storage/test_storage_owned_undone_write.lua

--- ==============================================================================
--- MODULE: Owned Settings After An Undone Write
--- DESCRIPTION:
--- Proves that a write whose settings service was replaced under it is not taken
--- for committed: once somebody else put the old value back, the other keys of the
--- same publication are still restored.
---
--- WHY:
--- A key expected at a value nobody wrote refuses the whole restore, and the user
--- keeps half of a layout switch that failed.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.core.fs.owned_settings_fixture")

helpers.describe("storage owned: a write under a replaced service", function()
	helpers.it("does not stop the restore of the keys written before it", function()
		Fixture.with_storage({ a = 1, b = 1 }, function(storage, state, values)
			local owner, receipt = Fixture.captured(storage, { "a", "b" })
			local get = state.settings.get
			state.on.set = function(key)
				if key == "ergopti.b" then state.settings.get = function(...) return get(...) end end
			end
			local updates = { a = Fixture.present(2), b = Fixture.present(2) }
			Fixture.refuses(storage.publish_owned(owner, receipt, updates, "/b", state.files))
			helpers.assert_eq(state.take(), { "set ergopti.a", "set ergopti.b" })
			state.settings.get, state.on.set, values["ergopti.b"] = get, nil, 1
			helpers.assert_eq(storage.restore_owned(owner, receipt), true)
			helpers.assert_eq({ state.take(), values["ergopti.a"], values["ergopti.b"] }, { { "set ergopti.a" }, 1, 1 })
		end)
	end)
end)

return true
