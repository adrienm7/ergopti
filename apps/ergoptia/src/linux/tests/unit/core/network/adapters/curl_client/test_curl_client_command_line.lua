--- tests/unit/core/network/adapters/curl_client/test_curl_client_command_line.lua

--- ==============================================================================
--- MODULE: Curl Client Command Line
--- DESCRIPTION:
--- Pins the complete argument vector and the complete stdin config curl gets for
--- each request option. Whole-vector equality is the promise here: one extra or
--- missing flag changes redirects, TLS, limits or where a body is written.
--- ==============================================================================

package.loaded["tests.support.core.network.http_client_curl_fixture"] = nil
local Fixture = require("tests.support.core.network.http_client_curl_fixture")
local helpers, fresh_client = Fixture.helpers, Fixture.fresh_client

local URL = "https://api.example/v1"
local STATUS_FIELD = "\nERGOPTI_HTTP_STATUS:%{http_code}\n"
local HOP_FIELD = "%{stderr}\nERGOPTI_GET_REDIRECT_JSON:\n%{url_effective}\n%{redirect_url}\n%{json}\n"

--- Builds the expected vector around the flags one option adds.
--- @param extra table Flags between the protocol fence and --write-out.
--- @param write_out string|nil
--- @param seconds string|nil
--- @param protocols string|nil
--- @return table
local function vector(extra, write_out, seconds, protocols)
	local args = { "--disable", "--globoff", "--silent", "--show-error", "--no-buffer", "--fail-with-body",
		"--max-time", seconds or "2", "--proto", protocols or "=http,https" }
	for _, value in ipairs(extra) do args[#args + 1] = value end
	for _, value in ipairs({ "--write-out", write_out or STATUS_FIELD, "--config", "-" }) do args[#args + 1] = value end
	return args
end

--- Starts one owned request and returns the operation and the native state.
--- @param options table
--- @param url string|nil
--- @param headers table|nil
--- @param body string|nil
--- @return table operation
--- @return table state
--- @return table client
local function dispatch(options, url, headers, body)
	local client, state = fresh_client()
	if options.timeout_ms == nil then options.timeout_ms = 1500 end
	local operation = client.dispatch_owned(url or URL, headers or {}, body, options, nil, function() end)
	return operation, state, client
end

helpers.describe("curl client: argument vector", function()
	for _, case in ipairs({
		{ name = "a plain GET", options = { method = "GET", buffered = true }, extra = { "--request", "GET" } },
		{ name = "a POST leaves the method to curl's data", options = { method = "POST", buffered = true }, extra = {} },
		{ name = "a missing method is a POST", options = { buffered = true }, extra = {} },
		{ name = "a followed http request", url = "http://api.example/v1", options = { method = "GET", buffered = true, follow_redirects = true },
			extra = { "--request", "GET", "--location" } },
		{ name = "a followed https request keeps TLS", options = { method = "GET", buffered = true, follow_redirects = true },
			extra = { "--request", "GET", "--location", "--proto-redir", "=https" } },
		{ name = "an upper-case https scheme keeps TLS", url = "HTTPS://api.example/v1", options = { method = "GET", buffered = true, follow_redirects = true },
			extra = { "--request", "GET", "--location", "--proto-redir", "=https" } },
		{ name = "https inside an http address is no TLS request", url = "http://api.example/?to=https://other", options = { method = "GET", buffered = true, follow_redirects = true },
			extra = { "--request", "GET", "--location" } },
		{ name = "https only without redirects", options = { method = "GET", buffered = true, https_only = true }, protocols = "=https",
			extra = { "--request", "GET", "--tlsv1.2" } },
		{ name = "https only with redirects", options = { method = "GET", buffered = true, https_only = true, follow_redirects = true }, protocols = "=https",
			extra = { "--request", "GET", "--location", "--proto-redir", "=https", "--tlsv1.2" } },
		{ name = "a truthy https flag is not the literal constraint", options = { method = "GET", buffered = true, https_only = "yes" },
			extra = { "--request", "GET" } },
		{ name = "conditional files", options = { method = "GET", buffered = true, etag_compare = "/c/in", etag_save = "/c/out" },
			extra = { "--request", "GET", "--etag-compare", "/c/in", "--etag-save", "/c/out" } },
		{ name = "an output file", options = { method = "GET", buffered = true, output_path = "/d/file" },
			extra = { "--request", "GET", "--output", "/d/file" } },
		{ name = "a zero offset starts a whole file", options = { method = "GET", buffered = true, output_path = "/d/file", resume_from = 0 },
			extra = { "--request", "GET", "--output", "/d/file" } },
		{ name = "one received byte resumes after it", options = { method = "GET", buffered = true, output_path = "/d/file", resume_from = 1 },
			extra = { "--request", "GET", "--output", "/d/file", "--continue-at", "1" } },
		{ name = "a large offset is written in full digits", options = { method = "GET", buffered = true, output_path = "/d/file", resume_from = 9007199254740991 },
			extra = { "--request", "GET", "--output", "/d/file", "--continue-at", "9007199254740991" } },
		{ name = "a download limit", options = { method = "GET", buffered = true, output_path = "/d/file", max_download_bytes = 4096 },
			extra = { "--request", "GET", "--output", "/d/file", "--max-filesize", "4096" } },
		{ name = "the smallest idle bound", options = { method = "GET", buffered = true, receive_idle_timeout_ms = 1000 },
			extra = { "--request", "GET", "--speed-limit", "1", "--speed-time", "1" } },
		{ name = "an idle bound rounds down to whole seconds", options = { method = "GET", buffered = true, receive_idle_timeout_ms = 2999 },
			extra = { "--request", "GET", "--speed-limit", "1", "--speed-time", "2" } },
	}) do
		helpers.it("curl-command-line: " .. case.name, function()
			local operation, state = dispatch(case.options, case.url)
			helpers.assert_true(operation.started, "the request must reach curl")
			helpers.assert_eq(state.options.args, vector(case.extra, nil, nil, case.protocols))
		end)
	end

	for _, case in ipairs({ { 1, "1" }, { 1000, "1" }, { 1001, "2" }, { 60000, "60" }, { 0.5, "1" }, { "2500", "3" } }) do
		helpers.it("curl-command-line: a timeout of " .. case[1] .. " ms allows curl " .. case[2] .. " s", function()
			local operation, state = dispatch({ method = "GET", buffered = true, timeout_ms = case[1] })
			helpers.assert_true(operation.started)
			helpers.assert_eq(state.options.args, vector({ "--request", "GET" }, nil, case[2]))
			helpers.assert_eq(state.timer_starts[1].timeout, math.ceil(tonumber(case[1])), "the client's own deadline is in whole milliseconds")
			helpers.assert_eq(state.timer_starts[1].repeat_ms, 0, "the deadline fires once")
		end)
	end

	helpers.it("curl-command-line: a request without a timeout uses the published default", function()
		local client, state = fresh_client()
		client.dispatch_owned(URL, {}, nil, { method = "GET", buffered = true }, nil, function() end)
		helpers.assert_eq(client.default_timeout_ms(), 30000)
		helpers.assert_eq(state.options.args, vector({ "--request", "GET" }, nil, "30"))
		helpers.assert_eq(state.timer_starts[1].timeout, 30000)
	end)

	for _, value in ipairs({ 999, 0, -1000, 1000.5, "1000", true }) do
		helpers.it("curl-command-line: refuses the idle bound " .. tostring(value), function()
			local client, state = fresh_client()
			local result
			local started = client.get(URL, {}, { receive_idle_timeout_ms = value }, function(answer) result = answer end)
			helpers.assert_eq(started, false)
			helpers.assert_eq(result, { ok = false, status = 0, body = "", error = "curl configuration refused" })
			helpers.assert_eq(#state.handles, 0, "a refused option allocates nothing")
		end)
	end
end)

helpers.describe("curl client: receipt format", function()
	local direct = { mode = "direct" }
	for _, case in ipairs({
		{ name = "a buffered body shares stdout with its status", options = { buffered = true }, field = STATUS_FIELD },
		{ name = "a streamed body keeps the status on stderr", options = {}, field = "%{stderr}" .. STATUS_FIELD },
		{ name = "a routed buffered request reports its proxy on stderr", options = { buffered = true, proxy_selection = direct },
			field = "%{stderr}\nERGOPTI_PROXY_STATUS:%{http_connect}:?\n%{stdout}" .. STATUS_FIELD },
		{ name = "a routed streamed request reports both on stderr", options = { proxy_selection = direct },
			field = "%{stderr}\nERGOPTI_PROXY_STATUS:%{http_connect}:?\n%{stderr}" .. STATUS_FIELD },
		{ name = "a single hop prints its redirect first", options = { buffered = true, proxy_selection = direct, single_hop_redirect = true,
			single_hop_receipt_bytes = 1024, single_hop_url_bytes = 512, follow_redirects = true },
			field = HOP_FIELD .. "%{stderr}\nERGOPTI_PROXY_STATUS:%{http_connect}:?\n%{stdout}" .. STATUS_FIELD },
	}) do
		helpers.it("curl-command-line: " .. case.name, function()
			case.options.method = "GET"
			local operation, state = dispatch(case.options)
			helpers.assert_true(operation.started)
			helpers.assert_eq(state.options.args, vector({ "--request", "GET" }, case.field))
		end)
	end

	helpers.it("curl-command-line: a verified executable also reports whether it used the proxy", function()
		local client, state = Fixture.private_client()
		client.dispatch_owned(URL, {}, nil, { method = "GET", buffered = true, timeout_ms = 1500, proxy_selection = direct,
			curl_executable = "/opt/owned/curl", curl_executable_identity = Fixture.EXECUTABLE_IDENTITY,
			proxy_metrics_available = true }, nil, function() end)
		helpers.assert_eq(state.options.args, vector({ "--request", "GET" },
			"%{stderr}\nERGOPTI_PROXY_STATUS:%{http_connect}:%{proxy_used}\n%{stdout}" .. STATUS_FIELD))
	end)
end)

helpers.describe("curl client: stdin config", function()
	for _, case in ipairs({
		{ name = "only the address", config = 'url = "https://api.example/v1"\n' },
		{ name = "a body is read from the inherited pipe", body = "x=1", method = "POST",
			config = 'data-binary = "@/dev/fd/3"\nurl = "https://api.example/v1"\n' },
		{ name = "headers are sorted and an empty one is still sent", headers = { ["X-B"] = "two", ["X-A"] = "one", ["X-C"] = "", ["X-D"] = " \t" },
			config = 'header = "X-A: one"\nheader = "X-B: two"\nheader = "X-C;"\nheader = "X-D;"\nurl = "https://api.example/v1"\n' },
		{ name = "quotes, backslashes and tabs keep their meaning", headers = { ["X-A"] = 'a"b\\c\td' }, url = 'https://api.example/"q"\\',
			config = 'header = "X-A: a\\"b\\\\c\\td"\nurl = "https://api.example/\\"q\\"\\\\"\n' },
		{ name = "line controls in an address cannot add a directive", url = "https://api.example/\n\r\v",
			config = 'url = "https://api.example/\\n\\r\\v"\n' },
		{ name = "a direct route ignores every inherited proxy", selection = { mode = "direct" },
			config = 'proxy = ""\nnoproxy = "*"\nurl = "https://api.example/v1"\n' },
		{ name = "an environment route adds no directive", selection = { mode = "environment" },
			config = 'url = "https://api.example/v1"\n' },
		{ name = "a selected proxy", selection = { mode = "selected", proxy = "http://proxy.example:3128", bypass = "environment" },
			config = 'proxy = "http://proxy.example:3128"\nurl = "https://api.example/v1"\n' },
		{ name = "a selected proxy with a session ticket", negotiate = true, executable = "/opt/owned/curl",
			selection = { mode = "selected", proxy = "http://proxy.example:3128/a@b", bypass = "environment" },
			config = 'proxy = "http://proxy.example:3128/a@b"\nproxy-anyauth\nproxy-user = ":"\nurl = "https://api.example/v1"\n' },
		{ name = "proxy credentials are never replaced", negotiate = true, executable = "/opt/owned/curl",
			selection = { mode = "selected", proxy = "http+x://me:pw@proxy.example:3128", bypass = "environment" },
			config = 'proxy = "http+x://me:pw@proxy.example:3128"\nurl = "https://api.example/v1"\n' },
		{ name = "a proxy without a scheme may use the session ticket", negotiate = true, executable = "/opt/owned/curl",
			selection = { mode = "selected", proxy = "proxy.example:3128", bypass = "environment" },
			config = 'proxy = "proxy.example:3128"\nproxy-anyauth\nproxy-user = ":"\nurl = "https://api.example/v1"\n' },
		{ name = "a ticket needs the probed executable", negotiate = true,
			selection = { mode = "selected", proxy = "http://proxy.example:3128", bypass = "environment" },
			config = 'proxy = "http://proxy.example:3128"\nurl = "https://api.example/v1"\n' },
		{ name = "a ticket needs a literal capability", negotiate = "yes", executable = "/opt/owned/curl",
			selection = { mode = "selected", proxy = "http://proxy.example:3128", bypass = "environment" },
			config = 'proxy = "http://proxy.example:3128"\nurl = "https://api.example/v1"\n' },
	}) do
		helpers.it("curl-stdin-config: " .. case.name, function()
			local operation, state = dispatch({ method = case.method or "GET", buffered = true, proxy_selection = case.selection,
				proxy_negotiate_available = case.negotiate, curl_executable = case.executable }, case.url, case.headers, case.body)
			helpers.assert_true(operation.started)
			helpers.assert_eq(state.config, case.config)
			helpers.assert_eq(state.body, case.body, "the body travels only on its own pipe")
			if case.executable then helpers.assert_eq(state.command, case.executable) end
		end)
	end

	helpers.it("curl-stdin-config: a prepared snapshot sends the headers it admitted, in order", function()
		local client, state = fresh_client()
		local headers = { ["X-B"] = "two", ["X-A"] = "", ["X-C"] = " " }
		local admitted, refusal, token, view, follow = client.preflight(URL, headers, nil,
			{ method = "GET", buffered = true, follow_redirects = true })
		helpers.assert_eq({ admitted, refusal, view, follow }, { true, nil, headers, true })
		client.dispatch_owned(URL, view, nil, { method = "GET", buffered = true, timeout_ms = 1500, prepared_headers = token }, nil, function() end)
		helpers.assert_eq(state.config, 'header = "X-A;"\nheader = "X-B: two"\nheader = "X-C;"\nurl = "https://api.example/v1"\n')
	end)

	helpers.it("curl-stdin-config: curl gets three pipes in its own process group", function()
		local _, state = dispatch({ method = "GET", buffered = true })
		helpers.assert_true(state.options.detached, "a group of its own can be ended whole")
		helpers.assert_eq({ state.options.stdio[1] == state.handles[1], state.options.stdio[2] == state.handles[2],
			state.options.stdio[3] == state.handles[3], #state.options.stdio }, { true, true, true, 3 })
		helpers.assert_true(state.handles[1].closing, "stdin ends once the config is written")
		helpers.assert_true(not state.handles[2].closing and not state.handles[3].closing, "both answers stay open")
	end)
end)
