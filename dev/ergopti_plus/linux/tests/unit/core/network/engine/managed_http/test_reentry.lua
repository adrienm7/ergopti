--- tests/unit/core/network/engine/managed_http/test_reentry.lua

--- ==============================================================================
--- MODULE: Managed HTTP Interruption at Every Port Call
--- DESCRIPTION:
--- Any port the coordinator calls can cancel the request, stop the client,
--- withdraw its source or let its deadline pass before it answers. Each flow is
--- replayed once per port call with the interruption at that call, and the same
--- promises must hold wherever it falls: no completion after a cancellation, one
--- timeout after the deadline, no transfer started afterwards, nothing owed.
--- ==============================================================================

local helpers = require("tests.helpers")
local Ports = require("tests.support.core.managed_http_coordinator_ports")

local NEXT = "https://next.invalid/file"
-- The very end of the first budget: the last instant that is already too late.
local LATE = 1000

-- Ports that read or change something outside: none may be called for a request
-- that is already over. The route, redirect and retry rules only compute, over
-- an environment that is only read.
local ASKS = { prepare = true, ["prepare headers"] = true, redirect = true, address = true,
	["next output"] = true, ["complete output"] = true, deadline = true }

--- A transfer another hop follows.
local function moved() return Ports.failure({ status = 302 }) end
--- A transfer another choice of route relays.
local function unrelayed() return Ports.failure({ proxy_used = true }) end

--- Each flow: the coordinator's extra ports, the request, and curl's answers.
local FLOWS = {
	{ name = "a direct page", answers = { Ports.success } },
	{ name = "a relayed page", system = true, answers = { unrelayed, Ports.success } },
	{ name = "a prepared page", admitted = true, prepared = true, answers = { Ports.success } },
	{ name = "an admitted, relayed page", admitted = true, system = true, answers = { unrelayed, Ports.success } },
	{ name = "a redirected page", redirect = true, options = { follow_redirects = true }, answers = { moved, Ports.success } },
	{ name = "an admitted, redirected page", admitted = true, redirect = true, options = { follow_redirects = true },
		answers = { moved, Ports.success } },
	{ name = "an interrupted archive", admitted = true, redirect = true, output = true, resume = true, system = true,
		options = { buffered = false, archive_redirects = true, max_download_bytes = 100 },
		answers = { moved, unrelayed, Ports.broken, moved, Ports.success } },
}

--- Builds the coordinator a flow runs on; every port it adds tells its calls.
--- @param flow table
--- @return table coordinator
--- @return table state
--- @return table waits The waits between two attempts, when the flow has some.
local function build(flow)
	local overrides, state = {}, nil
	local hops, resumed = {}, { waits = {} }
	if flow.redirect then
		overrides.redirect, hops = Ports.redirects(function(input)
			return input.result.status == 302 and Ports.follow(input, NEXT) or { action = "terminal" }
		end)
	end
	if flow.resume then
		overrides.resume, resumed = Ports.resumption()
		resumed.bytes = 30
	end
	if flow.output then
		overrides.output = {
			next = function() state.moved = (state.moved or 0) + 1; state.event(state, "next output"); return {} end,
			complete = function() state.event(state, "complete output"); return {} end,
		}
	end
	if flow.prepared then
		overrides.prepare_headers = function(token) state.event(state, "prepare headers"); return token end
	end
	local coordinator
	coordinator, state = Ports.new(overrides)
	hops.state, resumed.state = state, state
	if flow.system then
		state.route, state.choices, state.retry = { mode = "system" }, { { mode = "proxy" }, { mode = "direct" } }, true
	end
	return coordinator, state, resumed.waits
end

