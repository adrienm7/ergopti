--- tests/unit/core/fs/adapters/test_storage_publication.lua

--- ==============================================================================
--- MODULE: Storage Publication
--- DESCRIPTION:
--- A setting is written to a stage of this process, then renamed over the
--- store. Each native step may refuse, write less than asked or be overtaken by
--- another writer: the old store and the values in memory must then stay as
--- they were, and no stage may be left behind.
--- ==============================================================================

local Fixture = require("tests.support.core.fs.storage_adapter_fixture")
local helpers, with_store = Fixture.helpers, Fixture.storage_cohort_fixture
-- The native half exists under LuaJIT alone; plain Lua only has to load this file.
if not pcall(require, "ffi") then return end
local Native = require("tests.support.core.fs.native_doubles")
local uv = require("luv")
local Shell = require("core.process.adapters.shell_runner")

--- Runs a body with some libuv calls replaced; false removes one.
--- @param overrides table|false false for no libuv at all.
--- @param body function
--- @return any What the body returned.
local function with_luv(overrides, body)
	return Native.with({ luv = overrides and Native.luv_with(overrides) }, body)
end

--- Asserts that a refused write left the store, its cache and no stage.
--- @param storage table
--- @param path string
--- @param read function
--- @param name string|nil
local function assert_unchanged(storage, path, read, name)
	helpers.assert_eq({ read(path), storage.get("a") }, { '{"a":1}', 1 }, name)
	helpers.assert_nil(uv.fs_lstat(helpers.stage_path(path)), name)
end

