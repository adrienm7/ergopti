--- tests/support/platform/compositor_focus_native.lua

--- ==============================================================================
--- MODULE: Focus Worker Process Double
--- DESCRIPTION:
--- Runs a focus worker inside the test process. LuaJIT's own FFI stays in place
--- (struct layouts, casts and C callbacks are the real ones); only what reaches
--- outside is replaced: the libraries it loads, the kernel calls, its standard
--- streams, its environment, its arguments and its exit.
--- ==============================================================================

local M = {}

local helpers = require("tests.helpers")
local ffi = require("ffi")
local jit = require("jit")

local LOADER = "core.lifecycle.engine.literal_module_loader"
local PARENT_PID = 4321
-- Fake addresses: one page apart, never dereferenced.
local ADDRESS_STEP = 4096
local BROKEN_PIPE = 32




-- ======================================
-- ======================================
-- ======= 1/ Kernel and Streams ========
-- ======================================
-- ======================================

--- A stream that keeps its text, or refuses it as a closed pipe does.
--- @param native table The double that owns the stream.
--- @param name string "stdout" or "stderr".
--- @return table stream
local function stream(native, name)
	local file = {}
	local buffer = ""
	native[name] = ""
	function file:write(...)
		if native[name .. "_refuses"] == "write" then return nil, "Broken pipe", BROKEN_PIPE end
		buffer = buffer .. table.concat({ ... })
		return self
	end
	function file:flush()
		if native[name .. "_refuses"] == "flush" then return nil, "Broken pipe", BROKEN_PIPE end
		native[name], buffer = native[name] .. buffer, ""
		return true
	end
	function file.settle() native[name], buffer = native[name] .. buffer, "" end
	return file
end

