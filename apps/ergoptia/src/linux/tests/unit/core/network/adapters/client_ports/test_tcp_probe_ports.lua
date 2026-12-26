--- tests/unit/core/network/adapters/client_ports/test_tcp_probe_ports.lua

--- ==============================================================================
--- MODULE: Test TCP Reachability Probe Over Scripted Ports
--- DESCRIPTION:
--- Drives core/network/adapters/tcp_probe.lua over a scripted libuv whose
--- resolver, connects and closes answer only when a case says so:
--- 1. argument bounds, and the exact values handed to each native call;
--- 2. one answer whatever arrives later, and the next address on a refusal;
--- 3. a handle closed once, retried only when the refused close is not pending;
--- 4. the bounds and defaults of a relay address.
--- ==============================================================================

local helpers = require("tests.helpers")
local Logger = require("core.logger.engine.shim")
local Probe = require("core.network.adapters.tcp_probe")

local ADDRESS = { addr = "192.0.2.1", port = 80, family = "inet" }

--- Builds a libuv double whose completions are fired by the case.
--- @param config table|nil Overrides: timer, tcp (handle fields), arm, new_timer, new_tcp, resolve.
--- @return table luv, table world
local function scripted(config)
	config = config or {}
	local world = { closes = {}, pending = {}, connects = {}, cancels = {}, sockets = 0, resolves = {} }
	--- One owned handle; its close completes at world.retire().
	local function handle(kind, fields)
		local value = { kind = kind }
		value.is_closing = function() return false end
		value.close = function(self, callback)
			world.closes[#world.closes + 1] = kind
			if callback then world.pending[#world.pending + 1] = callback end
		end
		value.connect = function(self, address, port, callback)
			world.connects[#world.connects + 1] = { address = address, port = port, done = callback }
			return config.connect_receipt == nil and 0 or config.connect_receipt or nil
		end
		for key, field in pairs(fields or {}) do value[key] = field end
		return value
	end
	local luv = {
		update_time = function() end,
		new_timer = function()
			if config.new_timer == false then return nil end
			world.timer = handle("timer", config.timer)
			return world.timer
		end,
		timer_start = function(timer, timeout, repeat_ms, callback)
			world.armed, world.expire = { timer == world.timer, timeout, repeat_ms }, callback
			if config.arm == false then return nil, "EINVAL" end
			return 0
		end,
		getaddrinfo = function(host, service, hints, callback)
			world.resolves[#world.resolves + 1] = { host, service, hints }
			world.resolved = callback
			if config.resolve == false then return nil, "ENOSYS" end
			world.request = {}
			return world.request
		end,
		cancel = function(request) world.cancels[#world.cancels + 1] = request == world.request; return 0 end,
		new_tcp = function()
			world.sockets = world.sockets + 1
			if config.new_tcp == false then return nil end
			return handle("tcp" .. world.sockets, config.tcp)
		end,
	}
	--- Completes every close requested so far.
	function world.retire()
		local pending = world.pending
		world.pending = {}
		for _, callback in ipairs(pending) do callback() end
	end
	return luv, world
end

--- Starts one probe and records its answers.
--- @param config table|nil See scripted().
--- @param host string|nil Host to probe.
--- @return table child, table world, table answers
local function start(config, host)
	local luv, world = scripted(config)
	local answers = {}
	local child, err = Probe.probe(host or "relay.example", 80, 250, function(...)
		answers[#answers + 1] = { ... }
	end, luv)
	helpers.assert_nil(err)
	return assert(child), world, answers
end

--- Counts the errors reported while `body` runs.
--- @param body function
--- @param words string|nil What every one of them says.
--- @return number
local function reported(body, words)
	local original, messages = Logger.error, {}
	Logger.error = function(tag, message)
		assert(tag == "core.network.adapters.tcp_probe", "a report names its module")
		messages[#messages + 1] = message
	end
	local ok, err = pcall(body)
	Logger.error = original
	if not ok then error(err, 0) end
	for _, message in ipairs(messages) do helpers.assert_contains(message, words or "TCP probe") end
	return #messages
end

helpers.describe("tcp probe ports: arguments and native calls", function()
	helpers.it("(tcp-probe-ports) admits exactly the documented argument range", function()
		local function callback() end
		local cases = {
			{ "h", 1, 1, callback, true }, { "h", 65535, 0.5, callback, true },
			{ "h", 0, 1, callback }, { "h", 65536, 1, callback }, { "h", 1.5, 1, callback }, { "h", "80", 1, callback },
			{ "h", 80, 0, callback }, { "h", 80, "9", callback }, { "h", 80, nil, callback }, { "h", 80, 1, nil },
			{ "h", 80, 1, "callback" }, { "", 80, 1, callback }, { nil, 80, 1, callback }, { 7, 80, 1, callback },
			{ "\0h", 80, 1, callback }, { "h\0", 80, 1, callback },
		}
		for index, case in ipairs(cases) do
			local luv, world = scripted()
			local child, err = Probe.probe(case[1], case[2], case[3], case[4], luv)
			helpers.assert_eq(child ~= nil, case[5] == true, "case " .. index)
			helpers.assert_eq(err, not case[5] and "tcp probe arguments are invalid" or nil, "case " .. index)
			helpers.assert_eq(world.timer ~= nil, case[5] == true, "a refusal allocates nothing, case " .. index)
		end
	end)

	helpers.it("(tcp-probe-ports) arms a one-shot deadline and resolves a stream address", function()
		local child, world, answers = start()
		helpers.assert_eq(world.armed, { true, 250, 0 })
		helpers.assert_eq(world.resolves, { { "relay.example", "80", { socktype = "stream" } } })
		world.resolved(nil, { ADDRESS })
		helpers.assert_eq(world.connects[1].address, "192.0.2.1")
		helpers.assert_eq(world.connects[1].port, 80)
		helpers.assert_eq(#answers, 0)
		helpers.assert_eq(child.is_settled(), false)
	end)

	helpers.it("(tcp-probe-ports) uses the installed libuv when the caller names none", function()
		local luv, world = scripted()
		local restore = helpers.keep_loaded({ "luv" })
		package.loaded.luv = luv
		local ok, child = pcall(Probe.probe, "relay.example", 80, 250, function() end)
		restore()
		helpers.assert_true(ok, tostring(child))
		helpers.assert_eq(#world.resolves, 1)
		helpers.assert_not_nil(child)
	end)

	helpers.it("(tcp-probe-ports) refuses a missing or unarmed timer without resolving", function()
		local luv, world = scripted({ new_timer = false })
		local child, err = Probe.probe("h", 80, 250, function() end, luv)
		helpers.assert_nil(child)
		helpers.assert_eq(err, "tcp probe timer unavailable")
		helpers.assert_eq(#world.resolves, 0)
		luv, world = scripted({ arm = false })
		child, err = Probe.probe("h", 80, 250, function() end, luv)
		helpers.assert_nil(child)
		helpers.assert_eq(err, "tcp probe timer refused: EINVAL")
		helpers.assert_eq(#world.resolves, 0)
		helpers.assert_eq(world.closes, { "timer" }, "the unused timer is released")
	end)
end)

helpers.describe("tcp probe ports: one answer", function()
	helpers.it("(tcp-probe-ports) names why no address answered", function()
		local cases = {
			{ function(world) world.resolved("EAI_AGAIN", { ADDRESS }) end, "resolve" },
			{ function(world) world.resolved(nil, "not a list") end, "resolve" },
			{ function(world) world.resolved(nil, {}) end, "resolve" },
			{ function(world) world.resolved(nil, { ADDRESS }); world.connects[1].done("ECONNREFUSED") end, "connect" },
			{ function(world) world.resolved(nil, { ADDRESS }) end, "connect", { new_tcp = false } },
			{ function(world) world.resolved(nil, { ADDRESS }) end, "connect", { connect_receipt = false } },
			{ function(world) world.expire(); world.resolved(nil, { ADDRESS }) end, "timeout" },
			{ function() end, "resolve", { resolve = false } },
		}
		for index, case in ipairs(cases) do
			local child, world, answers = start(case[3])
			case[1](world)
			helpers.assert_eq(#answers, 0, "nothing before the handles close, case " .. index)
			world.retire()
			helpers.assert_eq(answers, { { false, case[2] } }, "case " .. index)
			helpers.assert_true(child.is_settled())
		end
	end)

	helpers.it("(tcp-probe-ports) keeps its first answer and cancels no finished lookup", function()
		local child, world, answers = start()
		world.resolved(nil, { ADDRESS, { addr = "192.0.2.2", port = 80 } })
		world.connects[1].done(nil)
		world.expire()
		world.connects[1].done("ECONNRESET")
		helpers.assert_eq(#world.connects, 1, "a later event starts no other connect")
		helpers.assert_eq(#world.cancels, 0)
		world.retire()
		world.connects[1].done("ECANCELED")
		helpers.assert_eq(answers, { { true } })
		helpers.assert_eq(world.closes, { "timer", "tcp1" }, "a late connect result touches no retired handle")
		helpers.assert_true(child.is_settled())
	end)

	helpers.it("(tcp-probe-ports) cancels only the lookup still running", function()
		local child, world, answers = start()
		helpers.assert_eq(child.cancel(), true)
		helpers.assert_eq(world.cancels, { true })
		world.retire()
		helpers.assert_eq(child.is_settled(), false, "the resolver still owns its callback")
		world.resolved("ECANCELED")
		helpers.assert_true(child.is_settled())
		helpers.assert_eq(answers, {})
	end)

	helpers.it("(tcp-probe-ports) walks the addresses in order and closes each refused socket", function()
		local _, world, answers = start()
		world.resolved(nil, { ADDRESS, { addr = "192.0.2.2", port = 81 }, { addr = "192.0.2.3", port = 82 } })
		world.connects[1].done("ECONNREFUSED")
		helpers.assert_eq(world.closes, { "tcp1" })
		world.connects[2].done("ECONNREFUSED")
		world.connects[3].done(nil)
		local asked = {}
		for index, connect in ipairs(world.connects) do asked[index] = { connect.address, connect.port } end
		helpers.assert_eq(asked, { { "192.0.2.1", 80 }, { "192.0.2.2", 81 }, { "192.0.2.3", 82 } })
		helpers.assert_eq(world.closes, { "tcp1", "tcp2", "timer", "tcp3" })
		world.retire()
		helpers.assert_eq(answers, { { true } })
	end)

	helpers.it("(tcp-probe-ports) adds the literal's zone only to an unscoped IPv6 address", function()
		local cases = {
			{ "fe80::1%eth0", { addr = "fe80::1", port = 80, family = "inet6" }, "fe80::1%eth0" },
			{ "fe80::1%eth0", { addr = "fe80::1%eth1", port = 80, family = "inet6" }, "fe80::1%eth1" },
			{ "fe80::1%eth0", { addr = "192.0.2.9", port = 80, family = "inet" }, "192.0.2.9" },
			{ "fe80::1%br-lan_0.1", { addr = "fe80::1", port = 80, family = "inet6" }, "fe80::1%br-lan_0.1" },
			{ "relay.example", { addr = "2001:db8::1", port = 80, family = "inet6" }, "2001:db8::1" },
			{ "relay%eth0", { addr = "2001:db8::1", port = 80, family = "inet6" }, "2001:db8::1" },
		}
		for index, case in ipairs(cases) do
			local _, world = start(nil, case[1])
			world.resolved(nil, { case[2] })
			helpers.assert_eq(world.connects[1].address, case[3], "case " .. index)
		end
	end)
end)

helpers.describe("tcp probe ports: handle retirement", function()
	helpers.it("(tcp-probe-ports) never closes a handle twice while its close is pending", function()
		local child, world, answers = start()
		world.resolved(nil, { ADDRESS })
		world.connects[1].done(nil)
		child.cancel()
		helpers.assert_eq(world.closes, { "timer", "tcp1" })
		world.retire()
		helpers.assert_true(child.is_settled())
		helpers.assert_eq(answers, {}, "a cancel before publication revokes the answer")
	end)

	helpers.it("(tcp-probe-ports) forgets a refused socket once it closed", function()
		local closes = 0
		local child, world, answers = start({ tcp = { close = function(_, callback) closes = closes + 1; callback() end } })
		world.resolved(nil, { ADDRESS })
		world.connects[1].done("ECONNREFUSED")
		helpers.assert_eq(closes, 1, "the last answer must not close the retired socket again")
		world.retire()
		helpers.assert_true(child.is_settled())
		helpers.assert_eq(answers, { { false, "connect" } })
	end)

	helpers.it("(tcp-probe-ports) still owes a refused socket it could not inspect", function()
		local child, world, answers
		reported(function()
			child, world, answers = start({ tcp = { is_closing = function() error("inspection") end } })
			world.resolved(nil, { ADDRESS })
			world.connects[1].done("ECONNREFUSED")
		end)
		world.retire()
		helpers.assert_eq({ child.is_settled(), answers }, { false, {} })
	end)

	helpers.it("(tcp-probe-ports) counts one close per handle even when it reports twice", function()
		local child, world = start({ timer = { close = function(_, callback) callback(); callback() end } })
		world.resolved(nil, { ADDRESS })
		world.connects[1].done(nil)
		helpers.assert_eq(child.is_settled(), false, "the socket is still open")
		world.retire()
		helpers.assert_true(child.is_settled())
	end)

	helpers.it("(tcp-probe-ports) reports a refused close and retries it only when none is pending", function()
		--- A timer whose first close answers `receipt`.
		local function attempt(receipt, scheduled, completes)
			local closes, closing, last = 0, false, nil
			local child, world
			local errors = reported(function()
				child, world = start({ timer = {
					is_closing = function() return closing end,
					close = function(_, callback)
						closes, last = closes + 1, callback
						if completes then callback() end
						closing = scheduled
						return unpack(receipt, 1, 2)
					end,
				} })
				world.resolved("EAI_FAIL")
				if closing == true then closing = false end
				child.cancel()
			end, "close was refused")
			return closes, errors, child, last
		end
		local cases = {
			{ { false, nil }, false, false, 2, 2 }, { { nil, "EBADF" }, false, false, 2, 2 },
			{ { false, nil }, true, false, 1, 1 }, { { nil, nil }, false, false, 1, 0 },
			{ { true, nil }, false, false, 1, 0 }, { { false, "EBADF" }, false, true, 1, 0 },
		}
		for index, case in ipairs(cases) do
			local closes, errors, child, last = attempt(case[1], case[2], case[3])
			helpers.assert_eq(closes, case[4], "closes, case " .. index)
			helpers.assert_eq(errors, case[5], "reports, case " .. index)
			helpers.assert_eq(child.is_settled(), case[3], "case " .. index)
			last()
			helpers.assert_true(child.is_settled(), "case " .. index)
		end
	end)
end)

helpers.describe("tcp probe ports: reports", function()
	helpers.it("(tcp-probe-ports) leaves a handle it cannot inspect, and reports it unless it is closing", function()
		for index, case in ipairs({
			{ function() return true end, 0 }, { function() return nil end, 1, "inconclusive" }, { function() error("inspection") end, 1, "inspection failed" },
		}) do
			local child, world
			helpers.assert_eq(reported(function()
				child, world = start({ timer = { is_closing = case[1] } })
				world.resolved("EAI_FAIL")
			end, case[3]), case[2], "case " .. index)
			helpers.assert_eq(world.closes, {}, "case " .. index)
			helpers.assert_eq(child.is_settled(), false, "case " .. index)
		end
	end)

	helpers.it("(tcp-probe-ports) reports a raising callback once and no healthy one", function()
		--- Runs one probe with the given callback and listeners.
		local function run(callback, listener, words)
			return reported(function()
				local luv, world = scripted()
				local child = assert(Probe.probe("h", 80, 250, callback, luv))
				helpers.assert_eq(child.on_settled(listener), true)
				world.resolved("EAI_FAIL")
				world.retire()
				helpers.assert_eq(child.on_settled(listener), true)
			end, words)
		end
		local function healthy() end
		local function raising() error("controlled") end
		helpers.assert_eq(run(healthy, healthy), 0)
		helpers.assert_eq(run(raising, healthy, "completion callback raised"), 1)
		helpers.assert_eq(run(healthy, raising, "settlement callback raised"), 2, "before and after settlement")
		local child = start()
		helpers.assert_eq(child.on_settled("listener"), false)
	end)
end)

helpers.describe("tcp probe ports: relay addresses", function()
	helpers.it("(tcp-probe-ports) keeps the port bounds, defaults and decoding of a relay URL", function()
		local cases = {
			{ "http://relay:1", "relay", 1 }, { "http://relay:65535", "relay", 65535 },
			{ "http://relay:0" }, { "http://relay:65536" }, { "http://relay:" }, { "http://:80" }, { "http://a:b:80" },
			{ "https://[2001:db8::1]", "2001:db8::1", 443 }, { "http://[2001:db8::1]", "2001:db8::1", 1080 },
			{ "s5+x.y-z://relay", "relay", 1080 }, { "5s://relay:80" }, { "//relay:80" }, { "http://[::1" },
			{ "http://user@mail:pass@relay:80", "relay", 80 }, { "http://relay?x@y:81", "relay", 1080 },
			{ "http://relay#x:81", "relay", 1080 }, { "http://%72elay%2Da:80", "relay-a", 80 }, { "http://%00relay:80" }, { 7 }, {},
		}
		for index, case in ipairs(cases) do
			local host, port = Probe.relay_address(case[1])
			helpers.assert_eq(host, case[2], "host, case " .. index)
			helpers.assert_eq(port, case[3], "port, case " .. index)
		end
	end)
end)

return helpers
