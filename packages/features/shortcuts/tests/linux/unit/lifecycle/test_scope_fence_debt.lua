--- tests/unit/shortcuts/lifecycle/test_scope_fence_debt.lua

--- ==============================================================================
--- MODULE: What a Shortcuts scope still owes after a refusal (Linux)
--- DESCRIPTION:
--- A delivery fence that cannot be opened keeps the request pending even once
--- every owner is handed back, and a submenu's request over a leftover value is
--- refused by the writer without publishing anything.
--- ==============================================================================

package.loaded["tests.support.settings.scope.shortcuts_scope_fixture"] = nil
local Fixture = require("tests.support.settings.scope.shortcuts_scope_fixture")
local helpers, Sandbox, with_scope = Fixture.helpers, Fixture.Sandbox, Fixture.with_scope

helpers.describe("shortcut scope: a delivery fence that stays shut (Linux)", function()
	helpers.it("(mutation-scope) the request stays pending until the fence opens, with no owner left", function()
		with_scope(function(_, owners, controls, path)
			local pairs_owner, stuck, leases = owners.combinations, true, 0
			local open_fence, lease = pairs_owner.release_delivery_fence, pairs_owner.acquire_configuration
			pairs_owner.release_delivery_fence = function(token)
				if stuck then return false end
				return open_fence(token)
			end
			pairs_owner.acquire_configuration = function(token)
				leases = leases + 1
				if stuck and leases > 1 then return false end
				return lease(token)
			end
			local scope = require("shortcuts.engine.scope").new({ path = path, backup_path = path .. ".fence",
				files = controls.files })
			-- A file that cannot be read back refuses the request before anything is written.
			local handle = assert(io.open(path, "wb"))
			handle:write("[broken")
			handle:close()
			helpers.assert_eq(scope.apply("clear"), false)
			helpers.assert_eq(scope.pending(), true, "the fence is still owed")
			helpers.assert_eq(scope.apply("clear"), false)
			helpers.assert_eq(leases, 2, "a pending request takes no owner again")
			stuck = false
			helpers.assert_eq(scope.retry_restore(), true)
			helpers.assert_eq(scope.pending(), false)
			os.remove(path .. ".fence")
		end)
	end)
end)

helpers.describe("shortcut scope: a submenu's request over a leftover value (Linux)", function()
	helpers.it("(mutation-scope) is refused by the writer, which publishes nothing", function()
		local source = '[shortcuts]\nenabled = true\nkeyboard = "old"\n'
		with_scope(function(_, _, controls, path)
			local scope = require("shortcuts.engine.scope").new({ path = path, backup_path = path .. ".leftover",
				files = controls.files, only = "keyboard_group:primary_" })
			local committed, reason = scope.apply("recommended")
			helpers.assert_eq(committed, false)
			helpers.assert_contains(reason, "without ambiguous TOML keys")
			helpers.assert_eq(Sandbox.read_bytes(path), source)
		end, source)
	end)
end)
