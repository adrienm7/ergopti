--- tests/support/core/managed_http_coordinator_ports.lua

--- ==============================================================================
--- MODULE: Managed HTTP Coordinator Ports
--- DESCRIPTION:
--- Scripted native ports for the shipped managed HTTP coordinator: every child,
--- timer, clock reading and policy answer is decided by the test, one event at a
--- time. A child delivers its result and its physical retirement separately, as
--- the curl and GIO children do.
--- ==============================================================================

local M = {}
local Managed = require("core.network.engine.managed_http")
local Resume = require("core.network.engine.managed_http_resume")
local Retry = require("core.network.engine.download_retry")

M.URL = "http://host.invalid/start"
M.OWNER = "coordinator-ports"

--- Runs a one-time hook of the state.
--- @param state table
--- @param name string
--- @param ... any Passed to the hook.
local function hook(state, name, ...)
	local callback = state[name]
	if callback then state[name] = nil; callback(...) end
end

--- Tells the state's on_event which port is being called, before it answers.
--- @param state table
--- @param name string
local function event(state, name)
	if not state.on_event then return end
	state.events = (state.events or 0) + 1
	state.on_event(name, state.events)
end

--- Builds the retirement half every scripted child shares.
--- @param state table
--- @param kind string "proxy", "curl" or "deadline".
--- @return table item Test-side controls.
--- @return table child The operation handed to the coordinator.
local function new_child(state, kind)
	local item = { kind = kind, settled = false, cancels = 0, listeners = {} }
	-- The lookup child's methods are closures; the others are called with self.
	local function receiver(self)
		if kind == "proxy" then assert(self == nil, "a lookup child takes no receiver")
		else assert(rawequal(self, item.child), "a " .. kind .. " child is called with itself") end
	end
	local function is_settled(self)
		receiver(self)
		event(state, kind .. " probe")
		hook(item, "on_probe")
		if item.probe_error then error("probe") end
		return item.settled
	end
	local function cancel(self)
		receiver(self)
		item.cancels = item.cancels + 1
		event(state, kind .. " cancel")
		hook(item, "on_cancel")
		if item.cancel_error then error("cancel") end
		if item.refuse or state["refuse_" .. kind] then return false, item.refusal end
		if kind == "deadline" and not state.hold_deadlines then item.settle() end
		return true
	end
	local function on_settled(self, listener)
		if kind == "proxy" then listener = self else receiver(self) end
		if item.observer_error then error("observer") end
		if item.refuse_observer or state["refuse_observer_" .. kind] then return false end
		assert(type(listener) == "function")
		if item.settled then listener() else item.listeners[#item.listeners + 1] = listener end
		return true
	end
	--- Acknowledges the physical retirement.
	function item.settle()
		if item.settled then return end
		item.settled = true
		for _, listener in ipairs(item.listeners) do listener() end
	end
	item.child = { started = true, is_settled = is_settled, on_settled = on_settled }
	item.child[kind == "curl" and "request_cancel" or "cancel"] = cancel
	return item, item.child
end

--- The route policy, answering what the state says.
--- @param state table
--- @return table policy
local function policy_port(state)
	return {
		route = function(url, environment)
			state.routes[#state.routes + 1] = { url = url, environment = environment }
			event(state, "route")
			hook(state, "on_route")
			return state.route, state.route_error
		end,
		selection = function(result)
			event(state, "selection")
			state.selections[#state.selections + 1] = result
			return state.choices, state.selection_error
		end,
		can_retry = function(receipt, context)
			event(state, "retry")
			state.retries[#state.retries + 1] = { receipt = receipt, context = context }
			return state.retry
		end,
	}
end

--- The desktop's proxy lookup.
--- @param state table
--- @return table proxy
local function proxy_port(state)
	return { lookup_owned = function(url, options, done)
		if state.no_lookup then return nil, state.no_lookup end
		local item, child = new_child(state, "proxy")
		item.url, item.options, item.done = url, options, done
		--- Delivers the lookup's answer, then its retirement.
		function item.finish(result) done(result); item.settle() end
		state.proxies[#state.proxies + 1] = item
		event(state, "proxy")
		hook(state, "on_proxy", item)
		return child
	end }
end

--- The curl dispatch.
--- @param state table
--- @return function curl
local function curl_port(state)
	return function(url, headers, body, options, chunk, done)
		local item, child = new_child(state, "curl")
		item.url, item.headers, item.body = url, headers, body
		item.options, item.chunk, item.done, item.logical = options, chunk, done, options.on_native_terminal
		--- Delivers the transfer's result, then its retirement.
		function item.finish(result) done(result); item.settle() end
		state.curls[#state.curls + 1] = item
		event(state, "curl")
		hook(state, "on_curl", item)
		return child
	end
end

--- Adds the state's two ways to start a request.
--- @param coordinator table
--- @param state table
local function add_requests(coordinator, state)
	--- Starts one request and records what its caller is told.
	--- @param options table|nil Merged over an owned, buffered GET.
	--- @param more table|nil { url, headers, body, chunk, done, admission }
	--- @return table operation
	--- @return table results Each completion's result, in order.
	--- @return table options The options handed over.
	function state.start(options, more)
		more = more or {}
		local results = {}
		local request = { owner = M.OWNER, timeout_ms = 1000, owned_api = true, buffered = true, method = "GET" }
		for name, value in pairs(options or {}) do request[name] = value end
		local operation = coordinator.start(more.url or M.URL, more.headers or {}, more.body, request, more.chunk,
			more.done or function(...)
				results[#results + 1] = (...)
				results.arguments = { n = select("#", ...), ... }
			end, more.admission)
		return operation, results, request
	end

	--- Admits a request through the owned preparation path.
	--- @param admission table|nil { prepare, authorized } over a plain preparation.
	--- @param options table|nil
	--- @param more table|nil
	--- @return table operation
	--- @return table results
	function state.admit(admission, options, more)
		admission, more = admission or {}, more or {}
		local request
		admission.prepare = admission.prepare or function() return request end
		more.admission = admission
		request = { owner = M.OWNER, timeout_ms = 1000, owned_api = true, buffered = true, method = "GET" }
		for name, value in pairs(options or {}) do request[name] = value end
		return state.start(options, more)
	end
end

--- Builds a coordinator over scripted ports.
--- @param overrides table|nil Dependencies to replace or add.
--- @return table coordinator
--- @return table state
function M.new(overrides)
	-- state.event tells on_event of a port the test itself provides.
	local state = { event = event, now = 0, clocks = 0, route = { mode = "direct" }, choices = { { mode = "direct" } },
		environment = {}, routes = {}, selections = {}, retries = {}, retry = false,
		proxies = {}, curls = {}, deadlines = {}, reports = {} }
	local dependencies = {
		policy = policy_port(state),
		proxy = proxy_port(state),
		curl = curl_port(state),
		deadline = function(deadline, expired)
			local item, child = new_child(state, "deadline")
			item.deadline, item.expire = deadline, expired
			state.deadlines[#state.deadlines + 1] = item
			event(state, "deadline")
			hook(state, "on_deadline", item)
			return child
		end,
		clock = function()
			state.clocks = state.clocks + 1
			event(state, "clock")
			hook(state, "on_clock")
			if state.clock_error then error("clock") end
			return state.now
		end,
		environment = function()
			event(state, "environment")
			hook(state, "on_environment")
			if state.environment_error then error("environment") end
			return state.environment
		end,
		report = function(message)
			assert(type(message) == "string" and message ~= "", "a report says what happened")
			state.reports[#state.reports + 1] = message
		end,
	}
	for name, value in pairs(overrides or {}) do dependencies[name] = value end
	state.dependencies = dependencies
	local coordinator = assert(Managed.new(dependencies))

	add_requests(coordinator, state)
	return coordinator, state
end

--- A redirect policy whose decisions are the test's: decide(input) answers each
--- hop, and every input is recorded.
--- @param decide function|nil Terminal for every hop when absent.
--- @return function loader The coordinator's redirect port.
--- @return table seen Inputs of each decision, in order; its state hears the events.
function M.redirects(decide)
	local seen = {}
	local function told(name) if seen.state then event(seen.state, name) end end
	local policy = { max_native_receipt_bytes = 11, max_url_bytes = 22 }
	function policy.address(url)
		told("address")
		return { key = "key:" .. url, scheme = url:match("^%a+") }
	end
	function policy.transition(input)
		told("transition")
		local visited = {}
		for key, seen_before in pairs(input.visited) do
			if seen_before then visited[#visited + 1] = key end
		end
		table.sort(visited)
		seen[#seen + 1] = { url = input.current_url, headers = input.headers, result = input.result,
			https_floor = input.https_floor, hops = input.hops, visited = visited }
		return decide and decide(input) or { action = "terminal" }
	end
	return function() told("redirect"); return policy end, seen
end

--- A decision that follows to a URL.
--- @param input table The policy's input.
--- @param url string
--- @return table decision
function M.follow(input, url)
	return { action = "follow", url = url, headers = { Hop = tostring(input.hops + 1) }, key = "key:" .. url, hops = input.hops + 1 }
end

--- The shipped resumption over scripted waits and an output of known bytes.
--- @return table resume The coordinator's resume port.
--- @return table seen { waits, base, bytes } Waits are elapsed by the test.
function M.resumption()
	local seen = { waits = {}, base = 0, bytes = 0 }
	return Resume.new({
		policy = function()
			return assert(Retry.admit({ schema_version = 1, max_failures_without_progress = 5, max_attempts = 9,
				first_delay_ms = 100, max_delay_ms = 100, idle_timeout_ms = 5000, http_statuses = { 503 }, refused_reasons = { "file" } }))
		end,
		output = { base = function() return seen.base end, bytes = function() return seen.bytes end },
		warn = function() end,
		pause = function(delay_ms, elapsed)
			local item, child = new_child({ hold_deadlines = true }, "deadline")
			item.delay_ms = delay_ms
			--- Ends the wait as the native timer does.
			function item.elapse() elapsed(); item.settle() end
			seen.waits[#seen.waits + 1] = item
			if seen.state then event(seen.state, "wait") end
			return child
		end,
	}), seen
end

--- A transfer whose stream broke after its answer began.
--- @return table result
function M.broken() return M.failure({ status = 200, failure_receipt = { curl_exit = 56 } }) end

--- A successful answer.
--- @param body string|nil
--- @return table result
function M.success(body) return { ok = true, status = 200, body = body or "body" } end

--- A failed transfer.
--- @param fields table|nil Merged over a refused connection.
--- @return table result
function M.failure(fields)
	local result = { ok = false, status = 0, body = "", error = "curl failed", failure_receipt = { curl_exit = 7 } }
	for name, value in pairs(fields or {}) do result[name] = value end
	return result
end

return M
