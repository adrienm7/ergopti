--- _shared/tests/lua/metrics/typing/physical_coordinator_contract.lua

--- ==============================================================================
--- MODULE: History Coordinator Contract
--- DESCRIPTION:
--- A key is granted only once every writer, the pause and the capture itself
--- allowed it. These cases pin what grants, what withholds, and every answer or
--- receipt that ends the history, with the reason it then reports.
--- ==============================================================================

local M = {}

local World = require("tests.lua.metrics.typing.physical_history_world")
local History = require("metrics.engine.capture.physical_permission_history")

local RECEIPT, PREPARATION = "History source receipt failed", "History binding preparation failed"
local DENIED = { allowed = false }
local function raise() error("gone", 0) end
local function no() return false end

local function refused(helpers, w, why, label)
	helpers.assert_eq({ w.state(), w.reason() }, { "refused", why }, label)
	helpers.assert_eq(w.refusals, { why }, label)
	helpers.assert_eq(w.coordinator.context(1), DENIED, label)
end

--- What a permission takes.
local function permission_cases(helpers)
	helpers.describe("metrics.engine.capture.physical_history_coordinator: the permission", function()
		helpers.it("grants a key once every writer and the capture allowed, not before", function()
			local w = World.new()
			helpers.assert_eq(w.coordinator.status(), { state = "bound", retained_count = w.coordinator.status().retained_count,
				lifecycle_admission = "unqualified", capture_admission = "unqualified" })
			local before = w.at
			helpers.assert_eq(w.grant(), true)
			local status = w.coordinator.status()
			helpers.assert_eq({ status.lifecycle_admission, status.capture_admission }, { "observed_only", "observed" })
			helpers.assert_eq(w.coordinator.context(before), DENIED, "nothing is backdated")
			local decision = w.decide()
			helpers.assert_eq({ decision.allowed, decision.app }, { true, World.APP })
			helpers.assert_eq(w.coordinator.context_interval(w.at, w.at + 5).allowed, true)
			helpers.assert_eq(w.refusals, {})
		end)

		helpers.it("withholds while any writer says the typing is not to be kept", function()
			local cases = { { engine = { enabled = false } }, { engine = { paused = true } },
				{ system = { enabled = false } }, { system = { paused = true } }, { system = { hardware_committed = false } },
				{ pause = { paused = true } }, { pause = { admission_released = false } }, { pause = { settled = false } },
				{ engine = false }, { pause = false } }
			for index, over in ipairs(cases) do
				local w = World.new()
				w.grant(over)
				helpers.assert_eq(w.decide(), DENIED, "case " .. index)
				helpers.assert_eq(w.state(), "bound")
			end
		end)

		helpers.it("withholds while the session is locked", function()
			local w = World.new()
			w.grant()
			w.writer("system", "lock")
			helpers.assert_eq(w.decide(), DENIED)
			w.writer("system", "unlock")
			helpers.assert_eq(w.decide().allowed, true)
		end)
	end)
end

local function permission_more_cases(helpers)
	helpers.describe("metrics.engine.capture.physical_history_coordinator: the permission", function()
		helpers.it("takes a settled starting observation for a writer that has not run", function()
			local w = World.new()
			w.lifecycle("system", "initial_snapshot", "observed")
			w.emit("engine", World.receipt(w, "engine", { kind = "physical_lifecycle", domain = "engine",
				source = "initial_snapshot", stage = "observed", allowed = false, complete = false, fields_complete = true,
				settled = true, observation_complete = true, qualification = "observed", enabled = true, paused = false,
				runtime_generation = 1 }))
			w.context_writer()
			for _, source in ipairs({ "unlock", "screens_wake", "system_wake" }) do w.writer("system", source) end
			w.pause("resume", "boundary")
			w.pause("resume", "complete")
			helpers.assert_eq(w.decide(), DENIED, "no configuration yet")
		end)

		helpers.it("takes a settled pause observation, and nothing weaker", function()
			local function granted(over)
				local w = World.new()
				w.pause("initial_snapshot", "observed", over)
				w.grant({ pause = false })
				return w.decide().allowed, w.state()
			end
			helpers.assert_eq({ granted() }, { true, "bound" })
			for index, over in ipairs({ { source = "other" }, { stage = "incomplete" }, { complete = true },
				{ fields_complete = false }, { observation_complete = false }, { qualification = "unknown" },
				{ settled = false }, { paused = true }, { admission_released = false } }) do
				helpers.assert_eq({ granted(over) }, { false, "bound" }, "case " .. index)
			end
		end)

		helpers.it("lets a completed pause grant only as a resume, and only whole", function()
			for index, case in ipairs({ { "pause", nil }, { "resume", { complete = false } },
				{ "resume", { fields_complete = false } }, { "resume", { stage = "incomplete" } } }) do
				local w = World.new()
				w.grant({ pause = false })
				w.pause(case[1], "boundary")
				w.pause(case[1], "complete", case[2])
				helpers.assert_eq(w.decide(), DENIED, "case " .. index)
				helpers.assert_eq(w.state(), "bound")
			end
		end)
	end)
