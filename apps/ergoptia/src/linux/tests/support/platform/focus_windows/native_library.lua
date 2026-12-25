--- tests/support/platform/focus_windows/native_library.lua

--- ==============================================================================
--- MODULE: Native Library Stand-in (Linux tests)
--- DESCRIPTION:
--- An FFI whose shared libraries are Lua tables, for the modules that bind a
--- desktop library no test machine is sure to have.
---
--- FEATURES & RATIONALE:
--- 1. The declarations go to the real FFI under names of their own, so the
---    structures have their real layout and each case starts like a new process.
--- 2. As in the real FFI, a symbol nothing declared cannot be called.
--- 3. The heap is a ledger: what a library hands over must be released once.
--- ==============================================================================

local ffi = require("ffi")

local M = {}

--- A prefix no declaration of this process uses yet.
--- @return string
local function fresh_namespace()
	local number = 1
	while pcall(ffi.typeof, "fw" .. number .. "_used") do number = number + 1 end
	ffi.cdef("typedef int fw" .. number .. "_used;")
	return "fw" .. number .. "_"
end

--- @param pointer any A pointer or a structure.
--- @return number
local function address_of(pointer)
	return tonumber(ffi.cast("uintptr_t", ffi.cast("void *", pointer)))
end

--- Builds the ledger of what the libraries allocated.
--- @return table heap { own(value, name) -> value, release(pointer, kind), balance() -> table }
local function new_heap()
	local live, faults, anchors = {}, {}, {}
	local heap = {}

	function heap.own(value, name)
		anchors[#anchors + 1] = value
		live[address_of(value)] = name
		return value
	end

	--- @param kind string|nil What the releasing function accepts: the start of the owned name.
	function heap.release(pointer, kind)
		local address = address_of(pointer)
		local name = live[address]
		if name == nil then faults[#faults + 1] = "released what it does not own" end
		if name and kind and name:sub(1, #kind) ~= kind then faults[#faults + 1] = "released a " .. name .. " as a " .. kind end
		live[address] = nil
	end

	--- What is still owned and every wrong release: empty when all is balanced.
	function heap.balance()
		local out = {}
		for _, name in pairs(live) do out[#out + 1] = "leaked " .. name end
		for _, fault in ipairs(faults) do out[#out + 1] = fault end
		table.sort(out)
		return out
	end

	return heap
end

--- Builds one stand-in.
--- @param prefixes table Prefixes of the names the libraries declare.
--- @param libraries table Library name -> { symbol = function }; an absent name cannot be loaded.
--- @return table box { ffi, real, heap, loads, type(name) -> ctype, cdef_hook }
function M.new(prefixes, libraries)
	local namespace = fresh_namespace()
	local box = { real = ffi, heap = new_heap(), loads = {}, cdef_hook = nil }

	local function own_name(word)
		for _, prefix in ipairs(prefixes) do
			if word:sub(1, #prefix) == prefix then return namespace .. word end
		end
	end

	local function bound(library)
		return setmetatable({}, { __index = function(_, symbol)
			local _, detail = pcall(function() return ffi.C[namespace .. symbol] end)
			if tostring(detail):find("missing declaration", 1, true) then error(detail, 0) end
			return library[symbol] or error("undefined symbol: " .. symbol, 0)
		end })
	end

	--- A number standing for the object a pointer names.
	box.address_of = address_of

	--- The C type a library's own name stands for in this case.
	function box.type(name)
		return ffi.typeof((name:gsub("[%a_][%w_]*", own_name)))
	end

	box.ffi = {
		new = ffi.new, cast = ffi.cast, string = ffi.string, C = { free = function(pointer) box.heap.release(pointer) end },
		cdef = function(text)
			if box.cdef_hook then box.cdef_hook(text) end
			ffi.cdef((text:gsub("[%a_][%w_]*", own_name)))
		end,
		load = function(name)
			box.loads[#box.loads + 1] = name
			return bound(libraries[name] or error(name .. ": cannot open shared object file", 0))
		end,
	}
	return box
end

return M
