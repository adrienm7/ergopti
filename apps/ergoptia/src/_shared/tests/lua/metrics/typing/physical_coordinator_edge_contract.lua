--- _shared/tests/lua/metrics/typing/physical_coordinator_edge_contract.lua

--- ==============================================================================
--- MODULE: History Coordinator Edge Contract
--- DESCRIPTION:
--- What a coordinator asks of nobody once it ended, every owner it asks twice
--- before it lets go, and what may reach it while it is still being built.
--- ==============================================================================

local M = {}

local World = require("tests.lua.metrics.typing.physical_history_world")

local function no() return false end
local DENIED = { allowed = false }

local function building_cases(helpers)
	helpers.describe("metrics.engine.capture.physical_history_coordinator: while it is built", function()
		helpers.it("says no lifecycle is qualified before any writer reported", function()
			local w = World.new({ port = { ["configuration.bind"] = function() return nil end } })
			helpers.assert_eq(w.coordinator.status().lifecycle_admission, "unqualified")
		end)

		helpers.it("ends on a receipt delivered while it builds its projection", function()
			local receive, token, inner
			local w = World.new({ edit = function(d)
				local bind, project = d.binders.pause, d.projection
				d.binders.pause = function(owner, capacity, deliver, refuse)
					local given, reason, scope = bind(owner, capacity, deliver, refuse)
					receive, token = deliver, given
					return given, reason, scope
				end
				d.projection = function(history)
					inner = receive({ kind = "physical_lifecycle", domain = "pause", source = "resume", stage = "boundary",
						allowed = false, complete = false, fields_complete = false, revision = 2, at = 5000 }, token)
					return project(history)
				end
			end })
			helpers.assert_eq({ inner, w.state(), w.reason() }, { false, "refused", "History source receipt failed" })
		end)

		helpers.it("builds no projection once the capture is gone", function()
			local function built(lost_at)
				local asked, projected = 0, nil
				World.new({ edit = function(d)
					local project = d.projection
					d.capture.current = function() asked = asked + 1 return asked ~= lost_at end
					d.projection = function(history) projected = asked return project(history) end
				end })
				return projected
			end
			helpers.assert_nil(built(built()))
		end)

		helpers.it("binds no writer over a borrowed identity that is not an object", function()
			for _, key in ipairs({ "capture.identity", "clock.identity" }) do
				for _, identity in ipairs({ "token", setmetatable({}, {}) }) do
					local w = World.new({ port = { [key] = function() return identity end } })
					helpers.assert_eq(w.state(), "refused", key)
					helpers.assert_nil(w.calls["configuration.bind"], key)
				end
			end
		end)
	end)
end

local function building_more_cases(helpers)
	helpers.describe("metrics.engine.capture.physical_history_coordinator: while it is built", function()
		helpers.it("ends on a receipt delivered after the last writer is bound", function()
			local receive, token, calls, inner = nil, nil, 0, nil
			local w = World.new({ edit = function(d)
				local bind, current = d.binders.pause, d.capture.current
				d.binders.pause = function(owner, capacity, deliver, refuse)
					local given, reason, scope = bind(owner, capacity, deliver, refuse)
					receive, token = deliver, given
					return given, reason, scope
				end
				d.capture.current = function(capture)
					if receive then
						calls = calls + 1
						-- The second question after that binding comes from the history's first receipt.
						if calls == 2 then
							inner = receive({ kind = "physical_lifecycle", domain = "pause", source = "resume", stage = "boundary",
								allowed = false, complete = false, fields_complete = false, revision = 2, at = 5000 }, token)
						end
					end
					return current(capture)
				end
			end })
			helpers.assert_eq({ inner, w.state(), w.reason() }, { false, "refused", "History source receipt failed" })
		end)

		helpers.it("refuses a receipt signed by no object while its writer is bound", function()
			local w = World.new({ port = { ["pause.bind"] = function(_, _, receive)
				receive({ kind = "physical_lifecycle", domain = "pause" }, "token")
				return nil
			end } })
			helpers.assert_eq(w.reason(), "History source receipt failed")
		end)

		helpers.it("says that the lifecycle writers were refused", function()
			local w = World.new()
			helpers.assert_eq(w.lifecycle("engine", "start", "boundary", { kind = "other" }), false)
			helpers.assert_eq(w.reason(), "History lifecycle conjunction refused")
		end)
	end)