--- The FFI the worker sees: the real one, but for the outside world.
--- @param native table
--- @return table proxy
local function ffi_proxy(native)
	local kernel = {}
	function kernel.prctl(option, value, ...)
		assert(ffi.istype("unsigned long", value), "prctl reads an unsigned long from its variable arguments")
		native.prctl[#native.prctl + 1] = { option, tonumber(value), ... }
		return native.prctl_status
	end
	function kernel.getppid() return native.parent_pid end
	local proxy = { C = native.declared(kernel) }
	function proxy.cdef(text)
		if native.refused_declaration then error(native.refused_declaration, 0) end
		native.declarations = native.declarations .. "\n" .. text
		return ffi.cdef(text)
	end
	function proxy.new(kind, ...)
		local value = ffi.new(kind, ...)
		local address = native.address(value)
		native.memory[address] = ffi.sizeof(value)
		return ffi.gc(value, function() native.memory[address] = nil end)
	end
	function proxy.load(name)
		native.loaded[#native.loaded + 1] = name
		local library = native.libraries[name]
		if not library then error(name .. ": cannot open shared object file", 0) end
		return library()
	end
	function proxy.cast(kind, value)
		local result = ffi.cast(kind, value)
		if type(value) == "function" then native.callbacks[#native.callbacks + 1] = result end
		return result
	end
	return setmetatable(proxy, { __index = ffi })
end




-- ======================================
-- ======================================
-- ======= 2/ Process Double ============
-- ======================================
-- ======================================

--- Swaps fields of a table while a body runs, then puts them back.
--- @param swaps table Array of { target, key, value }.
--- @param body function
--- @return boolean ok, any result, any second
local function with_swaps(swaps, body)
	local previous = {}
	for index, swap in ipairs(swaps) do
		previous[index] = rawget(swap[1], swap[2])
		rawset(swap[1], swap[2], swap[3])
	end
	local ok, result, second = pcall(body)
	for index = #swaps, 1, -1 do rawset(swaps[index][1], swaps[index][2], previous[index]) end
	return ok, result, second
end

--- Frees the C callbacks the worker left allocated.
--- @param native table
--- @return number live How many it had not freed itself.
local function release_callbacks(native)
	local live = 0
	for _, callback in ipairs(native.callbacks) do
		if pcall(callback.free, callback) then live = live + 1 end
	end
	native.callbacks = {}
	return live
end

--- Adds what the double's libraries know of the worker's memory: the
--- functions it declared, the pointers it was given and the ones it gave.
--- @param native table
local function add_memory(native)
	--- A library that answers only for the functions the worker declared.
	--- @param symbols table name -> function or value.
	--- @return table library
	function native.declared(symbols)
		return setmetatable({}, { __index = function(_, name)
			if not native.declarations:find("[%s%*]" .. name .. "[%(;]") then
				error("missing declaration for symbol '" .. name .. "'", 0)
			end
			return assert(symbols[name], "the library double has no " .. name)
		end })
	end

	--- The address of a pointer, an array or a structure.
	function native.address(value) return tonumber(ffi.cast("uintptr_t", ffi.cast("const void *", value))) end

	--- Checks that memory the library kept a pointer to is still the worker's.
	--- @param pointer cdata
	--- @param size number The bytes the library reads there.
	--- @return cdata pointer
	function native.readable(pointer, size)
		local held = native.memory[native.address(pointer)]
		assert(held, "the library reads memory the worker let go")
		assert(held >= size, "the library reads past the worker's memory")
		return pointer
	end

	--- Reads a C string the worker allocated.
	function native.text(pointer)
		native.readable(pointer, 1)
		local text = ffi.string(pointer, native.memory[native.address(pointer)])
		return text:sub(1, assert(text:find("\0", 1, true), "an unterminated string") - 1)
	end

	--- Gives an object of the fake library an address, as a C library does.
	--- @param object table|nil nil gives NULL.
	--- @return cdata pointer
	function native.pointer(object)
		if object == nil then return ffi.cast("void *", nil) end
		if not object.address then
			native.addresses = native.addresses + 1
			object.address = native.addresses * ADDRESS_STEP
			native.objects[object.address] = object
		end
		return ffi.cast("void *", object.address)
	end

	--- The object behind an address the worker handed back.
	--- @param pointer cdata|nil
	--- @return table|nil object
	function native.object(pointer)
		if pointer == nil then return nil end
		return assert(native.objects[native.address(pointer)], "a pointer no library call returned")
	end
end

--- Creates the process double.
--- @return table native { parent_pid, libraries, stdout, stderr, ... }
function M.new()
	local native = { parent_pid = PARENT_PID, prctl = {}, prctl_status = 0, loaded = {}, libraries = {},
		callbacks = {}, objects = {}, addresses = 0, compiler_off = 0, declarations = "", memory = {} }

	add_memory(native)

	--- Runs a body with the double in place of the process.
	--- @param body function
	--- @param swaps table|nil More { target, key, value } to swap meanwhile.
	--- @return boolean ok, any result, any second
	function native.run(body, swaps)
		local out, err = stream(native, "stdout"), stream(native, "stderr")
		local all = { { package.loaded, "ffi", ffi_proxy(native) },
			{ package.loaded, "jit", { off = function() native.compiler_off = native.compiler_off + 1 end } },
			{ io, "stdout", out }, { io, "stderr", err } }
		for _, swap in ipairs(swaps or {}) do all[#all + 1] = swap end
		-- A compiled trace cannot host a C callback, in the worker as here.
		local compiling = jit.status()
		jit.off()
		jit.flush()
		local ok, result, second = with_swaps(all, body)
		if compiling then jit.on() end
		err.settle()
		native.unfreed_callbacks = release_callbacks(native)
		return ok, result, second
	end

	return native
end

--- Runs a worker file as the daemon starts it: as a script with arguments.
--- @param native table The process double.
--- @param module string The worker's module name.
--- @param arguments table Its arguments, [0] being the script's path.
--- @param environment table|nil Its literal-loader variables.
--- @return table outcome { code, failure, installs, prepends, loader_paths, path }
function M.script(native, module, arguments, environment)
	local outcome = { installs = {}, prepends = {}, loader_paths = {} }
	local loader = {
		install = function(...) outcome.installs[#outcome.installs + 1] = { n = select("#", ...), ... } end,
		prepend = function(templates) outcome.prepends[#outcome.prepends + 1] = templates end,
	}
	local exited = {}
	local getenv, path = os.getenv, package.path
	local swaps = {
		{ _G, "arg", arguments },
		{ os, "exit", function(code) outcome.code, outcome.path = code, package.path; error(exited, 0) end },
		{ os, "getenv", function(name)
			if name:match("^ERGOPTI_") then return (environment or {})[name] end
			return getenv(name)
		end },
		{ _G, "loadfile", function(file)
			outcome.loader_paths[#outcome.loader_paths + 1] = file
			return function() return loader end
		end },
		{ package.loaded, LOADER, loader },
	}
	local ok, failure = native.run(function()
		local loaded = helpers.fresh_module(module)
		outcome.path = package.path
		return loaded
	end, swaps)
	package.path = path
	if ok then outcome.module = failure
	elseif failure ~= exited then outcome.failure = tostring(failure) end
	return outcome
end

return M
