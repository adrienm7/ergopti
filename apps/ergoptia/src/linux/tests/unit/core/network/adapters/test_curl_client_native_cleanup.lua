--- tests/unit/core/network/adapters/test_curl_client_native_cleanup.lua

--- ==============================================================================
--- MODULE: Curl Client Native Cleanup
--- DESCRIPTION:
--- Every pipe, timer, descriptor and process a request took is given back once,
--- whichever call failed. A refused close stays owned and is tried again; a
--- descriptor number another file already reuses is never closed.
--- ==============================================================================

package.loaded["tests.support.core.network.http_client_curl_fixture"] = nil
package.loaded["tests.support.core.network.curl_client_ports"] = nil
local helpers = require("tests.helpers")
local Ports = require("tests.support.core.network.curl_client_ports")

local URL = "https://api.example/v1"
local TERM = { pid = -4321, signal = "sigterm" }

-- The calls that name one handle or one raw descriptor.
local HANDLE_PORTS = { close = true, is_closing = true, read_stop = true, timer_stop = true, fs_fstat = true, fs_close = true }

--- @param message string
--- @return table
local function failed(message) return { ok = false, status = 0, body = "", error = message } end

--- Asserts each allocated handle was given back exactly once.
--- @param state table
local function assert_all_closed_once(state)
	for index, handle in ipairs(state.handles) do
		helpers.assert_eq(Ports.count(state, "close", handle), 1, "handle " .. index .. " (" .. handle.kind .. ")")
	end
	-- libuv frees a closed handle: any later call on it reads freed memory.
	local closed = {}
	for index, call in ipairs(state.calls) do
		if HANDLE_PORTS[call[1]] then
			helpers.assert_true(call[2] ~= nil, "call " .. index .. " (" .. call[1] .. ") names a handle or a descriptor")
			helpers.assert_true(not closed[call[2]], "call " .. index .. " (" .. call[1] .. ") comes after the close of its handle")
			if call[1] == "close" then closed[call[2]] = true end
		end
	end
end

--- Wraps one native call, seeing the state and the original port.
--- @param name string
--- @param replacement function (port, state, ...)
--- @return function hook
local function replace(name, replacement)
	return function(fake, state)
		local port = fake[name]
		fake[name] = function(...) return replacement(port, state, ...) end
	end
end

