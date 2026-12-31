--- tests/support/core/network/pac_engine_ports.lua

--- ==============================================================================
--- MODULE: Scripted PAC Engine
--- DESCRIPTION:
--- The unit lanes do not ship Duktape, so core/network/adapters/pac_runtime.lua
--- runs over this engine double: it receives the driver's real native callbacks and
--- calls them as the engine would, over libc calls a case can fail.
--- ==============================================================================

local helpers = require("tests.helpers")
local ffi = require("ffi")

-- Native callbacks run from this file's calls: a compiled caller would forbid them.
if jit then jit.off(true, true) end

local M = {}

M.MODULE = "core.network.adapters.pac_runtime"
M.URL = "https://User@Relay.Example:8443/path"

--- Limits small enough to test their bounds.
--- @param overrides table|nil
--- @return table
function M.limits(overrides)
	local value = { max_heap_bytes = 1000, max_native_queries = 8, max_output_bytes = 64, max_selections = 4 }
	for key, field in pairs(overrides or {}) do value[key] = field end
	return value
end

--- The libc calls of one evaluation, each answered or failed by its world.
--- @param world table
--- @return table C
local function libc(world)
	return setmetatable({
		malloc = function(size) world.requests[#world.requests + 1] = tonumber(size); if world.no_memory then return nil end; return ffi.C.malloc(size) end,
		realloc = function(block, size) world.requests[#world.requests + 1] = tonumber(size); if world.no_memory then return nil end; return ffi.C.realloc(block, size) end,
		free = function(block) world.frees = world.frees + 1; ffi.C.free(block) end,
		_exit = function(status) world.exits[#world.exits + 1] = status end,
		getaddrinfo = function(host, service, hints, result)
			world.query = { host = host, service = service, family = hints.family, socktype = hints.socktype, flags = hints.flags }
			if world.dns_status then return world.dns_status end
			result[0] = world.addresses
			return 0
		end,
		freeaddrinfo = function(list) helpers.assert_true(list == world.addresses); world.freed_lists = world.freed_lists + 1 end,
		getifaddrs = function(result)
			if world.native_fault then error("fixture native fault") end
			if world.interface_status then return world.interface_status end
			result[0] = world.interfaces
			return 0
		end,
		freeifaddrs = function(list) helpers.assert_true(list == world.interfaces); world.freed_lists = world.freed_lists + 1 end,
		-- An address text holds 46 bytes at most; a larger claim would let libc write past it.
		inet_ntop = function(family, source, text, capacity)
			helpers.assert_true(capacity <= 46)
			world.texts = (world.texts or 0) + 1
			if world.no_text_form == true or world.no_text_form == world.texts then return nil end
			return ffi.C.inet_ntop(family, source, text, capacity)
		end,
	}, { __index = ffi.C })
end

--- Builds the engine and libc doubles.
--- @param script function|nil Runs as FindProxyForURL(engine_world, url, host); returns the answer.
--- @return table fake_ffi, table world
function M.scripted(script)
	local world = { globals = {}, evals = {}, stack = {}, events = {}, loads = {}, exits = {}, requests = {}, frees = 0,
		pushed_functions = {}, freed_lists = 0 }
	local context = ffi.new("char[1]")
	local engine = {}
	function engine.duk_create_heap(allocate, resize, release, _, fatal)
		world.stack = {}
		world.allocate, world.resize, world.release, world.fatal = allocate, resize, release, fatal
		if world.no_heap then return nil end
		return ffi.cast("ergopti_duk_context *", context)
	end
	function engine.duk_destroy_heap() world.destroyed = (world.destroyed or 0) + 1; if world.on_destroy then world.on_destroy() end end
	function engine.duk_push_c_function(_, callback, arguments)
		world.stack[#world.stack + 1] = callback
		world.pushed_functions[#world.pushed_functions + 1] = arguments
	end
	function engine.duk_put_global_string(_, name) world.globals[name] = table.remove(world.stack) end
	-- No way to read a global: a getter of the script would run outside any protected call.
	function engine.duk_eval_raw(_, source, length, flags)
		world.evals[#world.evals + 1] = { source, length, flags, stacked = #world.stack }
		-- Flag 256 (NORESULT) leaves nothing on the stack.
		if math.floor(flags / 256) % 2 == 0 then world.stack[#world.stack + 1] = { source = source } end
		return world.eval_status and world.eval_status[#world.evals] or 0
	end
	function engine.duk_push_lstring(_, text, length)
		if world.on_push then world.on_push() end
		world.stack[#world.stack + 1] = { text = text:sub(1, length), length = length }
	end
	function engine.duk_push_null() world.stack[#world.stack + 1] = { null = true } end
	function engine.duk_pcall(_, arguments)
		world.arguments, world.stack = world.stack, {}
		world.called = table.remove(world.arguments, 1)
		helpers.assert_eq(#world.arguments, arguments)
		local answer = script and script(world, world.arguments[1].text, world.arguments[2].text)
		world.stack = { answer }
		return world.call_status or 0
	end
	local function at(index) return world.stack[index < 0 and #world.stack + index + 1 or index + 1] end
	function engine.duk_get_top() return #world.stack end
	function engine.duk_is_string(_, index) return type(at(index)) == "string" and 1 or 0 end
	function engine.duk_is_boolean(_, index) return type(at(index)) == "boolean" and 1 or 0 end
	function engine.duk_get_boolean(_, index) return at(index) and 1 or 0 end
	function engine.duk_get_lstring(_, index, length)
		if world.no_text then return nil end
		length[0] = #at(index)
		return at(index)
	end
	--- Calls one bound helper as a script would; returns its code and answer.
	function world.call(name, ...)
		world.stack = { ... }
		local code = world.globals[name](ffi.cast("ergopti_duk_context *", context))
		local answer = world.stack[#world.stack]
		return code, code == 1 and (answer.null and "null" or answer.text) or nil
	end
	local C = libc(world)
	--- The one length slot has a neighbour here, so a read past it is seen.
	local function new(kind, ...)
		if kind ~= "size_t[1]" then return ffi.new(kind, ...) end
		local slot = ffi.new("size_t[2]")
		slot[1] = world.neighbour or 0
		return slot
	end
	local fake = setmetatable({ C = C, new = new, load = function(name) world.loads[#world.loads + 1] = name; return engine end }, { __index = ffi })
	return fake, world
end

--- Runs `body` with `replacement` as the ffi module, or a refused require for false.
--- @param replacement table|boolean
--- @param body function
--- @return any ... The body's results.
function M.with_ffi(replacement, body)
	local loaded, preload = package.loaded.ffi, package.preload.ffi
	package.loaded.ffi = replacement or nil
	package.preload.ffi = not replacement and function() error("no ffi in this fixture") end or preload
	local results = { pcall(body) }
	package.loaded.ffi, package.preload.ffi = loaded, preload
	if not results[1] then error(results[2], 0) end
	return unpack(results, 2, 3)
end

--- Evaluates one scripted PAC.
--- @param script function|nil See scripted().
--- @param options table|nil { limits = overrides, world = fields set before the run }
--- @return table|nil proxies, string|nil refusal, table world, table module
function M.evaluate(script, options)
	options = options or {}
	local fake, world = M.scripted(script)
	for key, value in pairs(options.world or {}) do world[key] = value end
	local Runtime = helpers.fresh_module(M.MODULE)
	local proxies, refusal = M.with_ffi(fake, function()
		return Runtime.evaluate("the script", "the helpers", M.URL, M.limits(options.limits))
	end)
	return proxies, refusal, world, Runtime
end

--- A script answering a fixed text after `body` ran.
function M.answering(body, text)
	return function(world, ...) body(world, ...); return text or "DIRECT" end
end

return M
