--- tests/support/platform/input/synthetic_input/native_double.lua

--- ==============================================================================
--- MODULE: Native Calls of the Clipboard's Children
--- DESCRIPTION:
--- An FFI module whose C calls and libraries are the case's own, over the real
--- types and memory: structures, pointers and arrays are what the driver reads
--- and writes, but no display, process or descriptor is touched.
---
--- FEATURES & RATIONALE:
--- 1. A callback becomes a numbered pointer the case calls by itself: a real one
---    is never released, and the interpreter holds few of them.
--- 2. An exit is an error only M.run catches, so a call after it is a failure.
--- ==============================================================================

local M = {}

local helpers = require("tests.helpers")
local real = require("ffi")

local EXIT = {}
-- The world of the running case.
local current

--- A library that has only the functions the driver declared, as the FFI does.
--- @param world table
--- @param library table
--- @return table
local function declared_only(world, library)
	return setmetatable({}, { __index = function(_, name)
		for _, text in ipairs(world.declared) do
			if text:find("%f[%w_]" .. name .. "[(;]") then return library[name] end
		end
		error("missing declaration for symbol '" .. name .. "'", 0)
	end })
end

--- The C calls of the detaching child, recorded.
--- @param world table
--- @return table C
local function c_calls(world)
	local C = {}
	function C.fork() world.forks = world.forks + 1; return world.pid end
	function C.setsid() world.sessions = world.sessions + 1; return 1 end
	function C._exit(status) world.child_exit = status; error(EXIT, 0) end
	function C.open(path, flags, mode)
		world.opens[#world.opens + 1] = { path, flags, mode and tonumber(mode) }
		return world.descriptors[path] or -1
	end
	function C.dup2(old, new) world.dups[#world.dups + 1] = { old, new }; return new end
	function C.close(fd) world.closed[fd] = (world.closed[fd] or 0) + 1; return 0 end
	function C.write(fd, buffer, count)
		local answer = table.remove(world.write_answers, 1)
		if answer and answer < 0 then return answer end
		local taken = math.min(answer or tonumber(count), tonumber(count))
		world.written[fd] = (world.written[fd] or "") .. real.string(buffer, taken)
		return real.new("long", taken)
	end
	function C.signal(number, handler)
		world.signals[#world.signals + 1] = { number, tonumber(real.cast("intptr_t", handler)) }
	end
	return C
end

--- A world of native calls.
--- @param libraries table soname -> function(world) -> library, called at its load.
--- @return table world { ffi, callbacks, opens, dups, closed, written, signals, forks, ... }
function M.new(libraries)
	local world = { pid = 0, forks = 0, sessions = 0, opens = {}, dups = {}, closed = {}, written = {}, signals = {},
		write_answers = {}, descriptors = { ["/dev/null"] = 9 }, callbacks = {}, declared = {}, made = {}, alive = setmetatable({}, { __mode = "k" }), errno = 0, anchors = {} }
	world.ffi = setmetatable({
		errno = function() return world.errno end,
		cdef = function(text)
			world.declared[#world.declared + 1] = text
			if world.refuse_cdef then error(world.refuse_cdef, 0) end
			return real.cdef(text)
		end,
		load = function(soname)
			world.loaded = soname
			return declared_only(world, assert(libraries[soname], "cannot open " .. tostring(soname))(world))
		end,
		cast = function(kind, value)
			if type(value) ~= "function" then return real.cast(kind, value) end
			assert(tostring(real.typeof(kind)):find("(*", 1, true), "a callback takes a function pointer's type")
			world.callbacks[#world.callbacks + 1] = value
			return real.cast("void *", #world.callbacks)
		end,
		new = function(kind, ...)
			local object = real.new(kind, ...)
			world.made[#world.made + 1] = kind
			world.alive[object] = kind
			return object
		end,
	}, { __index = real })
	world.ffi.C = declared_only(world, c_calls(world))
	return world
end

--- The objects of one type the driver made and still keeps.
--- @param world table
--- @param kind string
--- @return integer kept, integer made
function M.kept(world, kind)
	collectgarbage(); collectgarbage()
	local kept, made = 0, 0
	for _, alive in pairs(world.alive) do if alive == kind then kept = kept + 1 end end
	for _, one in ipairs(world.made) do if one == kind then made = made + 1 end end
	return kept, made
end

--- The callback a pointer stands for.
--- @param world table
--- @param pointer cdata
--- @return function
function M.callback(world, pointer) return assert(world.callbacks[tonumber(real.cast("intptr_t", pointer))], "a callback") end

--- @return table world The world of the running case.
function M.current() return current end

--- Runs a body with the world's FFI in place of the interpreter's.
--- @param world table
--- @param body function
--- @return any result What the body answered, nil once it exited.
function M.run(world, body)
	current = world
	local restore = helpers.keep_loaded({ "ffi", "jit" })
	local exit = os.exit
	package.loaded.ffi = world.ffi
	package.loaded.jit = { off = function() world.jit_off = true end }
	os.exit = function(status) world.exit = status; error(EXIT, 0) end
	local ok, result = pcall(body)
	os.exit = exit
	restore()
	if ok then return result end
	if result ~= EXIT then error(result, 0) end
	return nil
end

return M
