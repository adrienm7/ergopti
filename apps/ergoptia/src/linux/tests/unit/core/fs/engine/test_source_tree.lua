--- tests/unit/core/fs/engine/test_source_tree.lua

--- ==============================================================================
--- MODULE: Developer Source Tree
--- DESCRIPTION:
--- A developer run restarts when a source file of its tree is saved. The tree
--- lists the folders to follow and the .lua files to compare, leaves the tests
--- and the hidden folders out, and refuses a walk it could not finish.
--- ==============================================================================

local helpers = require("tests.helpers")
-- The native half exists under LuaJIT alone; plain Lua only has to load this file.
if not pcall(require, "ffi") then return end
local Native = require("tests.support.core.fs.native_doubles")
local uv = require("luv")
local Tree = require("core.fs.engine.source_tree")
local Directory = require("core.fs.engine.native_directory")

--- Runs a body on a source tree of its own, then removes the tree.
--- @param body function Receives the root.
local function with_tree(body)
	Native.with_folder(function(root)
		for _, folder in ipairs({ "core", "core/fs", "core/tests", "tests", ".git", "latests" }) do
			assert(uv.fs_mkdir(root .. "/" .. folder, 448))
		end
		assert(uv.fs_mkdir(root .. "/folder.lua", 448))
		for _, file in ipairs({ "main.lua", "main.luac", "lua", ".hidden.lua", "core/a.lua", "core/fs/b.lua", "core/fs/c.toml",
			"core/tests/d.lua", "tests/e.lua", ".git/f.lua", "latests/g.lua" }) do
			assert(assert(io.open(root .. "/" .. file, "wb")):close())
		end
		body(root)
	end)
end

--- A listing relative to its root, sorted: the kernel's order is not promised.
--- @param root string
--- @param kind string
--- @return table
local function listed(root, kind)
	local paths = {}
	for index, path in ipairs(Tree.list(root, kind)) do
		helpers.assert_eq(path:sub(1, #root), root, "every path is absolute")
		paths[index] = path:sub(#root + 1)
	end
	table.sort(paths)
	return paths
end

helpers.describe("developer source tree", function()
	helpers.it("lists the root and its folders without the tests and the hidden ones", function()
		with_tree(function(root)
			helpers.assert_eq(listed(root, "d"), { "", "/core", "/core/fs", "/folder.lua", "/latests" })
		end)
	end)

	helpers.it("lists only the .lua files of those folders", function()
		with_tree(function(root)
			helpers.assert_eq(listed(root, "f"), { "/.hidden.lua", "/core/a.lua", "/core/fs/b.lua", "/latests/g.lua", "/main.lua" })
		end)
	end)

	helpers.it("raises on a folder it cannot list rather than follow half a tree", function()
		local original = Directory.entries
		Directory.entries = function(path)
			if path == "/tree/shut" then return nil, "EACCES: refused" end
			return { { name = "shut", kind = "directory" }, { name = "a.lua", kind = "file" } }
		end
		local ok, err = pcall(Tree.list, "/tree", "f")
		Directory.entries = original
		helpers.assert_eq({ ok, err }, { false, "Developer source enumeration failed: /tree/shut: EACCES: refused" })
	end)
end)
