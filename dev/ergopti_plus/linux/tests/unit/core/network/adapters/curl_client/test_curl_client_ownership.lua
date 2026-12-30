--- tests/unit/core/network/adapters/curl_client/test_curl_client_ownership.lua

--- ==============================================================================
--- MODULE: Curl Client Request Ownership
--- DESCRIPTION:
--- One owner name holds one request. These cases pin who may replace or cancel
--- it, when its permission is asked again, what its terminal observer sees, and
--- that nothing is delivered once the permission or the interest is gone.
--- ==============================================================================

package.loaded["tests.support.core.network.http_client_curl_fixture"] = nil
package.loaded["tests.support.core.network.curl_client_ports"] = nil
local helpers = require("tests.helpers")
local Ports = require("tests.support.core.network.curl_client_ports")

local URL = "https://api.example/v1"
local TERM, KILL, PROBE = { pid = -4321, signal = "sigterm" }, { pid = -4321, signal = "sigkill" }, { pid = -4321, signal = 0 }
local OK_TEXT = "ok\nERGOPTI_HTTP_STATUS:200\n"
local OK = { ok = true, status = 200, body = "ok" }

local failed = Ports.failed

--- @return nil
local function ignore() end

--- Starts one owned GET whose permission the test scripts.
--- @param config table|nil Native ports.
--- @param allowed function|nil (count) Permission given its number of calls.
--- @param extra table|nil More options.
--- @return table h { client, state, operation, results, notices, asked }
local function start(config, allowed, extra)
	local h = { results = {}, notices = {}, asked = 0 }
	h.client, h.state = Ports.client(config)
	local options = { method = "GET", buffered = true, timeout_ms = 1000,
		on_native_terminal = function(result) h.notices[#h.notices + 1] = result end }
	if allowed then options.authorized = function() h.asked = h.asked + 1; return allowed(h.asked, h) end end
	for key, value in pairs(extra or {}) do options[key] = value end
	h.operation = h.client.dispatch_owned(URL, {}, extra and extra.body, options, extra and extra.on_chunk,
		function(result) h.results[#h.results + 1] = result end)
	return h
end

helpers.describe("curl client: owner names", function()
	helpers.it("curl-owner: a missing, empty or malformed name is the default owner", function()
		for _, owner in ipairs({ "", 7, false, "default" }) do
			local client = Ports.client()
			client.get(URL, {}, {}, ignore)
			helpers.assert_true(client.isActive(owner), tostring(owner))
			helpers.assert_eq(client.isActive("other"), false)
			helpers.assert_true(client.cancel(owner))
			helpers.assert_eq(client.isActive(), false)
		end
	end)

	helpers.it("curl-owner: a new request ends the one of the same owner only", function()
		local client, state = Ports.client()
		local first, other, second = {}, {}, {}
		client.get(URL, {}, { owner = "a" }, function(result) first[#first + 1] = result end)
		client.get(URL, {}, { owner = "b" }, function(result) other[#other + 1] = result end)
		client.get(URL, {}, { owner = "a" }, function(result) second[#second + 1] = result end)
		helpers.assert_eq(state.kills, { TERM, KILL })
		state.complete_request(1, OK_TEXT); state.complete_request(2, OK_TEXT); state.complete_request(3, OK_TEXT)
		helpers.assert_eq({ first, other, second }, { {}, { OK }, { OK } })
	end)

	helpers.it("curl-owner: a request that cannot be ended is not replaced", function()
		local client, state = Ports.client({ kill_failure = true })
		local first, second = {}, {}
		client.get(URL, {}, {}, function(result) first[#first + 1] = result end)
		helpers.assert_eq(client.get(URL, {}, {}, function(result) second[#second + 1] = result end), false)
		helpers.assert_eq(second, { failed("previous request cancellation failed") })
		helpers.assert_eq(#state.requests, 1)
		state.complete_request(1, OK_TEXT)
		helpers.assert_eq(first, { OK }, "it still answers")
	end)

	helpers.it("curl-owner: a refused replacement leaves the running request alone", function()
		local client, state = Ports.client()
		local first = {}
		client.get(URL, {}, {}, function(result) first[#first + 1] = result end)
		for _, method in ipairs({ "get", "get_owned" }) do client[method](URL, { ["X:Y"] = "1" }, {}, ignore) end
		helpers.assert_eq(#state.kills, 0)
		state.complete_request(1, OK_TEXT)
		helpers.assert_eq(first, { OK })
	end)

	helpers.it("curl-owner: an owned request waits until its predecessor is gone", function()
		local h = start()
		local answer
		local refused = h.client.get_owned(URL, {}, {}, function(result) answer = result end)
		helpers.assert_eq({ refused.started, refused:is_settled(), answer }, { false, true, failed("previous request cleanup pending") })
		helpers.assert_eq(#h.state.kills, 0)
		h.state.complete_request(1, OK_TEXT)
		helpers.assert_true(h.client.get_owned(URL, {}, {}, ignore).started)
	end)
end)

helpers.describe("curl client: owner reservation and release", function()
	helpers.it("curl-owner: a reserved owner refuses a second permission holder without asking it", function()
		local h = start()
		local asked, answers = 0, 0
		local second = h.client.get_owned(URL, {}, { authorized = function() asked = asked + 1; return true end }, function() answers = answers + 1 end)
		helpers.assert_eq({ second.started, second:is_settled(), asked, answers }, { false, true, 0, 0 })
	end)

	helpers.it("curl-owner: a start that fails does not forget a request begun meanwhile", function()
		local client, answers = nil, {}
		local state
		client, state = Ports.client({ hook = function(fake)
			local spawn, used = fake.spawn, 0
			fake.spawn = function(...)
				used = used + 1
				if used > 1 then return spawn(...) end
				client.get(URL, {}, {}, function(result) answers[#answers + 1] = result end)
				return nil, "EAGAIN"
			end
		end })
		helpers.assert_eq(client.get(URL, {}, {}, ignore), false)
		helpers.assert_true(client.isActive(), "the second request still runs")
		state.complete_request(1, OK_TEXT)
		helpers.assert_eq(answers, { OK })
	end)

	helpers.it("curl-owner: cancelling nobody succeeds and signals nothing", function()
		local client, state = Ports.client()
		helpers.assert_true(client.cancel("nobody"))
		client.get(URL, {}, {}, ignore)
		state.complete_request(1, OK_TEXT)
		helpers.assert_true(client.cancel())
		helpers.assert_eq(#state.kills, 0)
	end)
end)

helpers.describe("curl client: owned cancellation", function()
	helpers.it("curl-owned-cancel: the group is ended, probed and only then released", function()
		local h = start()
		helpers.assert_eq(h.operation:cancel(), false, "curl has not exited yet")
		helpers.assert_eq(h.notices, { failed("cancelled") })
		helpers.assert_eq(h.client.isActive(), false)
		helpers.assert_eq({ h.state.kills[1], h.state.kills[2], h.state.kills[#h.state.kills] }, { TERM, KILL, PROBE })
		h.state.exit(0, 15)
		helpers.assert_eq({ h.operation:is_settled(), #h.results }, { true, 0 })
		local kills = #h.state.kills
		helpers.assert_eq({ h.operation:cancel(), h.operation:request_cancel() }, { true, true })
		helpers.assert_eq(#h.state.kills, kills, "a settled request sends no signal to a reused number")
	end)

	helpers.it("curl-owned-cancel: a refused signal keeps the process but drops the answer", function()
		local h = start({ kill_failure = true })
		helpers.assert_eq(h.operation:request_cancel(), false)
		helpers.assert_eq(#h.notices, 0)
		h.state.complete_request(1, OK_TEXT)
		helpers.assert_eq({ #h.results, #h.notices, h.operation:is_settled() }, { 0, 1, true })
	end)

	helpers.it("curl-owned-cancel: a logical caller keeps its answer after a refused signal", function()
		local h = start({ kill_failure = true }, nil, { owned_api = false })
		helpers.assert_eq(h.operation:request_cancel(), false)
		h.state.complete_request(1, OK_TEXT)
		helpers.assert_eq(h.results, { OK })
		local accepted = start(nil, nil, { owned_api = false })
		helpers.assert_true(accepted.operation:request_cancel())
		accepted.state.exit(0, 15)
		helpers.assert_eq({ #accepted.results, accepted.operation:is_settled() }, { 0, true })
	end)

	helpers.it("curl-owned-cancel: a group whose leader left is polled until it is empty", function()
		local h = start({ descendants_alive = true })
		h.state.complete_request(1, OK_TEXT)
		helpers.assert_eq({ h.operation:is_settled(), #h.results, #h.notices }, { false, 0, 1 })
		local before = #h.state.kills
		h.state.timer.callback()
		helpers.assert_eq({ h.state.kills[before + 1], h.state.kills[before + 2], h.state.kills[before + 3], h.state.kills[before + 4], #h.state.kills - before },
			{ PROBE, TERM, KILL, PROBE, 4 })
		h.state.groups[4321] = false
		h.state.timer.callback()
		helpers.assert_eq({ h.operation:is_settled(), h.results }, { true, { OK } })
		helpers.assert_eq(#h.state.kills - before, 5, "an empty group is only probed")
	end)

	helpers.it("curl-owned-cancel: an empty group gets no more signals while curl's own exit is awaited", function()
		local h = start()
		h.state.groups[4321] = false
		helpers.assert_true(h.operation:request_cancel())
		local kills = #h.state.kills
		helpers.assert_true(h.operation:request_cancel())
		helpers.assert_eq({ #h.state.kills, h.operation:is_settled() }, { kills, false }, "the number may be reused")
		h.state.exit(0, 15)
		helpers.assert_true(h.operation:is_settled())
	end)
end)

helpers.describe("curl client: cancellation while curl is being ended", function()
	helpers.it("curl-owned-cancel: a cancellation during the deadline's signal is the only ending", function()
		local h
		h = start({ hook = function(fake)
			local kill = fake.kill
			fake.kill = function(...)
				if h and not h.reentered then h.reentered = true; h.operation:request_cancel() end
				return kill(...)
			end
		end })
		h.state.timer.callback()
		h.state.exit(0, 15)
		helpers.assert_eq({ h.reentered, h.notices, #h.results }, { true, { failed("cancelled") }, 0 })
	end)

	helpers.it("curl-owned-cancel: a refused poll timer is armed again by the next attempt", function()
		local h = start({ descendants_alive = true })
		h.state.monitor_refused = true
		h.state.complete_request(1, OK_TEXT)
		local armed = #h.state.timer_starts
		h.state.monitor_refused = false
		h.operation:request_cancel()
		helpers.assert_eq(#h.state.timer_starts, armed + 1)
		h.operation:request_cancel()
		helpers.assert_eq(#h.state.timer_starts, armed + 1, "a running poll is not armed twice")
		h.state.groups[4321] = false
		h.state.timer.callback()
		helpers.assert_true(h.operation:is_settled())
	end)
end)

helpers.describe("curl client: permission of an owned request", function()
	helpers.it("curl-permission: it is asked at the start, before curl and before delivery", function()
		local h = start(nil, function() return true end)
		helpers.assert_eq(h.asked, 2)
		h.state.complete_request(1, OK_TEXT)
		helpers.assert_eq({ h.asked, h.results }, { 3, { OK } })
	end)

	for _, case in ipairs({
		{ name = "false", answer = function() return false end }, { name = "nil", answer = function() return nil end },
		{ name = "a truthy value", answer = function() return 1 end }, { name = "a raise", answer = function() error("caller defect") end },
	}) do
		helpers.it("curl-permission: " .. case.name .. " withdraws at each stage", function()
			for stage = 1, 3 do
				local h = start(nil, function(count) if count >= stage then return case.answer() end return true end)
				helpers.assert_eq(h.operation.started, stage == 3, "stage " .. stage)
				helpers.assert_eq(#h.state.requests, stage == 3 and 1 or 0)
				if stage == 3 then h.state.complete_request(1, OK_TEXT) end
				helpers.assert_eq({ #h.results, h.operation:is_settled(), h.asked }, { 0, true, stage })
				helpers.assert_eq(h.notices, { stage == 3 and OK or failed("request authorization withdrawn") })
				helpers.assert_true(h.client.get_owned(URL, {}, {}, ignore).started, "the owner is free")
			end
		end)
	end

	helpers.it("curl-permission: a malformed capability owns nothing", function()
		local h = start(nil, nil, { authorized = "yes" })
		helpers.assert_eq({ h.operation.started, h.operation:is_settled(), #h.results, #h.state.handles }, { false, true, 0, 0 })
	end)

	helpers.it("curl-permission: a stream stops at the first chunk without it", function()
		local seen = {}
		local h = start(nil, function(count) return count <= 3 end, { buffered = false, method = "POST", body = "typed",
			on_chunk = function(chunk) seen[#seen + 1] = chunk end })
		h.state.stdout("a"); h.state.stdout("b"); h.state.stdout("c")
		helpers.assert_eq({ seen, h.asked }, { { "a" }, 4 })
		helpers.assert_eq(h.notices, { failed("request authorization withdrawn") })
		h.state.exit(0, 15)
		helpers.assert_eq({ #h.results, h.operation:is_settled() }, { 0, true })
	end)

	helpers.it("curl-permission: cancelling inside the last question delivers nothing", function()
		local h = start(nil, function(count, h)
			if count == 3 then h.operation:request_cancel() end
			return true
		end)
		h.state.complete_request(1, OK_TEXT)
		helpers.assert_eq({ #h.results, h.operation:is_settled(), h.asked }, { 0, true, 3 })
	end)

	helpers.it("curl-permission: a raise while the request is read frees its owner", function()
		local h = start(nil, nil, { timeout_ms = setmetatable({}, { __index = error }), failure_log_level = nil,
			authorized = function() return true end, proxy_selection = setmetatable({}, { __index = function() error("caller defect") end }) })
		helpers.assert_eq({ h.operation.started, h.operation:is_settled() }, { false, true })
		helpers.assert_eq(h.results, { failed("owned request admission failed") })
		helpers.assert_true(h.client.get_owned(URL, {}, {}, ignore).started)
	end)
end)

helpers.describe("curl client: terminal observer and settlement", function()
	helpers.it("curl-terminal: the observer gets a detached copy before the result is delivered", function()
		local seen, results = nil, {}
		local client, state = Ports.client()
		client.get_owned(URL, {}, { proxy_selection = { mode = "direct" }, on_native_terminal = function(result)
			seen = #results
			result.body, result.failure_receipt.stage = "changed", "changed"
		end }, function(result) results[#results + 1] = result end)
		state.complete_request(1, OK_TEXT)
		helpers.assert_eq({ seen, results[1].body, results[1].failure_receipt.stage }, { 0, "ok", "http" })
		helpers.assert_eq(results[1].failure_receipt.curl_exit, 0)
	end)

	helpers.it("curl-terminal: cancelling inside the observer waits for its return and drops the answer", function()
		local h
		local settled_inside
		h = start(nil, nil, { on_native_terminal = function()
			h.operation:request_cancel()
			settled_inside = h.operation:is_settled()
		end })
		h.state.complete_request(1, OK_TEXT)
		helpers.assert_eq({ settled_inside, h.operation:is_settled(), #h.results }, { false, true, 0 })
	end)

	helpers.it("curl-terminal: nothing is released while the observer runs", function()
		local h
		local closing
		h = start({ defer_close = true }, nil, { on_native_terminal = function()
			h.state.ack_closes()
			closing = h.state.handles[2].closing
		end })
		h.state.complete_request(1, OK_TEXT)
		helpers.assert_eq({ closing, h.state.handles[2].closing }, { false, true })
	end)

	helpers.it("curl-terminal: listeners run once, after the result, in order", function()
		local h = start()
		local order = {}
		for index = 1, 2 do h.operation:on_settled(function() order[#order + 1] = index .. ":" .. #h.results end) end
		h.state.complete_request(1, OK_TEXT)
		h.operation:cancel()
		helpers.assert_eq(order, { "1:1", "2:1" })
	end)

	helpers.it("curl-terminal: a receiver may start the next request of its owner", function()
		for _, method in ipairs({ "get", "get_owned" }) do
			local client, state = Ports.client()
			local started
			client[method](URL, {}, {}, function()
				started = client[method](URL, {}, {}, ignore)
				if type(started) == "table" then started = started.started end
			end)
			state.complete_request(1, OK_TEXT)
			helpers.assert_eq({ started, client.isActive(), #state.requests }, { true, true, 2 }, method)
		end
	end)

	helpers.it("curl-terminal: a request without a receiver still settles", function()
		local client, state = Ports.client()
		local operation = client.get_owned(URL, {}, {}, nil)
		state.complete_request(1, OK_TEXT)
		client.get(URL, {}, nil, nil)
		state.complete_request(2, OK_TEXT)
		helpers.assert_eq({ operation:is_settled(), client.isActive(), state.levels.error }, { true, false, 0 })
	end)
end)

helpers.describe("curl client: host without the native loop", function()
	helpers.it("curl-no-loop: it says so and refuses every request", function()
		local names = { "luv", "core.network.adapters.curl_http_client" }
		local restore, preload = helpers.keep_loaded(names), package.preload.luv
		package.loaded.luv, package.loaded[names[2]] = nil, nil
		package.preload.luv = function() error("no native loop here") end
		local ok, client = pcall(require, names[2])
		package.preload.luv = preload
		restore()
		assert(ok, client)
		local answer
		helpers.assert_eq(client.HAS_ASYNC, false)
		helpers.assert_eq(client.get(URL, {}, {}, function(result) answer = result end), false)
		helpers.assert_eq(answer, failed("asynchronous HTTP unavailable"))
		helpers.assert_true(Ports.client().HAS_ASYNC)
	end)

	helpers.it("curl-prepared-memory: headers of an admitted request nobody keeps are freed", function()
		local client = Ports.client()
		local size, rounds = 200000, 40
		collectgarbage(); collectgarbage()
		local before = collectgarbage("count")
		for round = 1, rounds do
			helpers.assert_true(client.preflight(URL, { ["X-A"] = tostring(round) .. ("a"):rep(size) }, nil, { method = "GET", buffered = true }))
		end
		collectgarbage(); collectgarbage()
		local kept = (collectgarbage("count") - before) * 1024
		helpers.assert_true(kept < size * rounds / 4, "kept " .. kept .. " bytes of " .. size * rounds)
	end)
end)

helpers.describe("curl client: refused owned dispatch", function()
	for _, case in ipairs({
		{ name = "options", args = { URL, {}, nil, "x" }, reason = "native HTTP options are invalid" },
		{ name = "headers", args = { URL, "x", nil, {} }, reason = "native HTTP headers are invalid" },
		{ name = "body", args = { URL, {}, 4, {} }, reason = "native HTTP body is invalid" },
	}) do
		helpers.it("curl-refused-dispatch: malformed " .. case.name, function()
			local client, state = Ports.client()
			local results, heard = {}, 0
			local operation = client.dispatch_owned(case.args[1], case.args[2], case.args[3], case.args[4], nil,
				function(result) results[#results + 1] = result end)
			helpers.assert_eq(results, { failed(case.reason) })
			helpers.assert_eq({ operation.started, operation:is_settled(), operation:cancel(), operation:request_cancel() }, { false, true, true, true })
			helpers.assert_true(operation:on_settled(function() heard = heard + 1 end))
			helpers.assert_eq({ heard, #state.handles, state.levels.error }, { 1, 0, 0 })
			helpers.assert_eq(client.dispatch_owned(case.args[1], case.args[2], case.args[3], case.args[4], nil, nil).started, false)
			helpers.assert_eq(state.levels.error, 0, "a missing receiver is no defect")
		end)
	end

	helpers.it("curl-refused-dispatch: a download needs an absolute path", function()
		local client, state = Ports.client()
		for _, path in ipairs({ "relative", "", 5 }) do
			local results = {}
			helpers.assert_eq(client.download(URL, {}, path, {}, function(result) results[#results + 1] = result end), false)
			helpers.assert_eq(results, { failed("invalid download path") })
			helpers.assert_eq(client.download(URL, {}, path, {}, nil), false)
		end
		helpers.assert_eq(#state.handles, 0)
	end)
end)

helpers.describe("curl client: public request forms", function()
	--- @param state table
	--- @return string
	local function line(state) return table.concat(state.options.args, " ") end

	helpers.it("curl-forms: each form keeps its own method, body and answer channel", function()
		local STDERR = "--write-out %{stderr}"
		for _, case in ipairs({
			{ form = "post", send = function(client, options) client.post(URL, {}, "typed", ignore, options) end, body = "typed", timeout = "9" },
			{ form = "get", send = function(client, options) client.get(URL, {}, options, ignore) end, method = "GET", timeout = "9" },
			{ form = "postStream", send = function(client, options) client.postStream(URL, {}, "typed", options, nil, ignore) end, body = "typed", stream = true, timeout = "9" },
			{ form = "get_owned", send = function(client, options) client.get_owned(URL, {}, options, ignore) end, method = "GET", timeout = "9" },
			{ form = "post_stream_owned", send = function(client, options) client.post_stream_owned(URL, {}, "typed", options, nil, ignore) end, body = "typed", stream = true, timeout = "9" },
			{ form = "download", send = function(client, options) client.download(URL, {}, "/d/f", options, ignore) end, method = "GET", timeout = "9", extra = "--location --proto-redir =https --output /d/f" },
		}) do
			-- The caller's own words for these fields must not change the form.
			local options = { timeout_ms = 9000, method = "PUT", buffered = "x", output_path = nil }
			local client, state = Ports.client()
			case.send(client, options)
			local text = line(state)
			helpers.assert_contains(text, "--max-time 9 ", case.form)
			helpers.assert_eq(text:match("%-%-request (%S+)"), case.method, case.form)
			helpers.assert_eq(state.body, case.body, case.form)
			helpers.assert_eq(text:find(STDERR, 1, true) ~= nil, case.stream == true, case.form)
			if case.extra then helpers.assert_contains(text, case.extra) end
			helpers.assert_eq(options, { timeout_ms = 9000, method = "PUT", buffered = "x" }, "the caller's options are not changed")
		end
	end)

	helpers.it("curl-forms: missing options, headers and bodies have a plain meaning", function()
		for _, send in ipairs({
			function(client) return client.post(URL, nil, nil, ignore) end,
			function(client) return client.postStream(URL, nil, nil, nil, nil, ignore) end,
			function(client) return client.post_stream_owned(URL, nil, nil, nil, nil, ignore).started end,
		}) do
			local client, state = Ports.client()
			helpers.assert_true(send(client))
			helpers.assert_eq({ state.body, state.config }, { "", 'data-binary = "@/dev/fd/3"\nurl = "' .. URL .. '"\n' })
		end
		for _, send in ipairs({
			function(client) return client.get(URL, nil, nil, ignore) end,
			function(client) return client.get_owned(URL, nil, nil, ignore).started end,
			function(client) return client.download(URL, nil, "/d/f", nil, ignore) end,
		}) do
			local client, state = Ports.client()
			helpers.assert_true(send(client))
			helpers.assert_eq({ state.body, state.config }, { nil, 'url = "' .. URL .. '"\n' })
		end
	end)
end)
