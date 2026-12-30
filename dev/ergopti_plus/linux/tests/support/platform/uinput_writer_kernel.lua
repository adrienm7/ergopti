--- tests/support/platform/uinput_writer_kernel.lua

--- ==============================================================================
--- MODULE: Modelled Kernel for the Native Writer
--- DESCRIPTION:
--- A stand-in for LuaJIT's FFI over a small kernel: the uinput node, and the
--- /dev and /sys folders that name the device it creates. The Writer binds it as
--- it binds the real library, so its native backend and its kernel node checks
--- run whole, with no device and on any interpreter.
---
--- FEATURES & RATIONALE:
--- 1. Every call is counted, and the test may answer or disturb the nth next
---    one, which is how a race with the desktop is played.
--- 2. What would crash or corrupt a real process (a read past a buffer, a close
---    of a descriptor nobody holds) is kept in faults.
--- ==============================================================================

local M = {}
local helpers = require("tests.helpers")
local Channel = require("tests.support.platform.uinput_writer_channel")

-- File types of st_mode, errno values and the flags the model understands.
M.DIRECTORY, M.CHARACTER, M.REGULAR, M.SYMLINK = 0x4000, 0x2000, 0x8000, 0xA000
M.ENOENT, M.EIO, M.EACCES = 2, 5, 13
local EBADF, ENOTDIR, EINVAL = 9, 20, 22
local O_DIRECTORY, O_NOFOLLOW, O_PATH = 0x10000, 0x20000, 0x200000
local AT_SYMLINK_NOFOLLOW, AT_EMPTY_PATH = 0x100, 0x1000
local GET_SYSNAME, DEV_SETUP, DEV_CREATE = 0x8040552c, 0x405C5503, 0x5501
local STATX = "ErgoptiStatx107"
-- What Linux fills even when unasked, but for the two bits asked explicitly.
local STATX_ALWAYS, STATX_TYPE, STATX_INO = 0xfff - 0x101, 1, 0x100
local STATX_RESERVED = 0x80000000

--- Whether a flag word carries one flag.
local function has(flags, flag) return math.floor(flags / flag) % 2 == 1 end




-- ============================================
-- ============================================
-- ======= 1/ The tree ========================
-- ============================================
-- ============================================

--- Creates one file of the tree.
local function file(kernel, kind, fields)
	kernel.next_inode = kernel.next_inode + 1
	local node = { ino = kernel.next_inode, kind = kind, dev_major = 0, dev_minor = 6, rdev_major = 0, rdev_minor = 0 }
	if kind == M.DIRECTORY then node.children = {} end
	for name, value in pairs(fields or {}) do node[name] = value end
	return node
end

--- Adds a file under a folder given by its absolute path, creating the folders between.
local function add(kernel, folder, name, kind, fields)
	local parent = kernel.root
	for part in folder:gmatch("[^/]+") do
		parent.children[part] = parent.children[part] or file(kernel, M.DIRECTORY)
		parent = parent.children[part]
	end
	parent.children[name] = file(kernel, kind, fields)
	return parent.children[name]
end

--- Reports one file into a statx buffer.
local function report(kernel, node, mask, buffer)
	local filled = STATX_ALWAYS
	if has(mask, STATX_TYPE) then filled = filled + STATX_TYPE end
	if has(mask, STATX_INO) then filled = filled + STATX_INO end
	local target = buffer[0]
	target.mask, target.ino, target.mode = node.mask or filled, node.ino, (node.reported_kind or node.kind) + kernel.permissions
	target.dev_major, target.dev_minor = node.dev_major, node.dev_minor
	target.rdev_major, target.rdev_minor = node.rdev_major, node.rdev_minor
	return 0
end




-- ============================================
-- ============================================
-- ======= 2/ System calls ====================
-- ============================================
-- ============================================

--- Fails one call the way libc does.
local function fail(kernel, number)
	kernel.error = number
	return -1
end