helpers.describe("storage publication: the stage", function()
	helpers.it("is written whole one byte at a time", function()
		with_store('{"a":1}', function(storage, _, path, _, _, read)
			helpers.assert_eq(with_luv({ fs_write = function(fd, bytes, offset) return uv.fs_write(fd, bytes:sub(1, 1), offset) end },
				function() return storage.set("a", 2) end), true)
			helpers.assert_eq(read(path), '{"a":2}')
		end)
	end)

	helpers.it("is written whole however little each native write takes", function()
		with_store('{"a":1}', function(storage, _, path, _, _, read)
			local offsets, stage_fd = {}, nil
			local written = with_luv({
				fs_open = function(target, flags, mode)
					local fd, detail, code = uv.fs_open(target, flags, mode)
					if target == helpers.stage_path(path) then
						stage_fd = fd
						helpers.assert_eq({ flags, mode }, { "wx", 384 })
					end
					return fd, detail, code
				end,
				fs_write = function(fd, bytes, offset)
					if fd ~= stage_fd then return uv.fs_write(fd, bytes, offset) end
					offsets[#offsets + 1] = offset
					if #offsets > 20 then error("the stage is written for ever") end
					return uv.fs_write(fd, bytes:sub(1, 3), offset)
				end,
			}, function() return storage.set("b", "xyz") end)
			helpers.assert_eq(written, true)
			helpers.assert_eq(read(path), '{"a":1,"b":"xyz"}')
			helpers.assert_eq(offsets, { 0, 3, 6, 9, 12, 15 })
		end)
	end)

	helpers.it("is dropped when a native write is refused or cannot be believed", function()
		for name, answer in pairs({
			refused = function() return nil, "ENOSPC" end, nothing = function() return 0 end, negative = function() return -1 end,
			["more than asked"] = function(bytes) return #bytes + 1 end, ["no number"] = function() return "5" end,
			raising = function() error("raised") end,
			["more than what is left"] = function(bytes, fd, offset)
				if offset > 0 then return #bytes + 1 end
				return uv.fs_write(fd, bytes:sub(1, 2), 0)
			end,
		}) do
			with_store('{"a":1}', function(storage, _, path, _, _, read)
				local calls = 0
				local written = with_luv({ fs_write = function(fd, bytes, offset)
					calls = calls + 1
					if calls > 20 then error("the stage is written for ever") end
					return answer(bytes, fd, offset)
				end },
					function() return storage.set("a", 2) end)
				helpers.assert_eq({ written, calls }, { false, name == "more than what is left" and 2 or 1 }, name)
				assert_unchanged(storage, path, read, name)
				helpers.assert_eq(storage.set("a", 3), true, "a later write is free again")
			end)
		end
	end)
end)

helpers.describe("storage publication: the stage's descriptor", function()
	helpers.it("is dropped when it did not close, and its descriptor is closed once", function()
		for name, answer in pairs({ refused = function() return nil, "EIO" end, raising = function() error("raised") end,
			unacknowledged = function() return 1 end }) do
			with_store('{"a":1}', function(storage, _, path, _, _, read)
				local stage_fd, closes = nil, 0
				local written = with_luv({
					fs_open = function(target, ...)
						local fd, detail, code = uv.fs_open(target, ...)
						if target == helpers.stage_path(path) then stage_fd = fd end
						return fd, detail, code
					end,
					fs_close = function(fd)
						local closed = uv.fs_close(fd)
						if fd ~= stage_fd then return closed end
						stage_fd, closes = nil, closes + 1
						return answer()
					end,
				}, function() return storage.set("a", 2) end)
				helpers.assert_eq({ written, closes }, { false, 1 }, name)
				assert_unchanged(storage, path, read, name)
			end)
		end
	end)

	helpers.it("is closed when its write is refused", function()
		with_store('{"a":1}', function(storage, _, path)
			local open = {}
			with_luv({
				fs_open = function(target, ...)
					local fd, detail, code = uv.fs_open(target, ...)
					if fd then open[fd] = target end
					return fd, detail, code
				end,
				fs_write = function() return nil, "ENOSPC" end,
				fs_close = function(fd) open[fd] = nil; return uv.fs_close(fd) end,
			}, function() return storage.set("a", 2) end)
			helpers.assert_eq(open, {})
			helpers.assert_eq(storage.path(), path)
		end)
	end)
end)

helpers.describe("storage publication: the stage without libuv", function()
	helpers.it("uses the C library's exclusive creation when libuv lacks a call", function()
		for _, overrides in ipairs({ false, { fs_open = false }, { fs_write = false }, { fs_close = false } }) do
			with_store('{"a":1}', function(storage, _, path, _, write, read)
				local modes, original = {}, io.open
				io.open = function(target, mode)
					if target == helpers.stage_path(path) then modes[#modes + 1] = mode end
					return original(target, mode)
				end
				local ok, written = pcall(with_luv, overrides, function() return storage.set("a", 2) end)
				io.open = original
				helpers.assert_eq({ ok, written, modes }, { true, true, { "wx" } })
				helpers.assert_eq(read(path), '{"a":2}')
				write(helpers.stage_path(path), "theirs")
				helpers.assert_eq(with_luv(overrides, function() return storage.set("a", 3) end), false)
				helpers.assert_eq({ read(path), read(helpers.stage_path(path)) }, { '{"a":2}', "theirs" })
			end)
		end
	end)

	helpers.it("is refused on another Lua without libuv, whose exclusive mode is not sure", function()
		with_store('{"a":1}', function(storage, _, path, _, _, read)
			helpers.assert_eq(storage.get("a"), 1)
			local version = _VERSION
			_VERSION = "Lua 5.4"
			local ok, written = pcall(with_luv, { fs_write = false }, function() return storage.set("a", 2) end)
			_VERSION = version
			helpers.assert_eq({ ok, written }, { true, false })
			assert_unchanged(storage, path, read)
		end)
	end)
end)

helpers.describe("storage publication: the folder", function()
	--- Counts what the shell is asked to run while a body runs.
	--- @param answer function|nil Replaces the real run.
	--- @param body function
	--- @return table commands
	local function commands_of(answer, body)
		local original, commands = Shell.run, {}
		Shell.run = function(command)
			commands[#commands + 1] = command
			if answer then return answer(command) end
			return original(command)
		end
		local ok, err = pcall(body)
		Shell.run = original
		if not ok then error(err, 0) end
		return commands
	end

	helpers.it("is created only when the stage could not be opened", function()
		with_store('{"a":1}', function(storage, _, path)
			helpers.assert_eq(commands_of(nil, function() helpers.assert_eq(storage.set("a", 2), true) end), {})
			local dir = path:match("^(.*)/")
			assert(os.remove(path))
			assert(uv.fs_rmdir(dir))
			local commands = commands_of(nil, function() helpers.assert_eq(storage.set("a", 3), true) end)
			helpers.assert_eq(#commands, 1)
			helpers.assert_eq(uv.fs_stat(dir).type, "directory")
		end)
	end)

	helpers.it("must be acknowledged before the stage is tried again", function()
		for _, answer in ipairs({ function() return false end, function() return 1 end, function() return nil end }) do
			with_store('{"a":1}', function(storage, _, path, _, _, read)
				local opens = 0
				local commands = commands_of(answer, function()
					helpers.assert_eq(with_luv({ fs_open = function(target, ...)
						if target ~= helpers.stage_path(path) then return uv.fs_open(target, ...) end
						opens = opens + 1
						return nil, "ENOENT"
					end }, function() return storage.set("a", 2) end), false)
				end)
				helpers.assert_eq({ #commands, opens }, { 1, 1 })
				assert_unchanged(storage, path, read)
			end)
		end
	end)

	helpers.it("does not help a stage that still cannot be opened", function()
		for _, open in ipairs({ function() return nil, "EACCES" end, function() error("raised") end }) do
			with_store('{"a":1}', function(storage, _, path, _, _, read)
				helpers.assert_eq(with_luv({ fs_open = function(target, ...)
					if target == helpers.stage_path(path) then return open() end
					return uv.fs_open(target, ...)
				end }, function() return storage.set("a", 2) end), false)
				assert_unchanged(storage, path, read)
			end)
		end
	end)
end)

helpers.describe("storage publication: the rename", function()
	--- Runs a body with a replaced rename.
	--- @param rename function(original, from, to)
	--- @param body function
	--- @return any What the body returned.
	local function with_rename(rename, body)
		local original = os.rename
		os.rename = function(from, to) return rename(original, from, to) end
		local ok, result = pcall(body)
		os.rename = original
		if not ok then error(result, 0) end
		return result
	end

	helpers.it("that did nothing leaves the store, and a later write goes through", function()
		for name, rename in pairs({ refused = function() return nil, "EACCES" end, raising = function() error("raised") end,
			unacknowledged = function() return 1 end }) do
			with_store('{"a":1}', function(storage, _, path, _, _, read)
				helpers.assert_eq(with_rename(rename, function() return storage.set("a", 2) end), false)
				assert_unchanged(storage, path, read, name)
				helpers.assert_eq(storage.set("a", 3), true, name)
				helpers.assert_eq({ read(path), storage.get("a") }, { '{"a":3}', 3 })
			end)
		end
	end)

	helpers.it("that another writer overtook acknowledges nothing and keeps their file", function()
		with_store('{"a":1}', function(storage, _, path, _, write, read)
			helpers.assert_eq(with_rename(function(original, from, to)
				local renamed = original(from, to)
				write(path, '{"a":"theirs"}')
				return renamed
			end, function() return storage.set("a", 2) end), false)
			helpers.assert_eq({ read(path), storage.get("a") }, { '{"a":"theirs"}', "theirs" })
			helpers.assert_eq(storage.set("a", 3), true)
			helpers.assert_eq(read(path), '{"a":3}')
		end)
	end)

	helpers.it("undone by another writer acknowledges nothing either", function()
		with_store('{"a":1}', function(storage, _, path, _, write, read)
			helpers.assert_eq(with_rename(function(original, from, to)
				local renamed = original(from, to)
				write(path, '{"a":1}')
				return renamed
			end, function() return storage.set("a", 2) end), false)
			helpers.assert_eq({ read(path), storage.get("a") }, { '{"a":1}', 1 })
		end)
	end)

	helpers.it("refuses every other write made while it runs", function()
		with_store('{"a":1,"b":1}', function(storage, _, path, _, _, read)
			local during
			helpers.assert_eq(with_rename(function(original, from, to)
				during = { storage.set("b", 2), storage.set_many({ b = 2 }), storage.delete("b"), storage.clear(),
					storage.acquire_owned({}, { "b" }), storage.capture_string_edit("b") == nil }
				return original(from, to)
			end, function() return storage.set("a", 2) end), true)
			helpers.assert_eq(during, { false, false, false, false, false, true })
			helpers.assert_eq(read(path), '{"a":2,"b":1}')
			helpers.assert_eq(storage.set("b", 3), true)
		end)
	end)
end)
