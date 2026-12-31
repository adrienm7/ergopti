--- platform/input/evdev_reader.lua

--- ==============================================================================
--- MODULE: evdev Reader (Linux)
--- DESCRIPTION:
--- The input side of the keystroke path: opens /dev/input/eventN directly, takes
--- EVIOCGRAB when the daemon needs to own the stream, and hands decoded events
--- back one at a time without ever blocking.
---
--- WHY THIS REPLACES A SUBPROCESS:
--- Capture used to scrape the TEXT output of `evtest --grab` (or `libinput
--- debug-events`) through io.popen. That had four defects at once, and they were
--- not independent:
---   1. A blocking `pipe:read("*l")`. The tray, the periodic tick, the file
---      watchers and the window cache advanced only when a key arrived — the
---      exact opposite of what the daemon's own header promised.
---   2. A binary dependency. `evtest` had to exist, and the daemon refused to
---      start without it. `libinput debug-events` additionally masks keycodes
---      unless it is given --show-keycodes, which it was not.
---   3. Lossy parsing. Re-emission under a grab has to be exact, and a regex
---      over prose loses whatever the prose does not spell out.
---   4. No control. EVIOCGRAB belonged to a child process, so the daemon could
---      not release it, could not re-take it after the device came back, and
---      could not know whether it had ever been taken.
--- Reading the fd ourselves removes all four, and it is what keyd, kanata, kmonad
--- and xremap do for the same reasons.
---
--- FEATURES & RATIONALE:
--- 1. O_NONBLOCK, always. read() returning "nothing right now" is what makes the
---    event loop an event loop instead of a keystroke-driven one. poll() is
---    offered for a caller that wants to sleep until input rather than spin.
--- 2. Swappable syscall backend, same seam as the uinput writer. Production binds
---    LuaJIT FFI; tests bind a recorder. Without it, "the grab is taken before
---    the first read" could only ever be verified on hardware, and "the keyboard
---    still works" is not an assertion.
--- 3. The grab needs no unwind handler. EVIOCGRAB is bound to the open file,
---    and the kernel drops it when the last descriptor on that file closes —
---    including when the process dies, however it dies. That holds only while
---    the daemon is the file's sole holder, so the device is opened O_CLOEXEC:
---    otherwise every child the daemon starts (`xdg-open … &`, a gesture's
---    application, the update relay) inherits a copy, and a daemon that dies
---    while one runs leaves the keyboard grabbed by a process that never reads
---    it. This module deliberately does not carry a signal-handler or __gc
---    mechanism that would only pretend to add safety.
--- 4. Decoding is not here. platform/input/event.lua owns the struct in both
---    directions, so the size comes from ffi.sizeof rather than from a comment
---    asserting 24 bytes.
--- ==============================================================================

local M = {}
local original_source_owner_ports = {}
local original_reconciliation_ports = {}

local Logger = require("core.logger.engine.shim")
local InputEvent = require("platform.input.event")
local EvdevAbs = require("platform.input.keycodes.evdev_abs")
local HeldKeyRelease = require("platform.input.held_key_release")

local LOG = "platform.input.evdev_reader"




-- ===========================================
-- ===========================================
-- ======= 1/ Kernel constants ===============
-- ===========================================
-- ===========================================

-- open(2) flags, asm-generic values (x86_64 and arm64). O_RDONLY is 0.
local O_NONBLOCK = 0x0800
-- Closes the descriptor in every child at exec, so no child can keep the grab.
local O_CLOEXEC  = 0x80000

-- EVIOCGRAB = _IOW('E', 0x90, int)
--   (1 << 30) | (sizeof(int) << 16) | ('E' << 8) | 0x90
--   0x40000000 |     0x00040000     |   0x4500   |  0x90  = 0x40044590
-- Argument: 1 takes the grab, 0 releases it.
local EVIOCGRAB = 0x40044590
local GRAB_ON   = 1
local GRAB_OFF  = 0

-- Variable-length _IOR requests used to rebuild kernel state after queue loss.
local IOC_READ = 0x80000000
local EVDEV_IOCTL_TYPE = 0x45
local EVIOCGKEY_NR = 0x18
local EVIOCGLED_NR = 0x19
local EVIOCGBIT_NR = 0x20
local KEY_MAX = InputEvent.KEY_MAX
local EVENT_TYPE_BYTES = 4 -- EV_MAX is 0x1f: one complete event-type bitmap.
-- EVIOCGMTSLOTS(len): a __u32 axis code in, then one __s32 per slot out.
local EVIOCGMTSLOTS_NR = 0x0a
-- EVIOCGABS(abs) = _IOR('E', 0x40 + abs, struct input_absinfo): six __s32.
-- The axis codes and the slot bound: common/platform/input/keycodes/evdev_abs.lua.
local EVIOCGABS_BASE = 0x80184540

-- poll(2) event mask for "there is something to read".
local POLLIN = 0x001

-- How many struct reads one drain may perform before yielding to the caller.
-- A bound rather than a limit: under autorepeat the kernel can hand back events
-- faster than the loop consumes them, and an unbounded drain would starve the
-- tray and the periodic tick — the very defect this module exists to remove.
local MAX_EVENTS_PER_DRAIN = 256

--- The device this daemon grabs: the keyboard, or the remap daemon's output.
M.KEYBOARD = "keyboard"

--- The device it only watches: a pointer, for the click that moves the caret.
M.POINTER = "pointer"

--- The touchpad, read for gestures and NEVER grabbed.
---
--- The grab is right for the keyboard, where every keystroke has to be swallowed
--- and re-emitted. It would be wrong here: taking the touchpad from the
--- compositor leaves the user with a dead cursor, and evdev is broadcast, so
--- reading in parallel costs nothing. libinput never calls EVIOCGRAB for the same
--- reason — the caller owns the fd.
M.TOUCHPAD = "touchpad"




-- ===========================================
-- ===========================================
-- ======= 2/ Backend seam ===================
-- ===========================================
-- ===========================================

-- The syscall surface, as a table so tests can replace it wholesale. nil until
-- someone binds one.
local _backend = nil
local _native_backend, _native_ports = nil, nil
local _busy, _native_debt = false, false
local _generation = 0
local _events = setmetatable({}, { __mode = "kv" })
-- A receipt keeps its record, and the hook keeps an event's receipt for as long
-- as the event lives. The record therefore refers to its event weakly: held
-- strongly, the three kept one another alive and every key typed since the
-- daemon started stayed in memory, about 2.6 KB each. Lua's weak keys do not
-- break a cycle through their own values.
local WEAK_VALUES = { __mode = "v" }
local _receipts = setmetatable({}, { __mode = "k" })
local _held_receipts = setmetatable({}, { __mode = "k" })
local _source_owners = setmetatable({}, { __mode = "k" })
local _codec = {}
for _, name in ipairs({ "decode", "native_size", "unpack_u16_le", "unpack_i32_le", "unpack_uint_le", "EV_KEY", "EV_SYN" }) do
	_codec[name] = rawget(InputEvent, name)
end
local EVENT_FIELDS = { "type", "code", "value", "seconds", "microseconds", "timestamp_us" }
local EVENT_FIELD_SET = {}
for _, field in ipairs(EVENT_FIELDS) do EVENT_FIELD_SET[field] = true end
local SYN_DROPPED = 3
local SYN_REPORT = 0

-- Open descriptors, by caller-owned slot. A machine may expose several physical
-- keyboards and pointers; slots keep their handles and grab state independent.
-- One module rather than one per source because the syscall surface, struct and
-- drain are identical; the hook decides which keyboard slots are grabbed and
-- keeps pointer slots read-only.
local _slots = {}

