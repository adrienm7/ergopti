--- common/tests/lua/core/runner_temporary_folder_contract.lua

--- ==============================================================================
--- MODULE: Shared Lua Runner Temporary Folder Contract
--- DESCRIPTION:
--- Two test processes given the same temporary folder must still never share a
--- file of a fixed name, and must leave nothing behind.
--- ==============================================================================

local M = {}

-- What a new test process does first: it isolates, then keeps a file of a fixed name.
local PROCESS = [[
package.path = arg[1]
local folder = require("tests.lua.core.runner_temporary_folder").isolate()
assert(folder == require("tests.lua.core.runner_temporary_folder").isolate(), "a second call moved the folder")
local file = assert(io.open(os.getenv("TMPDIR") .. "/fixed_name", "w"))
file:close()
local names = {}
for _, name in ipairs({ "TMPDIR", "TEMP", "TMP" }) do names[#names + 1] = os.getenv(name) end
print(table.concat(names, "\t"))
os.exit(0)
]]

--- Registers the checks in each driver's runner owner.
--- @param helpers table Actual driver's describe/it/assertion functions.
function M.run(helpers)
	helpers.describe("Lua runner temporary folder", function()
		helpers.it("two test processes given one folder never share a file (runner-temporary-folder)", function()
			local uv = require("luv")
			local quote = require("core.text.engine.utils_core").shell_quote
			local given = assert(uv.fs_mkdtemp(os.getenv("TMPDIR") .. "/given_XXXXXX"))
			local script = given .. "/process.lua"
			local file = assert(io.open(script, "wb"))
			assert(file:write(PROCESS)); assert(file:close())
			local interpreter = quote(assert(uv.exepath()))
			local folders = {}
			for _ = 1, 2 do
				local pipe = assert(io.popen("TMPDIR=" .. quote(given) .. " " .. interpreter .. " " .. quote(script)
					.. " " .. quote(package.path) .. " 2>&1"))
				local answer = pipe:read("*a"):gsub("%s+$", "")
				pipe:close()
				local first, second, third = answer:match("^([^\t]+)\t([^\t]+)\t([^\t]+)$")
				helpers.assert_true(first ~= nil, "the process must answer its three variables: " .. answer)
				helpers.assert_true(first == second and second == third, "the three spellings name one folder: " .. answer)
				helpers.assert_eq(first:sub(1, #given + 1), given .. "/", "the folder lies in the one its caller gave")
				helpers.assert_nil(uv.fs_stat(first), "the folder and its file are removed when the process exits")
				folders[#folders + 1] = first
			end
			assert(os.remove(script)); assert(uv.fs_rmdir(given))
			helpers.assert_true(folders[1] ~= folders[2], "both processes were given " .. folders[1])
		end)

		helpers.it("the runner itself, and a program it starts, use its own folder (runner-temporary-folder)", function()
			local own = os.getenv("TMPDIR")
			helpers.assert_eq(own, require("tests.lua.core.runner_temporary_folder").isolate())
			local pipe = assert(io.popen("printf %s \"$TMPDIR\""))
			local child = pipe:read("*a")
			pipe:close()
			helpers.assert_eq(child, own, "a program must write beside the test that started it")
		end)
	end)
end

return M
