--- tests/unit/core/logger/adapters/transport/test_start_exchange.lua

--- ==============================================================================
--- MODULE: Log Transport Configure Exchange Tests
--- DESCRIPTION:
--- A refused start aborts the boot and its text is what the user and the support
--- report read. Each failure of the native exchange is named here.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.log_transport_fixture")
local Driver = require("tests.support.core.logger.transport_driver")
local without_luasocket = require("tests.support.core.logger.without_luasocket")

local each, with_bootstrap = Driver.each, Driver.with_bootstrap

local COMMITTED = "ergopti.logger.transport_session"

helpers.describe("log transport configure exchange", function()
	helpers.it("sends one exact configure datagram and opens the runtime socket in order", function()
		each({ { retention = 21 }, { retention = nil, expected = 14 }, { retention = "9", expected = 9 } },
			function(context, case)
				context.options.retention_days = case.retention
				helpers.assert_eq({ context:start() }, { true })
				local sent = context.state.sends[1]
				helpers.assert_eq({ sent.host, sent.port, #context.state.sends }, { "127.0.0.1", 49321, 1 })
				helpers.assert_eq(context.hs.json.decode(sent.data), {
					v = 1, token = Fixture.TOKEN, session = Fixture.SESSION, kind = "configure", sequence = 0,
					log_dir = "/tmp/ergopti/logs", retention_days = case.expected or case.retention,
				})
				helpers.assert_eq(context.state.preflight_timeouts, { 0.25 })
				helpers.assert_eq(context.state.activation_order, { "listen", "receive", "timer" })
				helpers.assert_eq({ context.state.listen_port, context.state.buffer_size, context.state.every_interval,
					context.state.bootstrap_close_calls }, { 0, 65535, 0.01, 1 })
			end)
	end)

	helpers.it("reads one answer of at most 8 KiB from the exact peer", function()
		each({ { port = "49321" } }, function(context, case)
			local calls = with_bootstrap(context, case)
			helpers.assert_eq({ context:start() }, { true })
			helpers.assert_eq(calls, { "settimeout 0.25", "sendto", "receivefrom 8192", "close" })
		end)
	end)
end)

helpers.describe("log transport failed exchange", function()
	helpers.it("names every way the exchange can fail and releases the socket", function()
		local refused = "bootstrap configure was refused: "
		local peer = "bootstrap configure ACK came from an unexpected peer"
		local contract = "bootstrap UDP socket contract is incomplete"
		each({
			{ detail = contract, socket = { settimeout = false } }, { detail = contract, socket = { sendto = false } },
			{ detail = contract, socket = { receivefrom = false } },
			{ detail = "bootstrap UDP timeout configuration failed: false", socket = { settimeout = function() return false end } },
			{ detail = "bootstrap UDP timeout configuration failed: nil", socket = { settimeout = function() end } },
			{ detail = "bootstrap UDP timeout configuration failed: t", socket = { settimeout = function() error("t", 0) end } },
			{ detail = "bootstrap configure send failed: 3", socket = { sendto = function() return 3 end } },
			{ detail = "bootstrap configure send failed: s", socket = { sendto = function() error("s", 0) end } },
			{ detail = "bootstrap configure ACK timed out or failed: nil", socket = { receivefrom = function() end } },
			{ detail = "bootstrap configure ACK timed out or failed: r", socket = { receivefrom = function() error("r", 0) end } },
			{ detail = peer, host = "192.168.1.2" }, { detail = peer, port = 49322 },
			{ detail = refused .. "invalid authenticated ACK", raw = "" },
			{ detail = refused .. "invalid authenticated ACK", raw = "not json" },
			{ detail = refused .. "invalid authenticated ACK", raw = "5" },
			{ detail = refused .. "invalid authenticated ACK", response = { v = 2 } },
			{ detail = refused .. "invalid authenticated ACK", response = { token = "other" } },
			{ detail = refused .. "invalid authenticated ACK", response = { session = "other" } },
			{ detail = refused .. "invalid authenticated ACK", response = { kind = "configure" } },
			{ detail = refused .. "invalid authenticated ACK", response = { ack = 1 } },
			{ detail = refused .. "invalid authenticated ACK", response = { ack = -1 } },
			{ detail = refused .. "invalid authenticated ACK", response = { ack = 0.5 } },
			{ detail = refused .. "native logger rejected the datagram", response = { kind = "nack" } },
			{ detail = refused .. "bad_folder", response = { kind = "nack", reason = "bad_folder", detail = 5 } },
			{ detail = refused .. "bad_folder (/x is a file)",
				response = { kind = "nack", reason = "bad_folder", detail = "/x is a file" } },
		}, function(context, case)
			local calls = with_bootstrap(context, case)
			helpers.assert_eq({ context:start() }, { false, case.detail })
			helpers.assert_eq(calls[#calls], "close", case.detail)
			helpers.assert_eq(context.state.new_calls, 0)
			helpers.assert_nil(context.hs.settings.get(COMMITTED), "an unproven session is not committed")
		end)
	end)

	helpers.it("reports a bootstrap socket that cannot be built, or was never available", function()
		each({
			{ function() error("no udp", 0) end, "no udp" }, { function() return nil end, "nil" },
			{ function() return false end, "false" },
		}, function(context, case)
			with_bootstrap(context, { factory = case[1] })
			helpers.assert_eq({ context:start() }, { false, "bootstrap UDP construction failed: " .. case[2] })
		end)
		helpers.with_fresh_modules({ "socket" }, function()
			without_luasocket(function()
				each({ { false }, { {} }, { { udp = 5 } } }, function(context, case)
					package.loaded["socket"] = case[1]
					context.options.bootstrap_socket_factory = nil
					helpers.assert_eq({ context:start() }, { false, "LuaSocket UDP bootstrap capability is unavailable" })
				end)
			end)
			each({ {} }, function(context)
				with_bootstrap(context, {})
				package.loaded["socket"] = { udp = context.options.bootstrap_socket_factory }
				context.options.bootstrap_socket_factory = nil
				helpers.assert_eq({ context:start() }, { true })
			end)
		end)
	end)
end)

helpers.describe("log transport bootstrap cleanup", function()
	helpers.it("adds the cleanup debt to the refusal, and retries it on the next start", function()
		each({
			{ close = function() return nil end, debt = "bootstrap UDP socket refused close: nil" },
			{ close = function() return false end, debt = "bootstrap UDP socket refused close: false" },
			{ close = function() error("c", 0) end, debt = "bootstrap UDP socket refused close: c" },
		}, function(context, case)
			local closes = 0
			with_bootstrap(context, { host = "10.0.0.1", socket = { close = function()
				closes = closes + 1
				return case.close()
			end } })
			helpers.assert_eq({ context:start() }, { false,
				"bootstrap configure ACK came from an unexpected peer; cleanup debt: " .. case.debt })
			helpers.assert_eq({ context:start() }, { false, "retained logger cleanup debt refused release" })
			helpers.assert_eq(closes, 2)
			case.close = function() return true end
			with_bootstrap(context, {})
			helpers.assert_eq({ context:start() }, { true })
			helpers.assert_eq(closes, 3, "the retained socket was released before the new one")
		end)
		each({ {} }, function(context)
			with_bootstrap(context, { socket = { close = function() return false end } })
			helpers.assert_eq({ context:start() }, { false, "bootstrap UDP socket refused close: false" })
		end)
		each({ {} }, function(context)
			with_bootstrap(context, { socket = { close = false } })
			helpers.assert_eq({ context:start() }, { false, "bootstrap UDP socket contract is incomplete; cleanup debt: "
				.. "bootstrap UDP socket has no close method" })
		end)
	end)
end)

return true
