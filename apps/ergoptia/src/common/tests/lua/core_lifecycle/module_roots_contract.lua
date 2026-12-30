--- common/tests/lua/core_lifecycle/module_roots_contract.lua

--- ==============================================================================
--- MODULE: Module Roots Contract (Shared Tests)
--- DESCRIPTION:
--- Which package file answers for a module name: the owner of a mounted file, the
--- first source that has it, the first root of the search, and nothing for a name
--- no package holds. A small repository stands for the cases; the generated table
--- is then asked for one real module.
--- ==============================================================================

local M = {}

local NativePath = require("core.fs.engine.native_path")

-- This file is at common/tests/lua/core_lifecycle: the shared folder is four levels up.
local SHARED = debug.getinfo(1, "S").source:gsub("^@", "")
for _ = 1, 4 do SHARED = assert(NativePath.dirname(SHARED)) end
local RepoRoot = require("core.text.engine.repo_root")
local REPOSITORY = SHARED .. "/" .. RepoRoot.UP

local ROOTS = "core.lifecycle.engine.module_roots"
local DATA = "_generated.module_roots_data"

local TABLE = {
	linux = {
		{ path = "one/engine/alone.lua", kind = "file", sources = { "mounts/one/made/alone.lua" } },
		{ path = "one/engine", kind = "folder", sources = { "mounts/one/made", "mounts/one/src" } },
	},
	shared = { { path = "one", kind = "folder", sources = { "mounts/shared" } } },
}
local FILES = {
	["mounts/one/made/both.lua"] = "return 'made'", ["mounts/one/src/both.lua"] = "return 'written'",
	["mounts/one/src/late.lua"] = "return 'written'", ["mounts/one/src/folder/init.lua"] = "return ...",
	["mounts/shared/engine/late.lua"] = "return 'shared'", ["mounts/shared/other.lua"] = "return 'shared'",
	["mounts/shared/broken.lua"] = "return return",
}

--- Runs body(roots, repository) over the small repository.
local function with_repository(body)
	local repository = os.tmpname()
	os.remove(repository)
	for path, text in pairs(FILES) do
		os.execute("mkdir -p '" .. repository .. "/" .. path:match("^(.*)/") .. "'")
		local handle = assert(io.open(repository .. "/" .. path, "wb"))
		handle:write(text)
		handle:close()
	end
	local previous = { [ROOTS] = package.loaded[ROOTS], [DATA] = package.loaded[DATA] }
	package.loaded[ROOTS], package.loaded[DATA] = nil, TABLE
	local ok, failure = pcall(function() body(require(ROOTS), repository) end)
	package.loaded[ROOTS], package.loaded[DATA] = previous[ROOTS], previous[DATA]
	os.execute("rm -rf -- '" .. repository .. "'")
	if not ok then error(failure, 0) end
end

--- Registers the cases.
--- @param helpers table The suite's helpers.
--- @param driver string "macos" or "linux".
function M.register(helpers, driver)
	helpers.describe("module roots", function()
		helpers.it("finds a file by its path, in the first source that has it", function()
			with_repository(function(roots, repository)
				for relative, source in pairs({ ["one/engine/alone.lua"] = "mounts/one/made/alone.lua",
					["one/engine/both.lua"] = "mounts/one/made/both.lua", ["one/engine/late.lua"] = "mounts/one/src/late.lua" }) do
					helpers.assert_eq(roots.file(repository, "linux", relative), repository .. "/" .. source)
				end
				helpers.assert_nil(roots.file(repository, "linux", "one/engine/absent.lua"))
				helpers.assert_nil(roots.file(repository, "linux", "one/engines/both.lua"), "another folder with a longer name")
			end)
		end)

		helpers.it("finds a module by its name, root by root", function()
			with_repository(function(roots, repository)
				local both = { "linux", "shared" }
				for name, source in pairs({ ["one.engine.late"] = "mounts/one/src/late.lua", ["one.other"] = "mounts/shared/other.lua",
					["one.engine.folder"] = "mounts/one/src/folder/init.lua" }) do
					helpers.assert_eq(roots.module_file(repository, both, name), repository .. "/" .. source)
				end
				helpers.assert_eq(roots.module_file(repository, { "shared", "linux" }, "one.engine.late"),
					repository .. "/mounts/shared/engine/late.lua")
				helpers.assert_nil(roots.module_file(repository, both, "one.absent"))
			end)
		end)

		helpers.it("loads a module for require, and says which file it is", function()
			with_repository(function(roots, repository)
				local search = roots.searcher(repository, { "linux", "shared" })
				local load, file = search("one.engine.both")
				helpers.assert_eq({ load(), file }, { "made", repository .. "/mounts/one/made/both.lua" })
				helpers.assert_eq(search("one.absent"), "\n\tno module 'one.absent' in the module roots")
				helpers.assert_eq(pcall(search, "one.broken"), false, "a file that does not compile is not a missing one")
			end)
		end)

		helpers.it("refuses a root it does not know", function()
			with_repository(function(roots, repository)
				local ok, failure = pcall(roots.file, repository, "windows", "one/other.lua")
				helpers.assert_eq(ok, false)
				helpers.assert_true(failure:find("unknown root windows", 1, true) ~= nil, failure)
			end)
		end)

		helpers.it("names the package of a real module", function()
			package.loaded[DATA] = nil
			local roots = { driver, "shared" }
			for name, file in pairs({ ["dictionary.engine.dictionary_layer"] = driver .. "/engine/dictionary_layer.lua",
				["dictionary.engine.words.host"] = "common/engine/words/host.lua" }) do
				helpers.assert_eq(require(ROOTS).module_file(REPOSITORY, roots, name),
					SHARED .. "/" .. RepoRoot.id_from_tree("packages", "features/dictionary/src/" .. file))
			end
		end)
	end)
end

return M
