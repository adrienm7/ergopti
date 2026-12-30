--- tests/unit/core/fs/engine/test_private_file.lua

--- ==============================================================================
--- MODULE: Private Durable File
--- DESCRIPTION:
--- The remote API keys and the metrics vault key are written here. Another
--- account must never read them, a crash must never leave half a file, and a
--- refused write must leave the old secret in place. Real files prove the
--- result; a recorded C library proves the order that makes it durable.
--- ==============================================================================

local helpers = require("tests.helpers")
-- The native half exists under LuaJIT alone; plain Lua only has to load this file.
if not pcall(require, "ffi") then return end
local Native = require("tests.support.core.fs.native_doubles")
local uv = require("luv")
local real_ffi = require("ffi")
local MODULE = "core.fs.engine.private_file"
local write, read, with_folder = Native.write, Native.read, Native.with_folder

--- Runs a body over the real C library with every call recorded and some failed.
--- @param failing table Call name -> what it answers instead of the real result.
--- @param body function Receives the module and the record.
local function with_record(failing, body)
	local record, original_rename, previous = {}, os.rename, package.loaded.ffi
	local open_paths = {}
	local C = setmetatable({}, { __index = function(_, symbol)
		local name = symbol:match("^ergopti_private_file_(%a+)$")
		return function(first, ...)
			local result = real_ffi.C[symbol](first, ...)
			local target = name == "open" and first or open_paths[tonumber(first)]
			if name == "open" then open_paths[tonumber(result)] = first end
			record[#record + 1] = name .. " " .. tostring(target)
			if failing[name] ~= nil then return failing[name] end
			return result
		end
	end })
	package.loaded.ffi = setmetatable({ C = C, cdef = real_ffi.cdef }, { __index = real_ffi })
	os.rename = function(from, to)
		record[#record + 1] = "rename " .. from
		return original_rename(from, to)
	end
	local ok, err = pcall(function() body(helpers.fresh_module(MODULE), record) end)
	package.loaded.ffi, os.rename = previous, original_rename
	if not ok then error(err, 0) end
end

helpers.describe("private file: creation", function()
	helpers.it("is readable and writable by its owner alone, whatever the umask", function()
		with_folder(function(dir)
			local Private = require(MODULE)
			local bit = require("bit")
			for name, text in pairs({ secret = "a\0b\n", empty = "" }) do
				helpers.assert_eq({ Private.create(dir .. "/" .. name, text) }, { true })
				helpers.assert_eq(read(dir .. "/" .. name), text)
				helpers.assert_eq(bit.band(uv.fs_stat(dir .. "/" .. name).mode, 511), 384)
			end
		end)
	end)

	helpers.it("declares the C functions once, however many times it writes", function()
		-- LuaJIT's C type table holds 65536 types for the whole process and never
		-- gives one back: a declaration repeated by each write refused every write
		-- after some 2700. The runner declares a repeated text only once, so the
		-- requests are counted, not the types.
		local declared = 0
		local ffi = setmetatable({ cdef = function(text) declared = declared + 1; return real_ffi.cdef(text) end }, { __index = real_ffi })
		with_folder(function(dir)
			Native.with_fresh(MODULE, { ffi = ffi }, function(Private)
				helpers.assert_eq(declared, 0, "nothing is declared before a write needs it")
				for index = 1, 3 do helpers.assert_eq({ Private.replace(dir .. "/key", "text " .. index) }, { true }) end
			end)
			helpers.assert_eq({ declared, read(dir .. "/key") }, { 1, "text 3" })
		end)
	end)

	helpers.it("never adopts a file already there", function()
		with_folder(function(dir)
			write(dir .. "/taken", "theirs")
			helpers.assert_eq({ require(MODULE).create(dir .. "/taken", "mine") }, { false, "cannot create " .. dir .. "/taken" })
			helpers.assert_eq(read(dir .. "/taken"), "theirs")
		end)
	end)

	helpers.it("reports bytes that are not all on disk", function()
		for name, answer in pairs({ write = 2, fsync = -1, close = -1 }) do
			with_folder(function(dir)
				with_record({ [name] = answer }, function(Private, record)
					helpers.assert_eq({ Private.create(dir .. "/x", "abc") }, { false, "short write to " .. dir .. "/x" })
					helpers.assert_eq(record[#record], "close " .. dir .. "/x", "the descriptor is released all the same")
				end)
			end)
		end
	end)

	helpers.it("uses descriptor 0 like any other, which a daemon without a standard input gets", function()
		local synced, previous, rename, remove = {}, package.loaded.ffi, os.rename, os.remove
		package.loaded.ffi = { cdef = function() end, C = {
			ergopti_private_file_open = function() return 0 end,
			ergopti_private_file_write = function(_, _, count) return count end,
			ergopti_private_file_fsync = function(fd) synced[#synced + 1] = fd; return 0 end,
			ergopti_private_file_close = function() return 0 end,
		} }
		os.rename, os.remove = function() return true end, function() return true end
		local ok, replaced = pcall(function() return helpers.fresh_module(MODULE).replace("/x/keys.json", "new") end)
		package.loaded.ffi, os.rename, os.remove = previous, rename, remove
		helpers.assert_eq({ ok, replaced }, { true, true })
		helpers.assert_eq(synced, { 0, 0 }, "the file and its folder are both synced")
	end)

	helpers.it("loads on a runtime without the C interface, which only a write needs", function()
		local cached = package.loaded[MODULE]
		local Private = helpers.load_module_with_dependency(MODULE, "ffi", false)
		package.loaded[MODULE] = cached
		helpers.assert_eq(type(Private.create), "function")
	end)
end)

helpers.describe("private file: replacement", function()
	helpers.it("puts the new text in place, past a stage an earlier crash left", function()
		with_folder(function(dir)
			local path = dir .. "/keys.json"
			write(path, "old and longer")
			write(path .. ".tmp", "left by a crash")
			helpers.assert_eq({ require(MODULE).replace(path, "new") }, { true })
			helpers.assert_eq(read(path), "new")
			helpers.assert_nil(read(path .. ".tmp"))
		end)
	end)

	helpers.it("syncs the bytes before the rename and the folder after it", function()
		with_folder(function(dir)
			with_record({}, function(Private, record)
				local path = dir .. "/keys.json"
				helpers.assert_eq(Private.replace(path, "new"), true)
				local stage = path .. ".tmp"
				helpers.assert_eq(record, { "open " .. stage, "write " .. stage, "fsync " .. stage, "close " .. stage,
					"rename " .. stage, "open " .. dir, "fsync " .. dir, "close " .. dir })
			end)
		end)
	end)

	helpers.it("syncs the working folder for a bare file name", function()
		with_record({}, function(Private, record)
			-- Not one byte is written: the rename is what a bare name must reach.
			local rename, remove, create = os.rename, os.remove, Private.create
			os.rename, os.remove = function() return true end, function() return true end
			Private.create = function() return true end
			local ok, replaced = pcall(Private.replace, "keys.json", "new")
			os.rename, os.remove, Private.create = rename, remove, create
			helpers.assert_eq({ ok, replaced }, { true, true })
			helpers.assert_eq(record, { "open .", "fsync .", "close ." })
		end)
	end)
end)

helpers.describe("private file: a replacement that is refused", function()
	helpers.it("keeps the old text and no stage when the write is refused", function()
		with_folder(function(dir)
			local path = dir .. "/keys.json"
			write(path, "old")
			with_record({ fsync = -1 }, function(Private)
				helpers.assert_eq({ Private.replace(path, "new") }, { nil, "short write to " .. path .. ".tmp" })
			end)
			helpers.assert_eq(read(path), "old")
			helpers.assert_nil(read(path .. ".tmp"))
		end)
	end)

	helpers.it("removes the stage and says why when the rename is refused", function()
		with_folder(function(dir)
			assert(uv.fs_mkdir(dir .. "/keys.json", 448))
			local replaced, reason = require(MODULE).replace(dir .. "/keys.json", "new")
			helpers.assert_nil(replaced)
			helpers.assert_contains(reason, "keys.json")
			helpers.assert_nil(read(dir .. "/keys.json.tmp"))
		end)
	end)

	helpers.it("accepts a folder that refuses to be opened or synced", function()
		with_folder(function(dir)
			local path = dir .. "/keys.json"
			with_record({}, function(Private, record)
				local create = Private.create
				-- Once the bytes are on disk, only the folder is left to open.
				Private.create = function(...)
					local created, reason = create(...)
					assert(uv.fs_chmod(dir, 192))
					return created, reason
				end
				local ok, replaced = pcall(Private.replace, path, "new")
				assert(uv.fs_chmod(dir, 448))
				helpers.assert_eq({ ok, replaced }, { true, true })
				helpers.assert_eq(read(path), "new")
				if uv.getuid() ~= 0 then
					helpers.assert_eq(record[#record], "open " .. dir, "a refused descriptor is neither synced nor closed")
				end
			end)
		end)
	end)
end)
