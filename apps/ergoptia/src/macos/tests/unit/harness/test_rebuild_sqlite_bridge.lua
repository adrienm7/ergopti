--- tests/unit/harness/test_rebuild_sqlite_bridge.lua

--- ==============================================================================
--- MODULE: Real SQLite Bridge Of The Statistics Tests (macOS)
--- DESCRIPTION:
--- The rebuild and storage tests run their statements on a real database through
--- this bridge. Its own tests were a script nothing started, so a bridge that
--- hid a busy or failed close would have kept those tests green.
--- ==============================================================================

local helpers = require("tests.helpers")
local quote = require("core.text.engine.utils_core").shell_quote

local SCRIPT = "tests/support/keystats/rebuild_sqlite_bridge_test.py"

helpers.describe("real SQLite bridge (rebuild-sqlite-bridge)", function()
	helpers.it("copies a schema between databases and keeps a busy close visible", function()
		local lua = assert(os.getenv("LUA") or arg[-1], "the interpreter of this run is unknown")
		local command = "ERGOPTI_DIAGNOSTIC_LUA54=" .. quote(lua) .. " python3 " .. quote(SCRIPT) .. " 2>&1"
		local pipe = assert(io.popen(command, "r"))
		local output = pipe:read("*a")
		helpers.assert_eq(pipe:close(), true, output)
		helpers.assert_not_nil(output:find("Ran 2 tests", 1, true), output)
	end)
end)
