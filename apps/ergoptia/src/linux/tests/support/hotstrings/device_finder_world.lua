--- tests/support/hotstrings/device_finder_world.lua

--- ==============================================================================
--- MODULE: Device Finder World (Linux suite)
--- DESCRIPTION:
--- Loads a fresh device finder over a scripted kernel input list: the text of
--- /proc/bus/input/devices, a handle that fails on demand, or a fake libc
--- answering the key-bit query of one event node.
--- ==============================================================================

local Seams = require("tests.support.hotstrings.seams")

local M = {}

local PROC = "/proc/bus/input/devices"
local FINDER, APART = "hotstrings.engine.device_finder", "platform.input.apart_nodes"
local EVIOCGBIT_KEY_6 = 0x80064521

--- One kernel block.
--- @param node table { number, name, ev, key, handlers, sysfs, ids }.
--- @return string
function M.block(node)
	local number = node.number
	local lines = {
		"I: " .. (node.ids or "Bus=0003 Vendor=046d Product=c31c Version=0111"),
		'N: Name="' .. (node.name or "Pad") .. '"',
		"S: Sysfs=" .. (node.sysfs or "/devices/pci0000:00/usb1/input/input" .. number),
		"H: Handlers=" .. (node.handlers or "kbd event" .. number),
		"B: EV=" .. (node.ev or "120013"),
	}
	if node.key then lines[#lines + 1] = "B: KEY=" .. node.key end
	return table.concat(lines, "\n") .. "\n\n"
end

--- The event node of a number.
function M.event(number) return "/dev/input/event" .. number end

--- Runs `body` with a fresh finder whose /proc list is `source`.
--- @param source string|table|function|boolean Text; a handle { read, close };
---   a function raising at open time; false when the list cannot be opened.
--- @param body function body(finder, modes).
function M.run(source, body)
	local open, previous, previous_apart = io.open, package.loaded[FINDER], package.loaded[APART]
	local scratch = os.tmpname()
	local handle = assert(open(scratch, "w"))
	handle:write(type(source) == "string" and source or "")
	handle:close()
	io.open = function(path, mode, ...)
		if path ~= PROC then return open(path, mode, ...) end
		if source == false then return nil, "permission denied" end
		if type(source) == "function" then return source() end
		if type(source) == "table" then return source end
		-- The real open, so an unusable mode fails as it would on /proc.
		return open(scratch, mode)
	end
	local ok, problem = pcall(function()
		package.loaded[FINDER], package.loaded[APART] = nil, nil
		body(require(FINDER))
	end)
	io.open, package.loaded[FINDER], package.loaded[APART] = open, previous, previous_apart
	os.remove(scratch)
	if not ok then error(problem, 0) end
end

--- A libc as ffi exposes it, refusing whatever was not declared.
--- @param script table { os, cdef_error, fd, open_raises, bytes, ioctl_result,
---   ioctl_raises, close_result, close_raises, ffi }.
--- @return table ffi
--- @return table calls Names of the calls made, in order.
function M.libc(script)
	local calls, declared = {}, ""
	local functions = {
		open = function()
			calls[#calls + 1] = "open"
			if script.open_raises then error("open raised", 0) end
			return script.fd or 7
		end,
		ioctl = function(_, request, bits)
			calls[#calls + 1] = "ioctl"
			assert(request == EVIOCGBIT_KEY_6, "the query reads six bytes of EV_KEY bits")
			if script.ioctl_raises then error("ioctl raised", 0) end
			for index = 0, 5 do bits[index] = (script.bytes or {})[index + 1] or 255 end
			return script.ioctl_result or 6
		end,
		close = function()
			calls[#calls + 1] = "close"
			if script.close_raises then error("close raised", 0) end
			return script.close_result or 0
		end,
	}
	local ffi = {
		os = script.os or "Linux",
		cdef = function(text)
			declared = text
			if script.cdef_error then error(script.cdef_error, 0) end
		end,
		new = function(kind)
			assert(kind == "uint8_t[6]", "unknown C type " .. tostring(kind))
			return {}
		end,
		C = setmetatable({}, { __index = function(_, name)
			-- A redeclaration error means an earlier owner declared the same names.
			local known = script.cdef_error or declared:find("%f[%w]" .. name .. "%(")
			assert(known and functions[name], "missing declaration for " .. name)
			return functions[name]
		end }),
	}
	return ffi, calls
end

--- Runs `body` while `require("ffi")` answers `ffi` (false: unavailable).
function M.with_ffi(ffi, body)
	Seams.with_modules({ ffi = ffi }, body)
end

return M
