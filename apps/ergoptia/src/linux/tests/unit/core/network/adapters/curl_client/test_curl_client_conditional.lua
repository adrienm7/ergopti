--- tests/unit/core/network/adapters/curl_client/test_curl_client_conditional.lua

--- ==============================================================================
--- MODULE: Curl Client Conditional Requests
--- DESCRIPTION:
--- A cached copy is asked for again with the validator saved beside it. These
--- cases pin which validator is sent, which answer may be tied to which address,
--- and that a doubtful snapshot ends the request instead of reusing a stale copy.
--- ==============================================================================

package.loaded["tests.support.core.network.http_client_curl_fixture"] = nil
package.loaded["tests.support.core.network.curl_client_ports"] = nil
local helpers = require("tests.helpers")
local Ports = require("tests.support.core.network.curl_client_ports")

local URL = "https://api.example/index"
local BYTES = 65536
-- Handles in allocation order: stdin, stdout, stderr, timer, then these two.
local READER, WRITER = 5, 6

--- @param code string
--- @return string
local function status(code) return "\nERGOPTI_HTTP_STATUS:" .. code .. "\n" end

--- Admits one conditional request and dispatches it.
--- @param case table { files, options, config, authorized, hop, plain }
--- @return table operation
--- @return table state
--- @return table results
--- @return function again Dispatches the same admitted request once more.
--- @return table client
local function start(case)
	local config = case.config or {}
	config.files = case.files or { ["/c/in"] = '"old"\n' }
	local client, state = Ports.client(config)
	local options = { method = "GET", buffered = true, timeout_ms = 1000, etag_compare = "/c/in", etag_save = "/c/out" }
	for key, value in pairs(case.options or {}) do if value == "<absent>" then options[key] = nil else options[key] = value end end
	local admitted, reason, token, view = client.preflight(URL, {}, nil, options)
	helpers.assert_true(admitted, reason)
	-- One observed hop is only admitted with the snapshot of its preflight.
	for key, value in pairs(case.hop or {}) do options[key] = value end
	options.prepared_headers, options.authorized = token, case.authorized and case.authorized(state) or nil
	local results, notices = {}, {}
	options.on_native_terminal = function(result) notices[#notices + 1] = result end
	state.notices = notices
	-- The plain form answers a boolean: give it the shape of an operation.
	local function plain()
		local started = client.get(URL, view, options, function(result) results[#results + 1] = result end)
		return { started = started, is_settled = function() return not client.isActive() end }
	end
	if case.plain then return plain(), state, results, plain, client end
	local function again() return client.dispatch_owned(URL, view, nil, options, nil, function(result) results[#results + 1] = result end) end
	return again(), state, results, again, client
end

--- Ends one request with literal header frames, body receipt and exit.
--- @param state table
--- @param answer table { headers, code, exit, signal, saved }
local function finish(state, answer)
	state.files["/c/out"] = answer.saved
	local reader = state.handles[READER].read_callback
	if answer.headers then reader(nil, answer.headers) end
	reader(nil, nil)
	state.stdout("body" .. status(answer.code))
	if answer.stderr then state.stderr(answer.stderr) end
	state.stdout(nil); state.stderr(nil); state.exit(answer.exit, answer.signal)
end

helpers.describe("curl client: validator of a conditional request", function()
	for _, case in ipairs({
		{ name = "the saved validator", files = { ["/c/in"] = '"old"' }, header = '"old"' },
		{ name = "line ends are not part of it", files = { ["/c/in"] = '"o\r\nld"\r\n' }, header = '"old"' },
		{ name = "a missing file sends an empty one", files = {}, header = '""' },
		{ name = "an empty file sends an empty one", files = { ["/c/in"] = "\n" }, header = '""' },
		{ name = "the validator the caller expects", files = { ["/c/in"] = '"old"\n' }, options = { etag_expected_value = '"old"' }, header = '"old"' },
		{ name = "the address the caller expects", options = { etag_expected_url = URL }, header = '"old"' },
		{ name = "another address gets no validator", options = { etag_expected_url = URL .. "/2" } },
		{ name = "only saving asks unconditionally", options = { etag_compare = "<absent>" } },
	}) do
		helpers.it("curl-conditional-validator: " .. case.name, function()
			local operation, state = start(case)
			helpers.assert_true(operation.started)
			helpers.assert_eq(state.config, (case.header and 'header = "If-None-Match: ' .. case.header:gsub('"', '\\"') .. '"\n' or "")
				.. 'url = "' .. URL .. '"\n')
			helpers.assert_eq(state.options.args, { "--disable", "--globoff", "--silent", "--show-error", "--no-buffer", "--fail-with-body",
				"--max-time", "1", "--proto", "=http,https", "--request", "GET", "--etag-save", "/c/out", "--dump-header", "/dev/fd/4",
				"--write-out", "\nERGOPTI_HTTP_STATUS:%{http_code}\n", "--config", "-" }, "the client compares, curl only saves")
			helpers.assert_eq(state.options.stdio[5], state.handles[WRITER], "curl writes headers to descriptor 4")
			helpers.assert_true(state.handles[WRITER].closing, "the client keeps no writing end, or it never sees the end")
			helpers.assert_eq(state.open_files, {}, "the snapshot is closed before curl starts")
		end)
	end

	local refused, changed = "conditional validator snapshot refused", "conditional validator association changed"
	for _, case in ipairs({
		{ name = "an unreadable file", files = { ["/c/in"] = false }, reason = refused },
		{ name = "a file above the bound", files = { ["/c/in"] = ("a"):rep(BYTES + 1) }, reason = refused },
		{ name = "a validator with a forbidden byte", files = { ["/c/in"] = "a\0b" }, reason = changed },
		{ name = "a validator the caller does not expect", options = { etag_expected_value = '"other"' }, reason = changed },
	}) do
		helpers.it("curl-conditional-validator: refuses " .. case.name, function()
			local operation, state, results = start(case)
			helpers.assert_eq(operation.started, false)
			helpers.assert_eq(results, { { ok = false, status = 0, body = "", error = case.reason } })
			helpers.assert_eq(#state.requests, 0)
			helpers.assert_true(operation:is_settled())
			for index, handle in ipairs(state.handles) do helpers.assert_true(handle.closing, "handle " .. index) end
		end)
	end
end)

helpers.describe("curl client: snapshot of an admitted conditional request", function()
	helpers.it("curl-conditional-validator: a validator at the bound is sent", function()
		local operation, state = start({ files = { ["/c/in"] = ("a"):rep(BYTES) } })
		helpers.assert_true(operation.started)
		helpers.assert_contains(state.config, "If-None-Match: " .. ("a"):rep(BYTES) .. '"')
	end)

	helpers.it("curl-conditional-validator: another attempt keeps the first snapshot", function()
		local operation, state, _, again = start({})
		finish(state, { headers = "HTTP/2 503\r\n\r\n", code = "503", exit = 22 })
		helpers.assert_true(operation:is_settled())
		state.files["/c/in"] = '"newer"\n'
		helpers.assert_true(again().started)
		helpers.assert_contains(state.requests[2].options.stdio[1].written, 'If-None-Match: \\"old\\"')
		helpers.assert_eq(state.file_opens, { "/c/in" }, "the file is read once")
	end)

	helpers.it("curl-conditional-validator: an admitted request cannot change its files", function()
		local client = Ports.client({ files = {} })
		local base = { method = "GET", buffered = true, timeout_ms = 1000, etag_compare = "/c/in", etag_save = "/c/out",
			etag_expected_url = URL, etag_expected_value = '"old"', etag_affinity = true, follow_redirects = true }
		local _, _, token, view = client.preflight(URL, { ["X-A"] = "1" }, nil, base)
		for key, value in pairs({ etag_compare = "/c/x", etag_save = "/c/x", etag_expected_url = "x", etag_expected_value = "x", etag_affinity = false }) do
			local options = { prepared_headers = token }
			for name, kept in pairs(base) do options[name] = kept end
			helpers.assert_true(client.preflight(URL, view, nil, options), "the unchanged options stay admitted")
			options[key] = value
			local admitted, reason = client.preflight(URL, view, nil, options)
			helpers.assert_eq({ key, admitted, reason }, { key, false, "HTTP prepared conditional validator refused" })
		end
	end)

	helpers.it("curl-conditional-validator: prepared headers are bound to their capability", function()
		local client = Ports.client({ files = {} })
		local options = { method = "GET", buffered = true, timeout_ms = 1000 }
		local _, _, token, view = client.preflight(URL, { ["X-A"] = "1", ["X-B"] = "2" }, nil, options)
		options.prepared_headers = token
		helpers.assert_true(client.preflight(URL, view, nil, options))
		for _, case in ipairs({ { token, { ["X-A"] = "1" } }, { {}, view } }) do
			options.prepared_headers = case[1]
			local admitted, reason = client.preflight(URL, case[2], nil, options)
			helpers.assert_eq({ admitted, reason }, { false, "HTTP prepared headers refused" })
		end
		local fewer = { ["X-B"] = "2" }
		local rebound = client.rebind_prepared_headers(token, fewer)
		options.prepared_headers = rebound
		helpers.assert_true(client.preflight(URL, fewer, nil, options), "a removed field has its own capability")
		helpers.assert_eq(client.preflight(URL, view, nil, options), false, "which does not admit the first set")
		helpers.assert_nil(client.rebind_prepared_headers({}, fewer))
		helpers.assert_nil(client.rebind_prepared_headers(token, { ["X-B"] = "3" }))
	end)

	helpers.it("curl-conditional-validator: a rebound request keeps its conditional files", function()
		local client, state = Ports.client({ files = { ["/c/in"] = '"old"\n' } })
		local options = { method = "GET", buffered = true, timeout_ms = 1000, etag_compare = "/c/in", etag_save = "/c/out" }
		local _, _, token = client.preflight(URL, { ["X-A"] = "1" }, nil, options)
		options.prepared_headers = client.rebind_prepared_headers(token, {})
		client.dispatch_owned(URL, {}, nil, options, nil, function() end)
		helpers.assert_eq(state.config, 'header = "If-None-Match: \\"old\\""\nurl = "' .. URL .. '"\n')
	end)
end)

--- The receipt a conditional answer carries for the facts a case names.
--- @param facts table
--- @return table
local function receipt(facts)
	return { format = "curl-etag-final-v1", effective_url = facts.url or URL, conditional_sent = facts.sent ~= nil,
		sent_validator = facts.sent, validator = facts.validator, associated = facts.associated == true }
end

helpers.describe("curl client: receipt of a conditional answer", function()
	for _, case in ipairs({
		{ name = "a new copy", headers = 'HTTP/2 200\r\netag: "new"\r\n\r\n', code = "200", saved = '"new"\n',
			expected = { sent = '"old"', validator = '"new"', associated = true } },
		{ name = "saved line ends do not matter", headers = 'HTTP/2 200\r\netag: "new"\r\n\r\n', code = "200", saved = '"new"\r\n',
			expected = { sent = '"old"', validator = '"new"', associated = true } },
		{ name = "a copy whose validator was not saved", headers = 'HTTP/2 200\r\netag: "new"\r\n\r\n', code = "200", saved = '"old"\n',
			expected = { sent = '"old"', validator = '"new"' } },
		{ name = "a copy whose saved file is missing", headers = 'HTTP/2 200\r\netag: "new"\r\n\r\n', code = "200",
			expected = { sent = '"old"', validator = '"new"' } },
		{ name = "a copy without a validator", headers = "HTTP/2 200\r\n\r\n", code = "200", saved = '"old"\n', expected = { sent = '"old"' } },
		{ name = "a current copy", headers = "HTTP/2 304\r\n\r\n", code = "304", saved = '"old"\n',
			expected = { sent = '"old"', validator = '"old"', associated = true } },
		{ name = "a current copy that names its validator", headers = 'HTTP/2 304\r\netag: "same"\r\n\r\n', code = "304", saved = '"same"\n',
			expected = { sent = '"old"', validator = '"same"', associated = true } },
		{ name = "a request that sent none", options = { etag_compare = "<absent>" }, headers = 'HTTP/2 200\r\netag: "new"\r\n\r\n', code = "200", saved = '"new"\n',
			expected = { validator = '"new"', associated = true } },
		{ name = "nothing to save", options = { etag_save = "<absent>" }, headers = 'HTTP/2 200\r\netag: "new"\r\n\r\n', code = "200", saved = '"new"\n',
			expected = { sent = '"old"', validator = '"new"' } },
		{ name = "a followed request has no proven address", options = { follow_redirects = true }, headers = 'HTTP/2 200\r\netag: "new"\r\n\r\n', code = "200", saved = '"new"\n' },
		{ name = "a refusal", headers = 'HTTP/2 404\r\netag: "new"\r\n\r\n', code = "404", saved = '"new"\n' },
		{ name = "a cut transfer", headers = 'HTTP/2 304\r\n\r\n', code = "304", exit = 18, saved = '"old"\n' },
		{ name = "headers of another answer", headers = 'HTTP/2 200\r\netag: "new"\r\n\r\n', code = "304", saved = '"new"\n' },
		{ name = "cut headers", headers = 'HTTP/2 200\r\netag: "new"\r\n', code = "200", saved = '"new"\n' },
	}) do
		helpers.it("curl-conditional-receipt: " .. case.name, function()
			local operation, state, results = start({ options = case.options })
			finish(state, case)
			helpers.assert_true(operation:is_settled())
			helpers.assert_eq(#results, 1)
			helpers.assert_eq(results[1].etag_receipt, case.expected and receipt(case.expected))
			helpers.assert_eq(results[1].status, tonumber(case.code))
			helpers.assert_eq(state.open_files, {})
			if case.code == "304" and case.exit == nil then
				helpers.assert_eq(state.levels.error, 0, "a current copy opens no error window")
			end
		end)
	end
end)

helpers.describe("curl client: bounds of a conditional answer", function()
	helpers.it("curl-conditional-receipt: one observed hop names its own address", function()
		local operation, state, results = start({ hop = { single_hop_redirect = true, proxy_selection = { mode = "direct" },
			single_hop_receipt_bytes = 2048, single_hop_url_bytes = 512 } })
		local effective = URL .. "?seen"
		finish(state, { headers = 'HTTP/2 200\r\netag: "new"\r\n\r\n', code = "200", saved = '"new"\n',
			stderr = "\nERGOPTI_GET_REDIRECT_JSON:\n" .. effective .. "\n\n"
				.. '{"http_code":200,"exitcode":0,"num_redirects":0,"url_effective":"' .. effective .. '","redirect_url":null}\n\nERGOPTI_PROXY_STATUS:000:?\n' })
		helpers.assert_true(operation:is_settled())
		helpers.assert_eq(results[1].etag_receipt, receipt({ url = effective, sent = '"old"', validator = '"new"', associated = true }))
	end)

	for _, case in ipairs({
		{ code = "403", expected = { remaining = "0", reset = "1700" } },
		{ code = "429", expected = { remaining = "0", reset = "1700" } },
		{ code = "404" }, { code = "428" },
	}) do
		helpers.it("curl-conditional-receipt: the rate limit of HTTP " .. case.code, function()
			local _, state, results = start({})
			finish(state, { headers = "HTTP/2 " .. case.code .. "\r\nx-ratelimit-remaining: 0\r\nx-ratelimit-reset: 1700\r\n\r\n", code = case.code, exit = 22 })
			helpers.assert_eq(results[1].rate_limit, case.expected)
			helpers.assert_nil(results[1].etag_receipt)
		end)
	end

	helpers.it("curl-conditional-receipt: an answer waits for the end of its headers", function()
		local operation, state, results = start({})
		state.files["/c/out"] = '"new"\n'
		local reader = state.handles[READER].read_callback
		state.stdout("body" .. status("200")); state.complete()
		helpers.assert_eq(#results, 0)
		reader(nil, "HTTP/2 200\r\n"); reader(nil, 'etag: "new"\r\n\r\n'); reader(nil, nil)
		helpers.assert_eq(#results, 1)
		helpers.assert_eq(results[1].etag_receipt.validator, '"new"')
		helpers.assert_true(operation:is_settled())
	end)

	for _, case in ipairs({
		{ name = "a read error", send = function(reader) reader("EIO") end },
		{ name = "one byte above the bound", send = function(reader) reader(nil, ("a"):rep(BYTES)); reader(nil, "b") end },
		{ name = "one chunk above the bound", send = function(reader) reader(nil, ("a"):rep(BYTES + 1)) end },
		{ name = "a chunk that is no text", send = function(reader) reader(nil, 12) end },
	}) do
		helpers.it("curl-conditional-receipt: " .. case.name .. " ends the request", function()
			local _, state, results = start({})
			case.send(state.handles[READER].read_callback)
			helpers.assert_eq(state.kills[1], { pid = -4321, signal = "sigterm" })
			state.handles[READER].read_callback(nil, "late")
			state.exit(0, 15)
			helpers.assert_eq(results, { { ok = false, status = 0, body = "", error = "conditional response headers refused" } })
		end)
	end
	helpers.it("curl-conditional-receipt: headers at the bound are kept", function()
		local operation, state, results = start({})
		local head = "HTTP/2 200\r\nx: "
		finish(state, { headers = head .. ("a"):rep(BYTES - #head - 4) .. "\r\n\r\n", code = "200", saved = "" })
		helpers.assert_true(operation:is_settled())
		helpers.assert_eq(results[1].etag_receipt, receipt({ sent = '"old"' }))
	end)
end)

helpers.describe("curl client: refused conditional pipes", function()
	local allocation = "conditional header pipe allocation refused"
	local cases = {}
	for shape in pairs(Ports.REFUSALS) do
		cases[#cases + 1] = { name = "reader attachment " .. shape, hook = Ports.refuse("pipe_open", shape, 1), reason = allocation }
		cases[#cases + 1] = { name = "writer attachment " .. shape, hook = Ports.refuse("pipe_open", shape, 2), reason = allocation }
	end
	for _, shape in ipairs({ "throw", "false", "nil" }) do
		cases[#cases + 1] = { name = "reader handle " .. shape, hook = Ports.refuse("new_pipe", shape, 4), reason = allocation }
		cases[#cases + 1] = { name = "writer handle " .. shape, hook = Ports.refuse("new_pipe", shape, 5), reason = allocation }
		cases[#cases + 1] = { name = "pipe pair " .. shape, hook = Ports.refuse("pipe", shape), reason = allocation }
		cases[#cases + 1] = { name = "header reading " .. shape, hook = Ports.refuse("read_start", shape, 1), spawned = true,
			reason = "conditional header reader activation refused" }
	end
	table.sort(cases, function(left, right) return left.name < right.name end)
	local rows = {}
	for _, case in ipairs(cases) do
		rows[#rows + 1] = { case, false }
		if not case.spawned then rows[#rows + 1] = { case, true } end
	end
	for _, row in ipairs(rows) do
		local case, plain = row[1], row[2]
		helpers.it("curl-conditional-pipes: " .. case.name .. " (plain=" .. tostring(plain) .. ")", function()
			local operation, state, results = start({ plain = plain, config = { hook = case.hook } })
			helpers.assert_eq(operation.started, false)
			helpers.assert_eq(#state.requests, case.spawned and 1 or 0)
			if case.spawned then
				helpers.assert_eq(state.kills[1], { pid = -4321, signal = "sigterm" })
				state.exit(0, 15)
			end
			helpers.assert_true(operation:is_settled(), "nothing stays open")
			helpers.assert_eq(results, { { ok = false, status = 0, body = "", error = case.reason } })
			for index, handle in ipairs(state.handles) do helpers.assert_true(handle.closing, "handle " .. index) end
			table.sort(state.descriptor_closes)
			helpers.assert_eq(state.descriptor_closes, #state.descriptors == 0 and {} or { 100, 101 }, "each end is closed once")
		end)
	end
end)

helpers.describe("curl client: conditional snapshot cut short", function()
	helpers.it("curl-conditional-pipes: a writing end that stays open ends the request", function()
		local operation, state, results = start({ config = { hook = function(fake, state)
			local close = fake.close
			fake.close = function(handle, callback)
				if handle == state.handles[WRITER] and not state.allow_all then return nil, "EIO" end
				return close(handle, callback)
			end
		end } })
		helpers.assert_eq(operation.started, false)
		helpers.assert_eq(state.kills[1], { pid = -4321, signal = "sigterm" })
		state.exit(0, 15)
		helpers.assert_eq(operation:is_settled(), false, "the end is still owned")
		state.allow_all = true
		state.timer.callback()
		helpers.assert_true(operation:is_settled())
		helpers.assert_eq(results, { { ok = false, status = 0, body = "", error = "conditional header writer retirement refused" } })
	end)

	for _, plain in ipairs({ true, false }) do
		helpers.it("curl-conditional-pipes: a deadline during the snapshot stops the reading (plain=" .. tostring(plain) .. ")", function()
			local reads = 0
			local operation, state, results = start({ plain = plain, config = { hook = function(fake, state)
				local read = fake.fs_read
				fake.fs_read = function(...)
					reads = reads + 1
					if reads == 1 then state.timer.callback() end
					return read(...)
				end
			end } })
			helpers.assert_eq({ operation.started, reads, #state.requests }, { false, 1, 0 })
			helpers.assert_eq(results, { { ok = false, status = 0, body = "", error = "timeout" } })
			helpers.assert_eq(state.open_files, {})
			helpers.assert_true(operation:is_settled())
			for index, handle in ipairs(state.handles) do helpers.assert_true(handle.closing, "handle " .. index) end
		end)
	end

	helpers.it("curl-conditional-pipes: a deadline before the snapshot opens no file", function()
		local operation, state, results = start({ config = { hook = function(fake)
			local arm = fake.timer_start
			fake.timer_start = function(timer, delay, every, callback)
				local accepted = arm(timer, delay, every, callback)
				if every == 0 then callback() end
				return accepted
			end
		end } })
		helpers.assert_eq({ operation.started, #state.file_opens, #state.requests }, { false, 0, 0 })
		helpers.assert_eq(results, { { ok = false, status = 0, body = "", error = "timeout" } })
	end)

	helpers.it("curl-conditional-pipes: a snapshot that may still be open keeps its owner", function()
		local operation, state, results = start({ config = { hook = function(fake)
			local close = fake.fs_close
			fake.fs_close = function(descriptor)
				if descriptor >= 500 then return nil, "EIO", "EIO" end
				return close(descriptor)
			end
		end } })
		helpers.assert_eq({ operation.started, operation:is_settled(), #results, state.timer.closing }, { false, false, 0, false })
		helpers.assert_eq(state.notices[1].error, "conditional validator snapshot refused")
	end)

	helpers.it("curl-conditional-pipes: a caller that withdraws before the snapshot reads nothing", function()
		local asked = 0
		local operation, state, results = start({ authorized = function() return function() asked = asked + 1; return asked == 1 end end })
		helpers.assert_eq(operation.started, false)
		helpers.assert_eq({ asked, #results, #state.file_opens, #state.requests }, { 2, 0, 0, 0 })
		helpers.assert_eq(state.notices, { { ok = false, status = 0, body = "", error = "request authorization withdrawn" } })
		helpers.assert_true(operation:is_settled())
	end)
end)

helpers.describe("curl client: a conditional request that replaces or ends", function()
	helpers.it("curl-conditional-handover: sends its validator when it replaces a plain request", function()
		local operation, state, _, again, client = start({})
		operation:cancel(); state.exit(0, 15)
		helpers.assert_true(client.get(URL, {}, {}, function() end))
		helpers.assert_eq(again().started, true)
		helpers.assert_contains(state.config, 'If-None-Match: \\"old\\"')
	end)

	helpers.it("curl-conditional-late: headers that fail after the end signal nothing, whether the process still runs or not", function()
		for _, exited in ipairs({ true, false }) do
			local _, state, results = start({})
			local reader = state.handles[READER].read_callback
			state.timer.callback()
			if exited then state.exit(0, 15) end
			local signals, told = #state.kills, #results
			reader("EIO", nil); reader(nil, "HTTP/1.1 200 OK\r\n\r\n"); reader(nil, nil)
			helpers.assert_eq({ #state.kills, #results }, { signals, told }, tostring(exited))
		end
	end)
end)

return helpers