-- Descriptors handed to the multi-source wait, reused so a wait allocates nothing.
local _wait_fds = {}
-- Wait companions that failed once and are no longer polled.
local _refused_companions = setmetatable({}, { __mode = "k" })
-- The companions opened for the current wait and their record groups, reused
-- like _wait_fds: group i is { records = …, count = … } for opened[i].
local _wait_opened = {}
local _wait_groups = {}
local NO_COMPANIONS = {}

--- The state for a slot, created on first use.
--- @param slot string|nil Defaults to the keyboard.
--- @return table { fd, grabbed, path, close_error }
local function state(slot)
	local key = slot or M.KEYBOARD
	local entry = _slots[key]
	if not entry then
		entry = { fd = nil, grabbed = false, path = nil, generation = 0, read_epoch = 0, synchronized = false }
		_slots[key] = entry
	end
	return entry
end

--- Replaces the syscall backend. Test seam.
---
--- A backend implements:
---   open(path, flags)        → handle|nil, err
---   ioctl(handle, req, arg)  → boolean
---   read_event_bits(fd, req, count) → string|nil (full event-type bitmap)
---   read_abs(fd, req)        → table|nil, reason (struct input_absinfo, 6 integers)
---   read_mt_slots(fd, req, code, count) → table|nil, reason (count slot values)
---   read(handle, count)      → string|nil, "would_block"|"fatal"|nil, reason
---   poll(handle, timeout_ms) → boolean      (true when readable)
---   close(handle)            → true|nil on completion, false, reason on failure
---   device_number(handle)    → integer|nil (st_rdev of a character device; optional)
---   release_keys(path, codes) → boolean, reason (the held keys go up for every reader; optional)
--- A normally returning void backend acknowledges completion. Exceptions and
--- explicit failures retire the handle and fence its slot until process restart;
--- close(2) may have released it already, so retrying could close a reused fd.
--- @param backend table|nil
function M._set_backend(backend)
	if _busy or _native_debt then return false end
	if _native_backend ~= nil then
		for _, entry in pairs(_slots) do if entry.fd ~= nil then return false end end
	end
	_backend = backend
	_native_backend, _native_ports = nil, nil
	_slots = {}
	Logger.debug(LOG, "Backend replaced: %s.", backend and "custom" or "none")
end

--- Drops the backend after acknowledged native retirement. Test seam.
function M._reset_backend()
	if _busy or _native_debt then return false end
	if _native_backend ~= nil then
		for slot in pairs(_slots) do if M.close(slot) ~= true then return false end end
	else
		_busy = true
		for _, entry in pairs(_slots) do
			if entry.fd and _backend and _backend.close then pcall(_backend.close, entry.fd) end
		end
		_busy = false
	end
	_backend = nil
	_native_backend, _native_ports = nil, nil
	_slots = {}
	Logger.debug(LOG, "Backend reset.")
end

--- Builds the LuaJIT FFI backend, or nil when FFI is unavailable.
---
--- Isolated so requiring this module never depends on the interpreter: plain Lua
--- (what developers run) has no ffi, LuaJIT (what CI and the daemon run) does,
--- and neither should fail to LOAD the module.
--- @return table|nil backend, string|nil err
local function build_ffi_backend()
	local ok_ffi, ffi = pcall(require, "ffi")
	if not ok_ffi or type(ffi) ~= "table" then
		return nil, "LuaJIT FFI unavailable"
	end

	local ok_cdef, cdef_err = pcall(ffi.cdef, [[
		int open(const char *pathname, int flags, ...);
		int close(int fd);
		int ioctl(int fd, unsigned long request, ...);
		long read(int fd, void *buf, unsigned long count);
		long write(int fd, const void *buf, unsigned long count);
		struct pollfd;
		int poll(struct pollfd *fds, unsigned long nfds, int timeout);
	]])
	-- On its own: a refused struct drops the whole text it is in, and with the
	-- accessibility transport loaded first the reader had no ioctl: no keyboard.
	pcall(ffi.cdef, "struct pollfd { int fd; short events; short revents; };")
	-- A second require would redefine the same symbols; that raises rather than
	-- being a no-op, and it is not an error.
	if not ok_cdef and not tostring(cdef_err):find("redefin", 1, true) then
		return nil, "ffi.cdef failed: " .. tostring(cdef_err)
	end

	-- One buffer for the lifetime of the backend. Allocating per read would put
	-- a GC allocation on the keystroke path for no benefit; the bytes are copied
	-- into a Lua string before the next read can overwrite them.
	local size = _codec.native_size()
	local buf  = ffi.new("char[?]", size)
	local pfd  = ffi.new("struct pollfd[1]")
	local many_capacity = 8
	local many = ffi.new("struct pollfd[?]", many_capacity)
	local native_open, native_close, native_ioctl = ffi.C.open, ffi.C.close, ffi.C.ioctl
	local native_read, native_poll = ffi.C.read, ffi.C.poll
	local native_cast, native_new, native_string, native_errno = ffi.cast, ffi.new, ffi.string, ffi.errno

	return {
		open = function(path, flags)
			local fd = native_open(path, flags)
			if fd < 0 then return nil, "open failed" end
			return fd
		end,
		ioctl = function(fd, request, arg)
			return native_ioctl(fd, request, native_cast("int", arg or 0)) >= 0
		end,
		read_bits = function(fd, request, count)
			local bits = native_new("uint8_t[?]", count)
			local copied = tonumber(native_ioctl(fd, request, bits))
			if copied ~= count then return nil, "state ioctl did not acknowledge the full bitset" end
			return native_string(bits, count)
		end,
		read_owned_key_bits = function(fd, request, count)
			local bits = native_new("uint8_t[?]", count)
			local copied = tonumber(native_ioctl(fd, request, bits))
			if copied ~= count then return nil, "pressed-key ioctl did not acknowledge the full bitset" end
			return native_string(bits, count)
		end,
		read_event_bits = function(fd, request, count)
			local bits = native_new("uint8_t[?]", count)
			local copied = tonumber(native_ioctl(fd, request, bits))
			if copied ~= count then return nil, "event-type ioctl did not acknowledge the full bitset" end
			return native_string(bits, count)
		end,
		read_abs = function(fd, request)
			local info = native_new("int32_t[6]")
			if tonumber(native_ioctl(fd, request, info)) ~= 0 then
				return nil, "EVIOCGABS failed (errno=" .. tostring(native_errno()) .. ")"
			end
			local values = {}
			for index = 0, 5 do values[index + 1] = tonumber(info[index]) end
			return values
		end,
		read_mt_slots = function(fd, request, code, count)
			local values = native_new("int32_t[?]", count + 1)
			values[0] = code
			if tonumber(native_ioctl(fd, request, values)) ~= 0 then
				return nil, "EVIOCGMTSLOTS failed (errno=" .. tostring(native_errno()) .. ")"
			end
			local slots = {}
			for index = 1, count do slots[index] = tonumber(values[index]) end
			return slots
		end,
		read = function(fd, count)
			local got = tonumber(native_read(fd, buf, count))
			if not got then return nil, "fatal", "read returned no result" end
			if got < 0 then
				local errno = native_errno()
				if errno == 11 or errno == 4 then
					return nil, "would_block", errno == 11 and "EAGAIN" or "EINTR"
				end
				return nil, "fatal", "read failed (errno=" .. tostring(errno) .. ")"
			end
			if got == 0 then return nil, "fatal", "device returned EOF" end
			if got < count then
				return nil, "fatal", string.format("short input_event read (%d/%d bytes)", got, count)
			end
			return native_string(buf, got)
		end,
		poll = function(fd, timeout_ms)
			pfd[0].fd = fd
			pfd[0].events = POLLIN
			pfd[0].revents = 0
			local rc = tonumber(native_poll(pfd, 1, timeout_ms))
			return rc ~= nil and rc > 0
		end,
		-- Waits for any of several descriptors; the idle loop sleeps here instead
		-- of waking to find nothing. One array, regrown on demand, so a wait
		-- allocates nothing in steady state.
		-- `groups` / `group_count`: the companions' own pollfd-shaped records
		-- (the event loop's libuv descriptor, the tray's GLib descriptors), each
		-- { records, count } with records indexed from 0, polled with their own
		-- events and handed back their revents.
		poll_many = function(fds, count, timeout_ms, groups, group_count)
			group_count = groups and group_count or 0
			local total = count
			for group = 1, group_count do total = total + groups[group].count end
			if total > many_capacity then
				many_capacity = total * 2
				many = native_new("struct pollfd[?]", many_capacity)
			end
			for index = 1, count do
				many[index - 1].fd = fds[index]
				many[index - 1].events = POLLIN
				many[index - 1].revents = 0
			end
			local slot = count
			for group = 1, group_count do
				local records = groups[group].records
				for index = 0, groups[group].count - 1 do
					many[slot].fd = records[index].fd
					many[slot].events = records[index].events
					many[slot].revents = 0
					slot = slot + 1
				end
			end
			local rc = tonumber(native_poll(many, total, timeout_ms))
			if rc == nil or rc < 0 then return nil end
			slot = count
			for group = 1, group_count do
				local records = groups[group].records
				for index = 0, groups[group].count - 1 do
					records[index].revents = many[slot].revents
					slot = slot + 1
				end
			end
			local input = false
			for index = 0, count - 1 do
				if many[index].revents ~= 0 then input = true; break end
			end
			return rc > 0, input
		end,
		close = function(fd)
			if native_close(fd) == 0 then return true end
			return false, "close failed (errno=" .. tostring(native_errno()) .. ")"
		end,
		-- fstat(2) through libuv, which takes the same integer descriptor and
		-- spares this module the per-architecture struct stat layout.
		device_number = function(fd)
			local stat = require("luv").fs_fstat(fd)
			if type(stat) ~= "table" or stat.type ~= "char" then return nil end
			return stat.rdev
		end,
		release_keys = HeldKeyRelease.bind(native_open, ffi.C.write, native_close, O_NONBLOCK + O_CLOEXEC),
	}
