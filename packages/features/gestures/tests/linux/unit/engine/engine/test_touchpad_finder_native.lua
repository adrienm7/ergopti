--- tests/unit/gestures/engine/engine/test_touchpad_finder_native.lua

--- ==============================================================================
--- MODULE: Touchpad Finder, the Device Itself
--- DESCRIPTION:
--- What the finder asks a touchpad through its event node: the capability probe
--- that settles an ambiguous /proc entry, and the position axes whose resolution
--- turns device units into millimeters. A refused, failed or unacknowledged
--- call answers nothing. The kernel is a double of the LuaJIT FFI that, like the
--- real one, only offers the functions that were declared to it.
--- ==============================================================================

local helpers = require("tests.helpers")

local Finder = helpers.load_module("gestures.adapters.touchpad_finder")

local DEVICES_PATH = "/proc/bus/input/devices"
local EVIOCGBIT_ABS, EVIOCGBIT_KEY = 0x80084523, 0x802a4521
local EVIOCGABS_X, EVIOCGABS_Y = 0x80184575, 0x80184576
local OPEN_FLAGS = 0x80800

-- A touchpad whose /proc words are too narrow to prove their width.
local AMBIGUOUS = table.concat({
	"I: Bus=0018", 'N: Name="Pad"', "H: Handlers=event7", "B: PROP=5",
	"B: KEY=1e520 0 0 0 0 0 0 0 0 0 0", "B: ABS=8000 0", "",
}, "\n")

