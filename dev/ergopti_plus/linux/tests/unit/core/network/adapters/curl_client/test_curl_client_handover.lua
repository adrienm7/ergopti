--- tests/unit/core/network/adapters/curl_client/test_curl_client_handover.lua

--- ==============================================================================
--- MODULE: Curl Client Hand-over Between Two Requests
--- DESCRIPTION:
--- A request that replaces another one can only start once nothing of the first
--- is left to close. A handle libuv refused to close stays with its request,
--- whatever form the next request takes.
--- ==============================================================================

package.loaded["tests.support.core.network.http_client_curl_fixture"] = nil
package.loaded["tests.support.core.network.curl_client_ports"] = nil
local helpers = require("tests.helpers")
local Ports = require("tests.support.core.network.curl_client_ports")

local URL = "https://api.example/v1"

helpers.describe("curl client: a handle the first request could not close", function()
	for _, form in ipairs({ "get", "post", "get_owned", "post_stream_owned" }) do
		helpers.it("curl-handover: is not forgotten by a " .. form .. " that replaces it", function()
			local client, state = Ports.client({ hook = Ports.replace("close", function(port, state, handle, callback)
				if handle == state.stuck then return nil, "EIO: the handle stays open" end
				return port(handle, callback)
			end) })
			client.post(URL, {}, "typed", function() end, {})
			local stuck = state.options.stdio[2]
			state.stuck = stuck
			local results = {}
			local answer = Ports.send(client, form, results)
			local started = type(answer) == "table" and answer.started or answer == true
			helpers.assert_eq({ started, #state.requests }, { false, 1 }, "nothing starts over an open handle")
			helpers.assert_eq({ #results, results[1].error }, { 1, "previous request cleanup pending" })
			state.stuck = nil
			state.exit(0, 15)
			client.cancel()
			helpers.assert_eq(stuck.closing, true, "the next cancellation closes it")
			helpers.assert_true(client.get(URL, {}, {}, function() end), "then the owner is free")
			helpers.assert_eq(#state.requests, 2)
		end)
	end
end)

helpers.describe("curl client: a plain request that keeps an open handle", function()
	--- Cancels a plain POST whose output pipe refuses its close.
	--- @return table client
	--- @return table state
	local function stuck()
		local client, state = Ports.client({ kill_failure = true, hook = Ports.replace("close", function(port, state, handle, callback)
			if handle == state.stuck then return nil, "EIO: the handle stays open" end
			return port(handle, callback)
		end) })
		client.post(URL, {}, "typed", function() end, {})
		state.stuck, state.allow_kills = state.options.stdio[2], true
		helpers.assert_true(client.cancel())
		return client, state
	end

	helpers.it("curl-stuck: is asked to end again, and says so when that is refused", function()
		local client, state = stuck()
		state.allow_kills = false
		helpers.assert_eq(client.cancel(), false, "the process still runs and cannot be signalled")
		state.allow_kills = true
		local signals = #state.kills
		helpers.assert_eq(client.cancel(), false, "the handle is still open")
		helpers.assert_true(#state.kills > signals, "the running process is asked again")
		state.stuck = nil
		helpers.assert_eq({ client.cancel(), state.options.stdio[2].closing }, { false, true }, "the handle closes before the process ends")
		state.exit(0, 15)
		signals = #state.kills
		helpers.assert_eq({ client.cancel(), #state.kills }, { true, signals }, "an ended process is signalled no more")
	end)

	helpers.it("curl-stuck: a body pipe that stays open ends curl at once", function()
		local client, state = Ports.client({ hook = Ports.refuse("close", "error", 1) })
		local results = {}
		helpers.assert_eq(client.post(URL, {}, "typed", function(result) results[#results + 1] = result end, {}), false)
		helpers.assert_eq(state.kills[1], { pid = -4321, signal = "sigterm" })
	end)
end)

helpers.describe("curl client: a request refused before it starts", function()
	helpers.it("curl-refused-owner: leaves its owner free", function()
		local client, state = Ports.client()
		local results = {}
		local function done(result) results[#results + 1] = result end
		local operation = client.dispatch_owned("", {}, nil, { method = "GET", buffered = true, authorized = function() return true end }, nil, done)
		helpers.assert_eq({ operation.started, operation:is_settled(), #results, results[1].error },
			{ false, true, 1, "curl URL must be a non-empty string" })
		helpers.assert_true(client.get_owned(URL, {}, {}, done).started)
		helpers.assert_eq(#state.requests, 1)
	end)

	helpers.it("curl-refused-owner: a header whose name cannot be read refuses the request, not the caller", function()
		local client, state = Ports.client()
		local unreadable = setmetatable({}, { __tostring = function() error("caller defect") end })
		for _, authorized in ipairs({ false, function() return true end }) do
			local operation = client.get_owned(URL, { [unreadable] = "x" }, { authorized = authorized or nil }, function() end)
			helpers.assert_eq({ operation.started, operation:is_settled(), #state.requests }, { false, true, 0 }, tostring(authorized))
		end
	end)

	helpers.it("curl-refused-owner: an envelope that is no table settles at once and reports a raising listener", function()
		local client, state = Ports.client()
		local operation = client.dispatch_owned(URL, {}, nil, "options", nil, function() error("caller defect") end)
		helpers.assert_eq({ operation.started, operation:is_settled(), operation:cancel(), operation:request_cancel(), state.levels.error },
			{ false, true, true, true, 1 })
		local told = 0
		helpers.assert_eq({ operation:on_settled("listener"), operation:on_settled(function() told = told + 1 end), told, state.levels.error },
			{ false, true, 1, 1 })
		helpers.assert_eq({ operation:on_settled(function() error("caller defect") end), state.levels.error }, { true, 2 })
	end)
end)

return helpers
