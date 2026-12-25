--- tests/unit/core/network/engine/managed_http/test_producers.lua

--- ==============================================================================
--- MODULE: Managed HTTP Producers of Unknown State
--- DESCRIPTION:
--- A lookup, transfer or timer that raises, answers no child or refuses to be
--- observed may still hold a process or a descriptor. The coordinator keeps
--- owning it, says so, and starts nothing in its place.
--- ==============================================================================

local helpers = require("tests.helpers")
local Ports = require("tests.support.core.managed_http_coordinator_ports")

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
