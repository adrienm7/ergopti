--- tests/unit/core/network/engine/managed_http/test_hops.lua

--- ==============================================================================
--- MODULE: Managed HTTP Redirects, Owned Outputs and Interrupted Files
--- DESCRIPTION:
--- One operation goes over several transfers: a followed redirect, an archive
--- written through its lease, a file taken up again after its stream broke. The
--- deadline, the budget and the one completion stay those of the first request.
--- ==============================================================================

local helpers = require("tests.helpers")
local Ports = require("tests.support.core.managed_http_coordinator_ports")

local PAGE = { follow_redirects = true }
local NEXT = "https://next.invalid/file"

--- Follows once, to NEXT, then ends.
--- @param input table
--- @return table decision
local function once(input) return input.hops == 0 and Ports.follow(input, NEXT) or { action = "terminal" } end

--- A coordinator whose redirect policy is scripted.
--- @param decide function|nil
--- @param overrides table|nil
--- @return table state
--- @return table seen
--- @return table coordinator
local function redirecting(decide, overrides)
	local loader, seen = Ports.redirects(decide)
	local dependencies = { redirect = loader }
	for name, value in pairs(overrides or {}) do dependencies[name] = value end
	local coordinator, state = Ports.new(dependencies)
	return state, seen, coordinator
end

local ARCHIVE = { output_target = {}, buffered = false, archive_redirects = true }

--- Merges fields over a base.
local function with(base, fields)
	local merged = {}
	for name, value in pairs(base) do merged[name] = value end
	for name, value in pairs(fields) do merged[name] = value end
	return merged
end

