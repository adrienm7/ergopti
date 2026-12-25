--- tests/support/platform/atspi_answers_native.lua

--- ==============================================================================
--- MODULE: Scripted Native Libraries for the AT-SPI Adapters
--- DESCRIPTION:
--- Stands in for LuaJIT's ffi and for the shared libraries it loads. It refuses
--- what the real ffi refuses (an undeclared symbol, an unknown type, a struct
--- declared twice), and it counts every reference, string and error handed out:
--- one that is used after its release, released twice or kept fails the test.
--- ==============================================================================

local M = {}

-- Loaded once with the real ffi, so that nothing else binds the stand-in.
require("platform.focus.atspi_focus")
require("platform.focus.atspi.object_name")
require("platform.focus.atspi.field_state")

local MODULES = { "platform.focus.atspi_native_identity", "platform.focus.atspi.object_name",
	"platform.focus.atspi.field_state", "platform.focus.atspi_focus" }





-- ============================
-- ============================
-- ======= 1/ Ownership =======
-- ============================
-- ============================

--- Adds the reference and allocation accounting to a stand-in.
--- @param native table
local function add_ownership(native)
	native.references, native.allocations = {}, {}

	--- Hands out one reference of an object.
	function native.lend(object)
		if object ~= nil then native.references[object] = (native.references[object] or 0) + 1 end
		return object
	end

	--- Refuses an object nobody holds any more.
	function native.held(object)
		assert((native.references[object] or 0) > 0, "native object used without a reference")
		return object
	end

	--- Takes one reference back.
	function native.give_back(object)
		native.references[native.held(object)] = native.references[object] - 1
	end

	--- Hands out one block of memory the caller must free.
	function native.allocate(fields)
		native.allocations[fields] = true
		return fields
	end

	--- Frees one block of memory; NULL is a no-op, as for g_free.
	function native.free(block)
		if block == nil then return end
		assert(native.allocations[block], "freed twice, or never allocated")
		native.allocations[block] = nil
	end

	--- Fails when anything handed out was not given back.
	function native.assert_settled()
		for object, count in pairs(native.references) do
			assert(count == 0, "native reference kept: " .. tostring(object.name or object.kind))
		end
		assert(next(native.allocations) == nil, "native memory kept")
	end
end





-- ==============================
-- ==============================
-- ======= 2/ Foreign API =======
-- ==============================
-- ==============================

--- Adds the ffi functions the adapters use.
--- @param native table
--- @param symbols table Declared function names.
--- @param types table Declared struct names.
local function add_ffi(native, symbols, types)
	local ffi = native.ffi
	function ffi.cdef(text)
		native.declarations = native.declarations + 1
		for name in text:gmatch("}%s*([%w_]+)%s*;") do
			assert(not types[name], "attempt to redefine " .. name)
			types[name] = true
		end
		for name in text:gmatch("([%w_]+)%s*%(") do symbols[name] = true end
	end
	function ffi.load(name)
		native.loads[#native.loads + 1] = name
		return native.libraries[name] or error(name .. ": cannot open shared object file")
	end
	function ffi.new(name)
		if name == "void *[1]" then return {} end
		if name == "uint32_t[1]" then return { [0] = 0 } end
		assert(types[name], "declaration specifier expected near " .. name)
		return {}
	end
	function ffi.cast(name, object)
		assert(types[name:match("^([%w_]+) %*$") or ""], "declaration specifier expected near " .. name)
		return object
	end
	function ffi.string(pointer)
		if type(pointer) == "string" then return pointer end
		-- The real call reads address zero: no pcall survives it.
		if pointer == nil then native.crash = "a NULL string was read" end
		assert(native.allocations[pointer], "string read after its release")
		return pointer.text
	end
end

local host_ffi_loaded, host_ffi = pcall(require, "ffi")
-- What these functions answer for « nothing »: reading a field of it ends the process.
local RECORDS = { atspi_text_get_selection = "struct { int start_offset, end_offset; } *",
	atspi_text_get_character_extents = "struct { int x, y, width, height; } *" }

--- The NULL a library function answers, nil for one that gives no record.
--- @param symbol string Function name.
--- @return any null
function M.null(symbol)
	return host_ffi_loaded and RECORDS[symbol] and host_ffi.cast(RECORDS[symbol], nil) or nil
end

--- Builds the stand-in without any library.
--- @return table native { ffi, define, faults, before, calls, loads, declarations, … }
function M.new()
	local native = { ffi = {}, libraries = {}, functions = {}, calls = {}, loads = {}, declarations = 0,
		-- [symbol] = { nth, keep, value, silent }: fails that call, or every one.
		faults = {},
		-- [symbol] = function(nth, …): runs before the call, to change the world.
		before = {} }
	local symbols, types = {}, {}
	add_ownership(native)
	add_ffi(native, symbols, types)

	local function call(symbol, body, ...)
		local nth = (native.calls[symbol] or 0) + 1
		native.calls[symbol] = nth
		if native.before[symbol] then native.before[symbol](nth, ...) end
		local fault = native.faults[symbol]
		if fault and (fault.nth or nth) == nth then
			if not fault.silent then
				local slot = select(select("#", ...), ...)
				assert(slot[0] == nil, "an error slot is cleared before it is used again")
				slot[0] = native.allocate({ kind = "error" })
			end
			if not fault.keep then return fault.value ~= nil and fault.value or M.null(symbol) end
		end
		return body(...)
	end

	--- Defines one shared library from its functions.
	function native.define(name, functions)
		native.libraries[name] = setmetatable({}, { __index = function(_, symbol)
			assert(symbols[symbol], "missing declaration for symbol " .. symbol)
			local body = assert(functions[symbol], "undefined symbol " .. symbol)
			return function(...) return call(symbol, body, ...) end
		end })
		native.functions[name] = functions
	end

	--- Adds functions to a library already defined.
	function native.extend(name, functions)
		for symbol, body in pairs(functions) do native.functions[name][symbol] = body end
	end
	return native
end





-- ================================
-- ================================
-- ======= 3/ Fresh Modules =======
-- ================================
-- ================================

--- Runs a body with fresh adapters over a stand-in, then puts everything back.
--- @param native table|nil From new(); nil leaves the ffi itself unavailable.
--- @param body function Requires the adapters it needs.
function M.with(native, body)
	local restore = require("tests.helpers").keep_loaded({ "ffi", unpack(MODULES) })
	local preload = package.preload["ffi"]
	for _, name in ipairs(MODULES) do package.loaded[name] = nil end
	package.loaded["ffi"] = native and native.ffi or nil
	-- A loader may raise anything, a value without fields included, each time.
	if not native then package.preload["ffi"] = function() package.loaded["ffi"] = nil; error(nil) end end
	local ok, detail = pcall(body)
	package.preload["ffi"] = preload
	restore()
	if not ok then error(detail, 0) end
	if native then assert(not native.crash, native.crash); native.assert_settled() end
end

return M
