--- tests/unit/core/network/bounds/test_info_probes.lua

--- ==============================================================================
--- MODULE: NetworkInfo Probes
--- DESCRIPTION:
--- What each network probe answers for each thing macOS can say: Wi-Fi identity
--- and strength, the ping and ifconfig subprocesses, and the reachability
--- targets. The process owner is doubled, so the exact command lines, the one
--- probe in flight and the retry after a failed launch are all visible.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "core.network.adapters.info"

--- Runs a scenario over a fresh adapter.
--- @param overrides table|nil hs overrides.
--- @param scenario function fn(info, world): world has spawned (with done and start_answer) and logs.
local function with_info(overrides, scenario)
	helpers.with_stub_scope({ MODULE, "core.logger.engine.logger", "core.process.adapters.shell_runner",
		"core.crypto.crypto" }, function()
		local world = { spawned = {}, logs = {}, start = function() return true end, digest = "d1g35t" }
		local logger = helpers.make_logger_stub()
		for _, level in ipairs({ "debug", "error" }) do
			logger[level] = function(tag, message, ...)
				world.logs[#world.logs + 1] = { level = level, tag = tag, text = string.format(message, ...) }
			end
		end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.process.adapters.shell_runner"] = { spawn = function(executable, args, on_done)
			world.spawned[#world.spawned + 1] = { executable = executable, args = args, done = on_done }
			return { start = function() return world.start() end }
		end }
		package.loaded["core.crypto.crypto"] = { sha256 = function(text)
			world.hashed = text
			return world.digest
		end }
		scenario(helpers.load_with_stubs(MODULE, overrides), world)
	end)
end

--- Asserts a call is refused with exactly the given text: whether
--- Lua or a wrapped assert() raised it decides the position printed before it.
local function refuses(expected, fn, ...)
	local ok, err = pcall(fn, ...)
	helpers.assert_eq(ok, false)
	helpers.assert_eq(err:match("%.lua:%d+: (.*)$") or err, expected)
end

--- Asserts the only log is one error naming the cause.
local function one_error(world, cause)
	helpers.assert_eq(#world.logs, 1)
	helpers.assert_eq({ world.logs[1].level, world.logs[1].tag }, { "error", MODULE })
	helpers.assert_contains(world.logs[1].text, cause)
end

helpers.describe("network info: the Wi-Fi identity", function()
	helpers.it("answers the digest of the network name, never the name", function()
		with_info({ wifi = { currentNetwork = function() return "Home" end } }, function(info, world)
			helpers.assert_eq(info.getSsidHash(), "d1g35t")
			helpers.assert_eq(world.hashed, "Home")
			world.digest = ""
			helpers.assert_nil(info.getSsidHash(), "a refused digest is no identity")
			helpers.assert_eq(world.logs, {})
		end)
	end)

	for _, case in ipairs({
		{ "no Wi-Fi API", false }, { "no current-network call", {} },
		{ "no network", { currentNetwork = function() return nil end } },
		{ "an empty name", { currentNetwork = function() return "" end } },
		{ "a numeric name", { currentNetwork = function() return 5 end } },
	}) do
		helpers.it("has no identity and no strength with " .. case[1], function()
			local wifi = case[2]
			if wifi then wifi.interfaceDetails = function() return { rssi = -40 } end end
			with_info({ wifi = wifi }, function(info, world)
				helpers.assert_nil(info.getSsidHash())
				helpers.assert_nil(info.getSignalStrength())
				helpers.assert_eq({ world.hashed, world.logs }, { nil, {} })
			end)
		end)
	end

	helpers.it("records a raising Wi-Fi API and answers nothing", function()
		local wifi = { currentNetwork = function() error("CoreWLAN is gone") end }
		with_info({ wifi = wifi }, function(info, world)
			helpers.assert_nil(info.getSsidHash())
			one_error(world, "CoreWLAN is gone")
		end)
		with_info({ wifi = wifi }, function(info, world)
			helpers.assert_nil(info.getSignalStrength())
			one_error(world, "CoreWLAN is gone")
		end)
	end)
end)

helpers.describe("network info: the Wi-Fi strength", function()
	for _, case in ipairs({
		{ -100, 0 }, { -101, 0 }, { -99, 1 }, { -99.5, 0 }, { -40, 60 }, { -1, 99 }, { 0, 100 }, { 7, 100 },
		{ "-40", nil }, { nil, nil },
	}) do
		helpers.it("reads " .. tostring(case[1]) .. " dBm as " .. tostring(case[2]), function()
			with_info({ wifi = { currentNetwork = function() return "Home" end,
				interfaceDetails = function() return { rssi = case[1] } end } }, function(info, world)
				helpers.assert_eq(info.getSignalStrength(), case[2])
				helpers.assert_eq(world.logs, {})
			end)
		end)
	end

	helpers.it("has no strength without interface details", function()
		local function current() return "Home" end
		for _, wifi in ipairs({ { currentNetwork = current },
			{ currentNetwork = current, interfaceDetails = function() return nil end } }) do
			with_info({ wifi = wifi }, function(info, world)
				helpers.assert_nil(info.getSignalStrength())
				helpers.assert_eq(world.logs, {})
			end)
		end
	end)
end)

helpers.describe("network info: the internet probe", function()
	local RECEIVED = "1 packets transmitted, 1 packets received, 0.0% packet loss\n"

	helpers.it("pings once, answers the last result, and refreshes on each call", function()
		with_info(nil, function(info, world)
			helpers.assert_eq({ info.hasInternetProbeResult(), info.isInternetReachable() }, { false, false })
			helpers.assert_eq({ world.spawned[1].executable, world.spawned[1].args },
				{ "/sbin/ping", { "-c", "1", "-t", "1", "8.8.8.8" } })
			helpers.assert_eq(info.isInternetReachable(), false)
			helpers.assert_eq(#world.spawned, 1, "one probe in flight at a time")
			world.spawned[1].done(0, RECEIVED, "")
			helpers.assert_eq({ info.hasInternetProbeResult(), info.isInternetReachable() }, { true, true })
			helpers.assert_eq(#world.spawned, 2)
			world.spawned[2].done(2, RECEIVED, "")
			helpers.assert_eq({ info.hasInternetProbeResult(), info.isInternetReachable() }, { true, false })
			helpers.assert_eq({ world.logs[1].level, #world.logs }, { "debug", 2 })
		end)
	end)

	for _, case in ipairs({
		{ "a lost packet", 0, "1 packets transmitted, 0 packets received\n" },
		{ "a failed ping that printed a packet", 1, RECEIVED },
		{ "no output", 0, nil },
	}) do
		helpers.it("reads " .. case[1] .. " as unreachable, from a reachable state", function()
			with_info(nil, function(info, world)
				info.isInternetReachable()
				world.spawned[1].done(0, RECEIVED, "")
				info.isInternetReachable()
				world.spawned[2].done(case[2], case[3], "")
				helpers.assert_eq(info.isInternetReachable(), false)
			end)
		end)
	end
end)

helpers.describe("network info: a probe that cannot start", function()
	for _, method in ipairs({ "isInternetReachable", "isVpnActive" }) do
		for _, case in ipairs({
			{ "refuses", function() return false end, "false" },
			{ "answers something else", function() return "started" end, "started" },
			{ "raises", function() error("no process left") end, "no process left" },
		}) do
			helpers.it(method .. " retries after a start that " .. case[1], function()
				with_info(nil, function(info, world)
					world.start = case[2]
					helpers.assert_eq(info[method](), false)
					one_error(world, case[3])
					info[method]()
					helpers.assert_eq(#world.spawned, 2, "the failed launch holds no probe slot")
				end)
			end)
		end
	end
end)

--- An ifconfig block.
local function block(name, flags, ...)
	return name .. ": flags=8051<" .. flags .. "> mtu 1380\n\t" .. table.concat({ ... }, "\n\t") .. "\n"
end
local V4 = "inet 10.8.0.2 --> 10.8.0.2 netmask 0xffffffff"

helpers.describe("network info: the tunnel probe", function()
	for _, case in ipairs({
		{ "utun", block("utun4", "UP,RUNNING", V4), true },
		{ "ipsec", block("ipsec12", "UP,RUNNING", V4), true },
		{ "ppp", block("ppp0", "UP,RUNNING", V4), true },
		{ "a kind without its number", block("utun", "UP", V4), false },
		{ "a longer name", block("utun0x", "UP", V4) .. block("xutun0", "UP", V4) .. block("xipsec0", "UP", V4)
			.. block("ipsec0x", "UP", V4) .. block("xppp0", "UP", V4) .. block("ppp0x", "UP", V4), false },
		{ "an ordinary interface", block("en0", "UP", V4), false },
		{ "UP last among the flags", block("utun0", "POINTOPOINT,UP", V4), true },
		{ "UP alone", block("utun0", "UP", V4), true },
		{ "a flag that contains UP", block("utun0", "UPPER,SETUP", V4), false },
		{ "no flags", "utun0: mtu 1380\n\t" .. V4 .. "\n", false },
		{ "a self-assigned address", block("utun0", "UP", "inet 169.254.3.4 netmask 0xffff0000"), false },
		{ "an address that only looks self-assigned", block("utun0", "UP", "inet 169.253.3.4 netmask 0"), true },
		{ "an address containing 169.254", block("utun0", "UP", "inet 10.169.254.4 netmask 0"), true },
		{ "a second address after a self-assigned one", block("utun0", "UP", "inet 169.254.3.4 netmask 0", V4), true },
		{ "the first link-local IPv6", block("utun0", "UP", "inet6 fe80::1%utun0 prefixlen 64"), false },
		{ "the last link-local IPv6", block("utun0", "UP", "inet6 febf::1%utun0 prefixlen 64"), false },
		{ "the IPv6 below link-local", block("utun0", "UP", "inet6 fe7f::1 prefixlen 64"), true },
		{ "the IPv6 above link-local", block("utun0", "UP", "inet6 fec0::1 prefixlen 64"), true },
		{ "an IPv6 without a first group", block("utun0", "UP", "inet6 ::1 prefixlen 128"), false },
		{ "a private IPv6", block("utun0", "UP", "inet6 fd00::42 prefixlen 64"), true },
		{ "an address of the next interface", block("utun0", "UP", "options=0") .. block("en0", "UP", V4), false },
		{ "an address of a tunnel that is down", block("utun0", "UP", "options=0") .. block("utun1", "RUNNING", V4), false },
		{ "a last line without its newline", block("utun0", "UP", V4):sub(1, -2), true },
		{ "Windows line ends", (block("utun0", "UP", "inet6 fd00::42"):gsub("\n", "\r\n")), true },
		{ "an address before any interface", "\t" .. V4 .. "\n", false },
		{ "no output", "", false },
	}) do
		helpers.it("reads " .. case[1] .. " as " .. (case[3] and "up" or "down"), function()
			with_info(nil, function(info, world)
				local answers = {}
				helpers.assert_eq(info.probe_vpn_status(function(...) answers[#answers + 1] = table.pack(...) end), true)
				helpers.assert_eq({ world.spawned[1].executable, world.spawned[1].args }, { "/sbin/ifconfig", {} })
				world.spawned[1].done(0, case[2], "")
				helpers.assert_eq(answers, { { case[3] and "up" or "down", n = 1 } })
			end)
		end)
	end

	for _, case in ipairs({ { 1, block("utun0", "UP", V4) }, { -1, block("utun0", "UP", V4) }, { 0, nil } }) do
		helpers.it(string.format("cannot tell after exit %d with %s", case[1], type(case[2])), function()
			with_info(nil, function(info, world)
				local answers = {}
				info.probe_vpn_status(function(status) answers[#answers + 1] = status end)
				world.spawned[1].done(case[1], case[2], "")
				helpers.assert_eq(answers, { "unknown" })
				-- The polled answer forgets a tunnel it can no longer prove
				info.isVpnActive()
				world.spawned[2].done(0, block("utun0", "UP", V4), "")
				helpers.assert_eq(info.isVpnActive(), true)
				world.spawned[3].done(case[1], case[2], "")
				helpers.assert_eq(info.isVpnActive(), false)
			end)
		end)
	end

	helpers.it("reports a probe that did not start and needs a callback", function()
		with_info(nil, function(info, world)
			world.start = function() return false end
			helpers.assert_eq(info.probe_vpn_status(function() end), false)
			refuses("the VPN probe needs a callback", info.probe_vpn_status, nil)
			helpers.assert_eq(#world.spawned, 1)
		end)
	end)

	helpers.it("polls ifconfig once at a time and records each refresh", function()
		with_info(nil, function(info, world)
			helpers.assert_eq({ info.isVpnActive(), info.isVpnActive(), #world.spawned }, { false, false, 1 })
			helpers.assert_eq({ world.spawned[1].executable, world.spawned[1].args }, { "/sbin/ifconfig", {} })
			world.spawned[1].done(0, block("utun0", "UP", V4), "")
			helpers.assert_eq({ #world.logs, world.logs[1].level }, { 1, "debug" })
			helpers.assert_eq(info.isVpnActive(), true)
		end)
	end)
end)

helpers.describe("network info: host reachability", function()
	--- A reachability double with the flag values of SCNetworkReachability.
	local function reachability(state)
		return { reachability = { flags = { reachable = 2, connectionRequired = 4 }, forHostName = function(host)
			state.host = host
			if state.no_target then return nil end
			local target = { stops = 0 }
			function target:setCallback(callback) self.callback = callback; return self end
			function target:start() return state.refuse_start ~= true and self or nil end
			function target:stop() self.stops = self.stops + 1; return self end
			state.target = target
			return target
		end } }
	end

	for _, case in ipairs({ { 0, "down" }, { 2, "up" }, { 4, "down" }, { 6, "down" }, { 1 << 16 | 2, "up" },
		{ 2.0, "unknown" }, { "2", "unknown" }, { nil, "unknown" } }) do
		helpers.it("classifies the flags " .. helpers.inspect(case[1]), function()
			with_info({ network = reachability({}) }, function(info)
				helpers.assert_eq(info.classify_reachability_flags(case[1]), case[2])
			end)
		end)
	end

	helpers.it("reports each change until it is stopped, once", function()
		local state, seen = {}, {}
		with_info({ network = reachability(state) }, function(info)
			local watch = info.watch_host_reachability("dns.test", function(...) seen[#seen + 1] = table.pack(...) end)
			helpers.assert_eq(state.host, "dns.test")
			state.target.callback(state.target, 2)
			state.target.callback(state.target, 0)
			helpers.assert_eq(seen, { { "up", n = 1 }, { "down", n = 1 } })
			watch.stop()
			watch.stop()
			helpers.assert_eq(state.target.stops, 1)
		end)
	end)

	helpers.it("keeps a watched target alive for its caller, and frees a stopped one", function()
		local state = {}
		with_info({ network = reachability(state) }, function(info)
			local watch = info.watch_host_reachability("dns.test", function() end)
			local weak = setmetatable({ state.target }, { __mode = "v" })
			local stop = watch.stop
			state.target, watch = nil, nil
			info.watch_host_reachability("other.test", function() end)
			local other = setmetatable({ state.target }, { __mode = "v" })
			state.target = nil
			collectgarbage()
			helpers.assert_eq(other[1] ~= nil, true, "nothing but the adapter holds this target")
			stop()
			stop = nil
			collectgarbage()
			helpers.assert_eq(weak[1], nil)
		end)
	end)

	for _, case in ipairs({
		{ "no host", nil, true, {}, "a reachability watch needs a host and a callback" },
		{ "an empty host", "", true, {}, "a reachability watch needs a host and a callback" },
		{ "no callback", "dns.test", false, {}, "a reachability watch needs a host and a callback" },
		{ "no target", "dns.test", true, { no_target = true }, "no reachability target for dns.test" },
		{ "a refused start", "dns.test", true, { refuse_start = true },
			"the reachability target for dns.test did not start" },
	}) do
		helpers.it("refuses a watch with " .. case[1], function()
			with_info({ network = reachability(case[4]) }, function(info)
				refuses(case[5], info.watch_host_reachability, case[2], case[3] and function() end or nil)
			end)
		end)
	end
end)

return true
