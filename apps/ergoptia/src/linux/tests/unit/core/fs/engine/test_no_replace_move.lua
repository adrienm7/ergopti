--- tests/unit/core/fs/engine/test_no_replace_move.lua

--- ==============================================================================
--- MODULE: Native No-Replace File Move
--- DESCRIPTION:
--- A file moved aside must never replace one that already holds the name. The
--- same promises are checked on the kernel's atomic rename and on the checked
--- link and unlink used where the C interface or its symbol is missing.
--- ==============================================================================

local helpers = require("tests.helpers")
local uv = require("luv")
local real_ffi = require("ffi")
local MODULE = "core.fs.engine.no_replace_move"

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

--- Writes a file whole.
--- @param path string
--- @param text string
local function write(path, text)
	local handle = assert(io.open(path, "wb"))
	assert(handle:write(text))
	assert(handle:close())
end

--- Reads a file whole, nil when it does not exist.
--- @param path string
--- @return string|nil
local function read(path)
	local handle = io.open(path, "rb")
	if not handle then return nil end
	local text = handle:read("*a")
	handle:close()
	return text
end

--- Runs a body in its own folder, then removes the folder.
--- @param body function Receives the folder.
local function with_folder(body)
	local dir = assert(uv.fs_mkdtemp(uv.os_tmpdir() .. "/ergopti-move-XXXXXX"))
	local ok, err = pcall(body, dir)
	assert(os.execute(helpers.program("rm") .. " -rf '" .. dir .. "'"))
	if not ok then error(err, 0) end
end

--- Runs a body with a replaced luv.
--- @param value any What require("luv") answers, or nil to make it raise.
--- @param body function
local function with_luv(value, body)
	local loaded, preload = package.loaded.luv, package.preload.luv
	package.loaded.luv = value
	if value == nil then package.preload.luv = function() error("no luv in this fixture") end end
	local ok, err = pcall(body)
	package.loaded.luv, package.preload.luv = loaded, preload
	if not ok then error(err, 0) end
end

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
		with_luv(nil, function() check_promises(load_over(nil), "2") end)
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
		with_luv({ fs_link = function() return true end,
			fs_unlink = function(path) unlinked[#unlinked + 1] = path; return nil, "EPERM: refused", "EPERM" end }, function()
			helpers.assert_eq({ load_over(false).move("/x/a", "/x/b") }, { false, "EPERM" })
		end)
		helpers.assert_eq(unlinked, { "/x/a" }, "the published copy is never removed")
	end)

	helpers.it("refuses to move on a runtime with neither route", function()
		local linked = 0
		local function link() linked = linked + 1; return true end
		for _, uv_double in ipairs({ { fs_link = link }, { fs_unlink = link }, {} }) do
			with_luv(uv_double, function()
				local moved, failure = load_over(false).move("/x/a", "/x/b")
				helpers.assert_eq(moved, false)
				helpers.assert_contains(failure, "unavailable")
			end)
		end
		with_luv(nil, function()
			local moved, failure = load_over(false).move("/x/a", "/x/b")
			helpers.assert_eq(moved, false)
			helpers.assert_contains(failure, "unavailable")
		end)
		helpers.assert_eq(linked, 0)
	end)
end)
