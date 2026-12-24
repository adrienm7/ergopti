--- tests/unit/core/network/adapters/test_pac_engine_calls.lua

--- ==============================================================================
--- MODULE: PAC Evaluation Over a Scripted Engine
--- DESCRIPTION:
--- The unit lanes do not ship Duktape, so core/network/adapters/pac_runtime.lua
--- runs here over an engine double that receives the driver's real native
--- callbacks and calls them as the engine would:
--- 1. what the engine is asked to evaluate, and when its answer is refused;
--- 2. the heap cap, block by block, and the release of every callback;
--- 3. the DNS, interface and sort helpers a PAC script reaches.
--- The real engine is covered by the container proof named in
--- test_pac_runtime.lua.
--- ==============================================================================

local helpers = require("tests.helpers")
local ffi = require("ffi")

-- Native callbacks run from this file's calls: a compiled caller would forbid them.
if jit then jit.off(true, true) end

local MODULE = "core.network.adapters.pac_runtime"
local URL = "https://User@Relay.Example:8443/path"
-- duktape.h 2.x: EVAL | SAFE | NORESULT | NOSOURCE | NOFILENAME.
local EVAL_FLAGS = 0xB88

--- Limits small enough to test their bounds.
--- @param overrides table|nil
--- @return table
local function limits(overrides)
	local value = { max_heap_bytes = 1000, max_native_queries = 8, max_output_bytes = 64, max_selections = 4 }
	for key, field in pairs(overrides or {}) do value[key] = field end
	return value
end

