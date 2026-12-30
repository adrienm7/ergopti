--- tests/unit/core/network/adapters/curl_client/test_curl_client_native_cleanup.lua

--- ==============================================================================
--- MODULE: Curl Client Native Cleanup
--- DESCRIPTION:
--- Every pipe, timer and process an ended request took is given back once. A
--- refused close stays owned and is tried again until the native loop accepts it.
--- ==============================================================================

package.loaded["tests.support.core.network.http_client_curl_fixture"] = nil
package.loaded["tests.support.core.network.curl_client_ports"] = nil
local helpers = require("tests.helpers")
local Ports = require("tests.support.core.network.curl_client_ports")

local TERM = { pid = -4321, signal = "sigterm" }

local failed, replace, send, FORMS = Ports.failed, Ports.replace, Ports.send, Ports.FORMS
local assert_all_closed_once = Ports.assert_all_closed_once

helpers.describe("curl client: handles of an ended request", function()
	for _, form in ipairs(FORMS) do
		helpers.it("curl-cleanup: " .. form .. " gives everything back once after an answer", function()
			local client, state = Ports.client()
			local results = {}
			send(client, form, results)
			if form == "post_stream_owned" then
				state.stdout("ok"); state.stderr("\nERGOPTI_HTTP_STATUS:200\n"); state.complete()
			else state.complete_request(1, "ok\nERGOPTI_HTTP_STATUS:200\n") end
			helpers.assert_true(#results == 1 and results[1].ok)
			assert_all_closed_once(state)
			helpers.assert_true(Ports.count(state, "timer_stop", state.timer) >= 1, "the deadline is stopped")
			for index = 1, 3 do helpers.assert_true(state.handles[index].read_stopped, "stream " .. index .. " is stopped before its close") end
			helpers.assert_eq(state.descriptor_closes, (form == "post" or form == "post_stream_owned") and { 100, 101 } or {})
			state.timer.callback()
			helpers.assert_eq(#results, 1, "a late deadline changes nothing")
			assert_all_closed_once(state)
		end)

		helpers.it("curl-cleanup: " .. form .. " ends its process group at the deadline", function()
			local client, state = Ports.client()
			local results = {}
			send(client, form, results)
			state.timer.callback()
			helpers.assert_eq({ state.kills[1], state.kills[2] }, { TERM, { pid = -4321, signal = "sigkill" } })
			state.exit(0, 15)
			helpers.assert_eq(results, { failed("timeout") })
			helpers.assert_eq(client.isActive(), false)
			assert_all_closed_once(state)
		end)
	end

	helpers.it("curl-cleanup: the process handle is kept until curl exited", function()
		for _, form in ipairs(FORMS) do
			local client, state = Ports.client()
			send(client, form, {})
			state.timer.callback()
			helpers.assert_eq(state.process.closing, false, form)
			state.exit(0, 15)
			helpers.assert_true(state.process.closing, form)
		end
	end)
end)

helpers.describe("curl client: handles of a plain request", function()
	for _, case in ipairs({
		{ name = "a binding without read_stop", hook = function(fake) fake.read_stop = nil end },
		{ name = "a raising read_stop", hook = Ports.refuse("read_stop", "throw") },
		{ name = "a raising timer_stop", hook = Ports.refuse("timer_stop", "throw") },
	}) do
		helpers.it("curl-cleanup: " .. case.name .. " still closes a plain request", function()
			local client, state = Ports.client({ hook = case.hook })
			local results = {}
			send(client, "get", results)
			state.complete_request(1, "ok\nERGOPTI_HTTP_STATUS:200\n")
			helpers.assert_true(results[1].ok)
			assert_all_closed_once(state)
		end)
	end

	helpers.it("curl-cleanup: a plain request does not close what is already closing", function()
		local client, state = Ports.client()
		send(client, "get", {})
		state.handles[2].closing = true
		state.complete_request(1, "ok\nERGOPTI_HTTP_STATUS:200\n")
		helpers.assert_eq(Ports.count(state, "close", state.handles[2]), 0)
		helpers.assert_eq(Ports.count(state, "close", state.handles[3]), 1)
	end)

	helpers.it("curl-cleanup: a raising close does not cost a plain request its answer", function()
		local client, state = Ports.client({ hook = Ports.refuse("close", "throw") })
		local results = {}
		send(client, "get", results)
		state.complete_request(1, "ok\nERGOPTI_HTTP_STATUS:200\n")
		helpers.assert_true(results[1].ok)
	end)
end)

helpers.describe("curl client: refused closes", function()
	for shape in pairs(Ports.REFUSALS) do
		helpers.it("curl-refused-close: " .. shape .. " keeps an owned request until its retry", function()
			local client, state = Ports.client({ hook = replace("close", function(port, state, handle, callback)
				if handle == state.handles[2] and not state.allow_all then return Ports.REFUSALS[shape == "nil" and "error" or shape]() end
				return port(handle, callback)
			end) })
			local results = {}
			local operation = send(client, "get_owned", results)
			state.complete_request(1, "ok\nERGOPTI_HTTP_STATUS:200\n")
			helpers.assert_eq({ operation:is_settled(), #results }, { false, 0 }, "an open pipe is still owned")
			local monitor = state.timer_starts[#state.timer_starts]
			helpers.assert_eq({ monitor.timer == state.timer, monitor.timeout, monitor.repeat_ms }, { true, 50, 50 }, "the same timer polls")
			monitor.callback()
			helpers.assert_eq(operation:is_settled(), false)
			state.allow_all = true
			monitor.callback()
			helpers.assert_eq({ operation:is_settled(), #results }, { true, 1 })
			local calls = #state.calls
			monitor.callback()
			helpers.assert_eq(#state.calls, calls, "a late poll touches nothing")
		end)

		helpers.it("curl-refused-close: " .. shape .. " keeps a plain body until its retry", function()
			local client, state = Ports.client({ hook = replace("close", function(port, state, handle, callback)
				if handle == state.handles[2] and not state.allow_all then return Ports.REFUSALS[shape]() end
				return port(handle, callback)
			end) })
			local results = {}
			helpers.assert_true(send(client, "post", results))
			state.timer.callback()
			helpers.assert_eq({ #results, client.isActive() }, { 0, false })
			local refused = {}
			helpers.assert_eq(send(client, "get", refused), false)
			helpers.assert_eq(refused, { failed("previous request cleanup pending") })
			helpers.assert_eq(#state.requests, 1)
			state.allow_all = true
			state.exit(0, 15)
			helpers.assert_eq(results, { failed("timeout") }, "the retry at exit delivers the answer")
			helpers.assert_true(send(client, "get", refused), "and frees its owner")
		end)
	end

	for shape in pairs(Ports.REFUSALS) do
		helpers.it("curl-refused-close: a poll refused with " .. shape .. " is armed again by the next attempt", function()
			local client, state = Ports.client({ descendants_alive = true, hook = replace("timer_start", function(port, state, timer, delay, every, callback)
				if every > 0 and not state.allow_all then return Ports.REFUSALS[shape]() end
				return port(timer, delay, every, callback)
			end) })
			local operation = send(client, "get_owned", {})
			state.complete_request(1, "ok\nERGOPTI_HTTP_STATUS:200\n")
			state.allow_all = true
			local attempts = Ports.count(state, "timer_start")
			operation:request_cancel()
			helpers.assert_eq(Ports.count(state, "timer_start"), attempts + 1, "the refused poll")
			operation:request_cancel()
			helpers.assert_eq(Ports.count(state, "timer_start"), attempts + 1, "a running poll is left alone")
		end)
	end
end)

helpers.describe("curl client: cancelling with a refused close", function()
	helpers.it("curl-refused-close: cancelling again retries a plain body and drops its answer", function()
		local client, state = Ports.client({ hook = replace("close", function(port, state, handle, callback)
			if handle == state.handles[2] and not state.allow_all then return nil, "EIO" end
			return port(handle, callback)
		end) })
		local results = {}
		send(client, "post", results)
		state.timer.callback()
		helpers.assert_eq(client.cancel(), false, "the pipe is still open")
		state.allow_all = true
		local kills = #state.kills
		helpers.assert_eq(client.cancel(), false, "curl has not exited")
		helpers.assert_eq(state.kills[kills + 1], TERM, "a running group is ended again")
		state.exit(0, 15)
		helpers.assert_eq({ client.cancel(), #results }, { true, 0 })
		helpers.assert_true(send(client, "get", results))
	end)

	helpers.it("curl-refused-close: an unfinished foreign close is no acknowledgement", function()
		local client, state = Ports.client()
		local operation = send(client, "get_owned", {})
		state.handles[2].closing = true
		state.complete_request(1, "ok\nERGOPTI_HTTP_STATUS:200\n")
		helpers.assert_eq(operation:is_settled(), false)
		helpers.assert_eq(Ports.count(state, "close", state.handles[2]), 0)
		state.handles[2].closing = false
		state.timer.callback()
		helpers.assert_true(operation:is_settled())
	end)

	helpers.it("curl-refused-close: an unfinished foreign close keeps a plain body until its retry", function()
		local client, state = Ports.client()
		local results, refused = {}, {}
		helpers.assert_true(send(client, "post", results))
		state.handles[2].closing = true
		state.timer.callback()
		helpers.assert_eq(#results, 0)
		helpers.assert_eq(send(client, "get", refused), false)
		helpers.assert_eq(refused, { failed("previous request cleanup pending") })
		state.handles[2].closing = false
		state.exit(0, 15)
		helpers.assert_eq(results, { failed("timeout") })
	end)

	helpers.it("curl-refused-close: a close that schedules nothing is refused, whatever it answered", function()
		-- Handle 4 is the timer that polls the cleanup: it must stay usable.
		for index = 1, 4 do
			local client, state = Ports.client({ hook = replace("close", function(port, state, handle, callback)
				if handle == state.handles[index] and not state.allow_all then return 0 end
				return port(handle, callback)
			end) })
			local results = {}
			local operation = send(client, "post_stream_owned", results)
			state.stderr("\nERGOPTI_HTTP_STATUS:200\n"); state.complete()
			helpers.assert_eq({ operation:is_settled(), #results }, { false, 0 }, "handle " .. index)
			local monitor = state.timer_starts[#state.timer_starts]
			helpers.assert_eq({ monitor.timeout, monitor.repeat_ms }, { 50, 50 }, "handle " .. index .. " is polled")
			state.allow_all = true
			monitor.callback()
			helpers.assert_eq({ operation:is_settled(), #results }, { true, 1 }, "handle " .. index)
		end
	end)
end)

helpers.describe("curl client: closes that overlap", function()
	helpers.it("curl-refused-close: cancelling while a stream closes does not close it twice", function()
		local operation
		local client, state = Ports.client({ hook = replace("close", function(port, state, handle, callback)
			if handle == state.handles[1] and operation == nil then
				operation = state.operation
				operation:request_cancel()
			end
			return port(handle, callback)
		end) })
		-- Stdin closes inside the config write, before the operation is returned.
		local written
		local write = state.fake.write
		state.fake.write = function(pipe, data, callback)
			if pipe == state.handles[1] then written = callback; return true end
			return write(pipe, data, callback)
		end
		state.operation = send(client, "get_owned", {})
		written(nil)
		state.exit(0, 15)
		helpers.assert_true(state.operation:is_settled())
		for index, handle in ipairs(state.handles) do helpers.assert_eq(Ports.count(state, "close", handle), 1, "handle " .. index) end
	end)

	helpers.it("curl-refused-close: the answer of a refused attempt does not count for the next one", function()
		local late
		local client, state = Ports.client({ defer_close = true, hook = replace("close", function(port, state, handle, callback)
			if handle == state.handles[2] and not late then late = callback; return nil, "EIO" end
			return port(handle, callback)
		end) })
		local operation = send(client, "get_owned", {})
		state.complete_request(1, "ok\nERGOPTI_HTTP_STATUS:200\n")
		state.timer.callback()
		late()
		for _, close in ipairs(state.closes) do
			if close.handle ~= state.handles[2] then close.acknowledged = true; close.callback() end
		end
		helpers.assert_eq(operation:is_settled(), false, "the second attempt has not answered")
		state.ack_closes(); state.ack_closes()
		helpers.assert_true(operation:is_settled())
	end)
end)
