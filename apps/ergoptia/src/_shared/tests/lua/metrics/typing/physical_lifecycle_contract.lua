--- _shared/tests/lua/metrics/typing/physical_lifecycle_contract.lua

--- ==============================================================================
--- MODULE: Lifecycle Writer Observation Contract
--- DESCRIPTION:
--- Every native writer of the engine, the system and the pause reports a
--- boundary before it writes and a completion only when it did commit. These
--- cases pin each receipt, and that a writer keeps its own results whatever
--- happens to the subscription watching it.
--- ==============================================================================

local M = {}

local Observation = require("metrics.engine.capture.physical_lifecycle_observation")

local CONSTANTS = { systemWillSleep = 1, screensDidSleep = 2, systemDidWake = 3, screensDidWake = 4,
	screensDidLock = 5, screensDidUnlock = 6 }
local FIELDS = {
	engine = { enabled = true, paused = false, runtime_generation = 2 },
	system = { enabled = true, paused = false, hardware_committed = true, hardware_generation = 3,
		context_refresh_generation = 4 },
	pause = { paused = true, transition_generation = 5, admission_released = true, settled = true },
}

local function fields(domain, over)
	local result = {}
	for name, value in pairs(FIELDS[domain]) do result[name] = value end
	for name, value in pairs(over or {}) do
		if value == "absent" then result[name] = nil else result[name] = value end
	end
	return result
end

