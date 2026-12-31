--- tests/unit/core/network/adapters/curl_client/test_curl_client_failure_reports.lua

--- ==============================================================================
--- MODULE: Curl Client Failure Reports
--- DESCRIPTION:
--- An ERROR opens the error window on the user's screen. These cases pin which
--- endings are one, which are a warning or a note for a caller that asked for
--- it, and that a raising caller callback is reported without losing the result.
--- ==============================================================================

package.loaded["tests.support.core.network.http_client_curl_fixture"] = nil
local Fixture = require("tests.support.core.network.http_client_curl_fixture")
local Ports = require("tests.support.core.network.curl_client_ports")
local helpers = Fixture.helpers

local LOGGER = "core.logger.engine.shim"
local URL = "https://api.example/v1"
local DIRECT = { mode = "direct" }

--- Loads one client whose log lines are counted by level.
--- @param config table|nil
--- @return table client
--- @return table state
--- @return table levels { error, warn, info }
local function counted_client(config)
	local levels = { error = 0, warn = 0, info = 0 }
	local logger = setmetatable({}, { __index = function(_, level)
		return function() if levels[level] then levels[level] = levels[level] + 1 end end
	end })
	local previous = package.loaded[LOGGER]
	package.loaded[LOGGER] = logger
	local ok, client, state = pcall(Fixture.private_client, config)
	package.loaded[LOGGER] = previous
	if not ok then error(client) end
	return client, state, levels
end

--- @param code string
--- @return string
local function status(code) return "x\nERGOPTI_HTTP_STATUS:" .. code .. "\n" end

