--- tests/unit/core/network/engine/test_managed_http_stages.lua

--- ==============================================================================
--- MODULE: Managed HTTP Construction and Stages
--- DESCRIPTION:
--- What the coordinator demands of its ports, what it hands the proxy lookup and
--- curl, and how it goes from one choice of route to the next.
--- ==============================================================================

local helpers = require("tests.helpers")
local Ports = require("tests.support.core.managed_http_coordinator_ports")
local Managed = require("core.network.engine.managed_http")

local INVALID = "managed-http-initialization-invalid"
local SECOND = { mode = "proxy", proxy = "http://second.invalid:82" }
local FIRST = { mode = "proxy", proxy = "http://first.invalid:81" }

--- Starts a request whose route the desktop decides.
--- @param options table|nil
--- @param overrides table|nil
--- @return table state
--- @return table operation
--- @return table results
local function looked_up(options, overrides)
	local _, state = Ports.new(overrides)
	state.route = { mode = "system" }
	local operation, results = state.start(options)
	return state, operation, results
end

--- An exact curl identity as the lookup child reports it.
--- @return table identity
local function exact_identity()
	return { format = "linux-fdinfo-v1", inode_decimal = "42", device = 1, size = 2,
		mtime_sec = 3, mtime_nsec = 4, ctime_sec = 5, ctime_nsec = 6 }
end

helpers.describe("managed HTTP: construction", function()
	--- Builds with one port replaced, by its dotted name.
	--- @param name string
	--- @param value any
	--- @return boolean called
	--- @return any coordinator
	--- @return any reason
	local function build(name, value)
		local _, state = Ports.new()
		local dependencies = {}
		for key, port in pairs(state.dependencies) do dependencies[key] = port end
		local owner, member = name:match("^(%w+)%.([%w_]+)$")
		if owner then
			local copy = {}
			for key, port in pairs(dependencies[owner]) do copy[key] = port end
			copy[member] = value
			dependencies[owner] = copy
		else dependencies[name] = value end
		return pcall(Managed.new, dependencies)
	end

	helpers.it("refuses each required port that is missing or cannot be called", function()
		for _, name in ipairs({ "policy", "policy.route", "policy.selection", "policy.can_retry", "proxy",
			"proxy.lookup_owned", "curl", "clock", "environment", "deadline", "report" }) do
			for _, value in ipairs({ false, 7 }) do
				local called, coordinator, reason = build(name, value)
				helpers.assert_eq({ called, coordinator == nil, reason }, { true, true, INVALID }, name)
			end
		end
		for _, dependencies in ipairs({ false, 7 }) do
			local called, coordinator, reason = pcall(Managed.new, dependencies)
			helpers.assert_eq({ called, coordinator == nil, reason }, { true, true, INVALID })
		end
	end)

	helpers.it("takes the optional ports absent or callable, never malformed", function()
		for _, name in ipairs({ "redirect", "prepare_headers" }) do
			local _, coordinator, reason = build(name, "text")
			helpers.assert_eq({ coordinator == nil, reason }, { true, INVALID }, name)
			_, coordinator = build(name, function() end)
			helpers.assert_eq(type(coordinator), "table", name)
		end
		local inherited = setmetatable({}, { __index = { next = function() end } })
		for index, output in ipairs({ {}, { next = "text" }, inherited, "text" }) do
			local called, coordinator, reason = build("output", output)
			helpers.assert_eq({ called, coordinator == nil, reason }, { true, true, INVALID }, "output " .. index)
		end
		local _, coordinator = build("output", { next = function() end })
		helpers.assert_eq(type(coordinator), "table", "completion is optional")
	end)
end)

