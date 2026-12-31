--- tests/unit/core/network/adapters/curl_client/test_curl_client_option_admission.lua

--- ==============================================================================
--- MODULE: Curl Client Option Admission
--- DESCRIPTION:
--- Every option is checked before a handle exists. Each table row is one option
--- value next to its accepted neighbour, with the reason the caller receives.
--- ==============================================================================

package.loaded["tests.support.core.network.http_client_curl_fixture"] = nil
local Fixture = require("tests.support.core.network.http_client_curl_fixture")
local helpers, fresh_client = Fixture.helpers, Fixture.fresh_client

local URL = "https://api.example/v1"
local SAFE = 9007199254740991
local BYTES = 65536

--- Copies a base option set with one row's changes; false_nil removes a field.
--- @param base table
--- @param changes table|nil
--- @return table
local function with(base, changes)
	local copy = {}
	for key, value in pairs(base) do copy[key] = value end
	for key, value in pairs(changes or {}) do if value == "<absent>" then copy[key] = nil else copy[key] = value end end
	return copy
end

--- Runs one table of { name, changes, reason|nil, url?, headers?, body? } rows.
--- @param group string
--- @param base table
--- @param rows table
local function admission(group, base, rows)
	for index, row in ipairs(rows) do
		helpers.it(group .. " " .. index .. ": " .. row.name, function()
			local client, state = fresh_client()
			local url, headers = row.url or URL, row.headers or {}
			if row.no_headers then headers = nil end
			local options = with(base, row.with)
			if row.no_options then options = nil end
			local admitted, reason, token = client.preflight(url, headers, row.body, options)
			helpers.assert_eq(reason, row.reason)
			helpers.assert_eq(admitted, row.reason == nil)
			helpers.assert_eq(type(token), row.reason == nil and "table" or "nil")
			helpers.assert_eq(#state.handles, 0, "a check owns nothing")
			if row.reason ~= nil and not row.no_options and not row.no_headers and type(row.body) ~= "number" then
				local answer
				local operation = client.dispatch_owned(url, headers, row.body, options, nil, function(result) answer = result end)
				helpers.assert_eq(operation.started, false)
				helpers.assert_true(operation:is_settled())
				helpers.assert_eq(answer, { ok = false, status = 0, body = "", error = row.dispatch_reason or row.reason })
				-- Header text is only read while the request is built, after its handles.
				if row.dispatch_reason then
					for _, handle in ipairs(state.handles) do helpers.assert_true(handle.closing, "a refusal keeps no handle") end
				else helpers.assert_eq(#state.handles, 0, "a refusal owns nothing") end
				helpers.assert_eq(#state.requests, 0)
			end
		end)
	end
end

local GET = { method = "GET", buffered = true, timeout_ms = 1000 }

helpers.describe("curl client: request admission", function()
	admission("curl-admission", GET, {
		{ name = "a plain request" },
		{ name = "missing options", no_options = true, reason = "native HTTP options are invalid" },
		{ name = "missing headers", no_headers = true, reason = "native HTTP headers are invalid" },
		{ name = "a body that is no text", body = 7, reason = "native HTTP body is invalid" },
		{ name = "a text body", body = "a", with = { method = "POST" } },
		{ name = "a body with NUL", body = "a\0b", with = { method = "POST" }, reason = "curl request body cannot contain NUL" },
		{ name = "an address with NUL", url = URL .. "\0/x", reason = "curl config URL cannot contain NUL" },
		{ name = "an empty address", url = "", reason = "curl URL must be a non-empty string" },
		{ name = "a numeric address", url = 5, reason = "curl URL must be a non-empty string" },
		{ name = "an unsupported protocol", url = "file:///etc/passwd", reason = "HTTP URL protocol is unsupported" },
		{ name = "warn level", with = { failure_log_level = "warn" } },
		{ name = "info level", with = { failure_log_level = "info" } },
		{ name = "caller level", with = { failure_log_level = "caller" } },
		{ name = "error level", with = { failure_log_level = "error" } },
		{ name = "unknown level", with = { failure_log_level = "trace" }, reason = "HTTP failure log level is invalid" },
		{ name = "an invalid header name", headers = { ["X:Y"] = "1" }, reason = "curl configuration refused",
			dispatch_reason = "curl request construction failed", with = {} },
	})
	admission("curl-body-limit", GET, {
		{ name = "zero", with = { max_body_bytes = 0 } },
		{ name = "numeric text", with = { max_body_bytes = "12" } },
		{ name = "largest exact integer", with = { max_body_bytes = SAFE } },
		{ name = "one above it", with = { max_body_bytes = SAFE + 1 }, reason = "native HTTP response body limit is invalid" },
		{ name = "negative", with = { max_body_bytes = -1 }, reason = "native HTTP response body limit is invalid" },
		{ name = "fraction", with = { max_body_bytes = 0.5 }, reason = "native HTTP response body limit is invalid" },
		{ name = "not a number", with = { max_body_bytes = 0 / 0 }, reason = "native HTTP response body limit is invalid" },
		{ name = "text", with = { max_body_bytes = "many" }, reason = "native HTTP response body limit is invalid" },
	})
	admission("curl-offset", with(GET, { output_path = "/d/file" }), {
		{ name = "zero", with = { resume_from = 0 } },
		{ name = "largest exact integer", with = { resume_from = SAFE } },
		{ name = "one above it", with = { resume_from = SAFE + 1 }, reason = "native download offset is invalid" },
		{ name = "negative", with = { resume_from = -1 }, reason = "native download offset is invalid" },
		{ name = "fraction", with = { resume_from = 1.5 }, reason = "native download offset is invalid" },
		{ name = "text", with = { resume_from = "1" }, reason = "native download offset is invalid" },
		{ name = "no file to resume", with = { resume_from = 1, output_path = "<absent>" }, reason = "native download offset is invalid" },
	})
	admission("curl-output-target", with(GET, { buffered = false, max_download_bytes = 10 }), {
		{ name = "a table that is no registered target", with = { output_target = {} }, reason = "native archive output target is invalid" },
	})
	admission("curl-executable", GET, {
		{ name = "an absolute path", with = { curl_executable = "/opt/curl" } },
		{ name = "a relative path", with = { curl_executable = "opt/curl" }, reason = "native curl executable is invalid" },
		{ name = "a number", with = { curl_executable = 4 }, reason = "native curl executable is invalid" },
		{ name = "a NUL", with = { curl_executable = "/opt/curl\0x" }, reason = "native curl executable is invalid" },
		{ name = "a line feed", with = { curl_executable = "/opt/curl\nx" }, reason = "native curl executable is invalid" },
		{ name = "a carriage return", with = { curl_executable = "/opt/curl\rx" }, reason = "native curl executable is invalid" },
		{ name = "an exact identity", with = { curl_executable = "/opt/curl", curl_executable_identity_exact = Fixture.ExactPorts.identity() } },
		{ name = "a malformed exact identity", with = { curl_executable = "/opt/curl", curl_executable_identity_exact = {} },
			reason = "native curl exact identity is invalid" },
		{ name = "two identities at once", with = { curl_executable = "/opt/curl", curl_executable_identity = Fixture.EXECUTABLE_IDENTITY,
			curl_executable_identity_exact = Fixture.ExactPorts.identity() }, reason = "native curl exact identity is invalid" },
	})
end)

helpers.describe("curl client: conditional admission", function()
	local invalid, association = "native HTTP conditional options are invalid", "native HTTP conditional association is invalid"
	local file_nul = "curl conditional file argument cannot contain NUL"
	admission("curl-conditional", with(GET, { etag_compare = "/c/in", etag_save = "/c/out" }), {
		{ name = "two files" },
		{ name = "with its address and validator", with = { etag_expected_url = URL, etag_expected_value = '"a"' } },
		{ name = "an address without a compared file", with = { etag_compare = "<absent>", etag_expected_url = URL }, reason = association },
		{ name = "a validator without a compared file", with = { etag_compare = "<absent>", etag_expected_value = '"a"' }, reason = association },
		{ name = "NUL in the compared file", with = { etag_compare = "/c\0/in" }, reason = file_nul },
		{ name = "NUL in the saved file", with = { etag_save = "/c\0/out" }, reason = file_nul },
		{ name = "NUL in the validator", with = { etag_expected_value = "a\0b" }, reason = invalid },
		{ name = "NUL in the address", with = { etag_expected_url = "a\0b" }, reason = invalid },
		{ name = "an empty compared file", with = { etag_compare = "" }, reason = invalid },
		{ name = "an empty saved file", with = { etag_save = "" }, reason = invalid },
		{ name = "a line feed", with = { etag_save = "/c\n" }, reason = invalid },
		{ name = "a carriage return", with = { etag_expected_value = "a\r" }, reason = invalid },
		{ name = "a numeric validator", with = { etag_expected_value = 3 }, reason = invalid },
	})
	local ownership = "native HTTP ETag affinity ownership is unavailable"
	admission("curl-affinity", with(GET, { etag_save = "/c/out", etag_affinity = true, follow_redirects = true }), {
		{ name = "a followed buffered GET" },
		{ name = "no affinity asked", with = { etag_affinity = false, follow_redirects = false } },
		{ name = "a flag that is no boolean", with = { etag_affinity = 1 }, reason = "native HTTP ETag affinity option is invalid" },
		{ name = "another method", with = { method = "HEAD" }, reason = ownership },
		{ name = "a streamed answer", with = { buffered = "yes" }, reason = ownership },
		{ name = "a request body", body = "x", reason = ownership },
		{ name = "an output file", with = { output_path = "/d/file" }, reason = ownership },
		{ name = "nowhere to save", with = { etag_save = "<absent>" }, reason = ownership },
		{ name = "neither followed nor observed", with = { follow_redirects = false }, reason = ownership },
		{ name = "credentials stop the follow", headers = { Authorization = "x" }, reason = ownership },
		{ name = "observed hop by hop", with = { follow_redirects = false, single_hop_redirect = true, proxy_selection = { mode = "direct" },
			single_hop_receipt_bytes = 10, single_hop_url_bytes = 10, etag_save = "/c/out" }, reason = "native HTTP redirect options are invalid" },
	})
end)

helpers.describe("curl client: route admission", function()
	local invalid = "native proxy selection is invalid"
	admission("curl-route", GET, {
		{ name = "direct", with = { proxy_selection = { mode = "direct" } } },
		{ name = "environment", with = { proxy_selection = { mode = "environment" } } },
		{ name = "selected", with = { proxy_selection = { mode = "selected", proxy = "http://p", bypass = "environment" } } },
		{ name = "no table", with = { proxy_selection = "direct" }, reason = invalid },
		{ name = "unknown mode", with = { proxy_selection = { mode = "auto" } }, reason = invalid },
		{ name = "no bypass rule", with = { proxy_selection = { mode = "selected", proxy = "http://p" } }, reason = invalid },
		{ name = "no proxy", with = { proxy_selection = { mode = "selected", bypass = "environment" } }, reason = invalid },
		{ name = "an empty proxy", with = { proxy_selection = { mode = "selected", proxy = "", bypass = "environment" } }, reason = invalid },
		{ name = "a proxy with NUL", with = { proxy_selection = { mode = "selected", proxy = "a\0b", bypass = "environment" } }, reason = invalid },
		{ name = "a proxy with a line feed", with = { proxy_selection = { mode = "selected", proxy = "a\nb", bypass = "environment" } }, reason = invalid },
		{ name = "a proxy with a carriage return", with = { proxy_selection = { mode = "selected", proxy = "a\rb", bypass = "environment" } }, reason = invalid },
	})
	local refused = "native HTTP redirect options are invalid"
	-- The stderr tail must hold the whole receipt: JSON + 3 URLs + both markers.
	local MARKERS = #"RESUMED_HOP_LOCATION:" + #"ERGOPTI_GET_REDIRECT_JSON:" + 6
		+ #"ERGOPTI_HTTP_STATUS:" + #"ERGOPTI_PROXY_STATUS:" + 32
	local largest_json = BYTES - MARKERS - 3
	admission("curl-single-hop", with(GET, { single_hop_redirect = true, proxy_selection = { mode = "direct" },
		single_hop_receipt_bytes = 1024, single_hop_url_bytes = 512 }), {
		{ name = "a buffered GET" },
		{ name = "not asked", with = { single_hop_redirect = false, proxy_selection = "<absent>" } },
		{ name = "a flag that is no boolean", with = { single_hop_redirect = "yes" }, reason = refused },
		{ name = "another method", with = { method = "HEAD" }, reason = refused },
		{ name = "a streamed answer", with = { buffered = false }, reason = refused },
		{ name = "a request body", body = "x", reason = refused },
		{ name = "an output file", with = { output_path = "/d/file" }, reason = refused },
		{ name = "a compared file without its snapshot", with = { etag_compare = "/c/in" }, reason = refused },
		{ name = "a saved file without its snapshot", with = { etag_save = "/c/out" }, reason = refused },
		{ name = "no route", with = { proxy_selection = "<absent>" }, reason = refused },
		{ name = "credentials in the address", url = "https://me:pw@api.example/", reason = refused },
		{ name = "an at sign after the host", url = "https://api.example/a@b" },
		{ name = "a query after the host", url = "https://api.example?a@b" },
		{ name = "a fragment after the host", url = "https://api.example#a@b" },
		{ name = "smallest receipt", with = { single_hop_receipt_bytes = 1, single_hop_url_bytes = 1 } },
		{ name = "no receipt byte", with = { single_hop_receipt_bytes = 0 }, reason = refused },
		{ name = "no address byte", with = { single_hop_url_bytes = 0 }, reason = refused },
		{ name = "a fractional receipt", with = { single_hop_receipt_bytes = 1.5 }, reason = refused },
		{ name = "a fractional address", with = { single_hop_url_bytes = 1.5 }, reason = refused },
		{ name = "a textual receipt", with = { single_hop_receipt_bytes = "10" }, reason = refused },
		{ name = "a textual address", with = { single_hop_url_bytes = "10" }, reason = refused },
		{ name = "the largest receipt the tail holds", with = { single_hop_receipt_bytes = largest_json, single_hop_url_bytes = 1 } },
		{ name = "one byte more", with = { single_hop_receipt_bytes = largest_json + 1, single_hop_url_bytes = 1 }, reason = refused },
	})
end)

helpers.describe("curl client: admission without an owner", function()
	for _, case in ipairs({
		{ name = "a single hop", options = { single_hop_redirect = true, proxy_selection = { mode = "direct" }, single_hop_receipt_bytes = 10,
			single_hop_url_bytes = 10 }, reason = "owned curl redirect observation unavailable" },
		{ name = "an exact executable", options = { curl_executable = "/opt/curl", curl_executable_identity_exact = Fixture.ExactPorts.identity() },
			reason = "owned curl exact identity observation unavailable" },
	}) do
		helpers.it("curl-admission: " .. case.name .. " needs an owned request", function()
			local client, state = fresh_client()
			local answer
			helpers.assert_eq(client.get(URL, {}, case.options, function(result) answer = result end), false)
			helpers.assert_eq(answer, { ok = false, status = 0, body = "", error = case.reason })
			helpers.assert_eq(#state.handles, 0)
			helpers.assert_eq(client.isActive(), false)
		end)
	end

	helpers.it("curl-admission: a proxy selection changed after dispatch does not change the request", function()
		local client, state = fresh_client()
		local selection = { mode = "selected", proxy = "http://first", bypass = "environment", capability = "unavailable" }
		local answer
		local options = with(GET, { proxy_selection = selection })
		client.dispatch_owned(URL, {}, nil, options, nil, function(result) answer = result end)
		selection.mode, selection.capability = "direct", nil
		state.complete_request(1, "\nERGOPTI_HTTP_STATUS:200\n")
		helpers.assert_eq(answer.failure_receipt.proxy_mode, "unavailable")
	end)
end)