--- Sends one request through each of the public dispatch forms.
--- @param client table
--- @param form string
--- @param results table
--- @return any receipt Boolean for the plain forms, operation for the owned ones.
local function send(client, form, results)
	local function done(result) results[#results + 1] = result end
	if form == "get" then return client.get(URL, {}, {}, done) end
	if form == "post" then return client.post(URL, {}, "typed", done, {}) end
	if form == "get_owned" then return client.get_owned(URL, {}, {}, done) end
	return client.post_stream_owned(URL, {}, "typed", {}, nil, done)
end

local FORMS = { "get", "post", "get_owned", "post_stream_owned" }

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

	for _, case in ipairs({
		{ name = "a binding without is_closing", hook = function(fake) fake.is_closing = nil end },
		{ name = "a raising is_closing", hook = Ports.refuse("is_closing", "throw") },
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

helpers.describe("curl client: refused allocations", function()
	local allocation = "libuv handle allocation failed"
	for _, form in ipairs(FORMS) do
		local cases = {}
		for _, shape in ipairs({ "throw", "nil", "false" }) do
			for nth = 1, 3 do cases[#cases + 1] = { name = "pipe " .. nth .. " " .. shape, hook = Ports.refuse("new_pipe", shape, nth), reason = allocation } end
			cases[#cases + 1] = { name = "timer " .. shape, hook = Ports.refuse("new_timer", shape), reason = allocation }
			cases[#cases + 1] = { name = "deadline " .. shape, hook = Ports.refuse("timer_start", shape, 1), reason = "timeout activation failed" }
			cases[#cases + 1] = { name = "config write " .. shape, hook = Ports.refuse("write", shape, 1), reason = "curl config write failed", spawned = true }
			cases[#cases + 1] = { name = "stdout reading " .. shape, hook = Ports.refuse("read_start", shape, 1), reason = "pipe activation failed", spawned = true }
			cases[#cases + 1] = { name = "stderr reading " .. shape, hook = Ports.refuse("read_start", shape, 2), reason = "pipe activation failed", spawned = true }
			if form:find("post", 1, true) then
				for nth = 4, 5 do cases[#cases + 1] = { name = "body handle " .. nth .. " " .. shape, hook = Ports.refuse("new_pipe", shape, nth), reason = allocation } end
				cases[#cases + 1] = { name = "body pair " .. shape, hook = Ports.refuse("pipe", shape), reason = allocation }
				cases[#cases + 1] = { name = "body write " .. shape, hook = Ports.refuse("write", shape, 2), reason = "curl body write failed", spawned = true }
			end
		end
		if form:find("post", 1, true) then
			for shape in pairs(Ports.REFUSALS) do
				for nth = 1, 2 do cases[#cases + 1] = { name = "body attachment " .. nth .. " " .. shape, hook = Ports.refuse("pipe_open", shape, nth), reason = allocation } end
			end
		end
		table.sort(cases, function(left, right) return left.name < right.name end)
		helpers.it("curl-refused-allocation: " .. form .. " gives back what it took", function()
			for _, case in ipairs(cases) do
				local client, state = Ports.client({ hook = case.hook })
				local results = {}
				local receipt = send(client, form, results)
				if type(receipt) == "table" then receipt = receipt.started end
				helpers.assert_eq(receipt, false, case.name)
				helpers.assert_eq(#state.requests, case.spawned and 1 or 0, case.name)
				if case.spawned then
					helpers.assert_eq(state.kills[1], TERM, case.name .. " ends curl")
					state.exit(0, 15)
				else helpers.assert_eq(#state.kills, 0, case.name) end
				helpers.assert_eq(results, { failed(case.reason) }, case.name)
				helpers.assert_eq(client.isActive(), false)
				for index, handle in ipairs(state.handles) do helpers.assert_true(handle.closing, case.name .. ": handle " .. index) end
				table.sort(state.descriptor_closes)
				helpers.assert_eq(state.descriptor_closes, state.descriptors, case.name .. ": each descriptor is closed once")
			end
		end)
	end

	for _, case in ipairs({
		{ name = "a raising spawn", spawn = function() error("no process") end, text = "curl spawn failed: " },
		{ name = "a refused spawn", spawn = function() return nil, "ENOENT", "no such file" end, text = "curl spawn failed: no such file" },
		{ name = "a refusal without detail", spawn = function() return nil, "ENOENT" end, text = "curl spawn failed: ENOENT" },
		{ name = "a process without its number", spawn = function() return {} end, text = "curl spawn failed: table" },
	}) do
		helpers.it("curl-refused-allocation: " .. case.name, function()
			for _, form in ipairs(FORMS) do
				local client, state = Ports.client({ hook = function(fake) fake.spawn = case.spawn end })
				local results = {}
				send(client, form, results)
				helpers.assert_eq(#results, 1, form)
				helpers.assert_eq(results[1].error:sub(1, #case.text), case.text)
				assert_all_closed_once(state)
			end
		end)
	end

	helpers.it("curl-refused-allocation: a binding without spawn is refused before any handle", function()
		local client, state = Ports.client({ hook = function(fake) fake.spawn = nil end })
		local results = {}
		helpers.assert_eq(send(client, "get", results), false)
		helpers.assert_eq({ results, #state.handles }, { { failed("asynchronous HTTP unavailable") }, 0 })
	end)
end)

helpers.describe("curl client: streams that fail while curl runs", function()
	for _, case in ipairs({
		{ name = "stdout", handle = 2, reason = "EIO" }, { name = "stderr", handle = 3, reason = "EIO" },
	}) do
		helpers.it("curl-stream-failure: a read error on " .. case.name .. " ends the request", function()
			for _, form in ipairs(FORMS) do
				local client, state = Ports.client()
				local results = {}
				send(client, form, results)
				state.handles[case.handle].read_callback("EIO")
				helpers.assert_eq(state.kills[1], TERM, form)
				state.handles[case.handle].read_callback("late")
				state.exit(0, 15)
				helpers.assert_eq(results, { failed("EIO") }, form)
				assert_all_closed_once(state)
			end
		end)
	end

	helpers.it("curl-stream-failure: a config curl never read ends the request", function()
		for _, form in ipairs(FORMS) do
			local written
			local client, state = Ports.client({ hook = replace("write", function(port, state, pipe, data, callback)
				if pipe == state.handles[1] then written = callback; return true end
				return port(pipe, data, callback)
			end) })
			local results = {}
			send(client, form, results)
			helpers.assert_eq(state.handles[1].closing, false, "stdin stays open during its write")
			written("EPIPE")
			helpers.assert_eq(state.kills[1], TERM)
			state.exit(0, 15)
			helpers.assert_eq(results, { failed("curl config write failed: EPIPE") }, form)
			local kills = #state.kills
			written("EPIPE")
			helpers.assert_eq({ #results, #state.kills }, { 1, kills }, "a late write error is ignored")
		end
	end)

	helpers.it("curl-stream-failure: a body curl never read ends the request", function()
		for _, form in ipairs({ "post", "post_stream_owned" }) do
			local client, state = Ports.client({ defer_body_write = true })
			local results = {}
			send(client, form, results)
			local pipe = state.body_pipe
			helpers.assert_eq({ state.body, pipe.closing }, { "typed", false }, "the pipe stays open during its write")
			state.body_written("EPIPE")
			helpers.assert_eq(state.kills[1], TERM)
			state.exit(0, 15)
			helpers.assert_eq(results, { failed("curl body write failed") }, form)
			assert_all_closed_once(state)
		end
	end)

	helpers.it("curl-stream-failure: a written body closes its pipe so curl sees the end", function()
		for _, form in ipairs({ "post", "post_stream_owned" }) do
			local client, state = Ports.client({ defer_body_write = true })
			send(client, form, {})
			helpers.assert_true(state.options.stdio[4].closing, "the reading end belongs to curl alone")
			state.body_written(nil)
			helpers.assert_true(state.body_pipe.closing)
			helpers.assert_true(client.isActive(), "the request itself goes on")
		end
	end)
end)

helpers.describe("curl client: raw body descriptors", function()
	-- The attachment fails, so both raw descriptors are still the client's own.
	for _, change in ipairs({ "gone", "dev", "ino", "type", "none" }) do
		for _, form in ipairs({ "post", "post_stream_owned" }) do
			helpers.it("curl-descriptor: after a refused close, " .. form .. " checks the number (" .. change .. ")", function()
				local client, state = Ports.client({ body_attach_failure = true, hook = replace("fs_close", function(port, state, descriptor)
					if state.allow_all then return port(descriptor) end
					state.descriptor_closes[#state.descriptor_closes + 1] = descriptor
					local same = state.identities[descriptor]
					local now = { dev = same.dev, ino = same.ino, type = same.type }
					if change == "gone" then now = nil elseif change ~= "none" then now[change] = "other" end
					state.identities[descriptor] = now
					return nil, "EIO"
				end) })
				local results = {}
				local receipt = send(client, form, results)
				state.allow_all = true
				local refused = #state.descriptor_closes
				if form == "post" then helpers.assert_true(client.cancel())
				else
					state.timer.callback()
					helpers.assert_true(receipt:is_settled())
				end
				local retried = {}
				for index = refused + 1, #state.descriptor_closes do retried[#retried + 1] = state.descriptor_closes[index] end
				helpers.assert_eq(retried, change == "none" and { 100, 101 } or {}, "only an unchanged pipe is closed again")
				if change ~= "none" then helpers.assert_eq(state.descriptor_closes, { 100, 101 }) end
				helpers.assert_true(send(client, "get", {}), "the owner is free again")
			end)
		end
	end

	for _, kept in ipairs({ 100, 101 }) do
		helpers.it("curl-descriptor: one end that stays open (" .. kept .. ") still holds a plain body", function()
			local client, state = Ports.client({ body_attach_failure = true, hook = replace("fs_close", function(port, state, descriptor)
				if descriptor == kept and not state.allow_all then return nil, "EIO" end
				return port(descriptor)
			end) })
			local results = {}
			helpers.assert_eq(send(client, "post", results), false)
			helpers.assert_eq({ client.cancel(), #results, #state.descriptor_closes }, { false, 0, 1 })
			state.allow_all = true
			helpers.assert_true(client.cancel())
			table.sort(state.descriptor_closes)
			helpers.assert_eq(state.descriptor_closes, { 100, 101 })
		end)
	end

	for _, shape in ipairs({ "nil", "throw" }) do
		helpers.it("curl-descriptor: a number that cannot be checked again is not closed (" .. shape .. ")", function()
			local client, state = Ports.client({ body_attach_failure = true, hook = replace("fs_fstat", function(port, state, descriptor)
				state.checks = (state.checks or 0) + 1
				-- Both ends are identified first; every later look fails.
				if state.checks > 2 and not state.allow_all then
					if shape == "throw" then error("EIO") end
					return nil, "EIO", "EIO"
				end
				return port(descriptor)
			end) })
			local results = {}
			helpers.assert_eq(send(client, "post", results), false)
			helpers.assert_eq({ state.descriptor_closes, #results }, { {}, 0 })
			helpers.assert_eq(client.cancel(), false)
			state.allow_all = true
			helpers.assert_true(client.cancel())
			helpers.assert_eq(state.descriptor_closes, { 100, 101 })
		end)
	end

	helpers.it("curl-descriptor: a number whose file was never known is not closed", function()
		local client, state = Ports.client({ body_metadata_failure = true })
		local results = {}
		local operation = send(client, "post_stream_owned", results)
		helpers.assert_eq({ operation.started, operation:is_settled(), #results }, { false, false, 0 })
		helpers.assert_eq(state.descriptor_closes, {})
		local cancelled, reason = operation:request_cancel()
		helpers.assert_eq({ cancelled, reason }, { false, "body-descriptor-retirement-pending" })
		state.allow_metadata = true
		state.timer.callback()
		helpers.assert_eq(state.descriptor_closes, {}, "a later answer cannot prove whose file it is")
		helpers.assert_eq(operation:is_settled(), false)
	end)
end)
