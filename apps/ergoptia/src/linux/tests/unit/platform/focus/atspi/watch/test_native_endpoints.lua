--- tests/unit/platform/focus/atspi/watch/test_native_endpoints.lua

--- ==============================================================================
--- MODULE: Native Focus Endpoint Tests
--- DESCRIPTION:
--- The private folder and the two pipes between the daemon and its focus worker,
--- on the real kernel: who may open them, what a read or a write gives, and that
--- nothing stays behind, including after a refusal at any step.
--- ==============================================================================

local helpers = require("tests.helpers")
local Paths = require("core.fs.engine.paths")
local Timings = require("core.timing.engine.timings")

-- The endpoints are made through LuaJIT's FFI, which stock Lua has not.
if not pcall(require, "ffi") then
	helpers.describe("native focus endpoints", function()
		helpers.it("exist only under LuaJIT", function() helpers.assert_eq(rawget(_G, "jit"), nil) end)
	end)
	return
end

local uv = require("luv")
local Endpoints = require("tests.support.platform.atspi_watch.endpoints")
local Files = require("tests.support.platform.module_files")
local EINTR, EIO, EAGAIN = 4, 5, 11
local READ_SIZE = 4096
local PERMISSIONS = 4096

--- The permission bits of a path, nil when it does not exist.
local function permissions(path)
	local stat = uv.fs_stat(path)
	return stat and stat.mode % PERMISSIONS
end

--- Opens the worker's end of the events pipe for a body.
local function with_writer(transport, body)
	local writer = assert(uv.fs_open(transport.events_path, "w", 0))
	local ok, reason = pcall(body, writer)
	assert(uv.fs_close(writer))
	if not ok then error(reason, 0) end
end

helpers.describe("native focus endpoints: a private pair", function()
	helpers.it("belongs to this user alone and is never inherited", function()
		Endpoints.with(function(transport)
			helpers.assert_nil(transport.error)
			helpers.assert_true(transport.directory:match("^/tmp/[%w%-]+$") ~= nil, transport.directory)
			helpers.assert_eq(permissions(transport.directory), tonumber("700", 8))
			helpers.assert_eq({ transport.events_path, transport.control_path },
				{ transport.directory .. "/events", transport.directory .. "/control" })
			for _, path in ipairs({ transport.events_path, transport.control_path }) do
				helpers.assert_eq(permissions(path), tonumber("600", 8), path)
				helpers.assert_eq(uv.fs_stat(path).type, "fifo", path)
			end
			helpers.assert_eq(Endpoints.descriptor(transport.events_path), { access = 0, nonblock = true, cloexec = true })
			helpers.assert_eq(Endpoints.descriptor(transport.control_path), { access = 2, nonblock = true, cloexec = true },
				"held for writing without a reader: the worker opens its end later")
		end)
	end)

	helpers.it("keeps its folder private whatever the umask", function()
		local narrowed = 0
		Endpoints.with(function(transport)
			helpers.assert_eq(permissions(transport.directory), tonumber("700", 8))
			helpers.assert_eq(narrowed, 1)
		end, nil, { fs_mkdtemp = function(template)
			local folder = assert(uv.fs_mkdtemp(template))
			assert(uv.fs_chmod(folder, tonumber("755", 8)))
			narrowed = narrowed + 1
			return folder
		end })
	end)

	helpers.it("closes both ends and removes every name", function()
		Endpoints.with(function(transport)
			local directory, events, control = transport.directory, transport.events_path, transport.control_path
			helpers.assert_eq(transport.close(), true)
			helpers.assert_nil(Endpoints.descriptor(events))
			helpers.assert_nil(Endpoints.descriptor(control))
			helpers.assert_eq(transport.close(), true, "closing again closes nothing")
			helpers.assert_eq(transport.cleanup(), true)
			helpers.assert_nil(uv.fs_stat(directory))
			helpers.assert_eq(transport.cleanup(), true, "removing again removes nothing")
		end)
	end)

	helpers.it("stays usable once its names are gone", function()
		Endpoints.with(function(transport)
			with_writer(transport, function(writer)
				helpers.assert_eq(transport.cleanup(), true)
				assert(uv.fs_write(writer, "frame\n"))
				helpers.assert_eq(transport.read(), "frame\n")
			end)
		end)
	end)

	helpers.it("starts the worker of this driver with this interpreter", function()
		Endpoints.with(function(transport)
			local executable, arguments = transport.command()
			helpers.assert_eq(executable, uv.exepath())
			helpers.assert_eq(arguments, { Paths.driver_root() .. Files.below_driver("platform.focus.atspi_focus_watch_worker"),
				transport.events_path, tostring(uv.os_getpid()), tostring(Timings.ms("privacy", "focus_settle_ms")),
				transport.control_path, Paths.shared_root() })
		end)
	end)

	helpers.it("says which part of the worker's command is missing", function()
		Endpoints.with(function(transport)
			local ok, reason = pcall(transport.command)
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(reason):find("interpreter", 1, true) ~= nil, tostring(reason))
		end, nil, { exepath = function() return nil end })
		local shared_root = Paths.shared_root
		Paths.shared_root = function() return nil end
		local reason = nil
		Endpoints.with(function(transport) reason = select(2, pcall(transport.command)) end)
		Paths.shared_root = shared_root
		helpers.assert_true(tostring(reason):find("shared Lua", 1, true) ~= nil, tostring(reason))
	end)
