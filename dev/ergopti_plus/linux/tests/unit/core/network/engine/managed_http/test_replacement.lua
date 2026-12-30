--- tests/unit/core/network/engine/managed_http/test_replacement.lua

--- ==============================================================================
--- MODULE: Managed HTTP Replacement by Owner
--- DESCRIPTION:
--- One owner has one running request. A newer boolean request replaces the older
--- one and waits for its retirement; an owned request is never replaced, and
--- never replaces another.
--- ==============================================================================

local helpers = require("tests.helpers")
local Ports = require("tests.support.core.managed_http_coordinator_ports")

local PENDING = "previous request cleanup pending"

helpers.describe("managed HTTP: a newer request of the same owner", function()
	helpers.it("is refused when either of the two is owned, and disturbs nothing", function()
		for _, owned in ipairs({ { true, false }, { false, true }, { true, true } }) do
			local _, state = Ports.new()
			local first, first_results = state.start({ owned_api = owned[1] })
			local second, results = state.start({ owned_api = owned[2] })
			helpers.assert_eq({ second.started, second:is_settled(), #results, results[1].error }, { false, true, 1, PENDING })
			helpers.assert_eq({ first:is_settled(), state.curls[1].cancels, #state.curls }, { false, 0, 1 })
			state.curls[1].finish(Ports.success())
			helpers.assert_eq(#first_results, 1)
		end
	end)

	helpers.it("takes the place of the one that was waiting", function()
		local coordinator, state = Ports.new()
		state.start({ owned_api = false })
		local second, second_results = state.start({ owned_api = false })
		local third, results = state.start({ owned_api = false })
		helpers.assert_eq({ second:is_settled(), third.started, #state.curls }, { true, true, 1 })
		state.curls[1].settle()
		state.curls[2].finish(Ports.success("newest"))
		helpers.assert_eq({ #second_results, results[1].body, #state.curls, coordinator.shutdown() }, { 0, "newest", 2, true })
	end)

	helpers.it("is refused while the one that was waiting still owes its timer", function()
		local _, state = Ports.new()
		state.start({ owned_api = false })
		state.start({ owned_api = false })
		state.deadlines[2].refuse = true
		local third, results = state.start({ owned_api = false })
		helpers.assert_eq({ third.started, results[1].error, state.deadlines[2].cancels }, { false, PENDING, 1 })
	end)

	helpers.it("starts one transfer when the older one retires inside its cancellation", function()
		local coordinator, state = Ports.new()
		local first = state.start({ owned_api = false })
		state.curls[1].on_cancel = function() state.curls[1].settle() end
		local _, results = state.start({ owned_api = false })
		helpers.assert_eq({ first:is_settled(), #state.curls, #state.deadlines }, { true, 2, 2 })
		state.curls[2].finish(Ports.success())
		helpers.assert_eq({ #results, coordinator.shutdown() }, { 1, true })
	end)

	helpers.it("keeps to its own budget until its timer closed", function()
		local _, state = Ports.new()
		state.start({ owned_api = false })
		local _, results = state.start({ owned_api = false })
		state.curls[1].settle()
		state.hold_deadlines = true
		state.now = 999
		state.curls[2].finish(Ports.success())
		state.now = 1000
		state.deadlines[2].settle()
		helpers.assert_eq({ #results, results[1].error }, { 1, "timeout" })
	end)
end)

helpers.describe("managed HTTP: whether an owner is active", function()
	helpers.it("is true for an admitted request until it ends", function()
		local coordinator, state = Ports.new()
		state.admit()
		helpers.assert_eq(coordinator.is_active(Ports.OWNER), true)
		state.curls[1].finish(Ports.success())
		helpers.assert_eq(coordinator.is_active(Ports.OWNER), false)
	end)

	helpers.it("is false for every owner from the first instant of a stop", function()
		local coordinator, state = Ports.new()
		state.start({ owner = "first" }); state.start({ owner = "second" })
		local active = {}
		for _, curl in ipairs(state.curls) do
			curl.on_cancel = function()
				active[#active + 1] = coordinator.is_active("first") or coordinator.is_active("second")
			end
		end
		coordinator.shutdown()
		helpers.assert_eq(active, { false, false })
	end)
end)

return helpers
