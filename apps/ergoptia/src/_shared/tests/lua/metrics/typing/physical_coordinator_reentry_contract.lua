--- _shared/tests/lua/metrics/typing/physical_coordinator_reentry_contract.lua

--- ==============================================================================
--- MODULE: History Coordinator Reentry Contract
--- DESCRIPTION:
--- A source, the capture or the clock may call the coordinator back while it is
--- asking them something. Whatever arrives then ends it: a permission is never
--- granted on facts that changed while they were being read.
--- ==============================================================================

local M = {}

local World = require("tests.lua.metrics.typing.physical_history_world")

--- Answers a port once with what a body does first.
local function once(w, key, body, answer)
	w.port[key] = function()
		w.port[key] = nil
		body()
		return answer
	end
end

local function receipt_cases(helpers)
	helpers.it("ends when a receipt arrives while another is being taken", function()
		local w = World.new()
		local inner
		once(w, "capture.current", function() inner = w.pause("resume", "boundary") end, true)
		helpers.assert_eq(w.lifecycle("engine", "start", "boundary"), false)
		helpers.assert_eq({ inner, w.state(), w.reason() }, { false, "refused", "History source receipt failed" })
	end)

	helpers.it("refuses a receipt once taken when the capture went meanwhile", function()
		local w = World.new()
		w.grant()
		local kept = w.history.retained_count()
		w.port["capture.current"] = function() return w.history.retained_count() == kept end
		helpers.assert_eq(w.pause("pause", "boundary"), false)
		helpers.assert_eq({ w.state(), w.reason() }, { "refused", "History capture or clock was revoked" })
	end)
end

local function reading_cases(helpers)
	helpers.it("ends when a key asks for a permission while the capture is being admitted", function()
		local w = World.new()
		local inner
		once(w, "capture.admitted", function() inner = w.coordinator.context(w.at) end, "armed")
		helpers.assert_eq(w.coordinator.capture_ready(), false)
		helpers.assert_eq({ inner, w.state(), w.reason() },
			{ { allowed = false }, "refused", "History coordinator reentered" })
	end)
end

local function ending_cases(helpers)
	helpers.it("acknowledges no admission whose observation failed, whatever it raised", function()
		local w = World.new({ port = { ["capture.admitted"] = function() error(true, 0) end } })
		helpers.assert_eq(w.coordinator.capture_ready(), false)
		helpers.assert_eq({ w.state(), w.reason() }, { "refused", "History baseline readiness failed" })
	end)

	helpers.it("lets the history it lent retire once every owner has let go", function()
		local w = World.new()
		w.coordinator.stop()
		helpers.assert_eq({ w.history.retired(w.capture_token), w.history.retained_count() }, { true, 0 })
	end)

	helpers.it("announces its end only once it was asked to let go", function()
		local w = World.new()
		local inner, told = nil, 0
		helpers.assert_eq(w.coordinator.on_retirement_hint(function() told = told + 1 end), true)
		w.port["projection.stop"] = function() inner = w.coordinator.retired() return true end
		w.coordinator.stop()
		helpers.assert_eq({ inner, told }, { false, 0 })
		helpers.assert_eq({ w.coordinator.retired(), told }, { true, 1 })
	end)

	helpers.it("does not count a writer observed before it settled as ready", function()
		local w = World.new()
		w.emit("engine", World.receipt(w, "engine", { kind = "physical_lifecycle", domain = "engine",
			source = "initial_snapshot", stage = "observed", allowed = false, complete = false, fields_complete = true,
			settled = false, observation_complete = false, qualification = "unknown", enabled = true, paused = false,
			runtime_generation = 1 }))
		helpers.assert_eq(w.grant({ engine = false }), true)
		helpers.assert_eq(w.decide().allowed, false)
	end)
end

--- Registers the contract cases.
--- @param helpers table The driver's test helpers.
function M.register(helpers)
	helpers.describe("metrics.engine.capture.physical_history_coordinator: called back while it asks", function()
		receipt_cases(helpers)
		reading_cases(helpers)
		ending_cases(helpers)
	end)
end

return M