end

local function running_cases(helpers)
	helpers.describe("metrics.engine.capture.physical_history_coordinator: what it asks", function()
		helpers.it("denies a direct read of its history once the capture is gone", function()
			local w = World.new()
			w.grant()
			local function read() return w.history.resolve_interval(w.capture_token, w.clock_token, w.at).allowed end
			helpers.assert_eq(read(), true)
			w.port["capture.current"] = no
			helpers.assert_eq(read(), false)
		end)

		helpers.it("asks nobody who the capture is once a read stopped it", function()
			local w = World.new()
			w.grant()
			local asked
			w.port["projection.context"] = function()
				w.coordinator.stop()
				asked = w.calls["capture.identity"]
				return { allowed = true }
			end
			helpers.assert_eq(w.decide(), DENIED)
			helpers.assert_eq(w.calls["capture.identity"], asked)
		end)

		helpers.it("asks no admission of a capture that is gone", function()
			local w = World.new()
			w.port["capture.current"] = no
			helpers.assert_eq(w.coordinator.capture_ready(), false)
			helpers.assert_nil(w.calls["capture.admitted"])
		end)

		helpers.it("takes an admission of one character", function()
			local w = World.new({ port = { ["capture.admitted"] = function() return "a" end } })
			helpers.assert_eq(w.coordinator.capture_ready(), true)
		end)

		helpers.it("keeps a writer observed with fields missing from counting as ready", function()
			local w = World.new()
			w.emit("engine", World.receipt(w, "engine", { kind = "physical_lifecycle", domain = "engine",
				source = "initial_snapshot", stage = "observed", allowed = false, complete = false, fields_complete = false,
				settled = true, observation_complete = false, qualification = "unknown", enabled = true, paused = false }))
			helpers.assert_eq(w.grant({ engine = false }), true)
			helpers.assert_eq(w.decide().allowed, false)
		end)
	end)
end

local function retirement_cases(helpers)
	helpers.describe("metrics.engine.capture.physical_history_coordinator: letting go", function()
		helpers.it("is not retired by an owner that takes its answer back", function()
			for _, key in ipairs({ "configuration.retired", "context.retired", "pause.retired", "engine.retired",
				"system.retired", "clock.retired", "capture.settled", "engine.detach" }) do
				local w = World.new()
				w.grant()
				w.coordinator.stop()
				local asked = 0
				-- Acknowledged once, then taken back.
				w.port[key] = function()
					asked = asked + 1
					return asked == 1
				end
				helpers.assert_eq(w.coordinator.retired(), false, key)
			end
		end)

		helpers.it("does not retire from inside its projection's stop", function()
			local w = World.new()
			local inner
			w.port["projection.stop"] = function() inner = w.coordinator.retired() return true end
			w.coordinator.stop()
			helpers.assert_eq(inner, false)
			helpers.assert_eq(w.coordinator.retired(), true)
		end)

		helpers.it("does not retire from inside the listener of a refusal", function()
			local w, inner
			w = World.new({ edit = function(d)
				d.on_refused = function() inner = w.coordinator.retired() end
			end })
			w.sources.context.refuse("why", w.sources.context.token)
			helpers.assert_eq(inner, false)
			helpers.assert_eq(w.coordinator.retired(), true)
		end)
	end)
end

--- Registers the contract cases.
--- @param helpers table The driver's test helpers.
function M.register(helpers)
	building_cases(helpers)
	building_more_cases(helpers)
	running_cases(helpers)
	retirement_cases(helpers)
end

return M
