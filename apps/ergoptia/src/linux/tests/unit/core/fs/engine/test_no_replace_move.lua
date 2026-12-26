--- tests/unit/core/fs/engine/test_no_replace_move.lua

--- ==============================================================================
--- MODULE: Native No-Replace File Move
--- DESCRIPTION:
--- A file moved aside must never replace one that already holds the name. The
--- same promises are checked on the kernel's atomic rename and on the checked
--- link and unlink used where the C interface or its symbol is missing.
--- ==============================================================================

local helpers = require("tests.helpers")
-- The native half exists under LuaJIT alone; plain Lua only has to load this file.
if not pcall(require, "ffi") then return end
local Native = require("tests.support.core.fs.native_doubles")
local uv = require("luv")
local real_ffi = require("ffi")
local MODULE = "core.fs.engine.no_replace_move"
local write, read, with_folder = Native.write, Native.read, Native.with_folder

--- The module over a chosen C interface.
--- @param ffi table|false|nil false for none, nil for the real one.
--- @return table
local function load_over(ffi)
	if ffi == nil then ffi = real_ffi end
	local cached = package.loaded[MODULE]
	local Move = helpers.load_module_with_dependency(MODULE, "ffi", ffi)
	package.loaded[MODULE] = cached
	return Move
end

-- Every way the atomic rename can be missing at load.
local FALLBACKS = {
	["no C interface"] = false,
	["a refused declaration"] = { cdef = function() error("refused") end, errno = function() return 0 end,
		C = { renameat2 = function() return 0 end } },
	["no renameat2 symbol"] = { cdef = function() end, errno = function() return 0 end,
		C = setmetatable({}, { __index = function() error("missing symbol") end }) },
}

--- The promises both routes keep, with the code each gives for a missing source.
--- @param Move table
--- @param absent string
local function check_promises(Move, absent)
	with_folder(function(dir)
		write(dir .. "/a", "first")
		-- A relative path is resolved from the working directory.
		local relative = uv.cwd():gsub("[^/]+", ".."):gsub("^/", "") .. dir
		helpers.assert_eq(Move.move(relative .. "/a", relative .. "/b"), true)
		helpers.assert_nil(read(dir .. "/a"))
		helpers.assert_eq(read(dir .. "/b"), "first")
		write(dir .. "/c", "second")
		helpers.assert_eq({ Move.move(dir .. "/c", dir .. "/b") }, { false, "EEXIST" })
		helpers.assert_eq(read(dir .. "/c"), "second", "the source stays")
		helpers.assert_eq(read(dir .. "/b"), "first", "the taken name keeps its bytes")
		helpers.assert_eq({ Move.move(dir .. "/none", dir .. "/d") }, { false, absent })
		helpers.assert_nil(read(dir .. "/d"))
		for _, pair in ipairs({ { nil, dir .. "/d" }, { dir .. "/c", nil }, { dir .. "/c\0x", dir .. "/d" }, { dir .. "/c", dir .. "/d\0x" },
			{ "\0" .. dir .. "/c", dir .. "/d" }, { dir .. "/c", "\0" } }) do
			helpers.assert_eq({ Move.move(pair[1], pair[2]) }, { false, "EINVAL" })
		end
		helpers.assert_eq(read(dir .. "/c"), "second", "a cut path moves nothing")
	end)
end

helpers.describe("no-replace move: the atomic rename", function()
	helpers.it("moves to a free name and never replaces a taken one", function()
		Native.with({ luv = false }, function() check_promises(load_over(nil), "2") end)
	end)
end)

helpers.describe("no-replace move: the checked link and unlink", function()
	for name, ffi in pairs(FALLBACKS) do
		helpers.it("moves to a free name and never replaces a taken one with " .. name, function()
			check_promises(load_over(ffi), "ENOENT")
		end)
	end

	helpers.it("keeps both names and reports when the source cannot be removed", function()
		local unlinked = {}
		Native.with({ luv = { fs_link = function() return true end,
			fs_unlink = function(path) unlinked[#unlinked + 1] = path; return nil, "EPERM: refused", "EPERM" end } }, function()
			helpers.assert_eq({ load_over(false).move("/x/a", "/x/b") }, { false, "EPERM" })
		end)
		helpers.assert_eq(unlinked, { "/x/a" }, "the published copy is never removed")
	end)

	helpers.it("refuses to move on a runtime with neither route", function()
		local linked = 0
		local function link() linked = linked + 1; return true end
		for _, uv_double in ipairs({ { fs_link = link }, { fs_unlink = link }, {} }) do
			Native.with({ luv = uv_double }, function()
				local moved, failure = load_over(false).move("/x/a", "/x/b")
				helpers.assert_eq(moved, false)
				helpers.assert_contains(failure, "unavailable")
			end)
		end
		Native.with({ luv = false }, function()
			local moved, failure = load_over(false).move("/x/a", "/x/b")
			helpers.assert_eq(moved, false)
			helpers.assert_contains(failure, "unavailable")
		end)
		helpers.assert_eq(linked, 0)
	end)
end)