helpers.describe("managed HTTP: a direct request", function()
	helpers.it("hands curl the request, its own option copy and the remaining budget", function()
		local _, state = Ports.new()
		state.now = 300
		local headers = { Accept = "text/plain" }
		local authorized = function() error("a boolean start names no source") end
		local operation, results, options = state.start({ timeout_ms = 1000, custom = "kept", authorized = authorized,
			curl_executable = "stale", curl_executable_identity = {}, curl_executable_identity_exact = {},
			single_hop_redirect = true, single_hop_receipt_bytes = 1, single_hop_url_bytes = 2, follow_redirects = true,
		}, { headers = headers, body = "payload" })
		helpers.assert_eq({ #state.proxies, #state.curls, operation.started }, { 0, 1, true })
		local curl = state.curls[1]
		helpers.assert_eq({ curl.url, curl.body }, { Ports.URL, "payload" })
		helpers.assert_true(rawequal(curl.headers, headers))
		helpers.assert_eq({ curl.options.owner, curl.options.timeout_ms, curl.options.custom, curl.options.follow_redirects },
			{ Ports.OWNER, 1000, "kept", true })
		helpers.assert_true(rawequal(curl.options.proxy_selection, state.route))
		for _, name in ipairs({ "curl_executable", "curl_executable_identity", "curl_executable_identity_exact",
			"single_hop_redirect", "single_hop_receipt_bytes", "single_hop_url_bytes", "authorized" }) do
			helpers.assert_nil(curl.options[name], name .. " is never the caller's to give")
		end
		helpers.assert_eq({ curl.options.proxy_metrics_available, curl.options.proxy_negotiate_available }, { false, false })
		helpers.assert_eq({ options.curl_executable, options.single_hop_url_bytes, options.owner }, { "stale", 2, Ports.OWNER },
			"the caller's options are not changed")
		helpers.assert_eq(state.deadlines[1].deadline, 1300)
		local answer = Ports.success()
		curl.finish(answer)
		helpers.assert_eq({ #results, results.arguments.n, operation:is_settled() }, { 1, 1, true })
		helpers.assert_true(rawequal(results[1], answer))
		helpers.assert_nil(answer.proxy_selection_receipt)
	end)

	helpers.it("keeps the earlier of its timeout and an absolute deadline", function()
		for _, case in ipairs({ { 1200, 1200 }, { 1400, 1300 } }) do
			for _, method in ipairs({ "start", "admit" }) do
				local _, state = Ports.new()
				state.now = 300
				if method == "admit" then state.admit(nil, { absolute_deadline_ms = case[1] })
				else state.start({ absolute_deadline_ms = case[1] }) end
				helpers.assert_eq(state.deadlines[1].deadline, case[2], method)
				helpers.assert_eq(state.curls[1].options.timeout_ms, case[2] - 300, method)
			end
		end
	end)

	helpers.it("ends in words when its route, clock or environment is unusable", function()
		for name, case in pairs({
			["no route"] = { { route = false, route_error = "proxy-environment-invalid" }, "proxy-environment-invalid" },
			["no route, no reason"] = { { route = false }, "proxy-environment-unavailable" },
			["environment raises"] = { { environment_error = true }, "proxy-environment-unavailable" },
			["route raises"] = { { on_route = function() error("route") end }, "proxy-environment-unavailable" },
			["clock raises"] = { { clock_error = true }, "managed-http-clock-unavailable" },
			["clock answers text"] = { { now = "10" }, "managed-http-clock-unavailable" },
			["clock answers no number"] = { { now = 0 / 0 }, "managed-http-clock-unavailable" },
			["clock is infinite"] = { { now = math.huge }, "managed-http-clock-unavailable" },
			["clock is minus infinite"] = { { now = -math.huge }, "managed-http-clock-unavailable" },
		}) do
			for _, method in ipairs({ "start", "admit" }) do
				local coordinator, state = Ports.new()
				for key, value in pairs(case[1]) do state[key] = value end
				local operation, results = state[method]()
				local label = name .. ", " .. method
				helpers.assert_eq(results[1], { ok = false, status = 0, body = "", error = case[2] }, label)
				helpers.assert_eq({ #results, operation.started, operation:is_settled() }, { 1, false, true }, label)
				helpers.assert_eq({ #state.curls, #state.deadlines }, { 0, 0 }, label)
				helpers.assert_eq(coordinator.shutdown(), true, label .. " leaves no debt")
			end
		end
	end)

	helpers.it("passes the environment it read to the route policy", function()
		local _, state = Ports.new()
		state.start()
		helpers.assert_eq(#state.routes, 1)
		helpers.assert_eq(state.routes[1].url, Ports.URL)
		helpers.assert_true(rawequal(state.routes[1].environment, state.environment))
	end)
end)

helpers.describe("managed HTTP: the proxy lookup", function()
	helpers.it("asks the desktop within the budget, and says how a cancellation counts", function()
		for _, case in ipairs({
			{ owned = false, timeout = 900.4, expected = { 901, 900.4 } },
			{ owned = true, timeout = 60000, expected = { 60000, 60000 } },
			{ owned = true, timeout = 90000, expected = { 90000, 60000 } },
		}) do
			local _, state = Ports.new()
			state.route = { mode = "system", environment_exclusions = { "localhost" } }
			local operation = state.start({ owned_api = case.owned, timeout_ms = case.timeout })
			local lookup = state.proxies[1]
			helpers.assert_eq({ lookup.url, lookup.options.owner, operation.started, #state.curls }, { Ports.URL, Ports.OWNER, true, 0 })
			helpers.assert_eq(lookup.options.timeout_ms, case.expected[1])
			helpers.assert_eq(lookup.options.pac_check_timeout_ms, math.ceil(case.expected[2]))
			helpers.assert_eq({ lookup.options.probe_curl, lookup.options.logical_cancel }, { true, not case.owned })
			helpers.assert_true(rawequal(lookup.options.environment_exclusions, state.route.environment_exclusions))
		end
	end)

	helpers.it("tells the caller how the route was chosen", function()
		for _, case in ipairs({
			{ choices = { FIRST }, answer = { ok = true, backend = "gnome" }, status = "selected", backend = "gnome" },
			{ choices = { FIRST }, answer = { ok = false, backend = "dummy" }, status = "unavailable", backend = "dummy" },
			{ choices = { FIRST }, answer = "text", status = "unavailable" },
			{ choices = { { mode = "direct" } }, answer = { ok = true }, status = "direct" },
			{ choices = { { mode = "direct" }, SECOND }, answer = { ok = true }, status = "selected" },
		}) do
			local state, operation, results = looked_up()
			state.choices = case.choices
			state.proxies[1].finish(case.answer)
			helpers.assert_true(rawequal(state.selections[1], case.answer))
			helpers.assert_true(rawequal(state.curls[1].options.proxy_selection, case.choices[1]))
			state.curls[1].finish(Ports.success())
			helpers.assert_eq(results[1].proxy_selection_receipt, { backend = "gio", failure_provenance = "unavailable",
				proxy_resolution_status = case.status, native_backend = case.backend })
			helpers.assert_eq(operation:is_settled(), true)
		end
	end)

	helpers.it("ends with a lookup receipt when no choice can be read", function()
		local state, operation, results = looked_up()
		state.choices, state.selection_error = nil, "proxy-selection-malformed"
		state.proxies[1].finish({ ok = true })
		helpers.assert_eq(results, { { ok = false, status = 0, body = "", error = "proxy-selection-malformed",
			failure_receipt = { stage = "proxy_resolve", backend = "gio", failure_provenance = "unknown" } },
			arguments = results.arguments })
		helpers.assert_eq({ operation:is_settled(), #state.curls }, { true, 0 })
	end)

	helpers.it("lets the policy judge a lookup that could not start", function()
		local _, state = Ports.new()
		state.route, state.no_lookup = { mode = "system" }, "proxy-helper-missing"
		local operation = state.start()
		helpers.assert_eq(state.selections, { { ok = false, error = "proxy-helper-missing" } })
		helpers.assert_eq({ #state.curls, operation.started }, { 1, true })
	end)

	helpers.it("ends when the policy selects no choice at all", function()
		local state, _, results = looked_up()
		state.choices = {}
		state.proxies[1].finish({ ok = true })
		helpers.assert_eq({ results[1].error, #state.curls }, { "proxy-selection-invalid", 0 })
	end)

	helpers.it("ends when a child retires without an answer", function()
		local state, operation, results = looked_up()
		state.proxies[1].settle()
		helpers.assert_eq({ results[1].error, operation:is_settled(), #state.curls }, { "managed-http-completion-missing", true, 0 })
		state, operation, results = looked_up()
		state.proxies[1].finish({ ok = true })
		state.curls[1].settle()
		helpers.assert_eq({ results[1].error, operation:is_settled() }, { "managed-http-completion-missing", true })
		state, operation, results = looked_up()
		state.proxies[1].finish({ ok = true })
		state.curls[1].finish("text")
		helpers.assert_eq({ results[1].error, operation:is_settled() }, { "managed-http-completion-invalid", true })
	end)
end)

helpers.describe("managed HTTP: what the lookup proves", function()
	helpers.it("expires at once when the lookup itself ran out of time", function()
		local state, _, results = looked_up({ owned_api = false })
		state.proxies[1].options.on_native_terminal({ error = "proxy-lookup-failed" })
		state.proxies[1].options.on_native_terminal("proxy-lookup-timeout")
		helpers.assert_eq({ #results, state.proxies[1].cancels }, { 0, 0 }, "another failure waits for the retirement")
		state.proxies[1].options.on_native_terminal({ error = "proxy-lookup-timeout" })
		helpers.assert_eq({ #results, results[1].error, state.proxies[1].cancels }, { 1, "timeout", 1 })
	end)

	helpers.it("hands curl the executable the lookup proved, as its own copy", function()
		local legacy, exact = { size = 9 }, exact_identity()
		for index, case in ipairs({
			{ { executable = "/usr/bin/curl", executable_observation = "owned-child", executable_identity = legacy, proxy_used = true },
				"/usr/bin/curl", legacy, false, true },
			{ { executable = "/usr/bin/curl", executable_observation = "owned-child", executable_identity_exact = exact, proxy_used = true },
				"/usr/bin/curl", false, exact, true },
			{ { executable = "/usr/bin/curl", executable_observation = "owned-child", executable_identity = legacy, proxy_used = false },
				"/usr/bin/curl", legacy, false, false },
			{ { executable = "/usr/bin/curl", executable_observation = "path", executable_identity = legacy, proxy_used = true }, false, false, false, false },
			{ { executable = "/usr/bin/curl", executable_observation = "path", executable_identity_exact = exact, proxy_used = true }, false, false, false, false },
			{ { executable = "/usr/bin/curl", executable_observation = "owned-child", executable_identity = legacy, executable_identity_exact = exact },
				false, false, false, false },
			{ { executable = "/usr/bin/curl", executable_observation = "owned-child", executable_identity = "text" }, false, false, false, false },
			{ { executable = "/usr/bin/curl", executable_observation = "owned-child", executable_identity = "text", executable_identity_exact = exact },
				false, false, false, false },
			{ { executable = "/usr/bin/curl", executable_observation = "owned-child", executable_identity_exact = { format = "other" } },
				false, false, false, false },
			{ { executable = "/usr/bin/curl", executable_observation = "owned-child" }, false, false, false, false },
			{ { executable = 7, executable_observation = "owned-child", executable_identity = legacy }, false, false, false, false },
			{ { executable = 7, executable_observation = "owned-child", executable_identity_exact = exact }, false, false, false, false },
			{ "text", false, false, false, false },
		}) do
			local state = looked_up()
			state.proxies[1].finish({ ok = true, curl_capabilities = case[1] })
			local options = state.curls[1].options
			helpers.assert_eq({ options.curl_executable or false, options.curl_executable_identity or false,
				options.curl_executable_identity_exact or false, options.proxy_metrics_available },
				{ case[2], case[3], case[4], case[5] }, "case " .. index)
			helpers.assert_true(not rawequal(options.curl_executable_identity, legacy) and not rawequal(options.curl_executable_identity_exact, exact))
		end
	end)

	helpers.it("lets curl negotiate only when the lookup says it can", function()
		for index, case in ipairs({ { { proxy_negotiate = true }, true }, { { proxy_negotiate = "yes" }, false }, { {}, false }, { "text", false } }) do
			local state = looked_up()
			state.proxies[1].finish({ ok = true, curl_capabilities = case[1] })
			helpers.assert_eq(state.curls[1].options.proxy_negotiate_available, case[2], "case " .. index)
		end
	end)
end)

--- Fails the first of two choices.
--- @param options table|nil
--- @param result table|nil
--- @param prepare function|nil Called with the state before the failure.
--- @param overrides table|nil
--- @return table state
--- @return table results
--- @return table result
local function first_failed(options, result, prepare, overrides)
	local state, _, results = looked_up(options, overrides)
	state.choices, state.retry = { FIRST, SECOND }, true
	state.proxies[1].finish({ ok = true })
	if prepare then prepare(state) end
	result = result or Ports.failure({ proxy_used = true })
	state.curls[1].finish(result)
	return state, results, result
end

helpers.describe("managed HTTP: the ordered choices", function()
	helpers.it("tries the next choice with what is left of the budget", function()
		local state, results, failed = first_failed(nil, nil, function(state) state.now = 400 end)
		helpers.assert_eq({ #state.curls, #results, state.curls[2].options.timeout_ms }, { 2, 0, 600 })
		helpers.assert_true(rawequal(state.curls[2].options.proxy_selection, SECOND))
		helpers.assert_true(rawequal(state.retries[1].receipt, failed.failure_receipt))
		helpers.assert_eq(state.retries[1].context, { selection_mode = "proxy", delivered_bytes = 0, proxy_used = true })
		state.curls[2].finish(Ports.failure())
		helpers.assert_eq({ #state.curls, #results }, { 2, 1 }, "the last choice is the end")
	end)

	helpers.it("tells the policy the bytes delivered and whether a proxy answered", function()
		local state = first_failed(nil, Ports.failure({ proxy_used = "yes" }), function(state)
			state.curls[1].chunk("12345"); state.curls[1].chunk("678")
		end)
		helpers.assert_eq(state.retries[1].context, { selection_mode = "proxy", delivered_bytes = 8, proxy_used = false })
	end)

	helpers.it("ends at the first choice when the policy, the answer or the file forbids another", function()
		local admitted = 0
		for index, case in ipairs({
			{ prepare = function(state) state.retry = false end, asked = 1 },
			{ prepare = function(state) state.retry = "yes" end, asked = 1 },
			{ result = Ports.success(), asked = 0 },
			{ options = { output_path = "/file" }, asked = 0 },
			{ options = { output_target = {} }, asked = 0 },
			{ options = { output_path = "/file", proxy_retry_admit = function() return false end }, asked = 0 },
			{ options = { output_path = "/file", proxy_retry_admit = function() return "yes" end }, asked = 0 },
			{ options = { output_path = "/file", proxy_retry_admit = function() error("file") end }, asked = 0 },
			{ options = { output_target = {}, proxy_retry_admit = function() admitted = admitted + 1; return true end }, asked = 0 },
		}) do
			local state = first_failed(case.options, case.result, case.prepare)
			helpers.assert_eq({ #state.curls, #state.retries }, { 1, case.asked }, "case " .. index)
		end
		helpers.assert_eq(admitted, 0, "an owned output never asks the pathname admission")
	end)

	helpers.it("asks a pathname's owner before another choice writes it, and no one else", function()
		local asked = 0
		local function admit() asked = asked + 1; return true end
		helpers.assert_eq(#first_failed({ output_path = "/file", proxy_retry_admit = admit }).curls, 2)
		helpers.assert_eq(asked, 1)
		helpers.assert_eq(#first_failed({ proxy_retry_admit = admit }).curls, 2)
		helpers.assert_eq(asked, 1, "a page needs no admission")
	end)
end)

helpers.describe("managed HTTP: another choice for an owned output", function()
	helpers.it("moves an owned output on by its lease, from the exact attempt that failed", function()
		local first, moved, asked = {}, {}, {}
		local output = { next = function(target, producer, result, disposition, current)
			asked[#asked + 1] = { target = target, producer = producer, result = result, disposition = disposition, current = current() }
			return moved
		end }
		local state, _, failed = first_failed({ output_target = first }, nil, nil, { output = output })
		helpers.assert_eq({ #state.curls, #asked, asked[1].disposition, asked[1].current }, { 2, 1, "relay", true })
		helpers.assert_true(rawequal(asked[1].target, first) and rawequal(asked[1].producer, state.curls[1].child)
			and rawequal(asked[1].result, failed))
		helpers.assert_true(rawequal(state.curls[2].options.output_target, moved))
	end)

	helpers.it("gives the first failure back when the output cannot move on", function()
		for index, move in ipairs({ function() error("lease") end, function() return nil end, function() return "text" end }) do
			local state, results, failed = first_failed({ output_target = {} }, nil, nil, { output = { next = move } })
			helpers.assert_eq({ #state.curls, #results }, { 1, 1 }, "case " .. index)
			helpers.assert_true(rawequal(results[1], failed))
			helpers.assert_eq(failed.proxy_selection_receipt.proxy_resolution_status, "selected")
		end
	end)
end)

helpers.describe("managed HTTP: a producer it cannot trust", function()
	local function nothing() end

	helpers.it("keeps owning a producer that raised or answered no child, and starts nothing after it", function()
		for index, case in ipairs({
			{ "curl", function() error("spawn") end }, { "curl", function() return nil end },
			{ "curl", function() return { on_settled = nothing, request_cancel = nothing } end },
			{ "curl", function() return { is_settled = nothing, request_cancel = nothing } end },
			{ "curl", function() return { is_settled = nothing, on_settled = nothing } end },
			{ "deadline", function() error("timer") end }, { "deadline", function() return nil end },
			{ "deadline", function() return { on_settled = nothing, cancel = nothing } end },
			{ "deadline", function() return { is_settled = nothing, cancel = nothing } end },
			{ "deadline", function() return { is_settled = nothing, on_settled = nothing } end },
			{ "proxy", function() error("spawn") end }, { "proxy", function() return "text" end },
			{ "proxy", function() return { on_settled = nothing, cancel = nothing } end },
			{ "proxy", function() return { is_settled = nothing, cancel = nothing } end },
			{ "proxy", function() return { is_settled = nothing, on_settled = nothing } end },
		}) do
			local kind, producer = case[1], case[2]
			local coordinator, state = Ports.new({ [kind] = kind == "proxy" and { lookup_owned = producer } or producer })
			if kind == "proxy" then state.route = { mode = "system" } end
			local operation, results = state.start({ owned_api = false })
			local label = "case " .. index
			helpers.assert_eq({ #state.reports, #results, operation:is_settled() }, { 1, 0, false }, label)
			helpers.assert_eq({ operation:cancel(), operation:request_cancel() }, { false, false }, label)
			local successor, refused = state.start({ owned_api = false })
			helpers.assert_eq({ successor.started, refused[1].error }, { false, "previous request cancellation failed" }, label)
			helpers.assert_eq(coordinator.shutdown(), false, label .. " is still owed")
		end
	end)

	helpers.it("reports a child that refuses its observer, and still cancels it", function()
		for _, kind in ipairs({ "curl", "proxy" }) do
			for _, fault in ipairs({ "refuse_observer", "observer_error" }) do
				local coordinator, state = Ports.new()
				if kind == "proxy" then state.route = { mode = "system" } end
				state["on_" .. kind] = function(item) item[fault] = true end
				local operation = state.start()
				local item = (kind == "curl" and state.curls or state.proxies)[1]
				helpers.assert_eq({ #state.reports, operation:is_settled(), item.cancels }, { 1, false, 0 }, kind .. " " .. fault)
				helpers.assert_eq({ operation:request_cancel(), item.cancels }, { true, 1 })
				item.settled = true
				helpers.assert_eq(coordinator.shutdown(), true, "a later cancellation observes the retirement")
			end
		end
	end)

	helpers.it("asks a deadline that refuses its observer to close, and starts no child", function()
		for _, fault in ipairs({ "refuse_observer", "observer_error" }) do
			local _, state = Ports.new()
			state.on_deadline = function(item) item[fault] = true end
			local operation = state.start()
			helpers.assert_eq({ #state.reports, state.deadlines[1].cancels, #state.curls, operation:is_settled() }, { 1, 1, 0, false }, fault)
		end
	end)

	helpers.it("ends in words when the deadline is not armed", function()
		for _, owned in ipairs({ true, false }) do
			for _, method in ipairs({ "start", "admit" }) do
				local coordinator, state = Ports.new()
				state.on_deadline = function(item) item.child.started = false end
				local operation, results = state[method]({}, { owned_api = owned })
				if method == "start" then
					coordinator, state = Ports.new()
					state.on_deadline = function(item) item.child.started = false end
					operation, results = state.start({ owned_api = owned })
				end
				helpers.assert_eq({ #results, results[1].error }, { 1, "managed-http-deadline-unavailable" }, method)
				helpers.assert_eq({ operation.started, operation:is_settled(), #state.curls }, { false, true, 0 }, method)
				helpers.assert_eq(coordinator.is_active(Ports.OWNER), false)
			end
		end
	end)
end)

return helpers
