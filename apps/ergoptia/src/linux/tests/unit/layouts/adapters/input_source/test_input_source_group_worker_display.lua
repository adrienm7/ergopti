--- tests/unit/layouts/adapters/input_source/test_input_source_group_worker_display.lua

--- ==============================================================================
--- MODULE: X11 Group Worker — a server it cannot reach
--- DESCRIPTION:
--- XOpenDisplay answers NULL when the server is gone or refuses the client.
--- LuaJIT's NULL pointer is truthy, so a plain assert let it through and
--- XkbLockGroup dereferenced it: the child died of a segmentation fault
--- instead of refusing the switch.
--- ==============================================================================

-- LuaJIT alone has ffi, and the daemon runs on it. The runner check that loads
-- every module under Lua 5.4 has nothing to drive here.
if not pcall(require, "ffi") then return true end

local helpers = require("tests.helpers")
local Fixture = require("tests.support.layouts.adapters.x11_worker_fixture")

helpers.describe("X11 group worker: no display (x11-group-null-display)", function()
	helpers.it("refuses without using the connection it did not get", function()
		local double, trace = Fixture.native({
			XOpenDisplay = function() return Fixture.NULL end,
			XkbLockGroup = function() return 0 end,
		})
		local worker = Fixture.start("input_source_group_worker.lua", double, nil)
		Fixture.assert_refused("X display unavailable", worker.run, { tostring(Fixture.PARENT), Fixture.SONAME })
		helpers.assert_eq(trace, Fixture.BINDING, "no call may receive the NULL display")
	end)
end)

return true
