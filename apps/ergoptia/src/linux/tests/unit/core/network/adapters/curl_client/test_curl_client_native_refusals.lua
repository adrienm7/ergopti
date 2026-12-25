--- tests/unit/core/network/adapters/curl_client/test_curl_client_native_refusals.lua

--- ==============================================================================
--- MODULE: Curl Client Native Refusals
--- DESCRIPTION:
--- Any native call can be refused while a request starts or runs. Whatever it took
--- by then is given back, curl is ended if it already runs, and a descriptor
--- number another file already reuses is never closed.
--- ==============================================================================

package.loaded["tests.support.core.network.http_client_curl_fixture"] = nil
package.loaded["tests.support.core.network.curl_client_ports"] = nil
local helpers = require("tests.helpers")
local Ports = require("tests.support.core.network.curl_client_ports")

local TERM = { pid = -4321, signal = "sigterm" }

local failed, replace, send, FORMS = Ports.failed, Ports.replace, Ports.send, Ports.FORMS
local assert_all_closed_once = Ports.assert_all_closed_once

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
				for _, port in ipairs({ "close", "read_stop", "timer_stop" }) do
					for _, call in ipairs(state.calls) do
						helpers.assert_true(call[1] ~= port or call[2] ~= nil, case.name .. ": " .. port .. " names a handle that exists")
					end
				end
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
end)

helpers.describe("curl client: raw descriptors that cannot be closed", function()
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