helpers.describe("curl client: level of a failed request", function()
	for _, case in ipairs({
		-- A caller that treats its service as optional asks for "warn".
		{ level = "warn", code = "000", exit = 7, expected = "warn", name = "a local service that is not running" },
		{ level = "warn", code = "000", exit = 6, expected = "error", name = "a local name that does not resolve" },
		{ level = "warn", code = "500", exit = 22, expected = "warn", name = "the first server failure" },
		{ level = "warn", code = "599", exit = 22, expected = "warn", name = "the last server failure" },
		{ level = "warn", code = "503", exit = 0, expected = "warn", name = "a server failure curl accepted" },
		{ level = "warn", code = "499", exit = 22, expected = "error", name = "below the server failures" },
		{ level = "warn", code = "600", exit = 22, expected = "error", name = "above the server failures" },
		{ level = "warn", code = "503", exit = 18, expected = "error", name = "a server failure cut in transit" },
		{ level = "warn", code = "503", exit = 60, expected = "error", name = "a refused certificate" },
		{ level = "warn", code = "503", exit = 22, tunnel = "407", expected = "error", name = "a proxy that refused the tunnel" },
		{ level = "warn", code = "000", exit = 0, signal = 15, expected = "error", name = "a process ended by a signal" },
		{ level = "warn", code = "503", exit = 22, signal = 15, expected = "error", name = "a server failure of an ended process" },
		{ level = "warn", code = "503", exit = 22, route = { mode = "environment" }, expected = "error", name = "a service behind another route" },
		{ level = "warn", code = "503", exit = 22, route = { mode = "direct", capability = "unavailable" }, expected = "error", name = "a direct route that is only assumed" },
		{ level = "warn", code = "503", exit = 22, route = false, expected = "error", name = "a service without an admitted route" },
		-- A caller that names the cause itself asks for "info".
		{ level = "info", code = "000", exit = 6, expected = "info", name = "an unresolved host" },
		{ level = "info", code = "000", exit = 7, expected = "info", name = "a refused connection" },
		{ level = "info", code = "000", exit = 28, expected = "info", name = "no answer in time" },
		{ level = "info", code = "000", exit = 28, route = { mode = "environment" }, expected = "info", name = "no answer in time on an inherited route" },
		{ level = "info", code = "000", exit = 7, route = { mode = "environment" }, expected = "error", name = "a refusal nobody can place" },
		{ level = "info", code = "000", exit = 35, expected = "error", name = "a failed TLS handshake" },
		{ level = "info", code = "000", exit = 60, expected = "error", name = "a refused certificate" },
		{ level = "info", code = "000", exit = 7, tunnel = "502", expected = "error", name = "a proxy that failed the tunnel" },
		{ level = "info", code = "000", exit = 5, expected = "error", name = "a proxy name that does not resolve" },
		{ level = "info", code = "500", exit = 22, expected = "info", name = "the first server failure" },
		{ level = "info", code = "599", exit = 22, expected = "info", name = "the last server failure" },
		{ level = "info", code = "499", exit = 22, expected = "error", name = "below the server failures" },
		{ level = "info", code = "600", exit = 22, expected = "error", name = "above the server failures" },
		{ level = "info", code = "503", exit = 60, expected = "error", name = "a server failure with a refused certificate" },
		{ level = "info", code = "503", exit = 22, route = false, expected = "error", name = "a failure without an admitted route" },
		{ level = "info", code = "000", exit = 28, signal = 9, expected = "error", name = "a process ended by a signal" },
		-- A caller that names every answer itself asks for "caller".
		{ level = "caller", code = "404", exit = 22, expected = "info", name = "a file the server does not have" },
		{ level = "caller", code = "503", exit = 22, expected = "info", name = "a failing server" },
		{ level = "caller", code = "000", exit = 6, expected = "info", name = "an unresolved host" },
		{ level = "caller", code = "000", exit = 60, expected = "error", name = "a refused certificate" },
		{ level = "caller", code = "404", exit = 60, expected = "error", name = "an answer with a refused certificate" },
		{ level = "caller", code = "404", exit = 22, route = false, expected = "error", name = "an answer without an admitted route" },
		{ level = "info", code = "404", exit = 22, expected = "error", name = "a file the server does not have" },
		{ level = "error", code = "000", exit = 7, expected = "error", name = "no connection" },
		{ level = "error", code = "503", exit = 22, expected = "error", name = "a server failure" },
		{ code = "503", exit = 22, expected = "error", name = "a server failure without a wish" },
	}) do
		for _, buffered in ipairs({ true, false }) do
			helpers.it("curl-failure-level: " .. tostring(case.level) .. ": " .. case.name .. " (buffered=" .. tostring(buffered) .. ")", function()
				local client, state, levels = counted_client()
				local route = case.route
				if route == nil then route = DIRECT end
				local answer
				client.dispatch_owned(URL, {}, nil, { method = "GET", buffered = buffered, timeout_ms = 1000,
					failure_log_level = case.level, proxy_selection = route or nil }, nil, function(result) answer = result end)
				local receipt = "\nERGOPTI_HTTP_STATUS:" .. case.code .. "\n"
				state.stderr("\nERGOPTI_PROXY_STATUS:" .. (case.tunnel or "000") .. ":?\n" .. (buffered and "" or receipt))
				state.stdout("x" .. (buffered and receipt or ""))
				state.stdout(nil); state.stderr(nil); state.exit(case.exit, case.signal)
				local expected = { error = 0, warn = 0, info = 0 }
				expected[case.expected] = 1
				helpers.assert_eq(answer.ok, false)
				helpers.assert_eq(levels, expected)
			end)
		end
	end
end)

