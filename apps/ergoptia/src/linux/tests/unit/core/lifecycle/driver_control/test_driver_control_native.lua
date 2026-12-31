--- tests/unit/core/lifecycle/driver_control/test_driver_control_native.lua

--- ==============================================================================
--- MODULE: Local Driver Control Native Ports
--- DESCRIPTION:
--- The control session's own file operations on a private temporary folder: the
--- folder no other user can read, the exclusive stage and its cleanup, the
--- random token, and the start of the daemon's control from the shipped
--- declaration. Only this test's own folder is touched.
--- ==============================================================================

local helpers = require("tests.helpers")
local uv = require("luv")
local Control = helpers.fresh_module("core.lifecycle.engine.driver_control")

local PRIVATE = tonumber("700", 8)

--- Runs a case over the native ports and a temporary folder removed afterwards.
--- @param callback function (ports, root)
local function with_ports(callback)
	local root = assert(uv.fs_mkdtemp((os.getenv("TMPDIR") or "/tmp") .. "/erg-control-ports-XXXXXX"))
	local session = Control.new({ spec = {}, folder = root, pid = 1, reload = function() end })
	local ok, detail = pcall(callback, session.ports, root)
	assert(os.execute("rm -rf -- '" .. root .. "'"))
	if not ok then error(detail, 0) end
end

--- Replaces one field of a table while a callback runs.
--- @param owner table
--- @param name string
--- @param value any
--- @param callback function
--- @return any first
--- @return any second
local function replacing(owner, name, value, callback)
	local native = owner[name]
	owner[name] = value
	local ok, first, second = pcall(callback)
	owner[name] = native
	if not ok then error(first, 0) end
	return first, second
end

--- Writes one file.
--- @param path string
--- @param text string
local function write(path, text)
	local file = assert(io.open(path, "wb"))
	assert(file:write(text))
	assert(file:close())
end

helpers.describe("driver control ports: files", function()
	helpers.it("removes, renames and finds files, and says when it could not", function()
		with_ports(function(ports, root)
			local first, second = root .. "/a", root .. "/b"
			write(first, "bytes")
			helpers.assert_eq({ ports.exists(first), ports.exists(second) }, { true, false })
			helpers.assert_eq({ ports.rename(first, second), (ports.read(second)) }, { true, "bytes" })
			helpers.assert_eq(ports.rename(first, second), false, "nothing to rename")
			helpers.assert_eq({ ports.read_status(second) }, { "bytes", "ok" })
			helpers.assert_eq({ ports.remove(second), ports.exists(second) }, { true, false })
			helpers.assert_eq(ports.remove(second), true, "an absent file is already removed")
			helpers.assert_eq(select(2, ports.read_status(second)), "absent")
			helpers.assert_eq(ports.remove(root), false, "a folder is not removed as a file")
		end)
	end)

	helpers.it("stages new bytes exclusively and discards only its own", function()
		with_ports(function(ports, root)
			local path = root .. "/stage"
			local owned = ports.stage(path, "bytes")
			helpers.assert_eq({ (ports.read(path)), owned.current("bytes"), owned.current("other") }, { "bytes", true, false })
			local again, detail = ports.stage(path, "second")
			helpers.assert_nil(again)
			helpers.assert_contains(detail, "EEXIST")
			helpers.assert_eq({ owned.discard(), ports.exists(path) }, { true, false })
		end)
	end)

	helpers.it("explains a stage it could not write, and what remains of it", function()
		local Writer = require("core.fs.engine.regular_file_writer")
		local function yes() return true end
		local function no() return false end
		local function full() return nil, "disk full" end
		--- A callback raising one text.
		local function raise(text) return function() error(text, 0) end end
		local DEBT = "; owned stage cleanup remains pending"
		with_ports(function(ports)
			for label, case in pairs({
				["raised write"] = { raise("write lost"), yes, yes, "write lost" },
				["refused write"] = { full, yes, yes, "disk full" },
				["raised close"] = { yes, raise("close lost"), yes, "close lost" },
				["refused close"] = { yes, full, yes, "disk full" },
				["silent close"] = { yes, no, yes, "stage I/O refused" },
				["kept stage"] = { yes, full, no, "disk full" .. DEBT },
				["raising cleanup"] = { yes, full, raise("lost"), "disk full" .. DEBT },
			}) do
				local closes = 0
				local stage, detail = replacing(Writer, "open", function()
					return { write = case[1], close = function() closes = closes + 1; return case[2]() end }, nil, nil, case[3], yes
				end, function() return ports.stage("/unused", "bytes") end)
				helpers.assert_eq({ stage == nil, detail, closes }, { true, case[4], 1 }, label)
			end
			for label, open in pairs({ ["raised open"] = raise("disk full"), ["refused open"] = full }) do
				local stage, detail = replacing(Writer, "open", open, function() return ports.stage("/unused", "bytes") end)
				helpers.assert_eq({ stage == nil, detail }, { true, "disk full" }, label)
			end
		end)
	end)
end)

