--- tests/unit/ai/engine/bootstrap/test_pty_wrapper_shared_debt.lua

--- ==============================================================================
--- MODULE: PTY Wrapper Debts Settled Together
--- DESCRIPTION:
--- A wrapper created from inside another one's native close leaves two debts at
--- once. A cleanup that runs inside the other's close may settle both, and the
--- outer pass must then neither close a handle twice nor report a success that one
--- unlink refused.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.bootstrap_unit_fixture")

--- Leaves two unclosed wrappers behind, then hands them to the scenario.
--- @param paths string[] The two allocated paths.
--- @param callback function fn(module, native). native.closes counts the closes of each
---   file, native.on_close runs once inside the next close, native.remove answers unlinks.
local function with_two_debts(paths, callback)
	local open, tmpname, remove = io.open, os.tmpname, os.remove
	local native = { closes = {}, refuse = true, allocated = 0 }
	local ok, failure = xpcall(function()
		Fixture.with_module("ai.engine.bootstrap.pty_process_group", {}, function(module)
			os.tmpname = function() native.allocated = native.allocated + 1; return paths[native.allocated] end
			os.remove = function() if native.remove then return native.remove() end return true end
			io.open = function()
				local id = #native.closes + 1
				native.closes[id] = 0
				return {
					write = function() return true end,
					close = function()
						native.closes[id] = native.closes[id] + 1
						local hook = native.on_close
						native.on_close = nil
						if hook then hook() end
						if native.refuse then return nil, "busy" end
						return true
					end,
				}
			end
			native.on_close = function() module.create("Nested") end
			module.create("Outer")
			helpers.assert_eq(native.closes, { 1, 1 })
			native.closes, native.refuse = { 0, 0 }, false
			callback(module, native)
		end)
	end, debug.traceback)
	io.open, os.tmpname, os.remove = open, tmpname, remove
	if not ok then error(failure, 0) end
end

--- Asserts that only the close still on the stack ran twice.
local function assert_no_second_close(native)
	table.sort(native.closes)
	helpers.assert_eq(native.closes, { 1, 2 }, "a settled handle was closed again")
end

helpers.describe("PTY wrapper debts settled together", function()
	helpers.it("does not close again a wrapper that a nested retry settled", function()
		with_two_debts({ "/tmp/a", "/tmp/b" }, function(module, native)
			native.on_close = function() helpers.assert_eq(module.retry_cleanup(), true) end
			helpers.assert_eq(module.retry_cleanup(), true)
			assert_no_second_close(native)
		end)
	end)

	helpers.it("does not close again a handle of the same path that a nested removal settled", function()
		with_two_debts({ "/tmp/a", "/tmp/a" }, function(module, native)
			native.on_close = function() helpers.assert_eq(module.remove("/tmp/a"), true) end
			helpers.assert_eq(module.remove("/tmp/a"), true)
			assert_no_second_close(native)
		end)
	end)

	helpers.it("reports a removal unsettled when one of its unlinks was refused", function()
		with_two_debts({ "/tmp/a", "/tmp/a" }, function(module, native)
			local unlinks = 0
			native.remove = function()
				unlinks = unlinks + 1
				if unlinks == 1 then return nil, "denied" end
				return true
			end
			helpers.assert_eq(module.remove("/tmp/a"), false)
			helpers.assert_eq(unlinks, 2)
			helpers.assert_eq(native.closes, { 1, 1 })
		end)
	end)
end)
