--- tests/unit/core/network/engine/managed_http/test_overlaps.lua

--- ==============================================================================
--- MODULE: Managed HTTP Overlapping Events
--- DESCRIPTION:
--- Two things at once: a source withdrawn while its transfer refuses to stop, a
--- cancellation inside a cleanup, a deadline over a producer of unknown state, a
--- timer that fires before the clock says so. Each native debt is asked for once
--- and by its own owner only.
--- ==============================================================================

local helpers = require("tests.helpers")
local Ports = require("tests.support.core.managed_http_coordinator_ports")

helpers.describe("managed HTTP: a source that is withdrawn", function()
	helpers.it("stays withdrawn when the transfer refuses to stop and the source changes its mind", function()
		local _, state = Ports.new()
		local allowed, asked, bytes = true, 0, {}
		local operation, results = state.admit({ authorized = function() asked = asked + 1; return allowed end },
			{ owned_api = false, buffered = false }, { chunk = function(piece) bytes[#bytes + 1] = piece end })
		local curl = state.curls[1]
		curl.refuse = true
		curl.chunk("before")
		allowed = false
		curl.chunk("refused")
		allowed = true
		local asked_when_refused = asked
		curl.chunk("after")
		curl.finish(Ports.success())
		helpers.assert_eq({ bytes, asked, #results, operation:is_settled() }, { { "before" }, asked_when_refused, 0, true })
	end)

	helpers.it("is withdrawn by a no at the transfer's end, even when it says yes at the retirement", function()
		local _, state = Ports.new()
		local allowed = true
		local operation, results = state.admit({ authorized = function() return allowed end })
		allowed = false
		state.curls[1].done(Ports.success())
		allowed = true
		state.curls[1].settle()
		helpers.assert_eq({ #results, operation:is_settled(), state.curls[1].cancels }, { 0, true, 1 })
	end)

	helpers.it("is not asked again from inside its own answer", function()
		local _, state = Ports.new()
		local depth, deepest, bytes, nested = 0, 0, {}, false
		local operation, results = state.admit({ authorized = function()
			depth = depth + 1
			deepest = math.max(deepest, depth)
			if nested and depth < 3 then state.curls[1].chunk("nested") end
			depth = depth - 1
			return true
		end }, { buffered = false }, { chunk = function(piece) bytes[#bytes + 1] = piece end })
		nested = true
		state.curls[1].chunk("outer")
		state.curls[1].finish(Ports.success())
		helpers.assert_eq({ deepest, bytes, #results, operation:is_settled() }, { 1, {}, 0, true })
	end)

	helpers.it("settles nothing while the source is still answering", function()
		--- Finishes an admitted request that is cancelled at its nth port call.
		local function run(at)
			local _, state = Ports.new()
			local calls, during, last, hit = 0, nil, nil, nil
			local operation
			operation = state.admit({ authorized = function() state.event(state, "authorized"); return true end })
			state.on_event = function(name)
				calls, last = calls + 1, name
				if calls == at then operation:cancel(); during, hit = operation:is_settled(), name end
			end
			state.curls[1].finish(Ports.success())
			return { calls = calls, during = during, last = last, hit = hit, settled = operation:is_settled() }
		end
		local whole = run()
		helpers.assert_eq({ whole.settled, whole.last }, { true, "clock" })
		local authorizations = 0
		for at = 1, whole.calls do
			local interrupted = run(at)
			-- The last reading of the clock belongs to the last question.
			if interrupted.hit == "authorized" or at == whole.calls then
				authorizations = authorizations + 1
				helpers.assert_eq({ interrupted.during, interrupted.settled }, { false, true }, "call " .. at)
			end
		end
		helpers.assert_true(authorizations > 1)
	end)
end)

helpers.describe("managed HTTP: a source curl asks about itself", function()
	helpers.it("answers curl's own question for as long as the request may go on", function()
		local _, state = Ports.new()
		local allowed = true
		local operation, results = state.admit({ authorized = function() return allowed end })
		local may_go_on = state.curls[1].options.authorized
		helpers.assert_eq(may_go_on(), true)
		state.now = 999
		helpers.assert_eq(may_go_on(), true)
		state.now = 1000
		helpers.assert_eq({ may_go_on(), state.curls[1].cancels }, { false, 1 }, "the budget is over")
		state.now = 0
		helpers.assert_eq(may_go_on(), false, "an expired request stays expired")
		state.curls[1].settle()
		helpers.assert_eq({ #results, results[1].error, operation:is_settled(), may_go_on() }, { 1, "timeout", true, false })

		_, state = Ports.new()
		operation = state.admit({ authorized = function() return allowed end })
		may_go_on = state.curls[1].options.authorized
		operation:cancel()
		helpers.assert_eq(may_go_on(), false)
		_, state = Ports.new()
		state.admit({ authorized = function() return allowed end })
		allowed = false
		helpers.assert_eq({ state.curls[1].options.authorized(), state.curls[1].cancels }, { false, 1 })
	end)

	helpers.it("says no when the request ends while the clock is read for the answer", function()
		for _, ending in ipairs({ "cancel", "expire" }) do
			local _, state = Ports.new()
			local operation = state.admit({ authorized = function() return true end })
			state.on_clock = function()
				if ending == "cancel" then operation:cancel() else state.deadlines[1].expire() end
			end
			helpers.assert_eq(state.curls[1].options.authorized(), false, ending)
		end
	end)
end)

helpers.describe("managed HTTP: cleanups that overlap", function()
	helpers.it("never settles a producer of unknown state when its deadline comes", function()
		local coordinator, state = Ports.new({ curl = function() error("spawn") end })
		local operation, results = state.start()
		state.now = 1000
		state.deadlines[1].expire()
		helpers.assert_eq({ operation:is_settled(), #results, coordinator.shutdown() }, { false, 0, false })
	end)

	helpers.it("is over for its caller while only its timer is still owed", function()
		local coordinator, state = Ports.new()
		state.hold_deadlines = true
		state.on_deadline = function(item) item.child.started = false end
		local operation = state.start()
		helpers.assert_eq({ coordinator.is_active(Ports.OWNER), operation:is_settled() }, { false, false }, "a timer that never started")

		coordinator, state = Ports.new()
		state.hold_deadlines = true
		state.start({ owned_api = false })
		local queued = state.start({ owned_api = false })
		helpers.assert_eq(coordinator.is_active(Ports.OWNER), true)
		queued:cancel()
		helpers.assert_eq({ coordinator.is_active(Ports.OWNER), queued:is_settled() }, { false, false }, "a cancelled request in the queue")
	end)

	helpers.it("never takes the word of a transfer that refused to be observed", function()
		local _, state = Ports.new()
		state.on_curl = function(item) item.refuse_observer = true; item.finish(Ports.success()) end
		local operation, results = state.start()
		helpers.assert_eq({ #state.reports, #results, operation:is_settled() }, { 1, 0, false })
	end)

	helpers.it("lets no late logical end stop a transfer whose end is told otherwise", function()
		local _, state = Ports.new()
		state.start()
		state.now = 1000
		state.curls[1].logical(Ports.success())
		helpers.assert_eq(state.curls[1].cancels, 0, "an owned request ends with its transfer")
		_, state = Ports.new()
		state.start({ owned_api = false })
		state.curls[1].logical(Ports.success())
		state.now = 1000
		state.curls[1].logical(Ports.success())
		helpers.assert_eq(state.curls[1].cancels, 0, "a boolean request already told does not expire")
	end)

	helpers.it("asks a deadline to close once when its closing cancels the request", function()
		local _, state = Ports.new()
		local operation, results = state.start()
		local settled = 0
		operation:on_settled(function() settled = settled + 1 end)
		state.deadlines[1].on_cancel = function() operation:cancel() end
		state.curls[1].finish(Ports.success())
		helpers.assert_eq({ state.deadlines[1].cancels, #results, settled }, { 1, 0, 1 })
	end)

	helpers.it("leaves the retired transfer alone while the wait after it is being built", function()
		for _, interrupt in ipairs({ "cancel", "expire" }) do
			local resume, seen = Ports.resumption()
			seen.bytes = 30
			local coordinator, state = Ports.new({ resume = resume, output = { next = function(target) return target end } })
			seen.state = state
			local operation = state.start({ output_target = {}, max_download_bytes = 100, buffered = false })
			state.on_event = function(name)
				if name ~= "wait" then return end
				if interrupt == "cancel" then operation:cancel() else state.deadlines[1].expire() end
			end
			state.curls[1].finish(Ports.broken())
			helpers.assert_eq({ state.curls[1].cancels, seen.waits[1].cancels, operation:is_settled() }, { 0, 1, false }, interrupt)
			seen.waits[1].settle()
			helpers.assert_eq({ operation:is_settled(), coordinator.shutdown() }, { true, true })
		end
	end)
end)

helpers.describe("managed HTTP: a deadline timer that fires early", function()
	local NEXT = "https://next.invalid/"

	helpers.it("ends the request at every port of a redirected transfer, before the clock agrees", function()
		--- Runs one redirected page whose timer fires at a port call.
		local function run(at)
			local loader, seen = Ports.redirects(function(input)
				return input.hops == 0 and Ports.follow(input, NEXT) or { action = "terminal" }
			end)
			local _, state = Ports.new({ redirect = loader })
			seen.state, state.hold_deadlines = state, true
			local operation, results = state.start({ follow_redirects = true })
			local calls, transfers, routes = 0, nil, nil
			state.on_event = function(name)
				calls = calls + 1
				if calls ~= at then return end
				-- The environment is read to be judged by the route policy at once.
				transfers, routes = #state.curls, #state.routes + (name == "environment" and 1 or 0)
				state.deadlines[1].expire()
			end
			state.curls[1].finish(Ports.failure({ status = 302 }))
			-- The last answer is within its budget by the clock: only the way to it counts.
			local before_last = calls
			if state.curls[2] then state.curls[2].finish(Ports.success()) end
			state.on_event = nil
			state.deadlines[1].settle()
			return { calls = before_last, transfers = transfers, routes = routes, state = state, operation = operation, results = results }
		end
		local whole = run()
		helpers.assert_eq({ #whole.results, whole.results[1].ok, #whole.state.curls }, { 1, true, 2 })
		for at = 1, whole.calls do
			local early = run(at)
			local label = "call " .. at
			helpers.assert_eq({ #early.results, early.results[1].error, early.operation:is_settled() }, { 1, "timeout", true }, label)
			helpers.assert_eq({ #early.state.curls, #early.state.routes }, { early.transfers, early.routes }, label .. " starts nothing afterwards")
		end
	end)
end)

helpers.describe("managed HTTP: a transfer that is over speaks no more", function()
	--- Collects a stream's pieces.
	--- @return table bytes
	--- @return function chunk
	local function collector()
		local bytes = {}
		return bytes, function(piece) bytes[#bytes + 1] = piece end
	end

	helpers.it("while the next hop's route is looked up, and that lookup is cancelled as built", function()
		local bytes, chunk = collector()
		local loader = Ports.redirects(function(input)
			return input.hops == 0 and Ports.follow(input, "https://next.invalid/") or { action = "terminal" }
		end)
		local coordinator, state = Ports.new({ redirect = loader })
		local operation, results = state.start({ follow_redirects = true, owned_api = false }, { chunk = chunk })
		state.route = { mode = "system" }
		state.curls[1].finish(Ports.failure({ status = 302 }))
		helpers.assert_eq(#state.proxies, 1)
		state.curls[1].chunk("stale"); state.curls[1].logical(Ports.success("stale"))
		helpers.assert_eq({ bytes, #results }, { {}, 0 })

		coordinator, state = Ports.new({ redirect = loader })
		operation = state.start({ follow_redirects = true })
		state.route = { mode = "system" }
		state.on_proxy = function() operation:cancel() end
		state.curls[1].finish(Ports.failure({ status = 302 }))
		helpers.assert_eq({ operation:is_settled(), state.proxies[1].cancels }, { false, 1 }, "a lookup being built is still owed")
		state.proxies[1].settle()
		helpers.assert_eq({ operation:is_settled(), coordinator.shutdown() }, { true, true })
	end)

	helpers.it("while the file waits to be taken up again", function()
		local bytes, chunk = collector()
		local resume, seen = Ports.resumption()
		seen.bytes = 30
		local _, state = Ports.new({ resume = resume, output = { next = function(target) return target end } })
		local _, results = state.start({ owned_api = false, output_target = {}, max_download_bytes = 100, buffered = false }, { chunk = chunk })
		state.curls[1].finish(Ports.broken())
		helpers.assert_eq(#seen.waits, 1)
		state.curls[1].chunk("stale"); state.curls[1].logical(Ports.success("stale"))
		helpers.assert_eq({ bytes, #results }, { {}, 0 })
	end)

	helpers.it("nor is a choice tried after a failure the caller was already told", function()
		local _, state = Ports.new()
		state.route, state.choices = { mode = "system" }, { { mode = "proxy" }, { mode = "direct" } }
		local operation, results = state.start({ owned_api = false })
		state.proxies[1].finish({ ok = true })
		state.curls[1].logical(Ports.failure({ proxy_used = true }))
		state.retry = true
		state.curls[1].finish(Ports.failure({ proxy_used = true }))
		helpers.assert_eq({ #state.curls, #results, operation:is_settled() }, { 1, 1, true })
	end)

	helpers.it("and a request that started stays started when its next transfer does not", function()
		local _, state = Ports.new()
		state.route, state.choices, state.retry = { mode = "system" }, { { mode = "proxy" }, { mode = "direct" } }, true
		local operation = state.start()
		state.proxies[1].finish({ ok = true })
		state.on_curl = function(item)
			item.child.started = false
			item.logical(Ports.failure({ error = "curl could not start" }))
		end
		state.curls[1].finish(Ports.failure({ proxy_used = true }))
		helpers.assert_eq({ #state.curls, operation.started }, { 2, true })
		state.curls[2].settle()
		helpers.assert_eq(operation:settled_result().error, "managed-http-completion-missing")
	end)
end)

return helpers