--- The request of a flow, and how its caller hands it over.
--- @param flow table
--- @param run table
--- @param options table|nil Request options over the flow's.
--- @return table request
--- @return table more { done, admission }
local function request_of(flow, run, options)
	local request = { owner = Ports.OWNER, timeout_ms = 1000, owned_api = true, buffered = true, method = "GET" }
	for _, fields in ipairs({ flow.options or {}, options or {} }) do
		for name, value in pairs(fields) do request[name] = value end
	end
	if flow.output then request.output_target = {} end
	if flow.prepared then request.prepared_headers = {} end
	local state = run.state
	return request, {
		done = function(result) run.results[#run.results + 1] = result end,
		admission = flow.admitted and {
			prepare = function() state.event(state, "prepare"); return request, nil, {} end,
			authorized = function()
				run.authorizations = run.authorizations + 1
				run.answer = true
				state.event(state, "authorized")
				if run.answer == "raise" then error("source") end
				return run.answer
			end,
		} or nil,
	}
end

--- Ends every running child once, as one turn of the native loop would.
--- @param flow table
--- @param run table
local function turn(flow, run)
	local state = run.state
	if state.now >= LATE and not run.timer_is_late and state.deadlines[1] and not state.deadlines[1].settled then state.deadlines[1].expire() end
	for _, item in ipairs(state.proxies) do if not item.settled then item.finish({ ok = true }) end end
	for index, item in ipairs(state.curls) do
		if not item.settled then
			local result = (flow.answers[index] or Ports.success)()
			item.logical(result)
			item.finish(result)
		end
	end
	for _, item in ipairs(run.waits) do if not item.settled then item.elapse() end end
end

--- Starts a flow and runs it to its end, interrupting it at one port call.
--- @param flow table
--- @param at number|nil The port call to interrupt; none for a whole run.
--- @param interrupt function|nil Called with the run at that call.
--- @param options table|nil Request options over the flow's.
--- @return table run { state, coordinator, operation, results, started, total, hit, calls }
local function play(flow, at, interrupt, options)
	local run = { calls = 0, authorizations = 0, results = {}, ports = {}, asked = {} }
	run.coordinator, run.state, run.waits = build(flow)
	--- Every transfer, lookup and wait started so far, and every move of the output.
	local function started() return #run.state.proxies + #run.state.curls + #run.waits + (run.state.moved or 0) end
	run.state.on_event = function(name, index)
		run.calls, run.ports[index] = index, name
		if run.hit and ASKS[name] then run.asked[name] = true end
		if index ~= at then return end
		-- A child under construction is already counted.
		run.hit, run.started = name, started()
		interrupt(run)
	end
	--- Cancels as the adapter does: by owner while the operation is not yet returned.
	function run.cancel()
		if run.operation then run.operation:cancel() else run.coordinator.cancel(Ports.OWNER) end
	end
	run.operation = run.state.start(request_of(flow, run, options))
	for _ = 1, 40 do
		if run.operation:is_settled() and run.coordinator.is_active(Ports.OWNER) == false then break end
		turn(flow, run)
	end
	run.total = started()
	return run
end

--- Replays a flow with an interruption at every port call of a whole run.
--- @param flow table
--- @param interrupt function
--- @param check function Called with the run and a label.
--- @param port string|nil The only port to interrupt; every one when absent.
--- @param options table|nil
local function sweep(flow, interrupt, check, port, options)
	local whole = play(flow, nil, nil, options)
	helpers.assert_eq({ #whole.results, whole.results[1].ok, whole.operation:is_settled(), #whole.state.curls },
		{ 1, true, true, #flow.answers }, flow.name .. " succeeds when nothing interrupts it")
	local interrupted = 0
	for at = 1, whole.calls do
		if not port or whole.ports[at] == port then
			interrupted = interrupted + 1
			local run = play(flow, at, interrupt, options)
			check(run, string.format("%s, call %d (%s)", flow.name, at, tostring(run.hit)))
		end
	end
	helpers.assert_true(interrupted > 0, flow.name .. " was interrupted")
end

--- Checks a request that must have ended without a word.
--- @param run table
--- @param label string
local function silent(run, label)
	helpers.assert_eq({ #run.results, run.operation:is_settled() }, { 0, true }, label)
	helpers.assert_eq(run.operation:settled_result().error, "cancelled", label)
	helpers.assert_eq(run.total, run.started, label .. " starts nothing afterwards")
	helpers.assert_eq(run.asked, {}, label .. " asks nothing afterwards")
	helpers.assert_eq({ run.coordinator.is_active(Ports.OWNER), run.coordinator.shutdown() }, { false, true }, label .. " leaves nothing owed")
	helpers.assert_eq(#run.state.reports, 0, label)
end

helpers.describe("managed HTTP: interrupted at every port call", function()
	for _, flow in ipairs(FLOWS) do
		helpers.it("a stopped client tells nothing: " .. flow.name, function()
			sweep(flow, function(run) run.coordinator.shutdown() end, silent)
		end)

		helpers.it("a cancellation tells nothing: " .. flow.name, function()
			sweep(flow, function(run)
				-- Before a request holds its owner's name, that name cancels nothing.
				run.named = run.operation ~= nil or #run.state.deadlines > 0
				run.cancel()
			end, function(run, label)
				if run.named then silent(run, label)
				else helpers.assert_true(#run.results <= 1 and run.operation:is_settled(), label) end
			end)
		end)

		helpers.it("a passed deadline is one timeout: " .. flow.name, function()
			sweep(flow, function(run) run.state.now = LATE end, function(run, label)
				-- The budget begins with the first reading of the clock.
				local deadline = run.state.deadlines[1]
				if deadline and deadline.deadline > LATE then return end
				helpers.assert_eq({ #run.results, run.results[1].ok, run.results[1].error, run.operation:is_settled() },
					{ 1, false, "timeout", true }, label)
				helpers.assert_eq(run.total, run.started, label .. " starts nothing afterwards")
				helpers.assert_eq(run.operation:settled_result().error, "timeout", label)
				helpers.assert_eq({ run.coordinator.shutdown(), #run.state.reports }, { true, 0 }, label)
				-- The clock is read again once the preparation and the policy are there.
				run.asked.prepare, run.asked.redirect = nil, nil
				helpers.assert_eq(run.asked, {}, label .. " asks nothing afterwards")
			end)
		end)

		helpers.it("the last millisecond is still in time: " .. flow.name, function()
			-- A wait before another attempt needs more than one millisecond.
			if flow.resume then return end
			sweep(flow, function(run) run.state.now = LATE - 1 end, function(run, label)
				helpers.assert_eq({ #run.results, run.results[1].ok, run.operation:is_settled() }, { 1, true, true }, label)
			end)
		end)

		helpers.it("a passed deadline is told by the clock when its timer is late: " .. flow.name, function()
			sweep(flow, function(run) run.state.now, run.timer_is_late = LATE, true end, function(run, label)
				local deadline = run.state.deadlines[1]
				if deadline and deadline.deadline > LATE then return end
				helpers.assert_eq({ #run.results, run.results[1].error, run.operation:is_settled(), run.total }, { 1, "timeout", true, run.started }, label)
			end)
		end)

		for name, answer in pairs(flow.admitted and { ["says no"] = false, ["answers no boolean"] = "yes", ["raises"] = "raise" } or {}) do
			helpers.it("a source that " .. name .. " ends it for good: " .. flow.name, function()
				sweep(flow, function(run) run.answer, run.refused_at = answer, run.authorizations end, function(run, label)
					silent(run, label)
					helpers.assert_eq(run.authorizations, run.refused_at, label .. " never asks the source again")
				end, "authorized")
			end)
		end

		if not flow.admitted then
			helpers.it("a newer boolean request leaves both told at most once: " .. flow.name, function()
				sweep(flow, function(run)
					run.newer, run.newer_results = run.state.start({ owned_api = false })
				end, function(run, label)
					helpers.assert_eq({ run.operation:is_settled(), run.newer:is_settled(), run.coordinator.shutdown() }, { true, true, true }, label)
					helpers.assert_true(#run.results <= 1 and #run.newer_results <= 1, label)
					helpers.assert_true(#run.results + #run.newer_results >= 1, label .. " one of them is answered")
				end, nil, { owned_api = false })
			end)
		end
	end
end)

return helpers