end

--- Binds the production FFI backend.
--- @return boolean True when a backend is available.
function M.use_ffi_backend()
	if _busy or _native_debt then return false end
	for _, entry in pairs(_slots) do if entry.fd ~= nil then return false end end
	_busy = true
	local called, backend, err = pcall(build_ffi_backend)
	if not called or type(backend) ~= "table" then
		pcall(Logger.debug, LOG, "FFI backend unavailable.")
		_busy = false
		return false
	end
	_backend, _native_backend = backend, backend
	_native_ports = {}
	for _, name in ipairs({ "open", "read", "ioctl", "read_bits", "read_owned_key_bits", "read_event_bits", "read_abs",
		"read_mt_slots", "poll", "close" }) do
		_native_ports[name] = rawget(backend, name)
	end
	pcall(Logger.debug, LOG, "FFI backend bound.")
	_busy = false
	return true
end




-- ===========================================
-- ===========================================
-- ======= 3/ Device lifecycle ===============
-- ===========================================
-- ===========================================

--- True when this reader could plausibly open a device: a backend exists and the
--- node is readable. The temporary read probe never blocks, grabs or retains
--- a descriptor; only open() below owns a live device stream.
--- @param path string Device path, e.g. "/dev/input/event3".
--- @return boolean available, string|nil reason
function M.is_available(path)
	if not _backend and not M.use_ffi_backend() then
		return false, "no LuaJIT FFI on this runtime"
	end
	if type(path) ~= "string" or path == "" then
		return false, "no device path"
	end
	local readable = require("platform.input.device_access").readable(path)
	if not readable then
		return false, path .. " is not readable (is this user in the input group?)"
	end
	return true
end

--- Opens the device for reading, non-blocking.
--- @param path string Device path.
--- @return boolean True when the descriptor is live.
function M.open(path, slot)
	if _busy or _native_debt then return false end
	local st = state(slot)
	if st.close_error then
		Logger.error(LOG, "open(): previous close is not acknowledged: %s.", st.close_error)
		return false, st.close_error
	end
	if st.fd ~= nil then
		Logger.debug(LOG, "open(): already open on %s.", tostring(st.path))
		return true
	end
	if type(path) ~= "string" or path == "" then
		Logger.error(LOG, "open(): a device path is required.")
		return false
	end
	if not _backend and not M.use_ffi_backend() then
		Logger.error(LOG, "open(): no syscall backend — cannot read %s.", path)
		return false
	end
	local backend, open_port = _backend, rawget(_backend, "open")
	if type(open_port) ~= "function" then return false end
	_busy = true
	local called, fd, err = pcall(open_port, path, O_NONBLOCK + O_CLOEXEC)
	if not called or fd == nil or fd == false then
		pcall(Logger.error, LOG, "open(): cannot open %s — %s.", path, tostring(called and err or "backend raised"))
		_busy = false
		return false, called and err or nil
	end
	_generation = _generation + 1
	st.fd, st.path, st.grabbed = fd, path, false
	st.generation, st.read_epoch, st.synchronized = _generation, 0, true
	st.recovery_kind, st.recovery_ready = nil, false
	st.native = rawequal(backend, _native_backend) and type(fd) == "number"
		and fd >= 0 and fd <= 2147483647 and fd % 1 == 0
	st.native_grab = false
	st.native_close = st.native and _native_ports.close or nil
	st.native_ioctl = st.native and _native_ports.ioctl or nil
	st.descriptor_owner = { state = "open", native = st.native, backend = backend, fd = fd, close = st.native_close, ioctl = st.native_ioctl }
	pcall(Logger.success, LOG, "Reading %s (non-blocking).", path)
	_busy = false
	return true
end

--- The owned descriptor's device number (st_rdev, read by fstat on the open
--- descriptor), as the decimal string the shared media contract stores: the
--- device the descriptor reads, never a path or an event-node number.
--- @param slot string|nil
--- @return string|nil device, string|nil reason
function M.device_identity(slot)
	local st = state(slot)
	if st.fd == nil or st.close_error then return nil, "device is not open" end
	local backend, fd, generation = _backend, st.fd, st.generation
	local port = backend and rawget(backend, "device_number")
	if type(port) ~= "function" then return nil, "no device-number port" end
	local called, number = pcall(port, fd)
	if _native_debt or not rawequal(_backend, backend) or not rawequal(_slots[slot or M.KEYBOARD], st)
		or not rawequal(st.fd, fd) or st.generation ~= generation or st.close_error
		or rawget(backend, "device_number") ~= port then return nil, "device changed during identity query" end
	if not called or type(number) ~= "number" or number < 1 or number % 1 ~= 0 or number >= 2 ^ 53 then
		return nil, "the descriptor names no character device"
	end
	return string.format("%.0f", number)
end

--- Takes EVIOCGRAB, so the desktop stops receiving this device entirely. The keys
--- held at that moment are released first.
---
--- The caller must already be able to put every consumed event back. This module
--- cannot check that, so the guard lives at the keyboard hook, which owns both
--- ends; taking the grab here without one leaves the user with a dead keyboard.
--- @return boolean True when the grab is held.
function M.grab(slot)
	if _busy or _native_debt then return false end
	local st = state(slot)
	if st.fd == nil then
		Logger.error(LOG, "grab(): no device open.")
		return false
	end
	if st.grabbed then return true end
	HeldKeyRelease.before_grab(st.path, rawget(_backend, "release_keys"), M.pressed_keys, slot, KEY_MAX)
	local port = rawget(_backend, "ioctl")
	_busy = true
	local called, acknowledged = pcall(port, st.fd, EVIOCGRAB, GRAB_ON)
	if not called or not acknowledged then
		pcall(Logger.error, LOG, "grab(): EVIOCGRAB failed on %s — another process may already hold it.", tostring(st.path))
		_busy = false
		return false
	end
	st.grabbed = true
	st.native_grab = st.native and acknowledged == true
	if st.recovery_kind == "ungrab" then st.recovery_ready = true end
	pcall(Logger.success, LOG, "Grabbed %s — the desktop no longer sees this device.", tostring(st.path))
	_busy = false
	return true
