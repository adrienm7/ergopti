--- tests/unit/core/fs/engine/test_private_file_declarations.lua

--- ==============================================================================
--- MODULE: Private File Beside The SQLite Admission
--- DESCRIPTION:
--- LuaJIT keeps the first declaration of a C name for the whole process. Without
--- luv, the SQLite admission declared the name the private file used for open(),
--- with a variadic mode: the mode then travelled as a double, and a file promised
--- to its owner alone got whatever bits a register held. A child process loads
--- both in that order, because this process may have declared them already.
--- ==============================================================================

local helpers = require("tests.helpers")
local uv = require("luv")

local CHILD = [[
local root, database, target = arg[1], arg[2], arg[3]
package.path = root .. "/?.lua;" .. root .. "/../_shared/?.lua;" .. package.path
package.preload.luv = function() error("no luv in this process") end
require("core.fs.engine.private_sqlite_file").admit(database)
assert(require("core.fs.engine.private_file").create(target, "secret"))
]]

helpers.describe("private file: after the SQLite admission declared its functions", function()
	helpers.it("is still readable and writable by its owner alone", function()
		local dir = assert(uv.fs_mkdtemp((os.getenv("TMPDIR") or "/tmp") .. "/ergopti-private-XXXXXX"))
		local script, target = dir .. "/child.lua", dir .. "/secret"
		local file = assert(io.open(script, "wb"))
		file:write(CHILD)
		file:close()
		local quote = require("core.text.engine.utils_core").shell_quote
		local status = os.execute(table.concat({ quote(assert(arg[-1])), quote(script), quote((helpers.driver_root():gsub("/$", ""))),
			quote(dir .. "/metrics.db"), quote(target) }, " "))
		local stat = uv.fs_stat(target)
		for _, name in ipairs({ "secret", "metrics.db", "child.lua" }) do os.remove(dir .. "/" .. name) end
		uv.fs_rmdir(dir)
		helpers.assert_true(status == true or status == 0, "the child must create the file")
		helpers.assert_eq(string.format("%o", stat.mode % 4096), "600")
	end)
end)