--- Builds the engine and libc doubles.
--- @param script function|nil Runs as FindProxyForURL(engine_world, url, host); returns the answer.
--- @return table fake_ffi, table world
local function scripted(script)
	local world = { globals = {}, evals = {}, stack = {}, events = {}, loads = {}, exits = {}, mallocs = 0, frees = 0,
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
	function engine.duk_get_global_string(_, name) world.called = name; return 1 end
	function engine.duk_eval_raw(_, source, length, flags)
		world.evals[#world.evals + 1] = { source, length, flags }
		return world.eval_status and world.eval_status[#world.evals] or 0
	end
	function engine.duk_push_lstring(_, text, length)
		if world.on_push then world.on_push() end
		world.stack[#world.stack + 1] = { text = text:sub(1, length), length = length }
	end
	function engine.duk_push_null() world.stack[#world.stack + 1] = { null = true } end
	function engine.duk_pcall(_, arguments)
		world.arguments, world.stack = world.stack, {}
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
	local C = setmetatable({
		malloc = function(size) world.mallocs = world.mallocs + 1; if world.no_memory then return nil end; return ffi.C.malloc(size) end,
		realloc = function(block, size) if world.no_memory then return nil end; return ffi.C.realloc(block, size) end,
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
		inet_ntop = function(...) if world.no_text_form then return nil end; return ffi.C.inet_ntop(...) end,
	}, { __index = ffi.C })
	local fake = setmetatable({ C = C, load = function(name) world.loads[#world.loads + 1] = name; return engine end }, { __index = ffi })
	return fake, world
end

--- Runs `body` with `replacement` as the ffi module, or a refused require for false.
--- @param replacement table|boolean
--- @param body function
--- @return any ... The body's results.
local function with_ffi(replacement, body)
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
local function evaluate(script, options)
	options = options or {}
	local fake, world = scripted(script)
	for key, value in pairs(options.world or {}) do world[key] = value end
	local Runtime = helpers.fresh_module(MODULE)
	local proxies, refusal = with_ffi(fake, function()
		return Runtime.evaluate("the script", "the helpers", URL, limits(options.limits))
	end)
	return proxies, refusal, world, Runtime
end

--- A script answering a fixed text after `body` ran.
local function answering(body, text)
	return function(world, ...) body(world, ...); return text or "DIRECT" end
end

--- Whether an evaluation whose script runs `body` is admitted.
--- @param body function
--- @param options table|nil
--- @return boolean
local function admitted(body, options)
	local proxies, refusal, _, Runtime = evaluate(answering(body), options)
	helpers.assert_eq(refusal, not proxies and Runtime.EVALUATION_FAILED or nil)
	return proxies ~= nil
end

helpers.describe("PAC engine calls: what is evaluated", function()
	helpers.it("(pac-engine-calls) evaluates the helpers, then the script, then asks for the one destination", function()
		local proxies, refusal, world = evaluate(answering(function() end, "PROXY a:1; HTTP b:65535; DIRECT"))
		helpers.assert_nil(refusal)
		helpers.assert_eq(proxies, { "http://a:1", "http://b:65535", "direct://" })
		helpers.assert_eq(world.evals, { { "the helpers", 11, EVAL_FLAGS }, { "the script", 10, EVAL_FLAGS } })
		helpers.assert_eq(world.called, "FindProxyForURL")
		helpers.assert_eq(world.arguments, { { text = URL, length = #URL }, { text = "relay.example", length = 13 } })
		helpers.assert_eq(world.pushed_functions, { -1, -1, -1 }, "each helper takes any number of arguments")
		helpers.assert_eq(world.destroyed, 1)
		helpers.assert_eq(world.exits, {})
	end)

	helpers.it("(pac-engine-calls) refuses every engine failure with the one closed code", function()
		local function fine() return "DIRECT" end
		local cases = {
			{ fine, { eval_status = { 1 } }, 1 }, { fine, { eval_status = { 0, 1 } }, 2 }, { fine, { call_status = 1 }, 2 },
			{ function() return 7 end, {}, 2 }, { function() return "" end, {}, 2 }, { function() return "FTP a:1" end, {}, 2 },
			{ fine, { no_text = true }, 2 }, { fine, { no_heap = true }, 0 },
		}
		for index, case in ipairs(cases) do
			local proxies, refusal, world, Runtime = evaluate(case[1], { world = case[2] })
			helpers.assert_nil(proxies, "case " .. index)
			helpers.assert_eq(refusal, Runtime.EVALUATION_FAILED, "case " .. index)
			helpers.assert_eq(#world.evals, case[3], "nothing runs after a failure, case " .. index)
			helpers.assert_eq(world.destroyed or 0, case[2].no_heap and 0 or 1, "case " .. index)
		end
		helpers.assert_eq(helpers.fresh_module(MODULE).EVALUATION_FAILED, "proxy-pac-evaluation-failed")
	end)

	helpers.it("(pac-engine-calls) admits an answer up to the output bound", function()
		local text = "PROXY " .. string.rep("a", 20) .. ":1"
		helpers.assert_not_nil((evaluate(function() return text end, { limits = { max_output_bytes = #text } })))
		helpers.assert_nil((evaluate(function() return text end, { limits = { max_output_bytes = #text - 1 } })))
		helpers.assert_not_nil((evaluate(function() return "DIRECT;DIRECT" end, { limits = { max_selections = 2 } })))
		helpers.assert_nil((evaluate(function() return "DIRECT;DIRECT" end, { limits = { max_selections = 1 } })))
	end)

	helpers.it("(pac-engine-calls) refuses incomplete input before touching the engine", function()
		local fake, world = scripted()
		local Runtime = helpers.fresh_module(MODULE)
		local cases = {
			{ nil, "h", URL, limits() }, { "", "h", URL, limits() }, { "s", nil, URL, limits() }, { "s", "", URL, limits() },
			{ "s", "h", "no url", limits() }, { "s", "h", nil, limits() }, { "s", "h", URL, nil }, { 7, "h", URL, limits() },
			{ "s", 7, URL, limits() },
		}
		for index, case in ipairs(cases) do
			local proxies, refusal = with_ffi(fake, function() return Runtime.evaluate(case[1], case[2], case[3], case[4]) end)
			helpers.assert_nil(proxies, "case " .. index)
			helpers.assert_eq(refusal, "proxy-pac-evaluation-failed", "case " .. index)
		end
		helpers.assert_eq(world.loads, {})
	end)

	helpers.it("(pac-engine-calls) ends the lookup child on an unrecoverable engine error", function()
		local _, _, world = evaluate(answering(function(world) world.fatal(nil, "engine panic") end))
		helpers.assert_eq(world.exits, { 125 })
	end)
end)

helpers.describe("PAC engine calls: loading the engine", function()
	helpers.it("(pac-engine-calls) loads the catalogued engine once", function()
		local fake, world = scripted(function() return "DIRECT" end)
		local Runtime = helpers.load_module_with_dependency(MODULE, "_generated.native_runtime",
			{ network_runtime = { pac_engine = "libfixture-engine.so.9" } })
		for _ = 1, 2 do
			helpers.assert_eq(with_ffi(fake, function() return Runtime.evaluate("s", "h", URL, limits()) end), { "direct://" })
		end
		helpers.assert_eq(world.loads, { "libfixture-engine.so.9" })
	end)

	helpers.it("(pac-engine-calls) refuses a runtime, catalogue or ABI it cannot use", function()
		local function raise() error("fixture refusal") end
		local function run(replace, catalogue)
			local fake = false
			if replace then
				fake = scripted(function() return "DIRECT" end)
				for key, value in pairs(replace) do fake[key] = value end
			end
			local Runtime = helpers.load_module_with_dependency(MODULE, "_generated.native_runtime",
				catalogue or { network_runtime = { pac_engine = "lib.so" } })
			return with_ffi(fake, function() return Runtime.evaluate("s", "h", URL, limits()) end)
		end
		local refused = {
			{ false }, { { load = raise } }, { { typeof = raise, cdef = raise } }, { {}, {} }, { {}, { network_runtime = {} } },
			{ {}, { network_runtime = { pac_engine = 7 } } }, { {}, { network_runtime = "none" } },
		}
		for index, case in ipairs(refused) do
			local proxies, refusal = run(case[1], case[2])
			helpers.assert_nil(proxies, "case " .. index)
			helpers.assert_eq(refusal, "proxy-pac-engine-unavailable", "case " .. index)
		end
		helpers.assert_eq(run({ cdef = raise }), { "direct://" }, "another instance already declared the ABI")
		helpers.assert_eq(run({ typeof = raise, cdef = function() end }), { "direct://" }, "this instance declares it")
	end)

	helpers.it("(pac-engine-calls) keeps the evaluation out of compiled traces", function()
		local original, asked = jit.off, {}
		jit.off = function(...) asked[#asked + 1] = { ... } end
		local ok, Runtime = pcall(helpers.fresh_module, MODULE)
		jit.off = original
		helpers.assert_true(ok, tostring(Runtime))
		local found = false
		for _, call in ipairs(asked) do found = found or (call[1] == Runtime.evaluate and call[2] == true) end
		helpers.assert_true(found, "a compiled caller cannot be called back by the engine")
	end)
end)

helpers.describe("PAC engine calls: the heap cap", function()
	helpers.it("(pac-engine-calls) counts each block with its 16-byte header against the cap", function()
		--- Allocates and releases blocks of the given sizes at once.
		local function blocks(...)
			local sizes = { ... }
			return function(world)
				local held = {}
				for index, size in ipairs(sizes) do held[index] = world.allocate(nil, size) end
				for index = 1, #sizes do if held[index] ~= nil then world.release(nil, held[index]) end end
			end
		end
		local cap = { limits = { max_heap_bytes = 200 } }
		helpers.assert_true(admitted(blocks(184), cap))
		helpers.assert_true(not admitted(blocks(185), cap))
		helpers.assert_true(admitted(blocks(84, 84), cap))
		helpers.assert_true(not admitted(blocks(84, 85), cap))
		helpers.assert_true(admitted(blocks(0), cap), "an empty block is no refusal")
		helpers.assert_true(admitted(function(world)
			for _ = 1, 3 do blocks(184)(world) end
			world.release(nil, nil)
			helpers.assert_true(world.allocate(nil, 0) == nil)
		end, cap), "a released block gives its bytes back")
	end)

	helpers.it("(pac-engine-calls) keeps content, alignment and the count across a resize", function()
		local cap = { limits = { max_heap_bytes = 200 } }
		--- Runs one resize scenario: from, to, then a second block of `rest`.
		local function moved(from, to, rest)
			return function(world)
				local block = world.resize(nil, nil, from)
				helpers.assert_eq(tonumber(ffi.cast("uintptr_t", block)) % 16, 0)
				ffi.copy(block, "abcdefg", 8)
				local next_block = world.resize(nil, block, to)
				if next_block == nil then world.release(nil, block); return end
				helpers.assert_eq(ffi.string(next_block), "abcdefg")
				local second = world.allocate(nil, rest)
				if second ~= nil then world.release(nil, second) end
				world.release(nil, next_block)
			end
		end
		helpers.assert_true(admitted(moved(20, 184, 0), cap))
		helpers.assert_true(not admitted(moved(20, 185, 0), cap))
		helpers.assert_true(admitted(moved(20, 100, 68), cap))
		helpers.assert_true(not admitted(moved(20, 100, 69), cap))
		helpers.assert_true(admitted(moved(100, 20, 148), cap))
		helpers.assert_true(not admitted(moved(100, 20, 149), cap))
		helpers.assert_true(admitted(moved(184, 184, 0), cap))
		helpers.assert_true(not admitted(function(world) helpers.assert_true(world.resize(nil, nil, 185) == nil) end, cap))
		helpers.assert_true(admitted(function(world)
			helpers.assert_true(world.resize(nil, nil, 0) == nil)
			local aligned = world.allocate(nil, 8)
			helpers.assert_eq(tonumber(ffi.cast("uintptr_t", aligned)) % 16, 0)
			helpers.assert_true(world.resize(nil, aligned, 0) == nil)
			local full = world.allocate(nil, 184)
			world.release(nil, full)
			helpers.assert_eq(world.frees, 2)
			helpers.assert_eq(world.mallocs, 2, "an empty request takes no memory")
		end, cap), "a resize to nothing releases the block")
	end)

	helpers.it("(pac-engine-calls) refuses the evaluation when the system has no memory left", function()
		helpers.assert_true(not admitted(function(world) world.no_memory = true; world.allocate(nil, 8) end))
		helpers.assert_true(not admitted(function(world) world.no_memory = true; world.resize(nil, nil, 8) end))
		helpers.assert_true(not admitted(function(world)
			local block = world.allocate(nil, 8)
			world.no_memory = true
			helpers.assert_true(world.resize(nil, block, 16) == nil)
			world.release(nil, block)
		end))
	end)

	helpers.it("(pac-engine-calls) admits the allocations a helper's answer needs, and only those", function()
		helpers.assert_true(admitted(function(world)
			local held
			world.on_push = function() held = world.allocate(nil, 184) end
			world.call("__ergoptiSortAddresses", "192.0.2.1")
			world.on_push = nil
			-- Keeping a block's size asks for no new byte, even over the cap.
			world.release(nil, world.resize(nil, held, 184))
		end, { limits = { max_heap_bytes = 100 } }), "an engine error must not unwind through a helper")
		helpers.assert_true(not admitted(function(world)
			world.call("__ergoptiSortAddresses", "192.0.2.1")
			world.allocate(nil, 184)
		end, { limits = { max_heap_bytes = 100 } }))
	end)

	helpers.it("(pac-engine-calls) refuses a leaked heap and leaves its callbacks valid", function()
		local block
		local proxies, refusal, world = evaluate(answering(function(world) block = world.allocate(nil, 8) end))
		helpers.assert_nil(proxies)
		helpers.assert_eq(refusal, "proxy-pac-evaluation-failed")
		world.release(nil, block)
		helpers.assert_eq(world.frees, 1, "the engine can still give the block back")
	end)

	helpers.it("(pac-engine-calls) releases its native callbacks after each evaluation", function()
		local fake = scripted(function() return "DIRECT" end)
		local Runtime = helpers.fresh_module(MODULE)
		-- LuaJIT holds under a thousand callbacks; each evaluation takes seven.
		for index = 1, 300 do
			local ok, proxies = pcall(with_ffi, fake, function() return Runtime.evaluate("s", "h", URL, limits()) end)
			helpers.assert_true(ok and proxies ~= nil, "evaluation " .. index)
		end
	end)
end)

--- Builds one socket address the way the kernel lays it out.
--- @param text string|nil nil for an entry without an address.
--- @return userdata|nil storage
local function socket_address(text)
	if not text then return nil end
	local six = text:find(":", 1, true) ~= nil
	local storage = ffi.new("unsigned char[28]")
	ffi.cast("unsigned short *", storage)[0] = text == "unix" and 1 or six and 10 or 2
	if text ~= "unix" then assert(ffi.C.inet_pton(six and 10 or 2, text, storage + (six and 8 or 4)) == 1) end
	return storage
end

--- Links native records holding the given addresses.
--- @param kind string C struct name.
--- @param entries table Each { address, flags }.
--- @param keep table Pins every record for the case.
--- @return userdata|nil head
local function chain(kind, entries, keep)
	local head = nil
	for index = #entries, 1, -1 do
		local record, storage = ffi.new("struct " .. kind), socket_address(entries[index][1])
		keep[#keep + 1], keep[#keep + 2] = record, storage
		record.addr = storage and ffi.cast("struct ergopti_pac_sockaddr *", storage) or nil
		record.flags = entries[index][2] or 0
		record.next = head
		head = ffi.cast("struct " .. kind .. " *", record)
	end
	return head
end

--- Calls one helper from a script and returns what the script would see.
--- @param prepare function(world, keep) Sets the native answers.
--- @param name string Global the shared PAC helpers call.
--- @param arguments table
--- @param overrides table|nil Limits.
--- @return number code, string|nil answer, table world, boolean admitted
local function helper(prepare, name, arguments, overrides)
	local keep, code, answer = {}, nil, nil
	local proxies, _, world = evaluate(answering(function(world)
		prepare(world, keep)
		code, answer = world.call(name, unpack(arguments))
	end), { limits = overrides })
	return code, answer, world, proxies ~= nil
end

helpers.describe("PAC engine calls: native helpers", function()
	local MIXED = { { nil }, { "unix" }, { "2001:db8::5" }, { "192.0.2.7" }, { "192.0.2.8" } }

	helpers.it("(pac-engine-calls) dnsResolve answers the first IPv4, dnsResolveEx every address", function()
		local function addresses(world, keep) world.addresses = chain("ergopti_pac_addrinfo", MIXED, keep) end
		local cases = {
			{ false, {}, "2001:db8::5", 2 }, { true, {}, "2001:db8::5;192.0.2.7;192.0.2.8", 0 },
			{ true, { max_native_queries = 4 }, "2001:db8::5;192.0.2.7", 0 }, { true, { max_native_queries = 2 }, "null", 0 },
		}
		for index, case in ipairs(cases) do
			local code, answer, world, ok = helper(addresses, "__ergoptiDns", { "relay.example", case[1] }, case[2])
			helpers.assert_eq(code, 1, "case " .. index)
			helpers.assert_eq(answer, case[3], "case " .. index)
			helpers.assert_eq(world.query, { host = "relay.example", family = case[4], socktype = 1, flags = 0 }, "case " .. index)
			helpers.assert_eq(world.freed_lists, 1, "case " .. index)
			helpers.assert_true(ok, "case " .. index)
		end
	end)

	helpers.it("(pac-engine-calls) an unknown host answers null without failing the script", function()
		local code, answer, world, ok = helper(function(world) world.dns_status = -2 end, "__ergoptiDns", { "none.example", true })
		helpers.assert_eq({ code, answer, world.freed_lists, ok }, { 1, "null", 0, true })
		code, answer, world, ok = helper(function(world, keep)
			world.no_text_form = true
			world.addresses = chain("ergopti_pac_addrinfo", MIXED, keep)
		end, "__ergoptiDns", { "relay.example", true })
		helpers.assert_eq({ code, answer, world.freed_lists, ok }, { 1, "null", 1, true })
	end)

	helpers.it("(pac-engine-calls) myIpAddress skips interfaces that are down, loopback or without an IP", function()
		-- Flags: 1 up, 8 loopback, 64 running, 4096 multicast.
		local INTERFACES = {
			{ "127.0.0.1", 73 }, { "192.0.2.1", 0 }, { "192.0.2.2", 4160 }, { nil, 65 }, { "unix", 65 },
			{ "2001:db8::9", 4161 }, { "192.0.2.3", 65 }, { "192.0.2.4", 1 },
		}
		local function interfaces(world, keep) world.interfaces = chain("ergopti_pac_ifaddrs", INTERFACES, keep) end
		local cases = {
			{ false, 8, "192.0.2.3" }, { true, 8, "2001:db8::9;192.0.2.3;192.0.2.4" }, { true, 7, "2001:db8::9;192.0.2.3" },
			{ false, 6, "null" },
		}
		for index, case in ipairs(cases) do
			local code, answer, world, ok = helper(interfaces, "__ergoptiLocalAddresses", { case[1] }, { max_native_queries = case[2] })
			helpers.assert_eq({ code, answer, world.freed_lists, ok }, { 1, case[3], 1, true }, "case " .. index)
		end
		local code, answer, world, ok = helper(function(world) world.interface_status = -1 end, "__ergoptiLocalAddresses", { false })
		helpers.assert_eq({ code, answer, world.freed_lists, ok }, { 1, "null", 0, true })
		code, answer = helper(function(world, keep)
			world.no_text_form = true
			world.interfaces = chain("ergopti_pac_ifaddrs", INTERFACES, keep)
		end, "__ergoptiLocalAddresses", { true })
		helpers.assert_eq({ code, answer }, { 1, "null" })
	end)

	helpers.it("(pac-engine-calls) sorts IPv6 before IPv4 and refuses a list it cannot read", function()
		local cases = {
			{ "192.0.2.2;2001:db8::2;192.0.2.1;::1", "2001:db8::2;::1;192.0.2.2;192.0.2.1" },
			{ "192.0.2.2;relay", "null" }, { "192.0.2.2;", "null" }, { ";192.0.2.2", "null" },
			{ "192.0.2.1;192.0.2.2;192.0.2.3;192.0.2.4", "192.0.2.1;192.0.2.2;192.0.2.3;192.0.2.4" },
			{ "192.0.2.1;192.0.2.2;192.0.2.3;192.0.2.4;192.0.2.5", "null" },
		}
		for index, case in ipairs(cases) do
			local code, answer, _, ok = helper(function() end, "__ergoptiSortAddresses", { case[1] }, { max_native_queries = 4 })
			helpers.assert_eq({ code, answer, ok }, { 1, case[2], true }, "case " .. index)
		end
	end)

	helpers.it("(pac-engine-calls) answers a type error and fails the script on an argument it cannot use", function()
		local cases = {
			{ "__ergoptiDns", {} }, { "__ergoptiDns", { 7, true } }, { "__ergoptiDns", { "relay.example" } },
			{ "__ergoptiDns", { "relay.example", "true" } }, { "__ergoptiDns", { "", true } },
			{ "__ergoptiDns", { "relay\0.example", true } }, { "__ergoptiDns", { string.rep("a", 65), true } },
			{ "__ergoptiLocalAddresses", {} }, { "__ergoptiLocalAddresses", { "x" } }, { "__ergoptiSortAddresses", {} },
			{ "__ergoptiSortAddresses", { false } },
		}
		for index, case in ipairs(cases) do
			local code, _, world, ok = helper(function(world) world.dns_status = -2 end, case[1], case[2])
			helpers.assert_eq({ code, ok }, { -6, false }, "case " .. index)
			helpers.assert_nil(world.query, "case " .. index)
		end
		local code, answer, world = helper(function(world) world.dns_status = -2 end, "__ergoptiDns", { string.rep("a", 64), true })
		helpers.assert_eq({ code, answer }, { 1, "null" }, "the bound itself is admitted")
		helpers.assert_eq(#world.query.host, 64)
		code = helper(function(world) world.no_text = true end, "__ergoptiSortAddresses", { "192.0.2.1" })
		helpers.assert_eq(code, -6)
	end)

	helpers.it("(pac-engine-calls) contains a native fault raised inside a helper", function()
		local code, _, _, ok = helper(function(world) world.native_fault = true end, "__ergoptiLocalAddresses", { false })
		helpers.assert_eq({ code, ok }, { -6, false })
	end)

	helpers.it("(pac-engine-calls) bounds the helper calls and the size of their answers", function()
		--- Calls the sorter `count` times under a bound of two calls.
		local function calls(count)
			local last
			local proxies = evaluate(answering(function(world)
				for _ = 1, count do last = world.call("__ergoptiSortAddresses", "192.0.2.1") end
			end), { limits = { max_native_queries = 2 } })
			return { last, proxies ~= nil }
		end
		helpers.assert_eq(calls(2), { 1, true })
		helpers.assert_eq(calls(3), { -6, false })
		local function addresses(world, keep)
			world.addresses = chain("ergopti_pac_addrinfo", { { "192.0.2.10" }, { "192.0.2.11" } }, keep)
		end
		local _, answer = helper(addresses, "__ergoptiDns", { "relay", true }, { max_output_bytes = 21 })
		helpers.assert_eq(answer, "192.0.2.10;192.0.2.11")
		_, answer = helper(addresses, "__ergoptiDns", { "relay", true }, { max_output_bytes = 20 })
		helpers.assert_eq(answer, "null", "an answer over the bound is withheld")
	end)
end)

helpers.describe("PAC engine calls: answers and destinations", function()
	helpers.it("(pac-engine-calls) reads the host whatever surrounds it", function()
		local Runtime = helpers.fresh_module(MODULE)
		for index, case in ipairs({
			{ "http://A.b?x@c", "a.b" }, { "http://A.b#x@c", "a.b" }, { "h+t.t-p1://A/x@c", "a" }, { "http://a@b@c:1", "c" },
			{ "http://[::FFFF:1.2.3.4]", "::ffff:1.2.3.4" }, { "http://:80" }, { "http:///x" }, { "1http://a" }, { "" }, { 7 }, {},
		}) do helpers.assert_eq(Runtime.host_of(case[1]), case[2], "case " .. index) end
	end)

	helpers.it("(pac-engine-calls) admits exactly the entries it can honour", function()
		local Runtime = helpers.fresh_module(MODULE)
		for index, case in ipairs({
			{ "HTTP a_b-c.d:1", "http://a_b-c.d:1" }, { "direct", "direct://" }, { "DIRECT; ", "direct://" },
			{ "PROXY\t[2001:DB8::1.2.3.4]:65535", "http://[2001:DB8::1.2.3.4]:65535" }, { "SOCKS4 a:01", "socks4://a:1" },
			{ "PROXY a:65536" }, { "PROXY a:0" }, { ";" }, { " " }, { "" }, { "DIRECT;;" }, { "DIRECT\r" }, { "DIRECT\n" }, { "DIRECT\0" },
			{ "PROXY a:1 b" }, { "PROXY:1" }, { "SOCKS55 a:1" }, { "PROXY [::1]" }, { 7 }, {},
		}) do
			local proxies = Runtime.parse_answer(case[1], 4)
			helpers.assert_eq(proxies, case[2] and { case[2] } or nil, "case " .. index)
		end
	end)
end)

return helpers