helpers.describe("driver control ports: private folder", function()
	helpers.it("creates a folder only this user can read, or restricts an existing one", function()
		with_ports(function(ports, root)
			local folder = root .. "/control"
			helpers.assert_eq(ports.private_dir(folder), true)
			helpers.assert_eq(uv.fs_stat(folder).mode % 512, PRIVATE)
			assert(uv.fs_chmod(folder, tonumber("755", 8)))
			helpers.assert_eq(ports.private_dir(folder), true)
			helpers.assert_eq(uv.fs_stat(folder).mode % 512, PRIVATE)
		end)
	end)

	helpers.it("refuses what it cannot create, restrict or prove", function()
		with_ports(function(ports, root)
			helpers.assert_eq(ports.private_dir(root .. "/missing/control"), false, "no parent")
			local file, folder = root .. "/file", root .. "/open"
			write(file, "")
			helpers.assert_eq(ports.private_dir(file), false, "a file")
			helpers.assert_true(uv.fs_stat(file).mode % 512 ~= PRIVATE, "a file keeps its mode")
			assert(uv.fs_mkdir(folder, PRIVATE))
			assert(uv.fs_chmod(folder, tonumber("755", 8)))
			local function admit() return ports.private_dir(folder) end
			helpers.assert_eq(replacing(uv, "fs_chmod", function() return true end, admit), false, "a mode that did not change")
			assert(uv.fs_chmod(folder, PRIVATE))
			helpers.assert_eq(replacing(uv, "fs_chmod", function() return nil, "EPERM" end, admit), false, "a refused restriction")
			-- The folder may vanish between two native calls.
			local stat = uv.fs_stat
			for vanished = 2, 3 do
				local asked = 0
				helpers.assert_eq(replacing(uv, "fs_stat", function(path)
					asked = asked + 1
					if asked == vanished then return nil end
					return stat(path)
				end, admit), false, "gone at stat " .. vanished)
			end
		end)
	end)
end)

helpers.describe("driver control ports: token", function()
	helpers.it("draws as many lowercase hexadecimal digits as asked, never the same", function()
		with_ports(function(ports)
			local first, second = ports.random_hex(64), ports.random_hex(64)
			helpers.assert_eq({ #first, first:match("^[0-9a-f]+$") == first, first == second }, { 64, true, false })
			helpers.assert_eq(#ports.random_hex(7), 6, "whole bytes only")
		end)
	end)

	helpers.it("keeps the leading zero of a byte and closes the generator", function()
		with_ports(function(ports)
			local closes, native = 0, io.open
			--- Draws eight digits from a generator holding fixed bytes.
			--- @param bytes string|nil|false false for no generator.
			local function draw(bytes)
				return (replacing(io, "open", function(path, mode)
					if path ~= "/dev/urandom" then return native(path, mode) end
					if bytes == false then return nil end
					return { read = function() return bytes end, close = function() closes = closes + 1 end }
				end, function() return ports.random_hex(8) end))
			end
			helpers.assert_eq(draw("\0\15\255\1"), "000fff01")
			helpers.assert_nil(draw("\1\2\3"), "a short read is no token")
			helpers.assert_nil(draw(nil), "no bytes")
			helpers.assert_eq(closes, 3)
			helpers.assert_nil(draw(false), "no generator")
		end)
	end)
end)

helpers.describe("driver control: daemon start", function()
	--- Starts the control under one runtime folder.
	--- @param runtime string|nil
	--- @param opts table
	--- @return table|nil session
	--- @return string|nil detail
	local function start(runtime, opts)
		local getenv = os.getenv
		return replacing(os, "getenv", function(name)
			if name == "XDG_RUNTIME_DIR" then return runtime end
			return getenv(name)
		end, function() return Control.start(opts) end)
	end

	helpers.it("publishes its session from the shipped declaration and asks its own boot", function()
		with_ports(function(ports, root)
			local asked = 0
			local parent = root .. "/" .. require("core.fs._generated.app_dirs").linux.folder_name
			local folder = parent .. "/control"
			assert(uv.fs_mkdir(parent, PRIVATE))
			assert(uv.fs_mkdir(folder, PRIVATE))
			write(folder .. "/reload.result", '{"schema":1,"request_id":"r1","state":"requested","driver_pid":41,'
				.. '"successor_pid":null,"deadline":' .. (os.time() + 600) .. "}\n")
			local session, detail = start(root, { pid = 77, reload = function() end,
				boot_outcome = function() asked = asked + 1; return false, "refused" end })
			helpers.assert_not_nil(session, detail)
			helpers.assert_contains((ports.read(folder .. "/session.json")), '"pid":77,"token":"' .. session.token .. '"')
			helpers.assert_eq(asked, 1)
			helpers.assert_contains((ports.read(folder .. "/reload.result")), '"state":"refused","driver_pid":77,"reason":"refused"')
			helpers.assert_eq({ session:stop(), ports.exists(folder .. "/session.json") }, { true, false })
		end)
	end)

	helpers.it("answers the reason instead of raising when it cannot start", function()
		local session, detail = start(nil, { pid = 77, reload = function() end })
		helpers.assert_nil(session)
		helpers.assert_eq(detail, "XDG_RUNTIME_DIR is not set")
	end)
end)
