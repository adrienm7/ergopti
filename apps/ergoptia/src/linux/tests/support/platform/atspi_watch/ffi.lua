--- tests/support/platform/atspi_watch/ffi.lua

--- ==============================================================================
--- MODULE: Controlled LuaJIT FFI
--- DESCRIPTION:
--- A pure-Lua double of the FFI calls the accessibility workers make. It keeps
--- the rules of the real one that a mistake would break: a symbol answers only
--- once it was declared, an array has bounds, a freed callback cannot be called
--- and a callback declared to return an int returns a number.
--- ==============================================================================

local M = {}

--- An array of pointers: every cell starts as NULL (nil), none exists outside.
local function pointers(size)
	local cells = {}
	local function check(index)
		if type(index) ~= "number" or index % 1 ~= 0 or index < 0 or index >= size then
			error("array index " .. tostring(index) .. " outside 0.." .. (size - 1), 3)
		end
		return index
	end
	return setmetatable({}, {
		__index = function(_, index) return cells[check(index)] end,
		__newindex = function(_, index, value) cells[check(index)] = value end,
	})
end

--- Wraps a Lua function as the C callback of one signature.
local function callback(port, returns, body)
	local native = { freed = false }
	port.callbacks[#port.callbacks + 1] = native
	function native.free(self)
		if self ~= native or native.freed then error("callback freed twice", 2) end
		native.freed = true
	end
	return setmetatable(native, { __call = function(_, ...)
		if native.freed then error("a freed callback was called", 2) end
		local result = body(...)
		if returns == "int" and type(result) ~= "number" then error("the callback returned no int", 2) end
		return result
	end })
end

--- A native library whose symbols answer once declared.
local function namespace(port, symbols)
	return setmetatable({}, { __index = function(_, name)
		if not port.declared[name] then error("missing declaration for symbol '" .. name .. "'", 2) end
		return symbols[name] or error("undefined symbol: " .. name, 2)
	end })
end

--- Reads the names a C declaration block introduces.
local function declare(port, text)
	for name in text:gmatch("([%a_][%w_]*)%s*%(") do port.declared[name] = true end
	for name in text:gmatch("([%a_][%w_]*)%s*;") do port.types[name] = true end
end

--- Creates one FFI over the given symbols.
--- @param symbols table Symbols of the C library, by name.
--- @param libraries table Loadable libraries: file name to symbols by name.
--- @return table port { api, callbacks, declared, errno }; api stands in for require("ffi").
function M.new(symbols, libraries)
	local port = { declared = {}, types = {}, callbacks = {}, errno = 0 }
	local api = { C = namespace(port, symbols) }
	port.api = api
	function api.cdef(text) declare(port, text) end
	function api.errno() return port.errno end
	function api.load(name)
		if not libraries[name] then error(name .. ": cannot open shared object file", 2) end
		return namespace(port, libraries[name])
	end
	function api.cast(ctype, value)
		local returns = ctype:match("^(%l+) %(%*%)%(.*%)$")
		if returns then return callback(port, returns, value) end
		if ctype == "unsigned long" then return { unsigned_long = value } end
		local name = ctype:match("^([%w_]+) %*$")
		if name and port.types[name] then return value end
		error("declaration specifier expected near '" .. ctype .. "'", 2)
	end
	function api.new(ctype, count)
		local kind, size = ctype:match("^(.-)%[(.+)%]$")
		if size == "?" then size = count end
		if kind == "void *" then return pointers(tonumber(size)) end
		if kind == "char" then return { size = tonumber(size), data = "" } end
		error("declaration specifier expected near '" .. ctype .. "'", 2)
	end
	function api.string(value, count)
		if count and count < 0 then error("string length overflow", 2) end
		if type(value) == "table" then return value.data:sub(1, count) end
		if type(value) ~= "string" then error("cannot convert " .. type(value) .. " to a C string", 2) end
		return value
	end
	return port
end

return M