--- A kernel double.
--- @param faults table|nil What it does differently.
--- @return table ffi, table seen
local function kernel(faults)
	faults = faults or {}
	local seen = { opened = 0, closed = 0, requests = {} }
	local declared = {}
	local functions = {
		open = function(path, flags)
			seen.opened = seen.opened + 1
			helpers.assert_eq(path, "/dev/input/event7")
			helpers.assert_eq(flags, OPEN_FLAGS)
			if faults.open then return faults.open() end
			return 31
		end,
		close = function(fd)
			seen.closed = seen.closed + 1
			seen.closed_fd = fd
			if faults.close then return faults.close() end
			return 0
		end,
		ioctl = function(fd, request, bytes)
			seen.requests[#seen.requests + 1] = request
			return faults.ioctl(fd, request, bytes)
		end,
	}
	local ffi = {
		os = faults.os or "Linux",
		cdef = function(text)
			for name in text:gmatch("(%w+)%(") do declared[name] = true end
			if faults.cdef then error(faults.cdef, 0) end
		end,
		new = function(kind)
			if faults.new then error("no memory") end
			local size = assert(tonumber(kind:match("^u?int%d+_t%[(%d+)%]$")), "unknown C type: " .. kind)
			local array = {}
			for index = 0, size - 1 do array[index] = 0 end
			return array
		end,
		C = setmetatable({}, { __index = function(_, name)
			if not declared[name] or faults.missing == name then error("missing declaration for " .. name) end
			return functions[name]
		end }),
	}
	return ffi, seen
end

--- Runs `body` with the FFI replaced.
--- @param ffi any
--- @param body function
local function with_ffi(ffi, body)
	local previous_ffi, previous_open = package.loaded.ffi, io.open
	package.loaded.ffi = ffi
	io.open = function(path, mode)
		if path ~= DEVICES_PATH then return previous_open(path, mode) end
		return { read = function() return AMBIGUOUS end, close = function() return true end }
	end
	local ok, failure = xpcall(body, debug.traceback)
	package.loaded.ffi, io.open = previous_ffi, previous_open
	if not ok then error(failure, 0) end
end

--- The ioctl of a five-finger pad; every finger bit is set unless stated.
--- @param overrides table|nil { [request] = function(bytes) -> return value }
--- @return function
local function pad_ioctl(overrides)
	return function(fd, request, bytes)
		assert(fd == 31 or fd == 0, "ioctl on a descriptor that was never opened")
		if overrides and overrides[request] then return overrides[request](bytes) end
		if request == EVIOCGBIT_ABS then
			bytes[5] = 255
			return 8
		end
		assert(request == EVIOCGBIT_KEY, "unknown request")
		bytes[40], bytes[41] = 255, 255
		return 42
	end
end




-- =================================================================
-- =================================================================
-- ======= 1/ The capability probe =================================
-- =================================================================
-- =================================================================

--- The touchpad found through the probe, and what the kernel saw.
--- @param faults table
--- @return table|nil pad, table seen
local function probed(faults)
	faults.ioctl = faults.ioctl or pad_ioctl()
	local ffi, seen = kernel(faults)
	local found
	with_ffi(ffi, function() found = Finder.find() end)
	return found, seen
end

helpers.describe("touchpad finder: asking the device", function()
	helpers.it("reads the slot axis and every finger bit, then closes", function()
		local found, seen = probed({})
		helpers.assert_eq(found.max_fingers, 5)
		helpers.assert_eq(seen.requests, { EVIOCGBIT_ABS, EVIOCGBIT_KEY })
		helpers.assert_eq(seen.closed, 1)
		helpers.assert_eq(seen.closed_fd, 31)
	end)

	helpers.it("takes descriptor zero as an open device", function()
		local found, seen = probed({ open = function() return 0 end })
		helpers.assert_eq(found.max_fingers, 5)
		helpers.assert_eq(seen.closed_fd, 0)
	end)

	helpers.it("accepts declarations another module already made", function()
		local found = probed({ cdef = "redefinition of 'open'" })
		helpers.assert_eq(found.max_fingers, 5)
	end)

	helpers.it("touches nothing when the declarations are refused or a call is missing", function()
		for _, faults in ipairs({ { cdef = "syntax error" }, { missing = "open" }, { os = "BSD" } }) do
			local found, seen = probed(faults)
			helpers.assert_nil(found)
			helpers.assert_eq(seen.opened, 0)
		end
	end)

	helpers.it("does nothing without a usable FFI", function()
		with_ffi(true, function() helpers.assert_nil(Finder.find()) end)
	end)

	helpers.it("asks a descriptor that failed to open nothing", function()
		for _, open in ipairs({ function() return -1 end, function() return nil end,
			function() error("denied") end }) do
			local found, seen = probed({ open = open })
			helpers.assert_nil(found)
			helpers.assert_eq(seen.requests, {})
			helpers.assert_eq(seen.closed, 0)
		end
	end)

	helpers.it("admits nothing when the slot query is refused", function()
		local found, seen = probed({ ioctl = pad_ioctl({ [EVIOCGBIT_ABS] = function(bytes)
			bytes[5] = 255
			return -1
		end }) })
		helpers.assert_nil(found)
		helpers.assert_eq(seen.closed, 1)
	end)

	helpers.it("leaves the count unknown when the key query is short", function()
		local found = probed({ ioctl = pad_ioctl({ [EVIOCGBIT_KEY] = function(bytes)
			bytes[40], bytes[41] = 255, 255
			return -1
		end }) })
		helpers.assert_eq(found.max_fingers, 0)
	end)

	helpers.it("admits nothing when the close is not acknowledged or the query fails", function()
		for _, faults in ipairs({ { close = function() return -1 end },
			{ close = function() error("lost") end }, { new = true } }) do
			local found, seen = probed(faults)
			helpers.assert_nil(found)
			helpers.assert_eq(seen.closed, 1)
		end
	end)
end)




-- =================================================================
-- =================================================================
-- ======= 2/ The position axes ====================================
-- =================================================================
-- =================================================================

--- An ioctl answering both MT position axes.
--- @param x_resolution number
--- @param y_resolution number
--- @param refused number|nil The request that fails.
--- @return function
local function axes_ioctl(x_resolution, y_resolution, refused)
	return function(_, request, info)
		local resolution = assert(({ [EVIOCGABS_X] = x_resolution, [EVIOCGABS_Y] = y_resolution })[request],
			"unknown request")
		for index = 0, 5 do info[index] = 100 * request % 1000 + index end
		info[1], info[2], info[5] = request % 16, 4000, resolution
		if request == refused then return -1 end
		return 0
	end
end

--- Calls a finder function against a kernel double.
--- @param faults table
--- @param name string "read_axes" or "read_resolution"
--- @return table results, table seen
local function read(faults, name)
	local ffi, seen = kernel(faults)
	local results
	with_ffi(ffi, function() results = { Finder[name]("/dev/input/event7") } end)
	return results, seen
end

helpers.describe("touchpad finder: the position axes", function()
	helpers.it("answers the range and resolution of both axes, then closes", function()
		local results, seen = read({ ioctl = axes_ioctl(31, 40) }, "read_axes")
		helpers.assert_eq(results[1], { x = { minimum = 5, maximum = 4000, resolution = 31 },
			y = { minimum = 6, maximum = 4000, resolution = 40 } })
		helpers.assert_eq(seen.requests, { EVIOCGABS_X, EVIOCGABS_Y })
		helpers.assert_eq(seen.closed_fd, 31)
	end)

	helpers.it("takes descriptor zero and declarations already made", function()
		local results = read({ ioctl = axes_ioctl(31, 40), open = function() return 0 end,
			cdef = "redefinition of 'open'" }, "read_axes")
		helpers.assert_eq(results[1].y.resolution, 40)
	end)

	helpers.it("answers nothing when either axis is refused", function()
		for _, refused in ipairs({ EVIOCGABS_X, EVIOCGABS_Y }) do
			local results, seen = read({ ioctl = axes_ioctl(31, 40, refused) }, "read_axes")
			helpers.assert_eq(results, {})
			helpers.assert_eq(seen.closed, 1)
		end
		local results, seen = read({ ioctl = axes_ioctl(31, 40), new = true }, "read_axes")
		helpers.assert_eq(results, {})
		helpers.assert_eq(seen.closed, 1)
	end)

	helpers.it("asks a descriptor that failed to open nothing", function()
		for _, open in ipairs({ function() return -1 end, function() return nil end }) do
			local results, seen = read({ ioctl = axes_ioctl(31, 40), open = open }, "read_axes")
			helpers.assert_eq(results, {})
			helpers.assert_eq(seen.requests, {})
			helpers.assert_eq(seen.closed, 0)
		end
	end)

	helpers.it("opens nothing off Linux, without an FFI, with a refused declaration or no path", function()
		for _, faults in ipairs({ { os = "BSD" }, { cdef = "syntax error" } }) do
			faults.ioctl = axes_ioctl(31, 40)
			local results, seen = read(faults, "read_axes")
			helpers.assert_eq(results, {})
			helpers.assert_eq(seen.opened, 0)
		end
		with_ffi(true, function() helpers.assert_nil(Finder.read_axes("/dev/input/event7")) end)
		local ffi, seen = kernel({ ioctl = axes_ioctl(31, 40) })
		with_ffi(ffi, function() helpers.assert_nil(Finder.read_axes(nil)) end)
		helpers.assert_eq(seen.opened, 0)
	end)

	helpers.it("gives units per millimeter only where the pad reports them", function()
		for _, case in ipairs({ { 31, 40, 31, 40 }, { 1, 1, 1, 1 }, { 0, 40, nil, 40 }, { 31, -1, 31, nil } }) do
			local results = read({ ioctl = axes_ioctl(case[1], case[2]) }, "read_resolution")
			helpers.assert_eq(results[1], case[3])
			helpers.assert_eq(results[2], case[4])
		end
		local results = read({ ioctl = axes_ioctl(31, 40), os = "BSD" }, "read_resolution")
		helpers.assert_nil(results[1])
		helpers.assert_nil(results[2])
	end)
end)

return true