--- One actor, its receipts and its refusals.
local function world(domain)
	local w = { domain = domain or "engine", now = 0, records = {}, refusals = {}, observed = {}, owner = {} }
	w.clock = function() w.now = w.now + 1 return w.now end
	w.receive = function(record) w.records[#w.records + 1] = record return true end
	w.observer = function(reason, token) w.observed[#w.observed + 1] = { reason, token } end
	w.actor = Observation.new(w.domain, function() return w.clock() end,
		function(reason) w.refusals[#w.refusals + 1] = reason end)
	function w.bind(capacity, snapshot, owner)
		local token, reason, scope = w.actor.bind(owner or w.owner, capacity or 64,
			function(record, given) return w.receive(record, given) end, w.observer, snapshot)
		if token then w.token = token end
		w.scope = scope
		return token, reason, scope
	end
	function w.snapshot(over) return function() return fields(w.domain, over) end end
	function w.run(source, result, over, ...)
		return w.actor.run(source, function(...) return result, ... end, w.snapshot(over), ...)
	end
	function w.last() return w.records[#w.records] end
	return w
end

--- What a binding and one writer publish.
local function receipt_cases(helpers)
	helpers.describe("metrics.engine.capture.physical_lifecycle_observation: the receipts", function()
		helpers.it("names the system events it knows and nothing else", function()
			local expected = { { "system_sleep", "system_awake", false }, { "screens_sleep", "screen_awake", false },
				{ "system_wake", "system_awake", true }, { "screens_wake", "screen_awake", true },
				{ "lock", "unlocked", false }, { "unlock", "unlocked", true } }
			for event, fact in ipairs(expected) do
				helpers.assert_eq(Observation.system_event(CONSTANTS, event),
					{ source = fact[1], event = event, component = fact[2], value = fact[3] })
			end
			local unknown = { source = "unknown_event" }
			for _, event in ipairs({ 7, -1, 1.5, "1", math.huge, 0 / 0 }) do
				helpers.assert_eq(Observation.system_event(CONSTANTS, event), unknown, tostring(event))
			end
			helpers.assert_eq(Observation.system_event(nil, 1), unknown)
			helpers.assert_eq(Observation.system_event({ systemWillSleep = -1 }, -1), unknown)
			helpers.assert_eq(Observation.system_event({ systemWillSleep = 0 }, 0).source, "system_sleep")
		end)

		helpers.it("denies at binding, then before and after each writer", function()
			local w = world()
			helpers.assert_true(w.bind() ~= nil)
			helpers.assert_eq(w.records[1], { kind = "physical_lifecycle", domain = "engine", source = "binding",
				revision = 1, at = 1, allowed = false, fields_complete = false, complete = false, stage = "boundary" })
			local result, extra = w.run("start", true, nil, "kept")
			helpers.assert_eq({ result, extra }, { true, "kept" })
			helpers.assert_eq(w.records[2].stage, "boundary")
			helpers.assert_eq(w.records[3], { kind = "physical_lifecycle", domain = "engine", source = "start",
				revision = 3, at = 3, allowed = false, fields_complete = true, complete = true, stage = "complete",
				enabled = true, paused = false, runtime_generation = 2 })
			w.run("stop", "yes")
			helpers.assert_eq({ w.last().complete, w.last().stage, w.last().fields_complete }, { false, "incomplete", true },
				"only a writer that returned true committed")
		end)

		helpers.it("keeps a report incomplete when a field is missing or of another kind", function()
			local bad = { engine = { "enabled", "paused", "runtime_generation" },
				system = { "enabled", "paused", "hardware_committed", "hardware_generation", "context_refresh_generation" } }
			for domain, names in pairs(bad) do
				for _, name in ipairs(names) do
					local w = world(domain)
					w.bind()
					w.run("start", true, { [name] = "1" })
					helpers.assert_eq({ w.last().complete, w.last().fields_complete, w.last()[name] }, { false, false }, name)
				end
				local w = world(domain)
				w.bind()
				w.run("start", true)
				helpers.assert_eq({ w.last().complete, w.last().stage }, { true, "complete" }, domain)
				for name, value in pairs(fields(domain)) do helpers.assert_eq(w.last()[name], value, name) end
				w.run(Observation.system_event(CONSTANTS, 9), true)
				helpers.assert_eq({ w.last().complete, w.last().source }, { false, "unknown_event" })
			end
		end)
	end)
end

local function receipt_more_cases(helpers)
	helpers.describe("metrics.engine.capture.physical_lifecycle_observation: the receipts", function()
		helpers.it("completes a pause or a resume only once it settled as asked", function()
			local function completed(source, over, result)
				local w = world("pause")
				w.bind()
				w.run(source, result ~= false, over)
				return w.last()
			end
			helpers.assert_eq(completed("pause").complete, true)
			helpers.assert_eq(completed("pause", { admission_released = false }).complete, true)
			helpers.assert_eq(completed("resume", { paused = false }).complete, true)
			for _, case in ipairs({ { "pause", { paused = false } }, { "pause", { settled = false } },
				{ "resume", { paused = true } }, { "resume", { paused = false, admission_released = false } },
				{ "start", { paused = false } } }) do
				local record = completed(case[1], case[2])
				helpers.assert_eq({ record.complete, record.fields_complete }, { false, true }, case[1])
			end
			helpers.assert_eq(completed("pause", nil, false).complete, false)
			for _, name in ipairs({ "paused", "transition_generation", "admission_released", "settled" }) do
				local record = completed("pause", { [name] = "1" })
				helpers.assert_eq({ record.complete, record.fields_complete, record[name] }, { false, false }, name)
			end
			local record = completed("pause")
			helpers.assert_eq({ record.paused, record.transition_generation, record.admission_released, record.settled },
				{ true, 5, true, true })
		end)

		helpers.it("observes the starting state once, without claiming a writer", function()
			for _, case in ipairs({ { true, true }, { false, false }, { "absent", false } }) do
				local w = world()
				w.bind(64, w.snapshot({ settled = case[1] }))
				local record = w.records[2]
				helpers.assert_eq({ record.source, record.stage, record.complete, record.observation_complete,
					record.qualification }, { "initial_snapshot", "observed", false, case[2],
					case[2] and "observed" or "unknown" }, tostring(case[1]))
				helpers.assert_eq(record.fields_complete, case[1] ~= "absent")
				if case[1] ~= "absent" then helpers.assert_eq(record.settled, case[1]) end
			end
			for _, snapshot in ipairs({ function() error("gone") end, function() return "state" end }) do
				local w = world()
				helpers.assert_true(w.bind(64, snapshot) ~= nil)
				helpers.assert_eq({ w.records[2].fields_complete, w.records[2].qualification }, { false, "unknown" })
			end
		end)
	end)
end

--- Who may subscribe, and what refuses or ends a subscription.
local function binding_cases(helpers)
	helpers.describe("metrics.engine.capture.physical_lifecycle_observation: the subscription", function()
		helpers.it("takes a known domain, a clock and a refusal port", function()
			for _, domain in ipairs({ "engine", "system", "pause" }) do Observation.new(domain, os.time, os.time) end
			local function refused(why, ...)
				local ok, failure = pcall(Observation.new, ...)
				helpers.assert_eq(ok, false, why)
				helpers.assert_contains(tostring(failure), why)
			end
			refused("Invalid lifecycle domain", "other", os.time, os.time)
			refused("Missing lifecycle ports", "engine", nil, os.time)
			refused("Missing lifecycle ports", "engine", os.time, "tell")
		end)

		helpers.it("refuses a malformed request and a second owner", function()
			local function nothing() return true end
			for index, request in ipairs({ { "owner", 8, nothing }, { {}, 0, nothing }, { {}, 1.5, nothing },
				{ {}, "8", nothing }, { {}, 8, "receive" }, { {}, 8, nothing, "observer" }, { {}, 8, nothing, nil, "snapshot" } }) do
				local w = world()
				helpers.assert_eq({ w.actor.bind(request[1], request[2], request[3], request[4], request[5]) },
					{ nil, "Invalid lifecycle subscription" }, index)
			end
			local w = world()
			w.bind()
			helpers.assert_eq({ w.actor.bind({}, 8, nothing) }, { nil, "Lifecycle observer already owned" })
			helpers.assert_eq(w.actor.unbind({}, w.token), false)
			helpers.assert_eq(w.actor.unbind(w.owner, {}), false)
			helpers.assert_eq(w.scope.current(w.owner, w.token), true)
			helpers.assert_eq(w.actor.unbind(w.owner, w.token), true)
			helpers.assert_eq(w.actor.unbind(w.owner, w.token), false)
			helpers.assert_eq(w.scope.retired(w.owner, w.token), true)
			local again = world()
			again.bind()
			helpers.assert_eq(again.scope.detach(again.owner, again.token), true)
			helpers.assert_true(again.bind(64, nil, {}) ~= nil, "a detached actor can be bound again")
		end)
	end)
end

local function binding_more_cases(helpers)
	helpers.describe("metrics.engine.capture.physical_lifecycle_observation: the subscription", function()
		helpers.it("gives a capability back when the first receipts are refused, and stays free", function()
			for _, setup in ipairs({ { receive = false }, { capacity = 1, snapshot = true } }) do
				local w = world()
				if setup.receive == false then w.receive = function() return false end end
				local token, reason, scope = w.bind(setup.capacity, setup.snapshot and w.snapshot() or nil)
				helpers.assert_eq({ token, reason }, { nil, "Lifecycle bootstrap refused" })
				helpers.assert_true(scope ~= nil)
				helpers.assert_eq(#w.refusals, 1)
				helpers.assert_eq(w.observed[1][1], w.refusals[1])
				helpers.assert_eq(scope.current(w.owner, w.observed[1][2]), false)
				helpers.assert_eq(scope.retired(w.owner, w.observed[1][2]), true)
				w.receive = function() return true end
				helpers.assert_true(w.bind(8) ~= nil)
			end
		end)

		helpers.it("says why it retires, once, and leaves every writer its results", function()
			local cases = {
				{ "Invalid or unordered native lifecycle clock", function(w) w.clock = function() return 1 end end },
				{ "Invalid or unordered native lifecycle clock", function(w) w.clock = function() return 2.5 end end },
				{ "Invalid or unordered native lifecycle clock", function(w) w.clock = function() return -1 end end },
				{ "Invalid or unordered native lifecycle clock", function(w) w.clock = function() error("gone") end end },
				{ "Lifecycle subscriber refused receipt", function(w) w.receive = function() return 1 end end },
				{ "Lifecycle subscriber refused receipt", function(w) w.receive = function() error("gone") end end },
			}
			for _, case in ipairs(cases) do
				local w = world()
				w.bind()
				case[2](w)
				helpers.assert_eq(w.run("start", "result"), "result")
				helpers.assert_eq(w.run("stop", "again"), "again")
				helpers.assert_eq(w.refusals, { case[1] })
				helpers.assert_eq(w.observed, { { case[1], w.token } })
				helpers.assert_eq(w.scope.current(w.owner, w.token), false)
			end
		end)

		helpers.it("stops at its receipt budget, before or after the writer", function()
			for capacity, receipts in ipairs({ 1, 2, 3 }) do
				local w = world()
				w.bind(capacity)
				helpers.assert_eq(w.run("start", "result"), "result")
				helpers.assert_eq(#w.records, receipts)
				helpers.assert_eq(w.refusals, capacity < 3 and { "Lifecycle receipt budget exhausted" } or {})
			end
		end)
	end)
end

--- Writers that nest, throw, or outlive their subscription.
local function writer_cases(helpers)
	helpers.describe("metrics.engine.capture.physical_lifecycle_observation: a writer's stack", function()
		helpers.it("passes an unbound writer through, errors included", function()
			local w = world()
			local result, second = w.run("start", nil, nil, 3)
			helpers.assert_eq({ result, second }, { nil, 3 })
			helpers.assert_eq(w.actor.bridge("start", function() return "bridged" end), "bridged")
			helpers.assert_eq(#w.records, 0)
			helpers.assert_nil(w.actor.begin("start"))
			helpers.assert_eq(w.actor.finish({}, w.snapshot(), true), false)
		end)

		helpers.it("raises a writer's own error after its incomplete receipt", function()
			local w = world()
			w.bind()
			local ok, why = pcall(w.actor.run, "start", function() error("write failed", 0) end, w.snapshot())
			helpers.assert_eq({ ok, why }, { false, "write failed" })
			helpers.assert_eq({ w.last().complete, w.last().stage }, { false, "incomplete" })
		end)

		helpers.it("retires on a writer begun inside another or inside a receipt", function()
			local w = world()
			w.bind()
			local inner
			w.actor.run("start", function() inner = w.run("stop", "inner") return true end, w.snapshot())
			helpers.assert_eq({ inner, w.refusals }, { "inner", { "Lifecycle writer reentered" } })
			helpers.assert_eq(#w.records, 2, "no completion after a reentry")
			for _, port in ipairs({ "receive", "clock" }) do
				w = world()
				w.bind()
				local original, nested = w[port], nil
				w[port] = function(...)
					if not nested then nested = true nested = w.run("stop", "nested") end
					return original(...)
				end
				helpers.assert_eq(w.run("start", "outer"), "outer")
				helpers.assert_eq({ nested, w.refusals }, { "nested", { "Lifecycle writer reentered" } }, port)
				w = world()
				local first, answered = w[port], nil
				w[port] = function(...)
					if not answered then answered = true answered = w.run("stop", "binding") end
					return first(...)
				end
				local _, reason = w.bind()
				helpers.assert_eq({ answered, reason, w.refusals },
					{ "binding", "Lifecycle bootstrap refused", { "Lifecycle writer reentered publication" } }, port)
			end
		end)
	end)
end

local function writer_more_cases(helpers)
	helpers.describe("metrics.engine.capture.physical_lifecycle_observation: a writer's stack", function()
		helpers.it("completes a bridged event only through its own child writer", function()
			local event = Observation.system_event(CONSTANTS, 6)
			local function bridged(child, result)
				local w = world("system")
				w.bind()
				local answer, more = w.actor.bridge(event, function(value)
					if child then child(w) end
					return result, value
				end, w.snapshot(), "arg")
				return w, answer, more
			end
			local w, answer, more = bridged(function(w)
				helpers.assert_eq({ w.run(event, true, nil, "x") }, { true, "x" })
			end, "outer")
			helpers.assert_eq({ answer, more }, { "outer", "arg" })
			helpers.assert_eq({ w.last().complete, w.last().source, w.last().value }, { true, "unlock", true })
			helpers.assert_eq(#w.records, 3)
			for _, child in ipairs({ false, function(world_) world_.run(event, "no") end }) do
				w = bridged(child or nil, true)
				helpers.assert_eq({ w.last().complete, w.last().stage }, { false, "incomplete" })
			end
			w = bridged(function(world_)
				local ok, why = pcall(world_.actor.run, event, function() error("child failed", 0) end, world_.snapshot())
				helpers.assert_eq({ ok, why }, { false, "child failed" })
			end, true)
			helpers.assert_eq(w.last().complete, false)
			for _, other in ipairs({ Observation.system_event(CONSTANTS, 5), "start",
				{ source = "unlock", event = 99 } }) do
				w = bridged(function(world_) world_.run(other, true) end, true)
				helpers.assert_eq(w.refusals, { "Lifecycle writer reentered" })
			end
			w = bridged(function(world_) world_.run(event, true) world_.run(event, true) end, true)
			helpers.assert_eq(w.refusals, { "Lifecycle writer reentered" }, "one child only")
			w = bridged(function(world_) world_.actor.bridge(event, function() return true end, world_.snapshot()) end, true)
			helpers.assert_eq(w.refusals, { "Lifecycle writer reentered" }, "a bridge is no child")
		end)

		helpers.it("lets a successor subscription ignore the writer of the one before", function()
			local w = world()
			w.bind()
			local successor = {}
			local inner
			helpers.assert_eq(w.actor.run("start", function()
				w.actor.unbind(w.owner, w.token)
				w.bind(64, nil, successor)
				inner = w.run("stop", "inner")
				return "outer"
			end, w.snapshot()), "outer")
			helpers.assert_eq({ inner, w.refusals }, { "inner", {} })
			helpers.assert_eq(#w.records, 3, "the old writer completes for neither")
			w.run("start", true)
			helpers.assert_eq(#w.records, 5)
		end)

		helpers.it("refuses a successor's observation while the old writer still runs", function()
			local w = world()
			w.bind()
			local refused
			w.actor.run("start", function()
				w.actor.unbind(w.owner, w.token)
				refused = select(2, w.bind(64, w.snapshot(), {}))
				return true
			end, w.snapshot())
			helpers.assert_eq({ refused, w.refusals },
				{ "Lifecycle bootstrap refused", { "Lifecycle initial observation reentered" } })
		end)
	end)
end

--- Asynchronous writers, begun and finished apart.
local function asynchronous_cases(helpers)
	helpers.describe("metrics.engine.capture.physical_lifecycle_observation: asynchronous writers", function()
		helpers.it("completes only its own ticket, and only when committed is true", function()
			for _, committed in ipairs({ true, "yes" }) do
				local w = world()
				w.bind()
				local ticket = w.actor.begin("start")
				helpers.assert_eq(w.records[2].stage, "boundary")
				helpers.assert_eq(w.actor.finish({}, w.snapshot(), true), false)
				helpers.assert_eq(w.actor.finish(nil, w.snapshot(), true), false)
				helpers.assert_eq(w.actor.finish(ticket, w.snapshot(), committed), true)
				helpers.assert_eq(w.last().complete, committed == true)
				helpers.assert_eq(w.actor.finish(ticket, w.snapshot(), true), false, "a writer finishes once")
				helpers.assert_true(w.actor.begin("stop") ~= nil)
				helpers.assert_eq(w.refusals, {})
			end
			local w = world()
			w.bind()
			local ticket = w.actor.begin("start")
			helpers.assert_eq(w.actor.finish(ticket, function() error("gone") end, true), true)
			helpers.assert_eq(w.last().fields_complete, false)
		end)

		helpers.it("is not retired while a writer it began is unfinished", function()
			local w = world()
			w.bind()
			local ticket = w.actor.begin("start")
			w.actor.unbind(w.owner, w.token)
			helpers.assert_eq(w.scope.retired(w.owner, w.token), false)
			helpers.assert_eq(w.actor.finish(ticket, w.snapshot(), true), false)
			helpers.assert_eq(w.scope.retired(w.owner, w.token), true)
			helpers.assert_eq(#w.records, 2)
		end)

		helpers.it("refuses a writer or a completion that reenters", function()
			local w = world()
			w.bind()
			w.actor.begin("start")
			helpers.assert_nil(w.actor.begin("stop"))
			helpers.assert_eq(w.refusals, { "Lifecycle asynchronous writer reentered" })
			w = world()
			w.bind()
			local original, inner = w.receive, "unset"
			w.receive = function(record) inner = w.actor.begin("stop") return original(record) end
			w.run("start", true)
			helpers.assert_nil(inner)
			helpers.assert_eq(w.refusals, { "Lifecycle asynchronous writer reentered" })
			w = world()
			w.bind()
			local ticket = w.actor.begin("start")
			local nested
			helpers.assert_eq(w.actor.finish(ticket, function()
				nested = { w.actor.finish(ticket, w.snapshot(), true) }
				return fields("engine")
			end, true), false)
			helpers.assert_eq({ nested[1], w.refusals }, { false, { "Lifecycle asynchronous completion reentered" } })
		end)

		helpers.it("stops at its budget and on a dead clock", function()
			local w = world()
			w.bind(2)
			local ticket = w.actor.begin("start")
			helpers.assert_eq(w.actor.finish(ticket, w.snapshot(), true), false)
			helpers.assert_eq(w.refusals, { "Lifecycle receipt budget exhausted" })
			w = world()
			w.bind()
			ticket = w.actor.begin("start")
			w.clock = function() return 1 end
			helpers.assert_eq(w.actor.finish(ticket, w.snapshot(), true), false)
			helpers.assert_eq(w.refusals, { "Invalid or unordered native lifecycle clock" })
		end)
	end)
end

--- Registers the contract cases.
--- @param helpers table The driver's test helpers.
function M.register(helpers)
	receipt_cases(helpers)
	receipt_more_cases(helpers)
	binding_cases(helpers)
	binding_more_cases(helpers)
	writer_cases(helpers)
	writer_more_cases(helpers)
	asynchronous_cases(helpers)
end

M.world, M.fields = world, fields

return M