helpers.describe("curl client: level of the other endings", function()
	for _, case in ipairs({
		{ name = "an answered request", code = "200", expected = 0 },
		{ name = "a 304 for a caller's validator", headers = { ["If-None-Match"] = '"a"' }, code = "304", expected = 0 },
		{ name = "a 304 for a caller's date", headers = { ["IF-MODIFIED-SINCE"] = "Tue" }, code = "304", expected = 0 },
		{ name = "a 304 nobody asked for", headers = { ["If-Match"] = '"a"' }, code = "304", expected = 1 },
		{ name = "a 404 for a caller's validator", headers = { ["If-None-Match"] = '"a"' }, code = "404", expected = 1 },
	}) do
		helpers.it("curl-failure-level: " .. case.name, function()
			for _, method in ipairs({ "get", "get_owned" }) do
				local client, state, levels = counted_client()
				client[method](URL, case.headers or {}, {}, function() end)
				state.complete_request(1, status(case.code))
				helpers.assert_eq(levels, { error = case.expected, warn = 0, info = 0 }, method)
			end
		end)
	end

	helpers.it("curl-failure-level: a cancelled request is no failure", function()
		local client, state, levels = counted_client()
		client.get(URL, {}, {}, function() end)
		helpers.assert_true(client.cancel())
		local operation = client.get_owned(URL, {}, {}, function() end)
		state.groups[4322] = false
		operation:cancel()
		helpers.assert_eq(levels, { error = 0, warn = 0, info = 0 })
	end)

	helpers.it("curl-failure-level: a deadline keeps ERROR for a caller that asked for less", function()
		for _, level in ipairs({ "warn", "info" }) do
			local client, state, levels = counted_client()
			client.get(URL, {}, { failure_log_level = level }, function() end)
			state.timer.callback()
			helpers.assert_eq(levels, { error = 1, warn = 0, info = 0 })
		end
	end)

	helpers.it("curl-failure-level: an ending without failure still leaves its line for support", function()
		local lines = {}
		local previous = package.loaded[LOGGER]
		package.loaded[LOGGER] = setmetatable({ debug = function(_, format, ...) lines[#lines + 1] = string.format(format, ...) end },
			{ __index = function() return function() end end })
		local ok, client, state = pcall(Fixture.fresh_client)
		package.loaded[LOGGER] = previous
		assert(ok, client)
		for index, code in ipairs({ "204", "304" }) do
			client.get(URL, { ["If-None-Match"] = '"a"' }, {}, function() end)
			local before = #lines
			state.complete_request(index, status(code))
			helpers.assert_eq(#lines, before + 1)
			helpers.assert_contains(lines[#lines], code)
			helpers.assert_contains(lines[before], tostring(4320 + index), "the dispatch names its process")
		end
	end)

	helpers.it("curl-failure-level: a failure names the HTTP client as its source", function()
		local source
		local previous = package.loaded[LOGGER]
		package.loaded[LOGGER] = setmetatable({ error = function(name) source = name end }, { __index = function() return function() end end })
		local ok, client = pcall(Fixture.fresh_client)
		package.loaded[LOGGER] = previous
		assert(ok, client)
		client.get("", {}, {}, function() error("caller defect") end)
		helpers.assert_eq(source, "core.network.adapters.http_client")
	end)

	helpers.it("curl-failure-level: a refused cancellation is reported once", function()
		local client, _, levels = counted_client({ kill_failure = true })
		client.get(URL, {}, {}, function() end)
		helpers.assert_eq(client.cancel(), false)
		helpers.assert_eq(levels, { error = 1, warn = 0, info = 0 })
		helpers.assert_true(client.isActive())
	end)
end)

helpers.describe("curl client: not modified answers", function()
	for _, case in ipairs({
		{ result = { status = 304 }, conditional = true, expected = true },
		{ result = { status = "304" }, conditional = true, expected = true },
		{ result = { status = 305 }, conditional = true, expected = false },
		{ result = { status = 304 }, conditional = "yes", expected = false },
		{ result = "304", conditional = true, expected = false },
		{ conditional = true, expected = false },
	}) do
		helpers.it("curl-not-modified: " .. tostring(case.result and case.result.status or case.result) .. " / " .. tostring(case.conditional), function()
			helpers.assert_eq(Fixture.fresh_client().is_not_modified_answer(case.result, case.conditional), case.expected)
		end)
	end
end)

helpers.describe("curl client: raising callbacks", function()
	--- @return nil Raises, as a caller's defect would.
	local function raise() error("caller defect") end

	helpers.it("curl-callback: a raising receiver is reported and changes nothing", function()
		for _, method in ipairs({ "get", "get_owned" }) do
			local client, state, levels = counted_client()
			client[method](URL, {}, {}, raise)
			state.complete_request(1, status("200"))
			helpers.assert_eq(levels.error, 1, method)
			helpers.assert_eq(client.isActive(), false)
		end
	end)

	helpers.it("curl-callback: a raising receiver of a refusal is reported", function()
		local client, _, levels = counted_client()
		helpers.assert_eq(client.get("", {}, {}, raise), false)
		helpers.assert_eq(levels.error, 1)
		helpers.assert_eq(client.get("", {}, {}, nil), false, "a refusal needs no receiver")
		helpers.assert_eq(levels.error, 1)
	end)

	helpers.it("curl-callback: a raising chunk receiver keeps the stream", function()
		local client, state, levels = counted_client()
		local answer
		client.postStream(URL, {}, "{}", {}, raise, function(result) answer = result end)
		state.stdout("a"); state.stdout("b")
		helpers.assert_eq(levels.error, 2, "each lost chunk is reported")
		state.stderr("\nERGOPTI_HTTP_STATUS:200\n"); state.complete()
		helpers.assert_eq(answer, { ok = true, status = 200, body = "" })
	end)

	helpers.it("curl-callback: a raising settlement listener does not starve the next one", function()
		local client, state, levels = counted_client()
		local seen = 0
		local operation = client.get_owned(URL, {}, {}, function() end)
		helpers.assert_true(operation:on_settled(raise))
		helpers.assert_true(operation:on_settled(function() seen = seen + 1 end))
		helpers.assert_eq(operation:on_settled("no function"), false)
		state.complete_request(1, status("200"))
		helpers.assert_eq({ levels.error, seen }, { 1, 1 })
		helpers.assert_true(operation:on_settled(raise), "a settled owner answers a late listener at once")
		helpers.assert_true(operation:on_settled(function() seen = seen + 1 end))
		helpers.assert_eq({ levels.error, seen }, { 2, 2 })
	end)

	helpers.it("curl-callback: a raising terminal observer keeps the result", function()
		local client, state, levels = counted_client()
		local answer
		client.get_owned(URL, {}, { on_native_terminal = raise }, function(result) answer = result end)
		state.complete_request(1, status("200"))
		helpers.assert_eq(levels.error, 1)
		helpers.assert_eq(answer, { ok = true, status = 200, body = "x" })
	end)

	helpers.it("curl-callback: a refused dispatch reports its raising observers", function()
		local client, _, levels = counted_client()
		local operation = client.dispatch_owned(URL, {}, 5, {}, nil, raise)
		helpers.assert_eq(levels.error, 1)
		helpers.assert_true(operation:on_settled(raise))
		helpers.assert_eq(levels.error, 2)
		helpers.assert_eq(operation:on_settled(nil), false)
		helpers.assert_eq(levels.error, 2)
	end)
end)

helpers.describe("curl client: reports of the files it reads", function()
	--- Counts the error lines of one dispatch whose file owners report a fault.
	--- @param options table
	--- @return number errors
	local function reported(options)
		local Identity = require("core.network.engine.curl_identity")
		local create = Identity.new
		Identity.new = function(native, report)
			report("a file observer raised")
			return create(native, report)
		end
		local ok, failure, state = pcall(function()
			local client, state = Ports.client({ files = { ["/c/in"] = '"old"\n', ["/opt/curl"] = "curl" } })
			local request = { method = "GET", buffered = true, timeout_ms = 1000 }
			for key, value in pairs(options) do request[key] = value end
			local admitted, reason, headers, view = client.preflight(URL, {}, nil, request)
			helpers.assert_true(admitted, reason)
			request.prepared_headers = headers
			helpers.assert_true(client.dispatch_owned(URL, view, nil, request, nil, function() end).started)
			return nil, state
		end)
		Identity.new = create
		if not ok then error(failure, 0) end
		return state.levels.error
	end

	helpers.it("curl-file-report: a fault of the validator's file is logged as an error", function()
		helpers.assert_eq(reported({}), 0)
		helpers.assert_eq(reported({ etag_compare = "/c/in", etag_save = "/c/out" }), 1)
	end)

	helpers.it("curl-file-report: a fault of the executable's file is logged as an error", function()
		helpers.assert_eq(reported({ proxy_selection = { mode = "direct" }, curl_executable = "/opt/curl",
			curl_executable_identity_exact = Fixture.ExactPorts.identity(), proxy_metrics_available = true }), 1)
	end)
end)
