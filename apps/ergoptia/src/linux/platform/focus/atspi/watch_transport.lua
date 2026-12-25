--- platform/focus/atspi/watch_transport.lua

--- ==============================================================================
--- MODULE: The Focus Worker's Private Pipes
--- DESCRIPTION:
--- The two named pipes between the daemon and its resident focus worker
--- (atspi_focus_watch_worker.lua): what the worker reports, and what the daemon
--- asks it. Only the watcher (atspi_focus_watch.lua) opens them.
--- ==============================================================================

local M = {}

local Timings = require("core.timing.engine.timings")
local Paths = require("core.fs.engine.paths")

--- Declares the C calls the pipes need, once per process.
local function declare(ffi)
	ffi.cdef([[
		int mkfifo(const char *path, unsigned int mode);
		int open(const char *path, int flags, ...);
		long read(int fd, void *buffer, unsigned long count);
		long write(int fd, const void *buffer, unsigned long count);
		int close(int fd);
	]])
	-- evdev_reader declares the same structure; whichever loads second is refused.
	pcall(ffi.cdef, "struct pollfd { int fd; short events; short revents; };")
	ffi.cdef("int poll(struct pollfd *fds, unsigned long nfds, int timeout);")
end

--- Adds what closes and removes the pipes.
--- @param transport table The transport under construction.
--- @param owned table { ffi, uv, directory, files, events_fd, control_fd, close_ambiguous }.
local function add_release(transport, owned)
	local ffi, uv = owned.ffi, owned.uv
	function transport.close()
		for _, descriptor in ipairs({ owned.events_fd or -1, owned.control_fd or -1 }) do
			if descriptor >= 0 then
				local called, result = pcall(ffi.C.close, descriptor)
				if not called or result ~= 0 then owned.close_ambiguous = true end
			end
		end
		owned.events_fd, owned.control_fd = nil, nil
		return not owned.close_ambiguous
	end
	function transport.cleanup()
		local accepted = true
		for path in pairs(owned.files) do
			local ok, _, code = uv.fs_unlink(path)
			if ok or code == "ENOENT" then owned.files[path] = nil else accepted = false end
		end
		if next(owned.files) == nil and owned.directory then
			local ok, _, code = uv.fs_rmdir(owned.directory)
			if ok or code == "ENOENT" then owned.directory = nil else accepted = false end
		end
		return accepted and owned.directory == nil
	end
end

--- Creates and opens both pipes.
--- @return boolean allocated
local function allocate(transport, owned)
	local ffi, uv = owned.ffi, owned.uv
	return (pcall(function()
		assert(uv.fs_chmod(owned.directory, 448)) -- 0700, independently of the caller's umask.
		for _, path in ipairs({ transport.events_path, transport.control_path }) do
			assert(ffi.C.mkfifo(path, 384) == 0, "private focus FIFO creation failed") -- 0600.
			owned.files[path] = true
		end
		owned.events_fd = ffi.C.open(transport.events_path, 2048 + 524288) -- O_RDONLY | O_NONBLOCK | O_CLOEXEC.
		assert(owned.events_fd >= 0, "private focus output could not be opened")
		owned.control_fd = ffi.C.open(transport.control_path, 2 + 2048 + 524288) -- O_RDWR | O_NONBLOCK | O_CLOEXEC.
		assert(owned.control_fd >= 0, "private focus control could not be opened")
	end))
end

--- Adds what reads the worker's reports and what asks it.
local function add_messages(transport, owned)
	local ffi = owned.ffi
	local awaited, buffer = ffi.new("struct pollfd[1]"), ffi.new("char[4096]")
	function transport.read()
		if owned.events_fd == nil then return nil, "closed" end
		local count = tonumber(ffi.C.read(owned.events_fd, buffer, 4096))
		if count > 0 then return ffi.string(buffer, count) end
		if count == 0 then return nil, "eof" end
		local code = ffi.errno()
		if code == 11 then return nil, "again" end -- EAGAIN.
		if code == 4 then return "" end -- EINTR retries within the pump's work bound.
		return nil, "read failed"
	end
	--- Sleeps until the worker writes, or for `longest_ms`.
	function transport.wait(longest_ms)
		awaited[0].fd, awaited[0].events = owned.events_fd or -1, 1 -- POLLIN; a negative descriptor only times out.
		ffi.C.poll(awaited, 1, longest_ms)
	end
	local function send(line)
		if owned.control_fd == nil then return false end
		return ffi.C.write(owned.control_fd, line, #line) == #line
	end
	function transport.request(request, selection)
		return send((selection == true and "S" or "R") .. tostring(request) .. "\n")
	end
	function transport.announce_paste(number, length)
		return send("P" .. tostring(number) .. ":" .. tostring(length) .. "\n")
	end
end

--- Allocates only daemon-owned FIFO endpoints with close-on-exec descriptors.
--- @return table transport { events_path, control_path, read, wait, request, announce_paste,
---   command, close, cleanup }; `error` names a refused allocation.
function M.open()
	local ffi, uv = require("ffi"), require("luv")
	declare(ffi)
	local directory = assert(uv.fs_mkdtemp("/tmp/ergopti-focus-XXXXXX"))
	local transport = { directory = directory, events_path = directory .. "/events", control_path = directory .. "/control" }
	-- A failed close is ambiguous: Linux may already have released the number,
	-- so retrying it could close a different owner's descriptor.
	local owned = { ffi = ffi, uv = uv, directory = directory, files = {}, close_ambiguous = false }
	add_release(transport, owned)
	if not allocate(transport, owned) then
		transport.error = "native endpoint allocation failed"
		transport.close()
		transport.cleanup()
		return transport
	end
	add_messages(transport, owned)
	function transport.command()
		local executable = assert(uv.exepath(), "native interpreter identity unavailable")
		local shared_lua = assert(Paths.shared_root(), "shared Lua library unavailable")
		return executable, { Paths.driver_root() .. "/platform/focus/atspi_focus_watch_worker.lua",
			transport.events_path, tostring(uv.os_getpid()),
			tostring(Timings.ms("privacy", "focus_settle_ms")), transport.control_path, shared_lua }
	end
	return transport
end

return M