end)

helpers.describe("native focus endpoints: reading and asking", function()
	helpers.it("tells no worker, no news and news apart", function()
		Endpoints.with(function(transport)
			helpers.assert_eq({ transport.read() == nil, select(2, transport.read()) }, { true, "eof" })
			with_writer(transport, function(writer)
				helpers.assert_eq({ transport.read() == nil, select(2, transport.read()) }, { true, "again" })
				assert(uv.fs_write(writer, ("x"):rep(READ_SIZE + 10)))
				helpers.assert_eq(#transport.read(), READ_SIZE, "one read never passes its buffer")
				helpers.assert_eq(#transport.read(), 10)
				assert(uv.fs_write(writer, "x"))
				helpers.assert_eq(transport.read(), "x", "a single byte is news")
			end)
			transport.close()
			helpers.assert_eq({ transport.read() == nil, select(2, transport.read()) }, { true, "closed" })
		end)
	end)

	helpers.it("takes an interrupted read for no data yet, and any other refusal for the end", function()
		for errno, expected in pairs({ [EINTR] = { "" }, [EAGAIN] = { nil, "again" }, [EIO] = { nil, "read failed" } }) do
			Endpoints.with(function(transport)
				local chunk, status = transport.read()
				helpers.assert_eq(chunk, expected[1], "errno " .. errno)
				helpers.assert_eq(status, expected[2], "errno " .. errno)
			end, { read = function() return -1 end, errno = errno })
		end
	end)

	helpers.it("writes each request whole, and says so", function()
		Endpoints.with(function(transport)
			local reader = assert(uv.fs_open(transport.control_path, "r", 0))
			helpers.assert_eq({ transport.request(1), transport.request(2, true), transport.request(3, false) }, { true, true, true })
			helpers.assert_eq(uv.fs_read(reader, 64), "R1\nS2\nR3\n")
			assert(uv.fs_close(reader))
			local sent = 0
			while transport.request(1000000) and sent < 100000 do sent = sent + 1 end
			helpers.assert_eq(transport.request(1000000), false, "a full pipe takes no request")
			transport.close()
			helpers.assert_eq(transport.request(1), false, "nor does a closed one")
		end)
		Endpoints.with(function(transport)
			helpers.assert_eq(transport.request(12), false, "a request cut short was not sent")
		end, { write = function(_, text) return #text - 1 end })
	end)

	helpers.it("announces a paste by its number and its length", function()
		Endpoints.with(function(transport)
			local reader = assert(uv.fs_open(transport.control_path, "r", 0))
			helpers.assert_eq(transport.announce_paste(3, 12), true)
			helpers.assert_eq(uv.fs_read(reader, 64), "P3:12\n")
			assert(uv.fs_close(reader))
			transport.close()
			helpers.assert_eq(transport.announce_paste(4, 1), false)
		end)
	end)

	helpers.it("waits on its own pipe only, for news to read", function()
		local waits = {}
		Endpoints.with(function(transport)
			local descriptor = nil
			for name in uv.fs_scandir_next, assert(uv.fs_scandir("/proc/self/fd")) do
				if uv.fs_readlink("/proc/self/fd/" .. name) == transport.events_path then descriptor = tonumber(name) end
			end
			transport.wait(30)
			helpers.assert_eq(waits, { { descriptor, 1, 1, 30 } })
			transport.close()
			transport.wait(5)
			helpers.assert_true(waits[2][1] < 0, "a closed pipe only lets the time pass")
		end, { poll = function(awaited, count, longest_ms)
			waits[#waits + 1] = { awaited[0].fd, awaited[0].events, count, longest_ms }
			return 0
		end })
	end)
end)

helpers.describe("native focus endpoints: refusals", function()
	--- Whether an allocation refused, leaving nothing open and no name.
	local function assert_nothing_left(name, c_calls, uv_calls)
		Endpoints.with(function(transport)
			helpers.assert_true(type(transport.error) == "string" and transport.error ~= "", name .. " is an error")
			helpers.assert_nil(Endpoints.descriptor(transport.events_path), name)
			helpers.assert_nil(Endpoints.descriptor(transport.control_path), name)
			helpers.assert_nil(uv.fs_stat(transport.directory), name .. ": its folder is removed")
			helpers.assert_nil(transport.read, name .. ": nothing to read")
		end, c_calls, uv_calls)
	end

	helpers.it("leaves nothing behind when a step is refused", function()
		local ffi = require("ffi")
		assert_nothing_left("an unprotected folder", nil, { fs_chmod = function() return nil, "EPERM" end })
		for refused = 1, 2 do
			for call, native in pairs({ mkfifo = function(path, mode) return ffi.C.mkfifo(path, mode) end,
				open = function(path, flags) return ffi.C.open(path, flags) end }) do
				local calls = 0
				assert_nothing_left(call .. " " .. refused, { [call] = function(...)
					calls = calls + 1
					return calls == refused and -1 or native(...)
				end })
			end
		end
	end)

	helpers.it("closes only descriptors it opened, 0 included", function()
		for first, expected in pairs({ [0] = { 0, 1 }, [-1] = {} }) do
			local closed, following = {}, first
			Endpoints.with(function(transport)
				helpers.assert_eq(transport.error == nil, first == 0)
				transport.close()
				helpers.assert_eq(closed, expected)
			end, {
				open = function() following = following + 1; return following - 1 end,
				close = function(descriptor) closed[#closed + 1] = descriptor; return 0 end,
			})
		end
	end)

	helpers.it("keeps owing a name it could not remove, not one that is gone", function()
		for _, call in ipairs({ "fs_unlink", "fs_rmdir" }) do
			local refusal = nil
			Endpoints.with(function(transport)
				refusal = "EBUSY"
				helpers.assert_eq(transport.cleanup(), false, call)
				helpers.assert_true(uv.fs_stat(transport.directory) ~= nil, call .. ": the folder is still there")
				refusal = nil
				helpers.assert_eq(transport.cleanup(), true, call .. " accepted later")
				helpers.assert_nil(uv.fs_stat(transport.directory))
			end, nil, { [call] = function(path)
				if refusal then return nil, refusal .. ": injected", refusal end
				return uv[call](path)
			end })
		end
		Endpoints.with(function(transport)
			assert(uv.fs_unlink(transport.events_path))
			assert(uv.fs_unlink(transport.control_path))
			assert(uv.fs_rmdir(transport.directory))
			helpers.assert_eq(transport.cleanup(), true, "another process removed them")
		end)
	end)

	helpers.it("refuses a watcher without a private folder", function()
		local Scope = require("tests.support.platform.atspi_watch.scope")
		local spawned = 0
		local watch = require("platform.focus.atspi_focus_watch").new({ start_process = function() spawned = spawned + 1 end })
		Scope.run({ modules = { luv = setmetatable({ fs_mkdtemp = function() return nil, "ENOSPC" end }, { __index = uv }) } },
			function() helpers.assert_eq(watch.start(), false) end)
		helpers.assert_eq(spawned, 0)
		helpers.assert_eq(watch.is_settled(), true)
	end)
end)
