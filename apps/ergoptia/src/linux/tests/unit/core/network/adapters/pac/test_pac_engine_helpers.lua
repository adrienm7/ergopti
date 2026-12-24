--- tests/unit/core/network/adapters/pac/test_pac_engine_helpers.lua

--- ==============================================================================
--- MODULE: PAC Native Helpers Over a Scripted Engine
--- DESCRIPTION:
--- The DNS, interface and sort helpers a PAC script reaches through
--- core/network/adapters/pac_runtime.lua, over native records laid out as the kernel
--- does: what each answers, and how an unusable call fails the script.
--- ==============================================================================

local helpers = require("tests.helpers")
-- The native half exists under LuaJIT alone; plain Lua only has to load this file.
if not pcall(require, "ffi") then return end
local ffi = require("ffi")
local Ports = require("tests.support.core.network.pac_engine_ports")

-- Native callbacks run from this file's calls: a compiled caller would forbid them.
if jit then jit.off(true, true) end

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
	local proxies, _, world = Ports.evaluate(Ports.answering(function(world)
		prepare(world, keep)
		code, answer = world.call(name, unpack(arguments))
	end), { limits = overrides })
	return code, answer, world, proxies ~= nil
end

local MIXED = { { nil }, { "unix" }, { "2001:db8::5" }, { "192.0.2.7" }, { "192.0.2.8" } }

helpers.describe("PAC engine calls: native helpers", function()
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
		code, answer = helper(function(world, keep)
			world.no_text_form = 1
			world.interfaces = chain("ergopti_pac_ifaddrs", INTERFACES, keep)
		end, "__ergoptiLocalAddresses", { false })
		helpers.assert_eq({ code, answer }, { 1, "192.0.2.4" }, "an address without a text form is skipped")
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
end)

helpers.describe("PAC engine calls: unusable helper calls", function()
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
			local proxies = Ports.evaluate(Ports.answering(function(world)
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

return helpers