end

--- Receipts the coordinator does not take.
local function receipt_cases(helpers)
	helpers.describe("metrics.engine.capture.physical_history_coordinator: refused receipts", function()
		helpers.it("ends on a pause receipt that is not one", function()
			for index, over in ipairs({ { kind = "physical_pause" }, { domain = "engine" }, { allowed = true },
				{ complete = 1 }, { fields_complete = "yes" }, { paused = "absent" }, { admission_released = 1 },
				{ settled = "absent" }, { transition_generation = 1.5 } }) do
				local w = World.new()
				helpers.assert_eq(w.pause("resume", "complete", over), false)
				refused(helpers, w, RECEIPT, "case " .. index)
			end
		end)

		helpers.it("ends on a receipt under a token that is not the writer's", function()
			for _, token in ipairs({ {}, "token" }) do
				local w = World.new()
				helpers.assert_eq(w.emit("context", { kind = "physical_context" }, token), false)
				refused(helpers, w, RECEIPT)
			end
		end)

		helpers.it("copies a receipt only within its bounds of depth, size and text", function()
			local function taken(extra)
				local w = World.new()
				local record = World.pause_record(w, "resume", "boundary")
				record.extra = extra
				return w.emit("pause", record)
			end
			helpers.assert_eq(taken({ { { 1 } } }), true, "four levels")
			helpers.assert_eq(taken({ { { { 1 } } } }), false, "five levels")
			local long = string.rep("a", History.MAX_TEXT_BYTES)
			helpers.assert_eq(taken(long), true)
			helpers.assert_eq(taken(long .. "a"), false)
			helpers.assert_eq(taken({ [long] = true }), true)
			helpers.assert_eq(taken({ [long .. "a"] = true }), false)
			helpers.assert_eq(taken({ [true] = 1 }), false, "a key that is neither a name nor an index")
			helpers.assert_eq(taken({ [1.5] = 1 }), false)
			helpers.assert_eq(taken(print), false, "a function is no receipt value")
			helpers.assert_eq(taken(setmetatable({}, {})), false)
			local fields = 0
			local w = World.new()
			for _ in pairs(World.pause_record(w, "resume", "boundary")) do fields = fields + 1 end
			local function filled(count)
				local list = {}
				for index = 1, count do list[index] = index end
				return list
			end
			local room = History.MAX_SELECTORS * 4 - fields - 1
			helpers.assert_eq(taken(filled(room)), true, "exactly the budget")
			helpers.assert_eq(taken(filled(room + 1)), false, "one field over")
		end)

		helpers.it("holds as many bootstrap receipts as its capacity, and no more", function()
			helpers.assert_eq(World.new({ capacity = 2 }).reason(), RECEIPT, "three writers report while binding")
			helpers.assert_eq(World.new({ capacity = 3 }).reason(), "History permission composition refused",
				"all three are held, and the history then fills up")
		end)
	end)
end

