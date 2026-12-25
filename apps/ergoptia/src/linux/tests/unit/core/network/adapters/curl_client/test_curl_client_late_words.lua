--- tests/unit/core/network/adapters/curl_client/test_curl_client_late_words.lua

--- ==============================================================================
--- MODULE: Curl Client Words Nobody Waits For
--- DESCRIPTION:
--- What a request says or is told once it is over, before it exists, or while
--- it is being built: a late native callback, a cancellation from inside a
--- caller's own table, a refused argument. None of it signals a process twice,
--- reaches a caller twice or leaves without a reason.
--- ==============================================================================

package.loaded["tests.support.core.network.http_client_curl_fixture"] = nil
package.loaded["tests.support.core.network.curl_client_ports"] = nil
local helpers = require("tests.helpers")
local Ports = require("tests.support.core.network.curl_client_ports")

local URL = "https://api.example/v1"
local send, failed = Ports.send, Ports.failed

--- The value that follows a flag of curl's command line.
--- @param args table
--- @param flag string
--- @return string|nil
local function after(args, flag)
	for index, value in ipairs(args) do if value == flag then return args[index + 1] end end
	return nil
end

helpers.describe("curl client: a native callback after the end", function()
	local LATE = {
		["the deadline"] = function(late) late.deadline() end,
		["an output error"] = function(late) late.stdout("EIO", nil) end,
		["more output"] = function(late) late.stdout(nil, "more") end,
		["the end of the output"] = function(late) late.stdout(nil, nil) end,
		["a diagnostics error"] = function(late) late.stderr("EIO", nil) end,
		["more diagnostics"] = function(late) late.stderr(nil, "more") end,
	}
	for _, form in ipairs(Ports.FORMS) do
		helpers.it("curl-late: signals nothing and says nothing after a cancelled " .. form, function()
			for name, tell in pairs(LATE) do
				local client, state = Ports.client()
				local results = {}
				send(client, form, results)
				local late = { deadline = state.timer.callback, stdout = state.options.stdio[2].read_callback,
					stderr = state.options.stdio[3].read_callback }
				client.cancel()
				state.exit(0, 15)
				local signals, told = #state.kills, #results
				tell(late)
				helpers.assert_eq({ #state.kills, #results }, { signals, told }, name)
			end
		end)
	end

	helpers.it("curl-late: gives a stream's receiver nothing", function()
		local client, state = Ports.client()
		local pieces = {}
		client.postStream(URL, {}, "typed", {}, function(piece) pieces[#pieces + 1] = piece end, function() end)
		local stdout = state.options.stdio[2].read_callback
		stdout(nil, "first")
		client.cancel()
		stdout(nil, "late")
		helpers.assert_eq({ pieces, state.levels.error }, { { "first" }, 0 }, "and a received piece is no failure")
	end)
end)

helpers.describe("curl client: the native handles it asks for", function()
	helpers.it("curl-handles: every pipe is a plain one, never a channel for handles", function()
		for _, form in ipairs(Ports.FORMS) do
			local client, state = Ports.client()
			send(client, form, {})
			local pipes = 0
			for _, call in ipairs(state.calls) do
				if call[1] == "new_pipe" then pipes = pipes + 1; helpers.assert_eq(call[2], false, form) end
			end
			helpers.assert_true(pipes >= 3, form)
		end
	end)
end)

helpers.describe("curl client: a refused command line", function()
	helpers.it("curl-refused: a path that would be cut short is refused in words, by every form", function()
		local path = "/tmp/part\0hidden"
		local client, state = Ports.client()
		local results = {}
		helpers.assert_eq(client.download(URL, {}, path, {}, function(result) results[#results + 1] = result end), false)
		local operation = client.get_owned(URL, {}, { output_path = path }, function(result) results[#results + 1] = result end)
		helpers.assert_eq({ operation.started, operation:is_settled(), #state.requests, #results }, { false, true, 0, 2 })
		for index, result in ipairs(results) do
			helpers.assert_eq({ result.ok, result.status, result.body }, { false, 0, "" }, "form " .. index)
			helpers.assert_contains(result.error, "curl argument vector refused: ")
			helpers.assert_true(#result.error > #"curl argument vector refused: ", "it names what is wrong")
		end
		local ok, message = client.preflight(URL, {}, nil, { method = "GET", buffered = true, output_path = path })
		helpers.assert_eq(ok, false)
		helpers.assert_contains(message, "curl argument vector refused: ")
		-- One line per refusal: a caller that ignores its answer still leaves a trace.
		helpers.assert_eq(state.levels.error, 1)
	end)

	helpers.it("curl-refused: a bound curl cannot express is refused before anything starts", function()
		local options = { method = "GET", buffered = true, receive_idle_timeout_ms = 999 }
		local client, state = Ports.client()
		local ok, message = client.preflight(URL, {}, nil, options)
		helpers.assert_eq({ ok, message }, { false, "curl configuration refused" })
		local results = {}
		helpers.assert_eq(client.get(URL, {}, options, function(result) results[#results + 1] = result end), false)
		helpers.assert_eq({ results, #state.handles, state.levels.error }, { { failed("curl configuration refused") }, 0, 1 })
	end)

	helpers.it("curl-refused: headers that cannot be read are refused, whether or not redirects are followed", function()
		local client = Ports.client()
		local headers = { Accept = setmetatable({}, { __tostring = function() error("caller defect") end }) }
		for _, follow in ipairs({ true, false }) do
			local ok, message = client.preflight(URL, headers, nil, { method = "GET", buffered = true, follow_redirects = follow })
			helpers.assert_eq(ok, false, tostring(follow))
			helpers.assert_true(type(message) == "string" and message ~= "", tostring(follow))
		end
	end)

	helpers.it("curl-refused: redirects are followed only when they were asked for", function()
		local client = Ports.client()
		for _, follow in ipairs({ true, false }) do
			local ok, _, _, _, followed = client.preflight(URL, {}, nil, { method = "GET", buffered = true, follow_redirects = follow })
			helpers.assert_eq({ ok, followed }, { true, follow })
		end
	end)
end)

helpers.describe("curl client: an end from inside its own start", function()
	helpers.it("curl-inside: a command that fails as it is written ends the start, not only the process", function()
		for _, form in ipairs(Ports.FORMS) do
			local client, state = Ports.client({ hook = Ports.replace("write", function(port, state, pipe, data, callback)
				if state.healed then return port(pipe, data, callback) end
				callback("EPIPE")
				return true
			end) })
			local results = {}
			local answer = send(client, form, results)
			state.exit(0, 15)
			helpers.assert_eq({ type(answer) == "table" and answer.started or answer == true, #results, client.isActive() }, { false, 1, false }, form)
			helpers.assert_eq({ results[1].ok, results[1].status }, { false, 0 }, form)
			state.healed = true
			helpers.assert_true(client.get(URL, {}, {}, function() end), form .. " leaves its owner free")
		end
	end)

	helpers.it("curl-inside: a settled cancellation is accepted again", function()
		local client, state = Ports.client()
		local operation = send(client, "get_owned", {})
		operation:cancel(); state.exit(0, 15)
		helpers.assert_eq({ operation:is_settled(), operation:request_cancel(), operation:cancel() }, { true, true, true })
	end)
end)

helpers.describe("curl client: a settled operation", function()
	helpers.it("curl-settled: keeps nothing of the listeners it told", function()
		local client, state = Ports.client()
		local operation = send(client, "get_owned", {})
		local watched = setmetatable({}, { __mode = "k" })
		do
			local heavy = {}
			watched[heavy] = true
			operation:on_settled(function() return heavy end)
		end
		state.complete_request(1, "ok\nERGOPTI_HTTP_STATUS:200\n")
		collectgarbage(); collectgarbage()
		helpers.assert_eq({ operation:is_settled(), next(watched) }, { true, nil })
	end)
end)

helpers.describe("curl client: what one form sends", function()
	helpers.it("curl-form: a body selects POST by itself, and only a resumed file asks where it is redirected", function()
		local client, state = Ports.client()
		send(client, "post_stream_owned", {})
		helpers.assert_eq(after(state.options.args, "--request"), nil)
		local base = { method = "GET", buffered = true, single_hop_redirect = true, single_hop_receipt_bytes = 100, single_hop_url_bytes = 100,
			proxy_selection = { mode = "direct" } }
		client, state = Ports.client()
		helpers.assert_true(client.dispatch_owned(URL, {}, nil, base, nil, function() end).started)
		helpers.assert_eq(after(state.options.args, "--write-out"):find("RESUMED_HOP_LOCATION", 1, true), nil)
	end)

	helpers.it("curl-form: a silent transfer is stopped below one byte a second, after the whole seconds of its bound", function()
		local client, state = Ports.client()
		client.get(URL, {}, { receive_idle_timeout_ms = 2000 }, function() end)
		helpers.assert_contains(table.concat(state.options.args, " "), "--speed-limit 1 --speed-time 2 ")
	end)
end)

return helpers
