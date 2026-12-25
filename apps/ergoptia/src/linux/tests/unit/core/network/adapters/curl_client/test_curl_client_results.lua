--- tests/unit/core/network/adapters/curl_client/test_curl_client_results.lua

--- ==============================================================================
--- MODULE: Curl Client Result Envelopes
--- DESCRIPTION:
--- Feeds literal curl output and exit codes to one request and compares the whole
--- envelope the caller receives. Rows sit on both sides of every status bound.
--- ==============================================================================

package.loaded["tests.support.core.network.http_client_curl_fixture"] = nil
local Fixture = require("tests.support.core.network.http_client_curl_fixture")
local helpers, fresh_client = Fixture.helpers, Fixture.fresh_client

local URL = "https://api.example/v1"
local BYTES = 65536

--- @param code string Three digits.
--- @return string
local function status(code) return "\nERGOPTI_HTTP_STATUS:" .. code .. "\n" end

--- @param facts string "<connect>:<used>"
--- @return string
local function proxy(facts) return "\nERGOPTI_PROXY_STATUS:" .. facts .. "\n" end

--- Runs one request to its native end and returns every callback argument list.
--- @param case table { options, headers, stdout, stderr, exit, signal }
--- @param client table|nil
--- @param state table|nil
--- @return table results
--- @return table chunks
local function complete(case, client, state)
	if not client then client, state = fresh_client() end
	local results, chunks = {}, {}
	local options = { method = "GET", buffered = true, timeout_ms = 1000 }
	for key, value in pairs(case.options or {}) do options[key] = value end
	local operation = client.dispatch_owned(URL, case.headers or {}, nil, options,
		function(chunk) chunks[#chunks + 1] = chunk end, function(result) results[#results + 1] = result end)
	helpers.assert_true(operation.started)
	if case.stdout then state.stdout(case.stdout) end
	if case.stderr then state.stderr(case.stderr) end
	state.stdout(nil); state.stderr(nil)
	state.exit(case.exit, case.signal)
	helpers.assert_true(operation:is_settled(), "a finished request keeps nothing")
	return results, chunks
end

--- @param code number
--- @param message string
--- @param error_body string|nil
--- @return table
local function failed(code, message, error_body)
	return { ok = false, status = code, body = "", error = message, error_body = error_body }
end

helpers.describe("curl client: buffered results", function()
	local rows = {
		{ name = "the first success", stdout = "hi" .. status("200"), expected = { ok = true, status = 200, body = "hi" } },
		{ name = "the last success", stdout = "hi" .. status("299"), expected = { ok = true, status = 299, body = "hi" } },
		{ name = "a receipt without its last line end", stdout = "hi\nERGOPTI_HTTP_STATUS:200", expected = { ok = true, status = 200, body = "hi" } },
		{ name = "a body that names the marker", stdout = "a" .. status("500") .. "b" .. status("200"),
			expected = { ok = true, status = 200, body = "a" .. status("500") .. "b" } },
		{ name = "below the successes", stdout = "hi" .. status("199"), expected = failed(199, "HTTP 199", "hi") },
		{ name = "above the successes", stdout = "hi" .. status("300"), expected = failed(300, "HTTP 300", "hi") },
		{ name = "a refusal curl itself reports", stdout = "no" .. status("404"), exit = 22, expected = failed(404, "HTTP 404", "no") },
		{ name = "a refusal cut in transit", stdout = "n" .. status("404"), exit = 18, expected = failed(404, "HTTP 404") },
		{ name = "a refusal just above curl's own code", stdout = "n" .. status("404"), exit = 23, expected = failed(404, "HTTP 404") },
		{ name = "a success cut in transit", stdout = "h" .. status("200"), stderr = "transfer closed", exit = 18, expected = failed(200, "transfer closed") },
		{ name = "a silent success cut in transit", stdout = "h" .. status("200"), exit = 18, expected = failed(200, "curl exited with code 18") },
		{ name = "no connection", stdout = status("000"), stderr = "refused", exit = 7, expected = failed(0, "refused") },
		{ name = "a silent connection failure", stdout = status("000"), exit = 7, expected = failed(0, "curl exited with code 7") },
		{ name = "a failure without a receipt", stdout = "partial", exit = 7, expected = failed(0, "curl exited with code 7") },
		{ name = "a clean end without a receipt", stdout = "partial", expected = failed(0, "missing HTTP status") },
		{ name = "a clean end without a status", stdout = "x" .. status("000"), expected = failed(0, "missing HTTP status") },
		{ name = "an ended process group", stdout = "x", signal = 15, expected = failed(0, "curl exited with code 143") },
		{ name = "a body at its limit", options = { max_body_bytes = 2 }, stdout = "hi" .. status("200"), expected = { ok = true, status = 200, body = "hi" } },
		{ name = "a body above its limit", options = { max_body_bytes = 1 }, stdout = "hi" .. status("200"), expected = failed(0, "response body exceeds limit") },
		{ name = "diagnostics are kept to their first bytes", stdout = status("000"), stderr = ("d"):rep(BYTES) .. "end", exit = 7,
			expected = failed(0, ("d"):rep(BYTES)) },
	}
	for _, case in ipairs(rows) do
		helpers.it("curl-buffered-result: " .. case.name, function()
			helpers.assert_eq(complete(case), { case.expected })
		end)
	end

	helpers.it("curl-buffered-result: diagnostics join in order up to their bound", function()
		local client, state = fresh_client()
		local answer
		client.get(URL, {}, {}, function(result) answer = result end)
		for _, text in ipairs({ "a", ("b"):rep(BYTES - 2), "cd", "e" }) do state.stderr(text) end
		state.stdout("x"); state.stdout("y" .. status("200")); state.complete(18)
		helpers.assert_eq(answer.error, "a" .. ("b"):rep(BYTES - 2) .. "c")
	end)

	helpers.it("curl-buffered-result: an endless body ends as soon as it cannot fit", function()
		-- Curl's own receipt may follow the body: marker + 16 bytes are allowed.
		local allowance = 3 + #"ERGOPTI_HTTP_STATUS:" + 16
		local client, state = fresh_client()
		local answer
		client.get(URL, {}, { max_body_bytes = 3 }, function(result) answer = result end)
		state.stdout(("x"):rep(allowance))
		helpers.assert_nil(answer, "the receipt may still be coming")
		helpers.assert_eq(#state.kills, 0)
		state.stdout("x")
		helpers.assert_eq(answer, failed(0, "response body exceeds limit"))
		helpers.assert_eq(state.kills, { { pid = -4321, signal = "sigterm" }, { pid = -4321, signal = "sigkill" } })
		helpers.assert_eq(client.isActive(), false)
	end)
end)

helpers.describe("curl client: streamed results", function()
	for _, case in ipairs({
		{ name = "a success", stdout = "data", stderr = status("200"), expected = { ok = true, status = 200, body = "" } },
		{ name = "the last success", stdout = "data", stderr = status("299"), expected = { ok = true, status = 299, body = "" } },
		{ name = "a receipt without its last line end", stderr = "\nERGOPTI_HTTP_STATUS:200", expected = { ok = true, status = 200, body = "" } },
		{ name = "below the successes", stdout = "why", stderr = status("199"), expected = failed(199, "HTTP 199", "why") },
		{ name = "above the successes", stdout = "why", stderr = status("300"), expected = failed(300, "HTTP 300", "why") },
		{ name = "a refusal curl itself reports", stdout = "why", stderr = "noise" .. status("429"), exit = 22, expected = failed(429, "HTTP 429", "why") },
		{ name = "a refusal cut in transit", stdout = "wh", stderr = status("429"), exit = 18, expected = failed(429, "HTTP 429") },
		{ name = "a refusal just above curl's own code", stdout = "wh", stderr = status("429"), exit = 23, expected = failed(429, "HTTP 429") },
		{ name = "a success cut in transit", stdout = "da", stderr = "closed" .. status("200"), exit = 18, expected = failed(200, "closed") },
		{ name = "a silent success cut in transit", stdout = "da", stderr = status("200"), exit = 18, expected = failed(200, "curl exited with code 18") },
		{ name = "no connection", stderr = "refused" .. status("000"), exit = 7, expected = failed(0, "refused") },
		{ name = "a silent connection failure", stderr = status("000"), exit = 7, expected = failed(0, "curl exited with code 7") },
		{ name = "a clean end without a receipt", expected = failed(0, "missing HTTP status") },
		{ name = "a clean end without a status", stderr = status("000"), expected = failed(0, "missing HTTP status") },
		{ name = "a refusal at the capture bound", stdout = ("w"):rep(BYTES), stderr = status("500"), exit = 22, expected = failed(500, "HTTP 500", ("w"):rep(BYTES)) },
		{ name = "a refusal one byte above it", stdout = ("w"):rep(BYTES + 1), stderr = status("500"), exit = 22, expected = failed(500, "HTTP 500") },
		{ name = "a receipt after diagnostics above their bound", stderr = ("d"):rep(BYTES + 9) .. status("204"), expected = { ok = true, status = 204, body = "" } },
	}) do
		helpers.it("curl-streamed-result: " .. case.name, function()
			case.options = { buffered = false }
			local results, chunks = complete(case)
			helpers.assert_eq(results, { case.expected })
			helpers.assert_eq(chunks, { case.stdout }, "the consumer sees every byte and no receipt")
		end)
	end

	helpers.it("curl-streamed-result: chunks of a refusal join until the bound", function()
		local client, state = fresh_client()
		local answer
		client.postStream(URL, {}, "{}", {}, nil, function(result) answer = result end)
		state.stdout("a"); state.stdout(("b"):rep(BYTES - 2)); state.stdout("c")
		state.stderr(status("500")); state.complete(22)
		helpers.assert_eq(answer.error_body, "a" .. ("b"):rep(BYTES - 2) .. "c")
	end)

	helpers.it("curl-streamed-result: chunks after a full capture still reach the consumer", function()
		local client, state = fresh_client()
		local answer, seen = nil, 0
		client.postStream(URL, {}, "{}", {}, function(chunk) seen = seen + #chunk end, function(result) answer = result end)
		state.stdout(("b"):rep(BYTES)); state.stdout("c")
		state.stderr(status("500")); state.complete(22)
		helpers.assert_eq(seen, BYTES + 1)
		helpers.assert_eq(answer, failed(500, "HTTP 500"), "a cut explanation is not published as a whole one")
	end)
end)

helpers.describe("curl client: completion order", function()
	local steps = {
		stdout = function(state) state.stdout(nil) end,
		stderr = function(state) state.stderr(nil) end,
		exit = function(state) state.exit(0) end,
	}
	for _, order in ipairs({ { "stdout", "stderr", "exit" }, { "stdout", "exit", "stderr" }, { "stderr", "stdout", "exit" },
		{ "stderr", "exit", "stdout" }, { "exit", "stdout", "stderr" }, { "exit", "stderr", "stdout" } }) do
		helpers.it("curl-completion: " .. table.concat(order, ", "), function()
			for _, method in ipairs({ "get", "get_owned" }) do
				local client, state = fresh_client()
				local results = {}
				client[method](URL, {}, {}, function(result) results[#results + 1] = result end)
				state.stdout("ok" .. status("200"))
				for index, step in ipairs(order) do
					helpers.assert_eq(#results, 0, "nothing is published before step " .. index)
					helpers.assert_true(client.isActive())
					steps[step](state)
				end
				helpers.assert_eq(results, { { ok = true, status = 200, body = "ok" } })
				helpers.assert_eq(client.isActive(), false)
				for index, handle in ipairs(state.handles) do
					helpers.assert_true(handle.closing, method .. " closes handle " .. index .. " (" .. handle.kind .. ")")
				end
			end
		end)
	end
end)

--- Ends one routed request with its proxy facts where curl writes them.
--- @param case table { route, metrics, facts, status, exit }
--- @param buffered boolean
--- @return table results
local function complete_routed(case, buffered)
	local client, state = Fixture.private_client()
	local options = { buffered = buffered, proxy_selection = case.route }
	if case.metrics then
		options.proxy_metrics_available, options.curl_executable = true, "/opt/curl"
		options.curl_executable_identity = Fixture.EXECUTABLE_IDENTITY
	end
	local stdout, stderr = "x", "PRIVATE" .. (case.facts and proxy(case.facts) or "")
	local receipt = status(string.format("%03d", case.status or 0))
	if buffered then stdout = stdout .. receipt else stderr = stderr .. receipt end
	return (complete({ options = options, exit = case.exit, stdout = stdout, stderr = stderr }, client, state))
end

helpers.describe("curl client: routed receipts", function()
	local DIRECT = { mode = "direct" }
	local SELECTED = { mode = "selected", proxy = "http://proxy", bypass = "environment" }
	for _, case in ipairs({
		{ name = "a proxy name that does not resolve", route = SELECTED, facts = "000:?", exit = 5, stage = "proxy_resolve", proven = true, connect = 0 },
		{ name = "the same code without a complete receipt", route = SELECTED, exit = 5, stage = "connect" },
		{ name = "a refused certificate", route = SELECTED, facts = "200:?", exit = 60, stage = "tls", proven = true, connect = 200 },
		{ name = "a refused certificate without a receipt", route = DIRECT, exit = 60, stage = "tls", proven = true },
		{ name = "a proxy that refuses the tunnel", route = SELECTED, facts = "407:?", exit = 56, stage = "proxy_connect", proven = true, connect = 407 },
		{ name = "the first refused tunnel status", route = SELECTED, facts = "300:?", exit = 56, stage = "proxy_connect", proven = true, connect = 300 },
		{ name = "an accepted tunnel then a cut", route = SELECTED, facts = "299:?", exit = 56, stage = "connect", connect = 299 },
		{ name = "an HTTP answer", route = SELECTED, facts = "200:?", exit = 22, status = 503, error = "HTTP 503", stage = "http", proven = true, connect = 200 },
		{ name = "the smallest HTTP answer", route = SELECTED, facts = "000:?", exit = 22, status = 1, error = "HTTP 1", stage = "http", proven = true, connect = 0 },
		{ name = "a refusal by a proxy curl reports it used", route = SELECTED, facts = "000:1", metrics = true, exit = 7, stage = "proxy_connect", proven = true, connect = 0, used = true },
		{ name = "a refusal by a host curl reached itself", route = SELECTED, facts = "000:0", metrics = true, exit = 7, stage = "connect", connect = 0, used = false },
		{ name = "a refusal whose metric curl could not give", route = SELECTED, facts = "000:?", metrics = true, exit = 7, stage = "connect", connect = 0 },
		{ name = "a metric nobody asked for", route = SELECTED, facts = "000:1", exit = 7, stage = "connect", connect = 0 },
		{ name = "a used proxy and another failure", route = SELECTED, facts = "000:1", metrics = true, exit = 35, stage = "connect", connect = 0, used = true },
		{ name = "a direct host that does not resolve", route = DIRECT, facts = "000:?", exit = 6, stage = "connect", proven = true, connect = 0 },
		{ name = "a direct host that refuses", route = DIRECT, facts = "000:?", exit = 7, stage = "connect", proven = true, connect = 0 },
		{ name = "a direct host and another failure", route = DIRECT, facts = "000:?", exit = 35, stage = "connect", connect = 0 },
		{ name = "a routed host that does not resolve", route = SELECTED, facts = "000:?", exit = 6, stage = "connect", connect = 0 },
		{ name = "no answer in time", route = SELECTED, facts = "000:?", exit = 28, stage = "connect", proven = true, connect = 0 },
		{ name = "an answer cut by the deadline", route = SELECTED, facts = "000:?", exit = 28, status = 200, stage = "http", proven = true, connect = 0 },
		{ name = "a route the desktop could not name", route = { mode = "environment", capability = "unavailable" }, facts = "000:?", exit = 6,
			stage = "connect", connect = 0, mode = "unavailable" },
	}) do
		for _, buffered in ipairs({ true, false }) do
			helpers.it("curl-routed-receipt: " .. case.name .. " (buffered=" .. tostring(buffered) .. ")", function()
				local results, code = complete_routed(case, buffered), case.status or 0
				helpers.assert_eq(#results, 1)
				helpers.assert_eq(results[1].failure_receipt, { stage = case.stage, backend = "curl",
					failure_provenance = case.proven and "verified" or "unavailable", curl_exit = case.exit, http_status = code,
					proxy_connect_status = case.connect, proxy_mode = case.mode or case.route.mode, tls_verification = "enforced" })
				helpers.assert_eq(results[1].proxy_used, case.used)
				helpers.assert_eq(results[1].status, code)
				helpers.assert_eq(results[1].error, case.error or "curl exited with code " .. case.exit,
					"a routed failure never shows curl's own text")
			end)
		end
	end

	helpers.it("curl-routed-receipt: an unrouted request carries no receipt", function()
		helpers.assert_nil(complete({ exit = 7, stderr = proxy("000:1") })[1].failure_receipt)
	end)

	helpers.it("curl-routed-receipt: a long diagnostic does not push the receipt out", function()
		local results = complete({ options = { buffered = false, proxy_selection = DIRECT },
			stderr = ("d"):rep(BYTES + 5) .. proxy("200:?") .. status("503"), exit = 22 })
		helpers.assert_eq(results[1].status, 503)
		helpers.assert_eq(results[1].failure_receipt.proxy_connect_status, 200)
	end)
end)

helpers.describe("curl client: single hop receipts", function()
	helpers.it("curl-single-hop: the redirect target reaches its owner whole", function()
		-- The receipt is longer than the plain trailer: the kept tail must grow with it.
		local target = "https://cdn.example/" .. ("p"):rep(400)
		local json = '{"http_code":302,"exitcode":0,"num_redirects":0,"url_effective":"' .. URL .. '","redirect_url":"' .. target .. '"}'
		local text = "\nERGOPTI_GET_REDIRECT_JSON:\n" .. URL .. "\n" .. target .. "\n" .. json .. "\n"
		local results = complete({ options = { proxy_selection = { mode = "direct" }, single_hop_redirect = true,
			single_hop_receipt_bytes = 2048, single_hop_url_bytes = 1024, follow_redirects = true },
			stdout = "moved" .. status("302"), stderr = text .. proxy("000:?") })
		helpers.assert_eq(results[1].redirect_receipt, { format = "curl-single-hop-v1", http_status = 302, curl_exit = 0,
			num_redirects = 0, effective_url = URL, redirect_url = target })
		helpers.assert_eq(results[1].status, 302)
	end)
end)