end

--- Releases EVIOCGRAB, returning the device to the desktop.
--- @return boolean True when the device is no longer grabbed.
function M.ungrab(slot)
	if _busy then return false end
	local st = state(slot)
	if st.fd == nil or not st.grabbed then return true end
	st.native_grab = false
	st.synchronized, st.recovery_kind, st.recovery_ready = false, "ungrab", false
	_generation = _generation + 1
	st.generation = _generation
	_busy = true
	local called, acknowledged = pcall(rawget(_backend, "ioctl"), st.fd, EVIOCGRAB, GRAB_OFF)
	if not called or not acknowledged then
		pcall(Logger.warn, LOG, "ungrab(): EVIOCGRAB(0) failed — closing the descriptor will release it.")
		_busy = false
		return false
	end
	st.grabbed = false
	pcall(Logger.done, LOG, "Released %s.", tostring(st.path))
	_busy = false
	return true
end

--- Closes the device, releasing the grab on the way out.
--- @return boolean acknowledged
--- @return string|nil reason
function M.close(slot)
	if _busy then return false end
	local st = state(slot)
	if st.close_error then return false, st.close_error end
	if st.fd == nil then return true end
	_busy = true
	local fd, path, backend = st.fd, st.path, _backend
	local native = st.native == true
	local descriptor_owner = st.descriptor_owner
	if descriptor_owner then descriptor_owner.state = "closing" end
	-- Revoke every receipt before callbacks, and retire this numeric fd once.
	st.fd, st.path, st.native_grab, st.synchronized, st.pending_record = nil, nil, false, false, nil
	_generation = _generation + 1
	st.generation = _generation
	if st.grabbed then pcall(st.native_ioctl or rawget(backend, "ioctl"), fd, EVIOCGRAB, GRAB_OFF) end
	st.grabbed = false
	local called, acknowledged, detail = pcall(st.native_close or rawget(backend, "close"), fd)
	if not called or (native and acknowledged ~= true)
		or (not native and acknowledged ~= nil and acknowledged ~= true) then
		if descriptor_owner then descriptor_owner.state = "debt" end
		st.close_error = tostring(not called and acknowledged or detail or "backend did not acknowledge close")
		if native then _native_debt = true end
		pcall(Logger.error, LOG, "Close of %s is not acknowledged; restart is required.", tostring(path))
		_busy = false
		return false, st.close_error
	end
	if descriptor_owner then descriptor_owner.state = "retired" end
	pcall(Logger.info, LOG, "Closed %s.", tostring(path))
	_busy = false
	return true
end

local retire_original_slot = M.close

--- @return boolean True when a device is open.
function M.is_open(slot)
	return state(slot).fd ~= nil
end

--- @return boolean True when EVIOCGRAB is currently held.
function M.is_grabbed(slot)
	return state(slot).grabbed
end