--- Counts a call and lets the test answer it.
local function step(kernel, name, detail)
	kernel.calls[#kernel.calls + 1] = { name = name, detail = detail }
	for index, plan in ipairs(kernel.plans) do
		if plan.at == #kernel.calls then
			table.remove(kernel.plans, index)
			return plan.run(name, detail)
		end
	end
end

--- Resolves a name as openat and statx do; nil and an errno when it cannot.
local function lookup(kernel, folder, name)
	if name == "/" then return kernel.root end
	local held = kernel.descriptors[folder]
	if not held then return nil, EBADF end
	if not held.node.children then return nil, ENOTDIR end
	local node = held.node.children[name]
	if not node then return nil, M.ENOENT end
	if node.denied then return nil, M.EACCES end
	return node
end

--- Gives a file or a device the next descriptor.
local function hold(kernel, held)
	kernel.next_descriptor = kernel.next_descriptor + 1
	kernel.descriptors[kernel.next_descriptor] = held
	return kernel.next_descriptor
end

local calls = {}

function calls.open(kernel, path, flags)
	if path ~= "/dev/uinput" then return fail(kernel, M.ENOENT) end
	local device = { flags = flags, requests = {}, frames = {}, closed = 0 }
	kernel.devices[#kernel.devices + 1] = device
	return hold(kernel, { device = device })
end

function calls.openat(kernel, folder, name, flags)
	local node, problem = lookup(kernel, folder, name)
	if not node then return fail(kernel, problem) end
	if node.kind == M.SYMLINK and not has(flags, O_NOFOLLOW) then node = node.target end
	if has(flags, O_DIRECTORY) and node.kind ~= M.DIRECTORY then return fail(kernel, ENOTDIR) end
	return hold(kernel, { node = node, readable = not has(flags, O_PATH) })
end

function calls.statx(kernel, folder, name, flags, mask, buffer)
	if mask < 0 or mask >= STATX_RESERVED then return fail(kernel, EINVAL) end
	if name == "" then
		local held = kernel.descriptors[folder]
		if flags ~= AT_EMPTY_PATH then return fail(kernel, M.ENOENT) end
		if not held then return fail(kernel, EBADF) end
		return report(kernel, held.node, mask, buffer)
	end
	if flags ~= AT_SYMLINK_NOFOLLOW and flags ~= 0 then return fail(kernel, EINVAL) end
	local node, problem = lookup(kernel, folder, name)
	if not node then return fail(kernel, problem) end
	if node.kind == M.SYMLINK and flags == 0 then node = node.target end
	return report(kernel, node, mask, buffer)
end

function calls.pread(kernel, descriptor, buffer, count, offset)
	local held = kernel.descriptors[descriptor]
	if count > buffer.size then kernel.faults[#kernel.faults + 1] = "a read past its buffer" end
	if not held or not held.readable or not held.node.content then return fail(kernel, EBADF) end
	local bytes = held.node.content:sub(offset + 1, offset + math.min(count, held.node.longest_read or count))
	buffer.bytes = bytes .. buffer.bytes:sub(#bytes + 1)
	return #bytes
end

function calls.ioctl(kernel, descriptor, request, argument)
	local held = kernel.descriptors[descriptor]
	if not held or not held.device then return fail(kernel, EBADF) end
	if request == GET_SYSNAME then
		if not held.device.created then return fail(kernel, M.ENOENT) end
		local reply = (kernel.sysname .. "\0"):sub(1, argument.size)
		argument.bytes = reply .. argument.bytes:sub(#reply + 1)
		return #reply
	end
	local wanted = request == DEV_SETUP and "const char *" or "int"
	if argument.ctype ~= wanted then return fail(kernel, EINVAL) end
	held.device.requests[#held.device.requests + 1] = { request, argument.value }
	if request == DEV_CREATE then held.device.created = true end
	return 0
end

function calls.write(kernel, descriptor, bytes, count)
	local held = kernel.descriptors[descriptor]
	if not held or not held.device then return fail(kernel, EBADF) end
	held.device.frames[#held.device.frames + 1] = bytes:sub(1, count)
	return count
end

function calls.close(kernel, descriptor)
	local held = kernel.descriptors[descriptor]
	if not held then
		kernel.faults[#kernel.faults + 1] = "a close of a descriptor nobody holds"
		return fail(kernel, EBADF)
	end
	kernel.descriptors[descriptor] = nil
	if held.device then held.device.closed = held.device.closed + 1 end
	return 0
end




-- ============================================
-- ============================================
-- ======= 3/ The library =====================
-- ============================================
-- ============================================

--- Declares C text: a type only once, and the functions it names.
local function declare(kernel, text)
	for name in text:gmatch("}%s*([%w_]+);") do
		if kernel.types[name] then error("attempt to redefine '" .. name .. "'") end
		kernel.types[name] = true
	end
	for name in text:gmatch("([%w_]+)%(") do
		local call = calls[name == "ergopti_uinput_statx107" and "statx" or name]
		if call and not kernel.ffi.C[name] then
			kernel.ffi.C[name] = function(...)
				local answered = step(kernel, name == "ergopti_uinput_statx107" and "statx" or name, { ... })
				if answered ~= nil then return answered end
				return call(kernel, ...)
			end
		end
	end
end

--- Builds the FFI functions the Writer uses.
local function library(kernel)
	local ffi = { arch = "x64", C = {} }
	function ffi.abi(name) return name == "64bit" and kernel.wide end
	function ffi.cdef(text)
		if kernel.refuse_declarations then error(kernel.refuse_declarations, 0) end
		declare(kernel, text)
	end
	function ffi.sizeof(name) return assert(kernel.types[name], "undeclared type") and kernel.layout.size end
	function ffi.offsetof(name, field) return assert(kernel.types[name], "undeclared type") and kernel.layout[field] end
	function ffi.errno() return kernel.error end
	function ffi.cast(ctype, value) return { ctype = ctype, value = value } end
	function ffi.new(ctype, value)
		if ctype == STATX .. "[1]" then return { [0] = {} } end
		if ctype == "uint64_t" then return value end
		local size = assert(tonumber(ctype:match("^unsigned char%[(%d+)%]$")), "undeclared type")
		return { size = size, bytes = ("\0"):rep(size) }
	end
	function ffi.string(buffer, count)
		if count < 0 or count > buffer.size then
			kernel.faults[#kernel.faults + 1] = "a string past its buffer"
			error("a string past its buffer")
		end
		return buffer.bytes:sub(1, count)
	end
	return ffi
end

--- Creates a kernel whose next uinput device is input7, with event5 as its node.
--- @return table kernel
function M.new()
	local kernel = { calls = {}, plans = {}, faults = {}, types = {}, devices = {}, descriptors = {}, error = 0,
		next_inode = 1000, next_descriptor = 100, sysname = "input7", wide = true, permissions = 0x1a4,
		layout = { size = 256, mode = 28, ino = 32, rdev_major = 128, rdev_minor = 132 } }
	kernel.ffi = library(kernel)
	kernel.root = file(kernel, M.DIRECTORY)
	kernel.node = add(kernel, "/dev/input", "event5", M.CHARACTER, { rdev_major = 13, rdev_minor = 69 })
	kernel.numbers = add(kernel, "/sys/devices/virtual/input/input7/event5", "dev", M.REGULAR, { content = "13:69\n" })

	--- Adds a file to the tree.
	function kernel.add(...) return add(kernel, ...) end
	--- The file or folder at an absolute path, and its parent folder.
	function kernel.find(path)
		local parent, node = nil, kernel.root
		for part in path:gmatch("[^/]+") do parent, node = node, node.children[part] end
		return node, parent
	end
	--- Runs a function at the nth next call; what it returns, but nil, answers the call.
	function kernel.at(nth, run) kernel.plans[#kernel.plans + 1] = { at = #kernel.calls + nth, run = run } end
	--- How many files, not counting uinput devices, are still held.
	function kernel.held()
		local count = 0
		for _, held in pairs(kernel.descriptors) do if held.node then count = count + 1 end end
		return count
	end
	--- Forgets the calls made so far.
	function kernel.forget() kernel.calls, kernel.plans = {}, {} end
	--- Nothing a real kernel would punish may have happened.
	function kernel.check() helpers.assert_eq(kernel.faults, {}) end
	return kernel
end

--- Opens and captures a Writer over a modelled kernel, with its node issuer.
--- @param kernel table|nil A prepared kernel.
--- @return table session { kernel, writer, log, capability, token, issuer }
function M.session(kernel)
	kernel = kernel or M.new()
	local writer, log = Channel.load()
	local session = { kernel = kernel, writer = writer, log = log }
	helpers.assert_eq(Channel.with_modules({ ffi = kernel.ffi }, writer.use_ffi_backend), true)
	helpers.assert_eq(writer.open(), true)
	session.capability = writer.capture_output()
	session.token = writer.capture_kernel_source()
	session.issuer = session.token and writer.kernel_source_ports(session.token)
	kernel.forget()
	log.take()
	return session
end

return M
