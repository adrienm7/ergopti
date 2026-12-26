--- _shared/tests/lua/metrics/typing/physical_conjunction_edge_contract.lua

--- ==============================================================================
--- MODULE: Lifecycle Conjunction Edge Contract
--- DESCRIPTION:
--- The exact instants a receipt may carry, which receipts leave the posture
--- alone, and what a stopped or still active conjunction no longer asks.
--- ==============================================================================

local M = {}

local world = require("tests.lua.metrics.typing.physical_conjunction_contract").world

local LARGEST = 9007199254740991

local function receipt_cases(helpers)
	local integer_type = type(math.type) == "function"
	--- Whether the first receipt dated `at` is accepted.
	local function dated(at)
		return world().emit("system", "binding", "boundary", { at = at })
	end

	helpers.describe("metrics.engine.capture.physical_lifecycle_conjunction: edge receipts", function()
		helpers.it("takes the instants its runtime holds exactly, from zero", function()
			helpers.assert_eq({ dated(0), dated(LARGEST), dated(-1) }, { true, true, false })
			helpers.assert_eq(dated(20.0), not integer_type, "a float is no instant where integers are a type")
			helpers.assert_eq(dated(LARGEST + 1), integer_type, "a double stops being exact past 2^53 - 1")
		end)

		helpers.it("knows every writer of the engine", function()
			local w = world().bound()
			for _, source in ipairs({ "start", "stop", "shutdown", "resync" }) do
				helpers.assert_eq(w.writer("engine", source), true, source)
			end
		end)

		helpers.it("keeps what the system showed when the engine is first observed", function()
			local w = world()
			w.emit("engine", "binding", "boundary")
			w.emit("system", "binding", "boundary")
			w.writer("system", "unlock")
			helpers.assert_eq(w.emit("engine", "initial_snapshot", "observed"), true)
			helpers.assert_eq(w.last().posture.unlocked.qualification, "observed_only")
		end)

		helpers.it("refuses a completion that names another source", function()
			local w = world().bound()
			w.emit("system", "initialization", "boundary")
			helpers.assert_eq(w.emit("system", "hardware_start", "complete"), false)
			helpers.assert_contains(w.refusals[1], "Lifecycle completion source changed")
		end)
	end)
end

local function authority_cases(helpers)
	helpers.describe("metrics.engine.capture.physical_lifecycle_conjunction: edge authority", function()
		helpers.it("never believes a failed identity question, whatever its error holds", function()
			local w = world()
			w.port["engine.identity"] = function() error(w.sources.engine.token) end
			helpers.assert_eq(w.emit("system", "binding", "boundary"), false)
			helpers.assert_eq(w.refusals, { "Lifecycle source identity changed" })
		end)

		helpers.it("asks no more of a source once a question stopped it", function()
			local w = world()
			local asked = 0
			w.port["engine.identity"] = function() w.owner.stop() return w.sources.engine.token end
			w.port["engine.current"] = function() asked = asked + 1 return true end
			helpers.assert_eq(w.emit("system", "binding", "boundary"), false)
			helpers.assert_eq(asked, 0)
		end)

		helpers.it("believes neither a refusing source nor one that stopped it while answering", function()
			for label, answer in pairs({ refusal = function() return false end,
				stop = function(w) w.owner.stop() return true end }) do
				local w = world()
				w.port["system.current"] = function() return answer(w) end
				helpers.assert_eq(w.emit("system", "binding", "boundary"), false, label)
				helpers.assert_eq(#w.facts, 0, label)
			end
		end)

		helpers.it("asks its sources nothing once stopped", function()
			local w = world()
			local asked = 0
			w.port["engine.identity"] = function() asked = asked + 1 return w.sources.engine.token end
			w.owner.stop()
			helpers.assert_eq(w.emit("system", "binding", "boundary"), false)
			helpers.assert_eq(asked, 0)
		end)

		helpers.it("is not retired while active, whatever its sources say", function()
			local w = world()
			w.port["engine.retired"] = function() return true end
			w.port["system.retired"] = function() return true end
			helpers.assert_eq(w.owner.retired(), false)
			helpers.assert_eq(w.emit("system", "binding", "boundary"), true)
		end)
	end)
end

--- Registers the contract cases.
--- @param helpers table The driver's test helpers.
function M.register(helpers)
	receipt_cases(helpers)
	authority_cases(helpers)
end

return M
