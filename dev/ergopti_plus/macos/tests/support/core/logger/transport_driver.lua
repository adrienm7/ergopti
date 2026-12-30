--- tests/support/core/logger/transport_driver.lua

--- ==============================================================================
--- MODULE: Log Transport Test Driver
--- DESCRIPTION:
--- Starts the real transport over its native fixture and moves its clock: the
--- steps every transport contract case shares.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.log_transport_fixture")

--- Runs a body over a started transport.
--- @param options table|nil Fixture configuration.
--- @param body function Receives the context.
local function with_transport(options, body)
	Fixture.with_fixture(function()
		local context = Fixture.new_context(options or { batch_records = 1 })
		Fixture.configure(context)
		body(context)
	end)
end

--- Advances the clock by one step and runs one pump tick.
local function tick(context, seconds)
	context.state.clock = context.state.clock + (seconds or 0)
	context.state.pump()
end

--- Runs quarter-second ticks up to a clock offset; the start is exact in binary.
local function run_until(context, offset)
	while context.state.clock < 100 + offset do tick(context, 0.25) end
end

local function count(context) return #context.state.sends - 1 end

--- Runs one body per case, each over its own fixture context.
local function each(cases, body)
	Fixture.with_fixture(function()
		for index, case in ipairs(cases) do body(Fixture.new_context(case.config), case, index) end
	end)
end

--- Replaces the bootstrap socket by one whose operations the case overrides.
local function with_bootstrap(context, overrides)
	local calls = {}
	local response = { v = 1, kind = "ack", token = Fixture.TOKEN, session = Fixture.SESSION, ack = 0 }
	for key, value in pairs(overrides.response or {}) do response[key] = value end
	local socket = {
		settimeout = function(self, seconds) calls[#calls + 1] = "settimeout " .. seconds return self end,
		sendto = function(_, payload) calls[#calls + 1] = "sendto" return #payload end,
		receivefrom = function(_, size)
			calls[#calls + 1] = "receivefrom " .. size
			return overrides.raw or context.hs.json.encode(response), overrides.host or "127.0.0.1",
				overrides.port or 49321
		end,
		close = function() calls[#calls + 1] = "close" return true end,
	}
	for name, method in pairs(overrides.socket or {}) do socket[name] = method or nil end
	context.options.bootstrap_socket_factory = overrides.factory or function() return socket end
	return calls
end

return {
	with_transport = with_transport, tick = tick, run_until = run_until, count = count, each = each,
	with_bootstrap = with_bootstrap,
}
