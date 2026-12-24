--- tests/unit/core/network/engine/test_managed_http_overlaps.lua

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
end)

helpers.describe("managed HTTP: cleanups that overlap", function()
	helpers.it("never settles a producer of unknown state when its deadline comes", function()
		local coordinator, state = Ports.new({ curl = function() error("spawn") end })
		local operation, results = state.start()
		state.now = 1000
		state.deadlines[1].expire()
		helpers.assert_eq({ operation:is_settled(), #results, coordinator.shutdown() }, { false, 0, false })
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

return helpers
