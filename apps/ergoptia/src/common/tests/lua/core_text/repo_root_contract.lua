--- common/tests/lua/core_text/repo_root_contract.lua

--- ==============================================================================
--- MODULE: Repository Root Contract
--- DESCRIPTION:
--- The one contract both Lua drivers replay for core/text/engine/repo_root.lua:
--- the derived way up really reaches the repository, and a folder that is not
--- the named tree is refused instead of yielding a wrong root.
--- ==============================================================================

local M = {}

local RepoRoot = require("core.text.engine.repo_root")
local ids = require("core.text._generated.repo_paths").ids

-- A tracked file that sits at the repository root in every layout.
local ROOT_FILE = "manifest/paths.json"

--- Declares the contract for one driver.
--- @param helpers table The driver's test helpers.
--- @param tree string Path id of the driver's folder, such as "ergoptia.linux".
function M.run(helpers, tree)
	local driver = helpers.driver_root():gsub("[/\\]$", "")

	--- Whether a file can be read.
	--- @param path string
	--- @return boolean
	local function readable(path)
		local file = io.open(path, "rb")
		if file then file:close() end
		return file ~= nil
	end

	helpers.describe("repository root from a driver tree", function()
		helpers.it("(repo-root-hops) reaches the root from the driver and from the shared tree", function()
			helpers.assert_true(readable(driver .. "/" .. RepoRoot.from_tree(ROOT_FILE)))
			helpers.assert_true(readable(driver .. "/../common/" .. RepoRoot.from_tree(ROOT_FILE)))
			helpers.assert_true(readable(driver .. "/" .. RepoRoot.id_from_tree("layouts.registry") .. "/index.json"))
		end)

		helpers.it("(repo-root-hops) names the root above an absolute driver folder", function()
			helpers.assert_eq(RepoRoot.above("/clone/" .. ids[tree], tree), "/clone")
			helpers.assert_eq(RepoRoot.above("/clone/" .. ids[tree] .. "/", tree), "/clone")
			helpers.assert_true(readable(RepoRoot.above(driver, tree) .. "/" .. ROOT_FILE))
		end)

		helpers.it("(repo-root-hops) refuses another folder, an unknown id and an empty path", function()
			helpers.assert_eq(pcall(RepoRoot.above, "/clone/elsewhere", tree), false)
			helpers.assert_eq(pcall(RepoRoot.id_from_tree, "no.such.id"), false)
			helpers.assert_eq(pcall(RepoRoot.from_tree, ""), false)
		end)
	end)
end

return M