local function receipt_more_cases(helpers)
	helpers.describe("metrics.engine.capture.physical_history_coordinator: refused receipts", function()
		helpers.it("ends on a receipt from a writer that is not the one being bound", function()
			local earlier
			local w = World.new({ port = {
				["configuration.bind"] = function(_, _, receive)
					earlier = receive
					local token = {}
					return token, nil, { identity = function() return token end, current = function() return true end,
						detach = function() return true end, retired = function() return true end }
				end,
				["context.bind"] = function()
					earlier({ kind = "physical_configuration" }, {})
					return nil
				end,
			} })
			helpers.assert_eq(w.reason(), RECEIPT)
		end)

		helpers.it("ends on a receipt delivered while it reads its projection", function()
			local w = World.new()
			w.grant()
			w.port["projection.context"] = function()
				helpers.assert_eq(w.pause("resume", "boundary"), false)
				return { allowed = true }
			end
			helpers.assert_eq(w.decide(), DENIED)
			helpers.assert_eq(w.reason(), RECEIPT)
		end)

		helpers.it("ends when a writer refuses, saying which refusal it was", function()
			local composed = "History permission composition refused"
			for _, name in ipairs(World.SOURCES) do
				local w = World.new()
				helpers.assert_eq(w.sources[name].refuse("why", w.sources[name].token), false)
				refused(helpers, w, composed, name)
				helpers.assert_eq(w.sources[name].refuse("again"), false)
				helpers.assert_eq(#w.refusals, 1)
				w = World.new()
				w.sources[name].refuse("why")
				refused(helpers, w, composed, name .. " without a token")
				w = World.new()
				w.sources[name].refuse("why", {})
				refused(helpers, w, "History refusal token changed", name)
			end
		end)

		helpers.it("says which writer refused while it was still binding", function()
			local w = World.new({ port = { ["context.bind"] = function(_, _, _, refuse)
				refuse("why")
				return nil
			end } })
			refused(helpers, w, "History writer refused: context")
			helpers.assert_eq(w.coordinator.status().retained_count, 0)
		end)
	end)
end

--- Every authority is asked again around what it allowed.
local function authority_cases(helpers)
	helpers.describe("metrics.engine.capture.physical_history_coordinator: withdrawn authority", function()
		helpers.it("ends once the capture, the clock or a writer is no longer the one bound", function()
			local lost = "History capture or clock was revoked"
			local cases = { ["capture.identity"] = lost, ["capture.current"] = lost, ["clock.identity"] = lost,
				["clock.current"] = lost, ["capture.admitted"] = "History capture admission was lost or changed" }
			for _, name in ipairs(World.SOURCES) do
				cases[name .. ".identity"], cases[name .. ".current"] = "History writer was revoked",
					"History writer was revoked"
			end
			for key, why in pairs(cases) do
				for _, answer in ipairs({ function() return {} end, raise }) do
					local w = World.new()
					w.grant()
					w.port[key] = answer
					helpers.assert_eq(w.decide(), DENIED, key)
					helpers.assert_eq({ w.reason(), w.refusals }, { why, { why } }, key)
				end
			end
		end)

		helpers.it("does not believe an owner that stops it while answering", function()
			local w = World.new()
			w.grant()
			w.port["capture.current"] = function() w.coordinator.stop() return true end
			helpers.assert_eq(w.decide(), DENIED)
			helpers.assert_eq(w.reason(), "History capture or clock was revoked")
		end)

		helpers.it("asks nobody anything once stopped", function()
			local w = World.new()
			w.grant()
			helpers.assert_eq(w.coordinator.stop(), true)
			local asked = w.calls["capture.current"]
			helpers.assert_eq(w.decide(), DENIED)
			helpers.assert_eq(w.coordinator.context_interval(1, 2), DENIED)
			helpers.assert_eq(w.coordinator.capture_ready(), false)
			helpers.assert_eq(w.pause("resume", "boundary"), false)
			helpers.assert_eq(w.sources.pause.refuse("why"), false)
			helpers.assert_eq(w.coordinator.stop(), true)
			helpers.assert_eq({ w.calls["capture.current"], w.state(), w.reason(), w.refusals }, { asked, "stopped", nil, {} })
			helpers.assert_eq(w.calls["projection.stop"], 1)
		end)

		helpers.it("refuses a clock instant that is not one", function()
			for _, at in ipairs({ -1, 1.5, "1", math.huge, 0 / 0 }) do
				local w = World.new({ port = { ["clock.read"] = function() return at end } })
				refused(helpers, w, PREPARATION, tostring(at))
			end
			local w = World.new({ port = { ["clock.read"] = function() return nil end } })
			refused(helpers, w, PREPARATION)
		end)

		helpers.it("takes the instants its runtime holds exactly, from zero", function()
			local integers = type(math.type) == "function"
			local function reason(first)
				local at = first
				local w = World.new({ port = { ["clock.read"] = function() local now = at at = at + 1 return now end } })
				return w.reason()
			end
			helpers.assert_eq(reason(0) == PREPARATION, false)
			helpers.assert_eq(reason(9007199254740991) == PREPARATION, false)
			helpers.assert_eq(reason(2000.0) == PREPARATION, integers, "a float is no instant where integers are a type")
			helpers.assert_eq(reason(9007199254740992.0) == PREPARATION, true)
		end)
	end)
end

--- The capture's own baseline.
local function admission_cases(helpers)
	local readiness = "History baseline readiness failed"

	helpers.describe("metrics.engine.capture.physical_history_coordinator: the baseline admission", function()
		helpers.it("takes one complete admission, read the same twice", function()
			for index, answer in ipairs({ function() return nil end, function() return "" end,
				function() return 1 end, raise }) do
				local w = World.new()
				w.port["capture.admitted"] = answer
				helpers.assert_eq(w.coordinator.capture_ready(), false, index)
				refused(helpers, w, readiness, index)
			end
			local w, reads = World.new(), 0
			w.port["capture.admitted"] = function() reads = reads + 1 return "read " .. reads end
			helpers.assert_eq(w.coordinator.capture_ready(), false)
			refused(helpers, w, readiness)
			w = World.new()
			helpers.assert_eq(w.coordinator.capture_ready(), true)
			helpers.assert_eq(w.coordinator.capture_ready(), false, "replayed")
			refused(helpers, w, readiness)
		end)

		helpers.it("needs the capture to offer it", function()
			local w = World.new({ edit = function(d) d.capture.admitted = nil end })
			helpers.assert_eq(w.coordinator.capture_ready(), false)
			refused(helpers, w, readiness)
		end)

		helpers.it("is refused from inside a context read", function()
			local w = World.new()
			w.port["projection.context"] = function()
				helpers.assert_eq(w.coordinator.capture_ready(), false)
				return { allowed = true }
			end
			helpers.assert_eq(w.coordinator.context(1), DENIED)
			helpers.assert_eq(w.reason(), "History readiness reentered")
		end)

		helpers.it("is free again once taken", function()
			local w = World.new()
			w.grant()
			helpers.assert_eq(w.pause("resume", "boundary"), true)
			helpers.assert_eq(w.pause("resume", "complete"), true)
			helpers.assert_eq(w.decide().allowed, true)
		end)

		helpers.it("ends on a projection that fails, answers nothing or reads itself", function()
			for index, answer in ipairs({ raise, function() return "yes" end,
				function() return setmetatable({ allowed = true }, {}) end }) do
				local w = World.new()
				w.grant()
				w.port["projection.context"] = answer
				helpers.assert_eq(w.decide(), DENIED, index)
				helpers.assert_eq(w.reason(), "History context failed", index)
			end
			local w, inner = World.new(), nil
			w.grant()
			w.port["projection.context"] = function()
				inner = w.coordinator.context(1)
				return { allowed = true }
			end
			helpers.assert_eq(w.decide(), DENIED)
			helpers.assert_eq({ inner, w.reason() }, { DENIED, "History coordinator reentered" })
		end)
	end)
end

--- Registers the contract cases.
--- @param helpers table The driver's test helpers.
function M.register(helpers)
	permission_cases(helpers)
	permission_more_cases(helpers)
	receipt_cases(helpers)
	receipt_more_cases(helpers)
	authority_cases(helpers)
	admission_cases(helpers)
	require("tests.lua.metrics.typing.physical_coordinator_end_contract").register(helpers)
	require("tests.lua.metrics.typing.physical_coordinator_edge_contract").register(helpers)
	require("tests.lua.metrics.typing.physical_coordinator_reentry_contract").register(helpers)
end

return M