helpers.describe("managed HTTP: which requests own their redirects", function()
	for _, case in ipairs({
		{ "a followed page", PAGE, true },
		{ "a page that does not follow", { follow_redirects = false }, false },
		{ "a streamed answer", with(PAGE, { buffered = false }), false },
		{ "a POST", with(PAGE, { method = "POST" }), false },
		{ "a GET with a body", PAGE, false, { body = "x" } },
		{ "a file curl writes", with(PAGE, { output_path = "/file" }), false },
		{ "a page with an owned output", with(PAGE, { output_target = {} }), false },
		{ "an archive", ARCHIVE, true },
		{ "a buffered archive", with(ARCHIVE, { buffered = true }), false },
		{ "an archive without its flag", { output_target = {}, buffered = false }, false },
		{ "an archive flag that is not true", with(ARCHIVE, { archive_redirects = "yes" }), false },
		{ "an archive flag without an output", { buffered = false, archive_redirects = true }, false },
		{ "a page compared and saved by its tag", with(PAGE, { etag_compare = "a", etag_save = "b" }), true },
		{ "a page only compared", with(PAGE, { etag_compare = "a" }), false },
		{ "a page only saved", with(PAGE, { etag_save = "b" }), false },
		{ "a page saved for its endpoint", with(PAGE, { etag_save = "b", etag_affinity = true }), true },
		{ "an endpoint flag that is not true", with(PAGE, { etag_save = "b", etag_affinity = "yes" }), false },
		{ "an endpoint that saves nothing", with(PAGE, { etag_compare = "a", etag_affinity = true }), false },
		{ "an archive with a tag", with(ARCHIVE, { etag_compare = "a", etag_save = "b" }), false },
		{ "a URL with credentials", PAGE, false, { url = "https://user@host.invalid/" } },
		{ "a URL with an at sign in its path", PAGE, true, { url = "https://host.invalid/@user" } },
		{ "a URL with an at sign in its query", PAGE, true, { url = "https://host.invalid?@user" } },
		{ "a URL without an authority", PAGE, false, { url = "host.invalid" } },
		{ "a URL with a line feed", PAGE, false, { url = "https://host.invalid/\nx" } },
		{ "a URL with a carriage return", PAGE, false, { url = "https://host.invalid/\rx" } },
	}) do
		helpers.it(case[1] .. (case[3] and " does" or " does not"), function()
			local state, seen = redirecting(nil, { output = { next = function() end, complete = function() return {} end } })
			local _, results = state.start(case[2], case[4])
			local options = state.curls[1].options
			local single = options.single_hop_redirect == true
			helpers.assert_eq({ single, options.single_hop_receipt_bytes or false, options.single_hop_url_bytes or false },
				case[3] and { true, 11, 22 } or { false, false, false })
			if case[3] then helpers.assert_eq(options.follow_redirects, false, "curl follows nothing itself") end
			state.curls[1].finish(Ports.success())
			helpers.assert_eq({ #seen, results[1].ok }, { case[3] and 1 or 0, true })
		end)
	end
end)

helpers.describe("managed HTTP: the redirect policy it loads", function()
	helpers.it("leaves the redirects to curl without a policy, and the archive without its lease", function()
		local _, state = Ports.new()
		state.start(PAGE)
		helpers.assert_eq({ state.curls[1].options.single_hop_redirect or false, state.curls[1].options.follow_redirects }, { false, true })
		state = redirecting()
		state.start(ARCHIVE)
		helpers.assert_nil(state.curls[1].options.single_hop_redirect)
	end)

	helpers.it("judges the options an admission prepared, not those it was asked with", function()
		local state = redirecting()
		local prepared = { owner = Ports.OWNER, timeout_ms = 1000, owned_api = true, buffered = true, method = "GET", follow_redirects = true }
		state.admit({ prepare = function() return prepared end })
		helpers.assert_eq(state.curls[1].options.single_hop_redirect, true)
	end)

	helpers.it("ends in words when the policy or the first URL is unusable", function()
		local function policy(fields)
			return function()
				local value = { address = function() return { key = "k", scheme = "https" } end, transition = function() end }
				for name, field in pairs(fields) do value[name] = field end
				return value
			end
		end
		for index, case in ipairs({
			{ function() error("policy") end, "HTTP redirect policy unavailable" },
			{ function() return nil, "HTTP redirect data missing" end, "HTTP redirect data missing" },
			{ function() return "text" end, "HTTP redirect policy unavailable" },
			{ policy({ transition = false }), "HTTP redirect policy unavailable" },
			{ policy({ address = false }), "HTTP redirect policy unavailable" },
			{ policy({ address = function() error("url") end }), "HTTP redirect URL refused" },
			{ policy({ address = function() return nil end }), "HTTP redirect URL refused" },
			{ policy({ address = function() return { scheme = "https" } end }), "HTTP redirect URL refused" },
			{ policy({}), "HTTP redirect headers refused", 7 },
		}) do
			for _, method in ipairs({ "start", "admit" }) do
				local coordinator, state = Ports.new({ redirect = case[1] })
				local operation, results
				if method == "start" then operation, results = state.start(PAGE, { headers = case[3] })
				else operation, results = state.admit(nil, PAGE, { headers = case[3] }) end
				helpers.assert_eq({ #results, results[1].error, operation:is_settled(), #state.curls, #state.deadlines },
					{ 1, case[2], true, 0, 0 }, "case " .. index .. ", " .. method)
				helpers.assert_eq(coordinator.shutdown(), true)
			end
		end
	end)
end)

helpers.describe("managed HTTP: following a redirect", function()
	helpers.it("starts the next hop from its URL, its headers and its own route", function()
		local state, seen = redirecting(once)
		local headers = { Accept = "text/plain" }
		local operation, results = state.start(PAGE, { headers = headers })
		local moved = Ports.failure({ status = 302 })
		state.now = 250
		state.route = { mode = "system" }
		state.curls[1].done(moved)
		helpers.assert_eq(#state.routes, 1, "nothing starts before the first transfer retired")
		state.curls[1].settle()
		helpers.assert_eq({ #state.routes, state.routes[2].url, #state.proxies, state.proxies[1].url }, { 2, NEXT, 1, NEXT })
		state.proxies[1].finish({ ok = true })
		local hop = state.curls[2]
		helpers.assert_eq({ hop.url, hop.options.timeout_ms }, { NEXT, 750 })
		helpers.assert_eq(hop.headers, { Hop = "1" })
		helpers.assert_eq({ #results, operation:is_settled() }, { 0, false })
		hop.finish(Ports.success("whole"))
		helpers.assert_eq({ #results, results[1].body, operation:is_settled(), #state.deadlines }, { 1, "whole", true, 1 })
		helpers.assert_true(not rawequal(seen[1].headers, headers), "the policy reads a copy of the caller's headers")
		helpers.assert_true(rawequal(seen[1].result, moved))
		helpers.assert_eq({ seen[1].url, seen[1].headers, seen[1].hops, seen[1].visited }, { Ports.URL, headers, 0, { "key:" .. Ports.URL } })
		helpers.assert_eq({ seen[2].url, seen[2].hops, seen[2].visited }, { NEXT, 1, { "key:" .. Ports.URL, "key:" .. NEXT } })
	end)

	helpers.it("holds a request to HTTPS when it began there or was asked to", function()
		for _, case in ipairs({ { "https://a.invalid/", nil, true }, { "http://a.invalid/", nil, false },
			{ "http://a.invalid/", true, true }, { "http://a.invalid/", "yes", false } }) do
			local state, seen = redirecting()
			state.start({ follow_redirects = true, https_only = case[2] }, { url = case[1] })
			state.curls[1].finish(Ports.success())
			helpers.assert_eq(seen[1].https_floor, case[3])
		end
	end)

	helpers.it("refuses a decision it cannot follow", function()
		local valid = { action = "follow", url = NEXT, headers = {}, key = "k", hops = 1 }
		local cases = { "text", false, { action = "guess" }, { action = "refuse", error = "HTTP redirect receipt refused" } }
		for name, value in pairs({ url = 7, headers = "text", key = 7, hops = "1" }) do
			local broken = {}
			for key, field in pairs(valid) do broken[key] = field end
			broken[name] = value
			cases[#cases + 1] = broken
		end
		for _, hops in ipairs({ 0, 2 }) do
			cases[#cases + 1] = { action = "follow", url = NEXT, headers = {}, key = "k", hops = hops }
		end
		cases[#cases + 1] = "raise"
		for index, decision in ipairs(cases) do
			local loader = Ports.redirects()
			local policy = loader()
			policy.transition = function()
				if decision == "raise" then error("policy") end
				return decision
			end
			local _, state = Ports.new({ redirect = function() return policy end })
			local operation, results = state.start(PAGE)
			state.curls[1].finish(Ports.failure({ status = 302 }))
			helpers.assert_eq({ #results, results[1].error, #state.curls, operation:is_settled() },
				{ 1, "HTTP redirect receipt refused", 1, true }, "case " .. index)
		end
	end)
end)

helpers.describe("managed HTTP: a redirect that is not followed", function()
	helpers.it("ends in words when the next hop has no route", function()
		for index, case in ipairs({
			{ { route = false, route_error = "proxy-environment-invalid" }, "proxy-environment-invalid" },
			{ { route = false }, "proxy-environment-unavailable" },
			{ { environment_error = true }, "proxy-environment-unavailable" },
			{ { on_route = function() error("route") end }, "proxy-environment-unavailable" },
		}) do
			local state = redirecting(once)
			local operation, results = state.start(PAGE)
			for name, value in pairs(case[1]) do state[name] = value end
			state.curls[1].finish(Ports.failure({ status = 302 }))
			helpers.assert_eq({ #results, results[1].error, #state.curls, operation:is_settled() }, { 1, case[2], 1, true }, "case " .. index)
		end
	end)

	helpers.it("keeps the first answer of a refused downgrade only for a caller that manages no redirect", function()
		for _, case in ipairs({
			{ {}, "https_downgrade", true }, { {}, nil, false },
			{ { managed_redirects = true }, "https_downgrade", false }, { { archive_redirects = true }, "https_downgrade", false },
		}) do
			for _, owned in ipairs({ true, false }) do
				local state = redirecting(function() return { action = "refuse", error = "HTTP redirect protocol refused", reason = case[2] } end)
				local options = { follow_redirects = true, owned_api = owned }
				for name, value in pairs(case[1]) do options[name] = value end
				local _, results = state.start(options)
				local answer = Ports.failure({ status = 302, body = "moved" })
				if owned then state.curls[1].finish(answer)
				else state.curls[1].logical(answer) end
				helpers.assert_eq({ #results, results[1].body, results[1].error },
					case[3] and { 1, "moved", "curl failed" } or { 1, "", "HTTP redirect protocol refused" })
				if not owned then
					state.curls[1].finish(answer)
					helpers.assert_eq(#results, 1, "a completion is told once")
				end
			end
		end
	end)

	helpers.it("tells a boolean caller nothing of a transfer another one follows", function()
		local state = redirecting(once)
		local _, results = state.start({ follow_redirects = true, owned_api = false })
		local moved = Ports.failure({ status = 302 })
		state.curls[1].logical(moved)
		helpers.assert_eq(#results, 0)
		state.curls[1].finish(moved)
		state.curls[2].logical(Ports.success("whole"))
		helpers.assert_eq({ #results, results[1].body }, { 1, "whole" })
	end)
end)

--- A fresh archive request.
local function archive() return { output_target = {}, buffered = false, archive_redirects = true } end

helpers.describe("managed HTTP: an output written through its lease", function()
	helpers.it("hands the completion token over with the answer", function()
		local token, asked = {}, {}
		local _, state = Ports.new({ output = { next = function() end, complete = function(...) asked = { n = select("#", ...), ... }; return token end } })
		local options = archive()
		local _, results = state.start(options)
		local answer = Ports.success()
		state.curls[1].finish(answer)
		helpers.assert_eq({ asked.n, #results, results.arguments.n }, { 3, 1, 2 })
		helpers.assert_true(rawequal(asked[1], options.output_target) and rawequal(asked[2], state.curls[1].child) and rawequal(asked[3], answer))
		helpers.assert_true(rawequal(results[1], answer) and rawequal(results.arguments[2], token))
	end)

	helpers.it("gives a failure without a token, and never completes it", function()
		local completed = 0
		local _, state = Ports.new({ output = { next = function() end, complete = function() completed = completed + 1; return {} end } })
		local _, results = state.start(archive())
		state.curls[1].finish(Ports.failure())
		helpers.assert_eq({ completed, #results, results[1].error, results.arguments[2] == nil }, { 0, 1, "curl failed", true })
	end)

	helpers.it("refuses an answer whose output does not complete", function()
		for index, complete in ipairs({ function() error("lease") end, function() return nil end, function() return "token" end, false }) do
			local _, state = Ports.new({ output = { next = function() end, complete = complete } })
			local _, results = state.start(archive())
			state.curls[1].finish(Ports.success())
			helpers.assert_eq({ #results, results[1].ok, results[1].error, results.arguments[2] == nil },
				{ 1, false, "archive output completion refused", true }, "case " .. index)
		end
	end)

	helpers.it("gives no token for a completion that outlived the budget", function()
		local state
		local _, built = Ports.new({ output = { next = function() end, complete = function() state.now = 1000; return {} end } })
		state = built
		local _, results = state.start(archive())
		state.curls[1].finish(Ports.success())
		helpers.assert_eq({ #results, results[1].error, results.arguments[2] == nil }, { 1, "timeout", true })
	end)
end)

helpers.describe("managed HTTP: an output that moves on", function()
	helpers.it("lets the lease ask whether the request still stands", function()
		for name, change in pairs({
			nothing = function() end,
			cancelled = function(run) run.operation:cancel() end,
			expired = function(run) run.state.deadlines[1].expire() end,
			late = function(run) run.state.now = 1000 end,
			retargeted = function(run) run.options.output_target = {} end,
		}) do
			local run, answers = {}, {}
			local state = redirecting(once, { output = { complete = function() return {} end, next = function(_, _, _, _, current)
				answers[1] = current()
				change(run)
				answers[2] = current()
				return {}
			end } })
			run.state, run.options, state.hold_deadlines = state, archive(), true
			local results, request
			run.operation, results, request = state.start(run.options)
			run.options = request
			state.curls[1].finish(Ports.failure({ status = 302 }))
			helpers.assert_eq({ answers[1], answers[2], #state.curls }, { true, name == "nothing", name == "nothing" and 2 or 1 }, name)
			helpers.assert_true(#results <= 1, name)
		end
	end)

	helpers.it("moves to a new output before it follows, or ends", function()
		for _, answered in ipairs({ true, false }) do
			local first, second, asked = {}, {}, {}
			local state = redirecting(once, { output = { complete = function() return {} end, next = function(target, _, _, disposition)
				asked[#asked + 1] = { rawequal(target, first), disposition }
				return answered and second or nil
			end } })
			local options = archive()
			options.output_target = first
			local _, results = state.start(options)
			state.curls[1].finish(Ports.failure({ status = 302 }))
			helpers.assert_eq(asked, { { true, "redirect" } })
			if answered then helpers.assert_true(rawequal(state.curls[2].options.output_target, second))
			else helpers.assert_eq({ #state.curls, #results, results[1].error }, { 1, 1, "archive redirect continuation refused" }) end
		end
	end)
end)

--- Starts a file whose first transfer breaks after 30 of 100 bytes.
--- @param options table|nil
--- @param overrides table|nil
--- @return table run { state, seen, operation, results, coordinator }
local function file(options, overrides)
	local resume, seen = Ports.resumption()
	seen.bytes = 30
	local dependencies = { resume = resume, output = { next = function(target) return target end, complete = function() return {} end } }
	for name, value in pairs(overrides or {}) do dependencies[name] = value end
	local coordinator, state = Ports.new(dependencies)
	local request = { output_target = {}, max_download_bytes = 100, buffered = false }
	for name, value in pairs(options or {}) do request[name] = value end
	if request.output_path then request.output_target = nil end
	local operation, results = state.start(request, { headers = { Accept = "file" } })
	return { state = state, seen = seen, operation = operation, results = results, coordinator = coordinator }
end

helpers.describe("managed HTTP: a file taken up again", function()
	helpers.it("waits, then starts from the first URL within the same deadline", function()
		local asked = {}
		local loader, hops = Ports.redirects(function(input) return input.result.status == 302 and Ports.follow(input, NEXT) or { action = "terminal" } end)
		local run = file({ archive_redirects = true }, { redirect = loader, output = { complete = function() return {} end,
			next = function(target, _, _, disposition) asked[#asked + 1] = disposition; return target end } })
		local state = run.state
		state.curls[1].finish(Ports.failure({ status = 302 }))
		state.curls[2].chunk("12345")
		state.now = 200
		state.curls[2].finish(Ports.broken())
		helpers.assert_eq({ #run.seen.waits, run.seen.waits[1].delay_ms, #state.curls, #run.results }, { 1, 100, 2, 0 })
		helpers.assert_eq(asked, { "redirect", "resume" })
		state.now = 300
		run.seen.waits[1].elapse()
		local again = state.curls[3]
		helpers.assert_eq({ again.url, again.headers, again.options.timeout_ms }, { Ports.URL, { Accept = "file" }, 700 })
		state.choices, state.retry = {}, false
		again.finish(Ports.failure({ status = 302 }))
		helpers.assert_eq({ hops[3].hops, hops[3].visited }, { 0, { "key:" .. Ports.URL } }, "the hops are counted again")
		helpers.assert_eq(state.curls[4].url, NEXT)
		state.curls[4].finish({ ok = true, status = 206, body = "" })
		helpers.assert_eq({ #run.results, run.results[1].ok, run.results[1].status, run.operation:is_settled(), #state.deadlines },
			{ 1, true, 200, true, 1 })
	end)

	helpers.it("counts the delivered bytes of each attempt apart", function()
		local run = file({ output_path = "/no-such-folder/file", proxy_retry_admit = function() return true end },
			{ output = { next = function() end } })
		local state = run.state
		state.curls[1].chunk("12345")
		state.route = { mode = "system" }
		state.choices, state.retry = { { mode = "proxy" }, { mode = "direct" } }, true
		state.curls[1].finish(Ports.broken())
		run.seen.waits[1].elapse()
		state.proxies[1].finish({ ok = true })
		state.curls[2].chunk("678")
		state.curls[2].finish(Ports.failure())
		helpers.assert_eq({ #state.retries, state.retries[1].context.delivered_bytes, #state.curls }, { 1, 3, 3 })
	end)

	helpers.it("gives the failure back when the file cannot be put back where the attempt began", function()
		local path = os.tmpname()
		local held = assert(io.open(path, "wb"))
		held:write(("x"):rep(10)); held:close()
		local run = file({ output_path = path })
		run.state.curls[1].finish(Ports.broken())
		run.seen.waits[1].elapse()
		helpers.assert_eq(run.state.curls[2].options.resume_from, 10)
		assert(os.remove(path))
		-- A busy server's page has to be cut away, from a file that is gone.
		local busy = Ports.failure({ status = 503, failure_receipt = { curl_exit = 22 } })
		run.state.curls[2].finish(busy)
		helpers.assert_eq({ #run.seen.waits, #run.results }, { 1, 1 })
		helpers.assert_true(rawequal(run.results[1], busy))
	end)

	helpers.it("waits only when the budget outlasts the wait", function()
		for _, case in ipairs({ { 899, 1 }, { 900, 0 }, { 901, 0 } }) do
			local run = file()
			run.state.now = case[1]
			run.state.curls[1].finish(Ports.broken())
			helpers.assert_eq({ #run.seen.waits, #run.results }, { case[2], 1 - case[2] }, "at " .. case[1])
		end
	end)

	helpers.it("gives the failure back when the output or the policy refuses another attempt", function()
		local refused = { output = { next = function() return nil end, complete = function() return {} end } }
		for index, run in ipairs({ file(nil, refused), file() }) do
			local failed = index == 1 and Ports.broken() or Ports.failure({ status = 404 })
			run.state.curls[1].finish(failed)
			helpers.assert_eq({ #run.seen.waits, #run.results, run.operation:is_settled() }, { 0, 1, true })
			helpers.assert_true(rawequal(run.results[1], failed))
		end
	end)
end)

helpers.describe("managed HTTP: the end of a file taken up again", function()
	helpers.it("tells a boolean caller nothing while the file can be taken up, and its end once", function()
		local run = file({ owned_api = false })
		run.state.curls[1].logical(Ports.broken())
		helpers.assert_eq(#run.results, 0)
		run.state.curls[1].finish(Ports.broken())
		helpers.assert_eq(run.coordinator.is_active(Ports.OWNER), true, "a wait is still the download")
		run.seen.waits[1].elapse()
		run.state.curls[2].logical({ ok = true, status = 206 })
		helpers.assert_eq({ #run.results, run.results[1].status }, { 1, 200 })

		run = file({ owned_api = false })
		run.seen.bytes = nil
		run.state.curls[1].logical(Ports.broken())
		helpers.assert_eq(#run.results, 1, "an output that cannot say its bytes ends it")
		run.seen.bytes = 30
		run.state.curls[1].finish(Ports.broken())
		helpers.assert_eq({ #run.seen.waits, #run.results, run.operation:is_settled() }, { 0, 1, true }, "an end that was told stays the end")
	end)

	helpers.it("ends the wait on a cancellation and on the deadline", function()
		local run = file()
		run.state.curls[1].finish(Ports.broken())
		helpers.assert_eq({ run.operation:request_cancel(), run.seen.waits[1].cancels, run.operation:is_settled() }, { true, 1, false })
		run.seen.waits[1].elapse()
		helpers.assert_eq({ run.operation:is_settled(), #run.results, #run.state.curls }, { true, 0, 1 })

		run = file()
		run.state.curls[1].finish(Ports.broken())
		run.state.now = 1000
		run.state.deadlines[1].expire()
		helpers.assert_eq({ run.seen.waits[1].cancels, #run.results }, { 1, 0 })
		run.seen.waits[1].settle()
		helpers.assert_eq({ #run.results, run.results[1].error, #run.state.curls }, { 1, "timeout", 1 })
	end)

	helpers.it("ends when the wait retires without having elapsed", function()
		local run = file()
		run.state.curls[1].finish(Ports.broken())
		run.seen.waits[1].settle()
		helpers.assert_eq({ #run.results, run.results[1].error, #run.state.curls }, { 1, "managed-http-completion-missing", 1 })
	end)
end)

return helpers