--- The paths of every device this process holds under EVIOCGRAB, for the
--- field run's session check: a touchpad must never be among them.
--- @return table paths Sorted absolute paths; empty when nothing is grabbed.
function M.grabbed_paths()
	local paths = {}
	for _, entry in pairs(_slots) do
		if entry.grabbed and entry.fd ~= nil and type(entry.path) == "string" then paths[#paths + 1] = entry.path end
	end
	table.sort(paths)
	return paths
end

--- @return string|nil The open device path.
function M.device_path(slot)
	return state(slot).path
end

local function ioctl_read_request(number, count)
	return IOC_READ + count * 0x10000 + EVDEV_IOCTL_TYPE * 0x100 + number
end

--- Queries event types on the acquired descriptor, independently of its pathname.
--- An eventN can be reused between proc discovery and open; its fd identifies
--- the device whose complete stream EVIOCGRAB would remove from the desktop.
--- @param slot string|nil Reader slot.
--- @param event_type integer|nil 0 for event types, 4 for EV_MSC codes.
--- @return number|nil mask, string|nil reason
function M.event_capabilities(slot, event_type)
	if _busy or _native_debt then return nil, "capability query is unavailable" end
	local kind = event_type or 0
	if kind ~= 0 and kind ~= 4 then return nil, "unsupported capability query" end
	local st = state(slot)
	if st.fd == nil or st.close_error then return nil, "device is not open" end
	local backend, fd, generation = _backend, st.fd, st.generation
	local query = type(backend) == "table" and rawget(backend, "read_event_bits")
	if type(query) ~= "function" or st.native and query ~= _native_ports.read_event_bits then
		return nil, "backend cannot query original event capabilities"
	end
	local function current()
		if not rawequal(_backend, backend) or rawget(backend, "read_event_bits") ~= query
			or st.fd ~= fd or st.generation ~= generation or st.close_error then return false end
		if st.native then
			for name, port in pairs(_native_ports) do
				if rawget(backend, name) ~= port then return false end
			end
		end
		return true
	end
	if not current() then return nil, "original capability provider is unavailable" end
	_busy = true
	local called, bytes = pcall(query, fd, ioctl_read_request(EVIOCGBIT_NR + kind, EVENT_TYPE_BYTES), EVENT_TYPE_BYTES)
	_busy = false
	if not called or type(bytes) ~= "string" or #bytes ~= EVENT_TYPE_BYTES or not current() then
		return nil, "event capability query was not acknowledged"
	end
	local mask = 0
	for i = 1, EVENT_TYPE_BYTES do mask = mask + bytes:byte(i) * 256 ^ (i - 1) end
	return mask
end

local function bit_snapshot(slot, number, max_code)
	if _busy then return nil, "native operation is unavailable" end
	local st = state(slot)
	if not st.fd then return nil, "device is not open" end
	if not _backend or type(_backend.read_bits) ~= "function" then
		return nil, "backend cannot query evdev state"
	end
	if number == EVIOCGKEY_NR then st.key_query_epoch = (st.key_query_epoch or 0) + 1 end
	local last = math.max(0, math.floor(tonumber(max_code) or 0))
	local count = math.floor(last / 8) + 1
	_busy = true
	local ok, bytes, err = pcall(_backend.read_bits, st.fd,
		ioctl_read_request(number, count), count)
	_busy = false
	if not ok or type(bytes) ~= "string" or #bytes ~= count then
		return nil, ok and tostring(err or "invalid ioctl bitset") or tostring(bytes)
	end
	local active = {}
	for code = 0, last do
		local byte = bytes:byte(math.floor(code / 8) + 1) or 0
		if math.floor(byte / (2 ^ (code % 8))) % 2 == 1 then active[code] = true end
	end
	return active
end

--- Returns the kernel's current pressed-key snapshot for one open source.
--- @param slot string
--- @param max_code integer
--- @return table|nil, string|nil
function M.pressed_keys(slot, max_code)
	return bit_snapshot(slot, EVIOCGKEY_NR, max_code)
end

--- Returns the kernel's current LED snapshot (Caps/Num/Scroll lock).
--- @param slot string
--- @param max_code integer
--- @return table|nil, string|nil
function M.active_leds(slot, max_code)
	return bit_snapshot(slot, EVIOCGLED_NR, max_code)
end

--- Calls one state-query port of the bound backend on an open source.
--- @param slot string|nil Reader slot.
--- @param port string Backend port name.
--- @return boolean called, any answer, any detail
local function state_query(slot, port, ...)
	if _busy then return false, nil, "native operation is unavailable" end
	local st = state(slot)
	if not st.fd or st.close_error then return false, nil, "device is not open" end
	local query = type(_backend) == "table" and rawget(_backend, port)
	if type(query) ~= "function" then return false, nil, "backend cannot query " .. port end
	_busy = true
	local called, answer, detail = pcall(query, st.fd, ...)
	_busy = false
	if not called then return false, nil, tostring(answer) end
	return true, answer, detail
end

--- Reads one absolute axis's struct input_absinfo (EVIOCGABS) on an open source.
--- @param slot string|nil Reader slot.
--- @param code integer ABS_* axis code.
--- @return table|nil info { value, minimum, maximum, fuzz, flat, resolution }
--- @return string|nil reason
function M.abs_info(slot, code)
	if not EvdevAbs.is_axis(code) then
		return nil, "not an absolute axis code"
	end
	local called, values, detail = state_query(slot, "read_abs", EVIOCGABS_BASE + code)
	if not called then return nil, detail end
	if type(values) ~= "table" then return nil, tostring(detail or "EVIOCGABS gave no answer") end
	for index = 1, 6 do
		if type(values[index]) ~= "number" then return nil, "EVIOCGABS answer is incomplete" end
	end
	return { value = values[1], minimum = values[2], maximum = values[3], fuzz = values[4], flat = values[5],
		resolution = values[6] }
end

--- Reads one multitouch axis in every slot (EVIOCGMTSLOTS) on an open source.
--- The kernel answers the retained value of retired slots too, which is what
--- a reader must know: it omits a later value equal to it.
--- @param slot string|nil Reader slot.
--- @param code integer ABS_MT_* axis code.
--- @param count integer Slots to read (the ABS_MT_SLOT maximum plus one).
--- @return table|nil values Indexed by slot number from 0.
--- @return string|nil reason
function M.mt_slot_values(slot, code, count)
	if not EvdevAbs.is_slot_axis(code) then
		return nil, "not a multitouch slot axis"
	end
	if not EvdevAbs.is_slot_count(count) then
		return nil, "slot count out of range"
	end
	local bytes = 4 * (count + 1)
	local called, values, detail = state_query(slot, "read_mt_slots",
		ioctl_read_request(EVIOCGMTSLOTS_NR, bytes), code, count)
	if not called then return nil, detail end
	if type(values) ~= "table" then return nil, tostring(detail or "EVIOCGMTSLOTS gave no answer") end
	local by_slot = {}
	for index = 1, count do
		if type(values[index]) ~= "number" then return nil, "EVIOCGMTSLOTS answer is incomplete" end
		by_slot[index - 1] = values[index]
	end
	return by_slot
end




-- ===========================================
-- ===========================================
-- ======= 4/ Reading ========================
-- ===========================================
-- ===========================================

--- Blocks until the device has something to read, or the timeout expires.
---
--- Optional: a caller polling on its own schedule never needs it. It exists so an
--- event loop can sleep on input instead of waking to find nothing, which is the
--- difference between an idle daemon costing nothing and one costing a wakeup per
--- tick.
--- @param timeout_ms integer Milliseconds; 0 returns immediately, -1 waits forever.
--- @return boolean True when a read would return data.
function M.wait_readable(timeout_ms, slot)
	if _busy then return false end
	local st = state(slot)
	if not st.fd then return false end
	if type(_backend.poll) ~= "function" then return true end
	_busy = true
	local ok, readable = pcall(_backend.poll, st.fd, timeout_ms or 0)
	_busy = false
	return ok and readable == true
end

--- Blocks until any open source has data, or the timeout expires.
---
--- The daemon's idle loop calls it with every keyboard, pointer and touchpad
--- open, so an idle daemon wakes once per timeout instead of spinning, and a key
--- wakes it at once. Nothing is read: the pump still owns every event.
--- @param timeout_ms integer Milliseconds; 0 returns at once.
--- @param companions table|nil Other event sources polled in the same wait (the
---   event loop's libuv descriptor, the tray's GLib main context), an array of
---   { begin() -> pollfd-shaped records, count, limit_ms; finish() }. limit_ms is
---   how soon the companion has work no descriptor announces (a GLib timer), nil
---   or negative for never; it shortens a longer wait, so a companion whose
---   work can always be due gives it a floor. A companion that raises once is
---   retired for the process; the others stay polled.
--- @return boolean|nil ready True when a source is readable (or in error, so the
---   pump sees and retires it); false on timeout; nil when no wait is possible
---   (busy reader, no open source, or a backend without a multi-descriptor wait),
---   so the caller yields another way instead of treating it as a quiet wait.
--- @return boolean|nil input Whether an input device is what woke it, not a
---   companion; nil when the backend cannot say.
function M.wait_any_readable(timeout_ms, companions)
	if _busy or _native_debt or not _backend then return nil end
	local many = rawget(_backend, "poll_many")
	if type(many) ~= "function" then return nil end
	local count = 0
	for _, st in pairs(_slots) do
		if st.fd ~= nil then
			count = count + 1
			_wait_fds[count] = st.fd
		end
	end
	if count == 0 then return nil end
	for index = count + 1, #_wait_fds do _wait_fds[index] = nil end
	if companions ~= nil then
		if type(companions) ~= "table" then error("wait companions must be an array", 2) end
		for _, companion in ipairs(companions) do
			if type(companion) ~= "table" or type(companion.begin) ~= "function"
				or type(companion.finish) ~= "function" then
				error("a wait companion needs begin() and finish()", 2)
			end
		end
	end
	local opened = 0
	for _, companion in ipairs(companions or NO_COMPANIONS) do
		if not _refused_companions[companion] then
			local begun, records, records_count, limit_ms = pcall(companion.begin)
			if begun then
				opened = opened + 1
				_wait_opened[opened] = companion
				local group = _wait_groups[opened]
				if not group then group = {}; _wait_groups[opened] = group end
				group.records, group.count = records, records and records_count or 0
				if type(limit_ms) == "number" and limit_ms >= 0 and limit_ms < timeout_ms then
					timeout_ms = limit_ms
				end
			else
				-- Retired after one report: the input wait alone stays correct. Its
				-- finish still runs, so a half-opened begin releases what it took.
				pcall(companion.finish)
				_refused_companions[companion] = true
				Logger.error(LOG, "The idle wait companion failed: %s; it is no longer polled.", tostring(records))
			end
		end
	end
	for index = opened + 1, #_wait_opened do _wait_opened[index] = nil end
	_busy = true
	local ok, ready, input = pcall(many, _wait_fds, count, timeout_ms, opened > 0 and _wait_groups or nil, opened)
	_busy = false
	for index = 1, opened do
		local companion = _wait_opened[index]
		_wait_groups[index].records = nil
		local finished, failure = pcall(companion.finish)
		if not finished then
			_refused_companions[companion] = true
			Logger.error(LOG, "The idle wait companion did not finish: %s; it is no longer polled.", tostring(failure))
		end
	end
	if not ok or type(ready) ~= "boolean" then return nil end
	return ready, input
end

--- Checks private provider/session identity, not an unobserved kernel state lease.
--- @param record table Private original event record.
--- @return boolean current
local function native_session_current(record, staging)
	local st = record.state
	if not staging and (_busy or st.synchronized ~= true
		or record.reconciliation and record.reconciliation.committed ~= true) then return false end
	if _native_debt or not rawequal(_slots[record.slot], st)
		or not rawequal(_backend, record.backend) or not rawequal(_backend, _native_backend)
		or st.fd ~= record.fd or st.generation ~= record.generation
		or st.native ~= true or st.native_grab ~= true or st.grabbed ~= true
		or st.close_error ~= nil then return false end
	for name, port in pairs(_native_ports or {}) do
		if not rawequal(rawget(record.backend, name), port) then return false end
	end
	for name, port in pairs(_codec) do
		if not rawequal(rawget(InputEvent, name), port) then return false end
	end
	return true
end

--- Constructs an opaque source owner without publishing input currency.
--- @param key string|table Original slot.
--- @param st table Private native state.
--- @return table|nil lease Opaque original descriptor identity, never its fd.
--- @return function|nil observer Original private issuer/port/lifetime RAM join.
local function source_owner(key, st)
	local owner = st.descriptor_owner
	local lease = {}
	local record = { state = st, slot = key, descriptor = owner, backend = owner.backend,
		fd = owner.fd, generation = st.generation, input = st.grabbed == true and st.native_grab == true }
	_source_owners[lease] = record
	local open_observer = function(original, capture, current, retire)
		if not rawequal(original, lease) or _source_owners[original] ~= record
			or getmetatable(original) ~= nil or next(original) ~= nil
			or capture ~= original_source_owner_ports.capture or current ~= original_source_owner_ports.current
			or retire ~= original_source_owner_ports.retire
			or rawget(M, "capture_source_owner") ~= capture or rawget(M, "source_owner_current") ~= current
			or rawget(M, "retire_source") ~= retire or _busy or _native_debt
			or owner.state ~= "open" or not rawequal(_slots[key], st) or not rawequal(st.descriptor_owner, owner)
			or st.fd ~= owner.fd
			or not rawequal(_backend, owner.backend) or not rawequal(_native_backend, owner.backend) then return false end
		for name, port in pairs(_native_ports or {}) do
			if not rawequal(rawget(owner.backend, name), port) then return false end
		end
		return true
	end
	local observer = function(...) return open_observer(...) and st.generation == record.generation end
	record.open_observer, record.observer = open_observer, observer
	return lease, observer
end

--- Captures only this genuine native descriptor's original open lifetime.
--- A pointer may retain cleanup ownership; only a grabbed synchronized keyboard
--- can pass source_owner_current. Neither token proves physical classification.
--- @param slot string|nil Exact already-open Reader slot.
--- @return table|nil lease Opaque original descriptor identity, never its fd.
--- @return function|nil observer Original private issuer/port/lifetime RAM join.
function M.capture_source_owner(slot)
	local key = slot or M.KEYBOARD
	local st = _slots[key]
	local owner = st and st.descriptor_owner
	if _busy or _native_debt or not owner or owner.state ~= "open" or owner.native ~= true
		or st.fd ~= owner.fd or st.native ~= true or not rawequal(_backend, owner.backend)
		or not rawequal(_native_backend, owner.backend) then return nil end
	for name, port in pairs(_native_ports or {}) do if not rawequal(rawget(owner.backend, name), port) then return nil end end
	return source_owner(key, st)
end

--- Observes the original grabbed input session without querying a native provider.
--- @param lease table Exact captured source owner.
--- @param observer function|nil Original private observer for staged cleanup currency.
--- @param capture function|nil Construction-captured original source getter.
--- @param current function|nil Construction-captured original input currency port.
--- @param retire function|nil Construction-captured original retirement port.
--- @return boolean current Native input currency; not physical-device proof.
--- @return boolean|nil cleanup Optional original cleanup currency, never input rights.
--- @return boolean|nil same_open Original descriptor lifetime only; ignores retired input generations.
function M.source_owner_current(lease, observer, capture, current, retire)
	local record = _source_owners[lease]
	local input = record ~= nil and getmetatable(lease) == nil and next(lease) == nil and record.input
		and record.descriptor.state == "open" and rawequal(record.state.descriptor_owner, record.descriptor)
		and native_session_current(record)
	if observer == nil and capture == nil and current == nil and retire == nil then return input end
	-- Only this constructor's registered observer may certify its existing
	-- per-open cleanup lifetime; a pointer still cannot pass the input result.
	local cleanup = record ~= nil and record.observer == observer and type(observer) == "function"
		and capture == original_source_owner_ports.capture and current == original_source_owner_ports.current
		and retire == original_source_owner_ports.retire and observer(lease, capture, current, retire) == true
	local same_open = record ~= nil and record.observer == observer and type(observer) == "function"
		and capture == original_source_owner_ports.capture and current == original_source_owner_ports.current
		and retire == original_source_owner_ports.retire and record.open_observer(lease, capture, current, retire) == true
	return input and cleanup, cleanup, same_open
end

--- Retires only the original descriptor; a reopened slot/FD remains untouched.
--- A prior acknowledged original close is idempotent, while close debt is never retried.
--- @param lease table Exact original descriptor owner.
--- @return boolean acknowledged Original descriptor settled.
function M.retire_source(lease)
	local record = _source_owners[lease]
	if not record or getmetatable(lease) ~= nil or next(lease) ~= nil then return false end
	local owner, st = record.descriptor, record.state
	if owner.state == "retired" then return true end
	if _busy or owner.state ~= "open" or not rawequal(_slots[record.slot], st)
		or not rawequal(st.descriptor_owner, owner) or st.fd ~= owner.fd
		or not rawequal(_backend, owner.backend) or not rawequal(_native_backend, owner.backend)
		or st.native_close ~= owner.close or st.native_ioctl ~= owner.ioctl then return false end
	return retire_original_slot(record.slot) == true and owner.state == "retired"
end

--- Reads the full requested native key bitmap on this exact grabbed session.
--- This is a last-observed per-source state, not a lease excluding later kernel input.
--- Custom providers and ordinary detached pressed_keys tables cannot mint receipts.
--- @param slot string|table|nil Exact reader slot.
--- @param max_code integer|nil Last observed code, defaults to evdev KEY_MAX.
--- @return table|nil capability Opaque native held-state receipt.
function M.capture_pressed_keys(slot, max_code)
	local last = max_code == nil and KEY_MAX or max_code
	if type(last) ~= "number" or last ~= last or last < 0 or last > KEY_MAX or last % 1 ~= 0 then return nil end
	local key = slot or M.KEYBOARD
	local st = _slots[key]
	if not st then return nil end
	local record = { state = st, slot = key, backend = _backend, fd = st.fd,
		generation = st.generation, path = st.path, read_epoch = st.read_epoch, max_code = last }
	if not native_session_current(record) then return nil end
	st.key_query_epoch = (st.key_query_epoch or 0) + 1
	record.query_epoch = st.key_query_epoch
	local count = math.floor(last / 8) + 1
	_busy = true
	local called, bytes = pcall(_native_ports.read_owned_key_bits, record.fd,
		ioctl_read_request(EVIOCGKEY_NR, count), count)
	_busy = false
	if not called or type(bytes) ~= "string" or #bytes ~= count
		or record.read_epoch ~= st.read_epoch or record.query_epoch ~= st.key_query_epoch
		or not native_session_current(record) then return nil end
	local down = {}
	for code = 0, last do
		if math.floor(bytes:byte(math.floor(code / 8) + 1) / (2 ^ (code % 8))) % 2 == 1 then
			down[#down + 1] = code
		end
	end
	record.down = down
	local capability = {}
	_held_receipts[capability] = record
	return capability
end

--- Observes issuer/session/query/read currency without provider callbacks.
--- A later read or pressed-key query revokes this observation even if bytes match.
--- @param capability table Opaque native held-state receipt.
--- @return boolean current
local function held_receipt_current(capability)
	local record = _held_receipts[capability]
	return record ~= nil and record.read_epoch == record.state.read_epoch
		and record.query_epoch == record.state.key_query_epoch and native_session_current(record)
end

function M.pressed_keys_current(capability)
	return held_receipt_current(capability)
end

--- Returns detached observed codes while this exact receipt is current.
--- @param capability table Opaque native held-state receipt.
--- @return table|nil view Never exposes a descriptor, backend or mutable native bitmap.
function M.pressed_keys_view(capability)
	local record = _held_receipts[capability]
	if not held_receipt_current(capability) then return nil end
	local down = {}
	for index, code in ipairs(record.down) do down[index] = code end
	return { source = record.path, slot = record.slot, generation = record.generation,
		read_epoch = record.read_epoch, query_epoch = record.query_epoch,
		max_code = record.max_code, down = down, origin = "native-evdev" }
end

--- Stages fresh native state without admitting any source until restoration acknowledges it.
--- The caller must also keep its logical cohort unpublished throughout the callback.
--- @param slots table Dense native reader slot list, including a recovered source.
--- @param restore function Receives detached snapshots with pending source/held leases.
--- @param originals table|nil Dense original per-open leases, independent of revoked input generations.
--- @return boolean committed
function M.reconcile_sources(slots, restore, originals)
	if _busy or _native_debt or type(slots) ~= "table" or getmetatable(slots) ~= nil
		or #slots == 0 or type(restore) ~= "function" then return false end
	for key in pairs(slots) do
		if type(key) ~= "number" or key % 1 ~= 0 or key < 1 or key > #slots then return false end
	end
	for index = 1, #slots do if rawget(slots, index) == nil then return false end end
	if originals ~= nil then
		if type(originals) ~= "table" or getmetatable(originals) ~= nil or #originals ~= #slots then return false end
		for key in pairs(originals) do
			if type(key) ~= "number" or key % 1 ~= 0 or key < 1 or key > #slots then return false end
		end
		for index = 1, #slots do if rawget(originals, index) == nil then return false end end
	end
	local transaction, records, snapshots, seen, recovering = {}, {}, {}, {}, false
	for index, slot in ipairs(slots) do
		local st = _slots[slot]
		if seen[slot] or not st then return false end
		seen[slot] = true
		local record = { state = st, slot = slot, backend = _backend, fd = st.fd,
			generation = st.generation, path = st.path, read_epoch = st.read_epoch,
			max_code = 0x2ff, reconciliation = transaction }
		if originals then
			local lease = rawget(originals, index)
			local origin = _source_owners[lease]
			if not origin or getmetatable(lease) ~= nil or next(lease) ~= nil
				or not rawequal(origin.slot, slot) or not rawequal(origin.state, st)
				or not rawequal(origin.descriptor, st.descriptor_owner) or origin.fd ~= st.fd
				or origin.descriptor.state ~= "open" or not rawequal(origin.backend, _backend) then return false end
			-- A native ungrab/drop revokes generation, not the original per-open
			-- descriptor. Retain this private join independently of input currency.
			record.original_lease, record.original_owner = lease, origin
		end
		if not native_session_current(record, true) then return false end
		if st.synchronized ~= true then
			if st.recovery_ready ~= true then return false end
			recovering = true
		end
		records[index] = record
	end
	if not recovering then return false end
	_busy = true
	local function current()
		for name, port in pairs(original_reconciliation_ports) do
			if rawget(M, name) ~= port then return false end
		end
		for _, record in ipairs(records) do
			local origin, lease = record.original_owner, record.original_lease
			if origin and (_source_owners[lease] ~= origin or getmetatable(lease) ~= nil or next(lease) ~= nil
				or not rawequal(origin.state, _slots[record.slot]) or not rawequal(origin.slot, record.slot)
				or not rawequal(origin.descriptor, record.state.descriptor_owner)
				or origin.descriptor.state ~= "open" or origin.fd ~= record.state.fd
				or not rawequal(origin.backend, _backend)) then return false end
			if record.read_epoch ~= record.state.read_epoch
				or record.query_epoch and record.query_epoch ~= record.state.key_query_epoch
				or not native_session_current(record, true) then return false end
		end
		return true
	end
	local called, acknowledged = pcall(function()
		for index, record in ipairs(records) do
			local st = record.state
			st.key_query_epoch = (st.key_query_epoch or 0) + 1
			record.query_epoch = st.key_query_epoch
			local bytes = _native_ports.read_owned_key_bits(record.fd, ioctl_read_request(EVIOCGKEY_NR, 96), 96)
			local leds = _native_ports.read_owned_key_bits(record.fd, ioctl_read_request(EVIOCGLED_NR, 2), 2)
			if type(bytes) ~= "string" or #bytes ~= 96 or type(leds) ~= "string" or #leds ~= 2
				or not current() then return false end
			local keys, active, down = {}, {}, {}
			for code = 0, record.max_code do
				if math.floor(bytes:byte(math.floor(code / 8) + 1) / (2 ^ (code % 8))) % 2 == 1 then
					keys[code], down[#down + 1] = true, code
				end
			end
			for code = 0, 15 do
				if math.floor(leds:byte(math.floor(code / 8) + 1) / (2 ^ (code % 8))) % 2 == 1 then active[code] = true end
			end
			record.down = down
			local held = {}; _held_receipts[held] = record
			local lease, observer = source_owner(record.slot, st)
			_source_owners[lease].reconciliation = transaction
			snapshots[index] = { slot = record.slot, source = record.path, keys = keys, leds = active,
				held = held, lease = lease, observer = observer, current = current }
		end
		return restore(snapshots) == true and current()
	end)
	if called and acknowledged == true then
		for _, record in ipairs(records) do
			record.state.synchronized = true
			record.state.recovery_kind, record.state.recovery_ready = nil, false
		end
		transaction.committed = true
	end
	_busy = false
	return transaction.committed == true
end

--- Whether a live decoded object is still the plain row the wire gave.
--- @param event table Decoded event.
--- @param row table Private copy of the wire's fields.
--- @return boolean plain
local function plain_row(event, row)
	if getmetatable(event) ~= nil then return false end
	for field in pairs(event) do if EVENT_FIELD_SET[field] ~= true then return false end end
	for _, field in ipairs(EVENT_FIELDS) do
		if rawget(event, field) ~= row[field] then return false end
	end
	return true
end

--- Rejects replaced, remapped or mutated decoded objects without metatable callbacks.
--- A collected object can no longer be presented or changed: it keeps the verdict
--- it last had, so one seen altered is never accepted again.
--- @param record table Private original event record.
--- @return boolean original
local function original_row(record)
	local event = record.refs.event
	if event ~= nil then record.original = plain_row(event, record.row) end
	return record.original == true
end

--- Reads one event and classifies the absence of one.
--- @return table|nil event
--- @return string status "event" | "would_block" | "fatal" | "closed"
--- @return string|nil reason
function M.read_event(slot)
	if _busy then return nil, "closed", "native operation is unavailable" end
	local st = state(slot)
	if st.fd == nil then return nil, "closed", "device is not open" end
	local backend, fd, generation, path = _backend, st.fd, st.generation, st.path
	st.pending_record = nil
	st.read_epoch = st.read_epoch + 1
	local read_epoch = st.read_epoch
	_busy = true
	local measured, size = pcall(_codec.native_size)
	if not measured or type(size) ~= "number" then
		_busy = false
		M.close(slot)
		return nil, "fatal", "input_event size is unavailable"
	end
	local ok, data, status, reason = pcall(rawget(backend, "read"), fd, size)
	if not ok then
		_busy = false
		local failure = "read raised: " .. tostring(data)
		M.close(slot)
		return nil, "fatal", failure
	end
	if type(data) ~= "string" then
		_busy = false
		if status == "fatal" then
			M.close(slot)
			return nil, "fatal", tostring(reason or "device read failed")
		end
		return nil, "would_block", reason
	end
	if #data ~= size then
		_busy = false
		local failure = string.format("input_event size mismatch (%d/%d bytes)", #data, size)
		M.close(slot)
		return nil, "fatal", failure
	end
	local decoded, event = pcall(_codec.decode, data, size)
	if not decoded or type(event) ~= "table" then
		_busy = false
		M.close(slot)
		return nil, "fatal", "input_event decode failed"
	end
	-- Independent pinned primitives bind provenance to the actual wire bytes,
	-- even if a public codec export was replaced during a callback and restored.
	local long_width, at = (size - 8) / 2, size - 7
	local row = { type = _codec.unpack_u16_le(data, at), code = _codec.unpack_u16_le(data, at + 2),
		value = _codec.unpack_i32_le(data, at + 4), seconds = _codec.unpack_uint_le(data, 1, long_width),
		microseconds = _codec.unpack_uint_le(data, long_width + 1, long_width) }
	row.timestamp_us = row.seconds * 1000000 + row.microseconds
	if row.type == _codec.EV_SYN and row.code == SYN_DROPPED then
		st.synchronized = false
		st.recovery_kind, st.recovery_ready = "drop", false
		_generation = _generation + 1
		st.generation = _generation
	elseif row.type == _codec.EV_SYN and row.code == SYN_REPORT and st.recovery_kind == "drop" then
		st.recovery_ready = true
	end
	_busy = false
	if row.type == _codec.EV_KEY and row.code >= 1 and row.code <= 0x2ff
		and (row.value == 0 or row.value == 1 or row.value == 2) then
		local record = { refs = setmetatable({ event = event }, WEAK_VALUES), row = row, state = st, slot = slot or M.KEYBOARD,
			backend = backend, fd = fd, generation = generation, read_epoch = read_epoch, path = path }
		if native_session_current(record) and original_row(record) then
			st.pending_record = record
			_events[event] = record
		end
	end
	return event, "event", nil
end

--- Drains every event currently available, calling `handler` for each.
---
--- Bounded so one burst cannot monopolize the loop. The handler is called
--- through pcall: an error in the domain callbacks must not abort the drain,
--- because under a grab an aborted drain is input the user typed and never sees.
--- @param handler function Called with (event_table).
--- @return integer Number of events dispatched.
--- @return string status Final read status.
--- @return string|nil reason
function M.drain(handler, slot)
	local st = state(slot)
	if not st.fd or type(handler) ~= "function" then return 0, "closed", "device is not open" end
	local count = 0
	for _ = 1, MAX_EVENTS_PER_DRAIN do
		local ev, status, reason = M.read_event(slot)
		if not ev then return count, status, reason end
		count = count + 1
		local ok, err = pcall(handler, ev)
		if not ok then
			Logger.error(LOG, "drain(): handler failed on type=%d value=%d — %s.",
				ev.type, ev.value, tostring(err))
		end
	end
	return count, "bounded", nil
end

--- Captures only the exact current object issued by this native grabbed reader.
--- Custom backends and caller-created decoded tables cannot acquire authority.
--- @param event table Actual decoded event returned by read_event.
--- @param slot string|nil Exact reader slot.
--- @return table|nil capability Opaque native-origin receipt, not a hardware-class claim.
function M.capture_event(event, slot)
	local record = _events[event]
	if not record or not rawequal(record.slot, slot or M.KEYBOARD) or record.read_epoch ~= record.state.read_epoch
		or not native_session_current(record) or not original_row(record) then return nil end
	local capability = record.refs.capability
	if capability == nil then
		capability = {}
		record.refs.capability = capability
		_receipts[capability] = record
	end
	return capability
end

--- Holds back a current event across later reads, or lets it go: a home row key
--- still undecided keeps the ones after it. The session it was read in revokes it.
--- @param capability table Opaque native-origin receipt.
--- @param held boolean
function M.retain_event(capability, held)
	if not held or M.event_current(capability) then _receipts[capability].retained = held or nil end
end

--- Observes this exact event before the next read, without native callbacks.
--- @param capability table Opaque native-origin receipt.
--- @return boolean current
function M.event_current(capability)
	local record = _receipts[capability]
	return record ~= nil and rawequal(capability, record.refs.capability)
		and (record.retained or record.read_epoch == record.state.read_epoch) and native_session_current(record) and original_row(record)
end

--- Returns detached original facts while the exact event/session is current.
--- @param capability table Opaque native-origin receipt.
--- @return table|nil view Never exposes the descriptor or backend.
function M.event_view(capability)
	local record = _receipts[capability]
	if not record or not rawequal(capability, record.refs.capability)
		or not record.retained and record.read_epoch ~= record.state.read_epoch
		or not native_session_current(record) or not original_row(record) then return nil end
	local view = { source = record.path, slot = record.slot, generation = record.generation,
		read_epoch = record.read_epoch, origin = "native-evdev" }
	for _, field in ipairs(EVENT_FIELDS) do view[field] = record.row[field] end
	return view
end

--- Preserves original event provenance across later reads in the same session.
--- This proves session currency, not that the original key is still pressed.
--- Revoked by queue loss, ungrab/close, rebind, codec/provider change or native debt.
--- @param capability table Opaque native-origin receipt.
--- @param lease table|nil Exact optional source owner for input admission.
--- @param observer function|nil Exact private source observer, never a public predicate.
--- @param capture function|nil Captured original source getter.
--- @param current function|nil Captured original input currency port.
--- @param retire function|nil Captured original lifetime retirement port.
--- @return boolean current
function M.source_current(capability, lease, observer, capture, current, retire)
	local record = _receipts[capability]
	local valid = record ~= nil and rawequal(capability, record.refs.capability)
		and native_session_current(record) and original_row(record)
	if lease == nil and observer == nil and capture == nil and current == nil and retire == nil then return valid end
	if not valid then return false end
	-- Authenticate the returned source observer against the actual event's private
	-- issuer record; invoking an arbitrary positive returned lambda grants no rights.
	local owned = _source_owners[lease]
	return owned ~= nil and getmetatable(lease) == nil and next(lease) == nil
		and owned.state == record.state and owned.slot == record.slot and owned.generation == record.generation
		and rawequal(owned.descriptor, record.state.descriptor_owner) and owned.observer == observer
		and type(observer) == "function" and capture == original_source_owner_ports.capture
		and current == original_source_owner_ports.current and retire == original_source_owner_ports.retire
		and observer(lease, capture, current, retire) == true
end

--- Reports unknown native retirement without exposing a reusable numeric descriptor.
--- @return boolean pending
function M.has_native_origin_debt()
	return _native_debt == true
end

-- Exposed for the tests that pin the ioctl request and the open flags.
M.EVIOCGRAB  = EVIOCGRAB
M.GRAB_ON    = GRAB_ON
M.GRAB_OFF   = GRAB_OFF
M.O_NONBLOCK = O_NONBLOCK
M.MAX_EVENTS_PER_DRAIN = MAX_EVENTS_PER_DRAIN
M.EVIOCGKEY_NR = EVIOCGKEY_NR
M.EVIOCGLED_NR = EVIOCGLED_NR
M.EVIOCGMTSLOTS_NR = EVIOCGMTSLOTS_NR
M.EVIOCGABS_BASE = EVIOCGABS_BASE

original_source_owner_ports.capture = M.capture_source_owner
original_source_owner_ports.current = M.source_owner_current
original_source_owner_ports.retire = M.retire_source
for _, name in ipairs({ "capture_source_owner", "source_owner_current", "retire_source", "reconcile_sources",
	"capture_pressed_keys", "pressed_keys_view", "pressed_keys_current" }) do
	original_reconciliation_ports[name] = rawget(M, name)
end

return M
