--- _shared/tests/lua/metrics/typing/physical_conjunction_contract.lua

--- ==============================================================================
--- MODULE: Lifecycle Conjunction Contract
--- DESCRIPTION:
--- The engine and the system each report their writers; only their exact,
--- ordered receipts become facts, and a wake or an unlock is believed only once
--- its writer completed. These cases pin what each receipt publishes, what
--- retires the conjunction and when its sources count as retired.
--- ==============================================================================

local M = {}

local Conjunction = require("metrics.engine.capture.physical_lifecycle_conjunction")

local ENGINE = { enabled = true, paused = false, runtime_generation = 1 }
local SYSTEM = { enabled = true, paused = false, hardware_committed = true, hardware_generation = 1,
	context_refresh_generation = 0 }
local EVENTS = {
	system_sleep = { "system_awake", false }, system_wake = { "system_awake", true },
	screens_sleep = { "screen_awake", false }, screens_wake = { "screen_awake", true },
	lock = { "unlocked", false }, unlock = { "unlocked", true },
}
local UNKNOWN = { qualification = "unknown" }

--- Two subscriptions, the facts published and the refusals.
local function world(capacity)
	local w = { facts = {}, refusals = {}, at = 0, revision = { engine = 0, system = 0 }, sources = {}, port = {} }
	for _, domain in ipairs({ "engine", "system" }) do
		local source = { owner = {}, token = {} }
		source.scope = {
			identity = function() return source.token end,
			current = function() return true end,
			detach = function() source.detached = (source.detached or 0) + 1 return true end,
			retired = function() return source.detached ~= nil end,
		}
		w.sources[domain] = source
		for name, port in pairs(source.scope) do
			source.scope[name] = function(...)
				local override = w.port[domain .. "." .. name]
				if override then return override(...) end
				return port(...)
			end
		end
	end
	w.receive = function(facts) w.facts[#w.facts + 1] = facts return true end
	w.owner = Conjunction.new(w.sources, capacity or 64, function(facts) return w.receive(facts) end,
		function(reason) w.refusals[#w.refusals + 1] = reason if w.on_refused then w.on_refused() end end)

	--- The next receipt of a domain, with `over` replacing fields; false removes one.
	function w.record(domain, source, stage, over)
		w.at, w.revision[domain] = w.at + 1, w.revision[domain] + 1
		local complete = stage == "complete"
		local record = { kind = "physical_lifecycle", domain = domain, allowed = false, at = w.at,
			revision = w.revision[domain], source = source, stage = stage, complete = complete,
			fields_complete = complete }
		if complete or stage == "observed" then
			for name, value in pairs(domain == "engine" and ENGINE or SYSTEM) do record[name] = value end
		end
		if stage == "observed" then
			record.fields_complete, record.settled, record.observation_complete, record.qualification = true, true, true, "observed"
		end
		if EVENTS[source] then
			record.event, record.component, record.value = 7, EVENTS[source][1], EVENTS[source][2]
		end
		for name, value in pairs(over or {}) do
			if value == "absent" then record[name] = nil else record[name] = value end
		end
		return record
	end
	function w.send(domain, record)
		local source = w.sources[domain]
		return w.owner.accept(domain, source.owner, source.token, record)
	end
	function w.emit(domain, source, stage, over) return w.send(domain, w.record(domain, source, stage, over)) end
	function w.writer(domain, source, over)
		w.emit(domain, source, "boundary")
		return w.emit(domain, source, "complete", over)
	end
	function w.last() return w.facts[#w.facts] end
	function w.bound()
		w.emit("engine", "binding", "boundary")
		w.emit("system", "binding", "boundary")
		return w
	end
	return w
end

--- What accepted receipts publish.
local function facts_cases(helpers)
	helpers.describe("metrics.engine.capture.physical_lifecycle_conjunction: the facts", function()
		helpers.it("publishes each domain's latest writer state, with an unknown posture", function()
			local w = world()
			helpers.assert_eq(w.emit("engine", "binding", "boundary"), true)
			helpers.assert_eq(w.last(), { kind = "physical_lifecycle_facts",
				engine = { revision = 1, observed_at = 1, source = "binding", stage = "boundary", fields_complete = false,
					writer_complete = false },
				system = { revision = 0, writer_complete = false },
				posture = { system_awake = UNKNOWN, screen_awake = UNKNOWN, unlocked = UNKNOWN } })
			w.emit("system", "binding", "boundary")
			w.writer("engine", "start")
			local engine = w.last().engine
			helpers.assert_eq(engine, { revision = 3, observed_at = 4, source = "start", stage = "complete",
				fields_complete = true, writer_complete = true, enabled = true, paused = false, runtime_generation = 1 })
			engine.paused = true
			w.writer("system", "initialization")
			helpers.assert_eq(w.last().engine.paused, false, "a consumer holds a copy")
			helpers.assert_eq(w.last().system.hardware_committed, true)
		end)

		helpers.it("believes a system notification only once its writer completed", function()
			for source, event in pairs(EVENTS) do
				local w = world().bound()
				w.emit("system", source, "boundary")
				helpers.assert_eq(w.last().posture[event[1]], UNKNOWN, source)
				w.emit("system", source, "complete")
				helpers.assert_eq(w.last().posture[event[1]], { qualification = "observed_only", value = event[2],
					observed_at = 4, revision = 3, source = source, event = 7 }, source)
				w.emit("system", source, "boundary")
				helpers.assert_eq(w.last().posture[event[1]], UNKNOWN, "a new writer makes it unknown again")
				w.emit("system", source, "incomplete", { complete = false })
				helpers.assert_eq(w.last().posture[event[1]], UNKNOWN)
			end
		end)

		helpers.it("forgets the posture when the hardware or the source of events changes", function()
			local function seen(change)
				local w = world().bound()
				w.writer("system", "unlock")
				change(w)
				helpers.assert_eq(w.refusals, {})
				return w.last().posture.unlocked.qualification
			end
			for _, source in ipairs({ "initialization", "hardware_start", "hardware_stop", "unknown_event" }) do
				helpers.assert_eq(seen(function(w) w.emit("system", source, "boundary") end), "unknown", source)
			end
			helpers.assert_eq(seen(function(w) w.writer("system", "lock") end), "observed_only")
			helpers.assert_eq(seen(function(w) w.writer("system", "system_wake") end), "observed_only")
			helpers.assert_eq(seen(function(w) w.writer("system", "system_wake", { hardware_generation = 2 }) end), "unknown")
			helpers.assert_eq(seen(function(w)
				w.writer("system", "system_wake", { hardware_generation = "absent", fields_complete = false,
					complete = false, stage = "incomplete" })
				w.writer("system", "system_sleep")
			end), "observed_only", "an unreported generation changes nothing")
			helpers.assert_eq(seen(function(w) w.writer("engine", "start") end), "observed_only")
		end)

		helpers.it("takes one initial observation right after the binding", function()
			for _, settled in ipairs({ true, false, "absent" }) do
				local w = world()
				w.emit("system", "binding", "boundary")
				local whole = settled ~= "absent"
				local accepted = w.emit("system", "initial_snapshot", "observed", { settled = settled,
					fields_complete = whole, observation_complete = settled == true,
					qualification = settled == true and "observed" or "unknown" })
				helpers.assert_eq(accepted, true, tostring(settled))
				local system = w.last().system
				helpers.assert_eq({ system.stage, system.observation_complete, system.qualification },
					{ "observed", settled == true, settled == true and "observed" or "unknown" })
				if whole then helpers.assert_eq(system.settled, settled) else helpers.assert_nil(system.settled) end
			end
		end)
	end)
end

--- Receipts that retire the conjunction.
local function refusal_cases(helpers)
	local function refused(why, prepare, domain, source, stage, over)
		local w = world().bound()
		if prepare then prepare(w) end
		local published = #w.facts
		helpers.assert_eq(w.emit(domain or "system", source or "lock", stage or "boundary", over), false, why)
		helpers.assert_eq({ #w.facts, #w.refusals }, { published, 1 }, why)
		helpers.assert_contains(w.refusals[1], why)
		helpers.assert_eq(w.emit("engine", "start", "boundary"), false, "nothing is accepted afterwards")
		helpers.assert_eq(#w.refusals, 1)
	end
	local function boundary(source) return function(w) w.emit("system", source, "boundary") end end

	helpers.describe("metrics.engine.capture.physical_lifecycle_conjunction: refused receipts", function()
		helpers.it("refuses a receipt of another kind, order or clock", function()
			for _, over in ipairs({ { kind = "other" }, { domain = "engine" }, { allowed = true } }) do
				refused("Unexpected lifecycle source kind or authority", nil, nil, nil, nil, over)
			end
			for _, revision in ipairs({ 1, 3, "2", 2.5 }) do
				refused("revision gap or exhaustion", nil, nil, nil, nil, { revision = revision })
			end
			for _, at in ipairs({ 2, 0, -1, 2.5, math.huge, "9", 0 / 0 }) do
				refused("Unordered lifecycle source clock", nil, nil, nil, nil, { at = at })
			end
			refused("Unknown lifecycle writer source", nil, nil, "reboot")
			refused("Unknown lifecycle writer source", nil, "engine", "lock")
			refused("Unknown lifecycle writer completeness", nil, nil, nil, nil, { complete = 1 })
			refused("Unknown lifecycle writer completeness", nil, nil, nil, nil, { fields_complete = "no" })
		end)

		helpers.it("refuses fields of the wrong kind, or missing from a whole report", function()
			for name, bad in pairs({ enabled = 1, paused = "no", hardware_committed = 0, hardware_generation = true,
				context_refresh_generation = -1 }) do
				refused("Invalid lifecycle writer field", boundary("lock"), nil, nil, "complete", { [name] = bad })
				refused("Incomplete lifecycle writer fields", boundary("lock"), nil, nil, "complete", { [name] = "absent" })
			end
			refused("Invalid lifecycle writer field", function(w) w.emit("engine", "start", "boundary") end, "engine",
				"start", "complete", { runtime_generation = "1" })
		end)

		helpers.it("refuses a notification that does not say what its source means", function()
			for _, over in ipairs({ { event = "7" }, { event = "absent" }, { component = "unlocked_too" }, { value = true } }) do
				refused("Invalid lifecycle notification fields", nil, nil, nil, nil, over)
			end
			refused("Unexpected lifecycle notification fields", nil, "engine", "start", "boundary", { event = 1 })
			refused("Unexpected lifecycle notification fields", nil, nil, "initialization", "boundary", { value = false })
		end)

		helpers.it("refuses a boundary or a completion out of turn", function()
			refused("Snapshot cannot declare a writer boundary", nil, nil, "initial_snapshot")
			refused("Boundary claims writer completion", nil, nil, nil, nil, { complete = true })
			refused("Boundary claims writer completion", nil, nil, nil, nil, { fields_complete = true, enabled = true,
				paused = false, hardware_committed = true, hardware_generation = 1, context_refresh_generation = 0 })
			refused("Lifecycle boundary reentered", boundary("lock"), nil, "unlock")
			refused("Repeated lifecycle bootstrap", nil, nil, "binding")
			refused("Missing lifecycle writer boundary", nil, nil, "lock", "complete")
			refused("Invalid lifecycle writer stage", boundary("lock"), nil, "lock", "done")
			refused("Invalid lifecycle writer stage", nil, nil, "initial_snapshot", "complete")
			refused("Lifecycle completion source changed", boundary("lock"), nil, "unlock", "complete")
			refused("Lifecycle completion source changed", boundary("lock"), nil, "lock", "complete", { event = 8 })
			for _, over in ipairs({ { complete = false }, { fields_complete = false }, { stage = "incomplete" } }) do
				refused("Invalid lifecycle completion verdict", boundary("lock"), nil, "lock", "complete", over)
			end
			refused("Invalid lifecycle completion verdict", boundary("lock"), nil, "lock", "incomplete",
				{ complete = true, fields_complete = false })
		end)
	end)
end

--- The initial observation and its refusals.
local function observation_cases(helpers)
	local function refused(why, over, prepare)
		local w = world()
		w.emit("system", "binding", "boundary")
		if prepare then prepare(w) end
		helpers.assert_eq(w.emit("system", "initial_snapshot", "observed", over), false, why)
		helpers.assert_contains(w.refusals[1], why)
	end

	helpers.describe("metrics.engine.capture.physical_lifecycle_conjunction: a refused observation", function()
		helpers.it("refuses an observation that does not qualify what it claims", function()
			refused("Invalid lifecycle settlement field", { settled = "yes" })
			refused("Missing observed settlement", { settled = "absent", observation_complete = false,
				qualification = "unknown" })
			for _, over in ipairs({ { observation_complete = false }, { observation_complete = "yes" },
				{ qualification = "unknown" }, { settled = false }, { settled = false, observation_complete = false } }) do
				refused("Invalid lifecycle observation qualification", over)
			end
			refused("Invalid initial lifecycle observation", { complete = true })
			refused("Invalid initial lifecycle observation", nil, function(w) w.emit("system", "lock", "boundary") end)
		end)

		helpers.it("refuses an observation that is not the second receipt after the binding", function()
			local w = world()
			helpers.assert_eq(w.emit("system", "initial_snapshot", "observed"), false)
			helpers.assert_contains(w.refusals[1], "Invalid initial lifecycle observation")
			w = world()
			w.emit("system", "binding", "boundary")
			helpers.assert_eq(w.emit("system", "lock", "observed"), false)
			helpers.assert_contains(w.refusals[1], "Invalid initial lifecycle observation")
		end)

		helpers.it("stops at its capacity, and refuses a receipt that is no plain table", function()
			local w = world(2).bound()
			helpers.assert_eq(w.writer("system", "lock"), false)
			helpers.assert_contains(w.refusals[1], "revision gap or exhaustion")
			for _, record in ipairs({ "receipt", setmetatable({}, {}) }) do
				local other = world()
				helpers.assert_eq(other.send("system", record), false)
				helpers.assert_contains(other.refusals[1], "Invalid lifecycle source receipt")
			end
		end)
	end)
end

--- Who may report, and what a port or a consumer can do.
local function authority_cases(helpers)
	helpers.describe("metrics.engine.capture.physical_lifecycle_conjunction: authority", function()
		helpers.it("refuses a stranger's receipt and an unknown domain", function()
			for _, case in ipairs({ { "system", {}, nil }, { "system", nil, {} }, { "pause", nil, nil } }) do
				local w = world()
				local source = w.sources.system
				helpers.assert_eq(w.owner.accept(case[1], case[2] or source.owner, case[3] or source.token,
					w.record("system", "binding", "boundary")), false)
				helpers.assert_eq(w.refusals, { "Lifecycle conjunction source owner changed" })
			end
		end)

		helpers.it("publishes nothing once a source is not the current one, before or after", function()
			local bad = { identity = { function() return {} end, function() error("gone") end },
				current = { function() return false end, function() return 1 end, function() error("gone") end } }
			for name, answers in pairs(bad) do
				local why = name == "identity" and "Lifecycle source identity changed"
					or "Lifecycle source authority is unavailable"
				for _, answer in ipairs(answers) do
					local w = world()
					w.port["engine." .. name] = answer
					helpers.assert_eq(w.emit("system", "binding", "boundary"), false, name)
					helpers.assert_eq({ w.refusals, #w.facts }, { { why }, 0 })
					w = world()
					w.receive = function() w.port["engine." .. name] = answer return true end
					helpers.assert_eq(w.emit("system", "binding", "boundary"), false, name .. " after")
					helpers.assert_eq(w.refusals, { why })
				end
			end
		end)

		helpers.it("retires when its consumer does not acknowledge, or reports from inside", function()
			for _, receive in ipairs({ function() return false end, function() return "yes" end,
				function() error("broken") end }) do
				local w = world()
				w.receive = receive
				helpers.assert_eq(w.emit("system", "binding", "boundary"), false)
				helpers.assert_contains(w.refusals[1], "Lifecycle facts subscriber refused or revoked")
			end
			local w, inner = world(), nil
			w.receive = function() inner = w.emit("engine", "binding", "boundary") return true end
			helpers.assert_eq(w.emit("system", "binding", "boundary"), false)
			helpers.assert_eq({ inner, w.refusals }, { false, { "Lifecycle conjunction reentered" } })
		end)

		helpers.it("keeps a refusal listener from detaching or retiring it on the spot", function()
			local w = world()
			local inner
			w.on_refused = function()
				inner = { w.owner.detach(), w.owner.retired(), w.emit("engine", "binding", "boundary") }
			end
			w.port["engine.current"] = function() return false end
			w.emit("system", "binding", "boundary")
			helpers.assert_eq(inner, { false, false, false })
			helpers.assert_nil(w.sources.system.detached)
		end)
	end)
end

--- Stop, detach and retirement.
local function retirement_cases(helpers)
	helpers.describe("metrics.engine.capture.physical_lifecycle_conjunction: retirement", function()
		helpers.it("is retired only once stopped and both sources are", function()
			local w = world().bound()
			helpers.assert_eq(w.owner.retired(), false, "still active")
			helpers.assert_eq(w.owner.stop(), true)
			helpers.assert_eq(w.emit("system", "lock", "boundary"), false)
			helpers.assert_eq(w.refusals, {}, "a stopped conjunction reports nothing")
			helpers.assert_eq(w.owner.retired(), false, "not detached")
			helpers.assert_eq(w.owner.detach(), true)
			helpers.assert_eq({ w.sources.engine.detached, w.sources.system.detached }, { 1, 1 })
			helpers.assert_eq(w.owner.retired(), true)
			w.port["engine.retired"] = function() return false end
			helpers.assert_eq(w.owner.retired(), true, "retirement is final")
			helpers.assert_eq({ w.owner.stop(), w.owner.detach() }, { false, false })
			helpers.assert_eq(w.emit("system", "lock", "boundary"), false)
		end)

		helpers.it("waits for both sources to detach and to report it", function()
			for _, port in ipairs({ "engine.detach", "system.detach" }) do
				for _, answer in ipairs({ function() return false end, function() error("busy") end }) do
					local w = world()
					w.port[port] = answer
					helpers.assert_eq(w.owner.detach(), false, port)
				end
			end
			for _, port in ipairs({ "engine.retired", "system.retired" }) do
				for _, answer in ipairs({ function() return false end, function() return 1 end,
					function() error("busy") end }) do
					local w = world()
					w.owner.detach()
					w.port[port] = answer
					helpers.assert_eq(w.owner.retired(), false, port)
					w.port[port] = nil
					helpers.assert_eq(w.owner.retired(), true, port)
				end
			end
		end)

		helpers.it("does not retire from inside one of its own retirement questions", function()
			for _, method in ipairs({ "detach", "retired" }) do
				local w = world()
				local inner
				w.port["engine." .. method] = function()
					w.port["engine." .. method] = nil
					inner = w.owner.retired()
					return true
				end
				w.sources.engine.detached = 1
				local outer
				if method == "detach" then outer = w.owner.detach() else w.owner.stop() outer = w.owner.retired() end
				helpers.assert_eq({ inner, outer }, { false, false }, method)
			end
		end)
	end)
end

--- How a conjunction is built.
local function construction_cases(helpers)
	helpers.describe("metrics.engine.capture.physical_lifecycle_conjunction: construction", function()
		helpers.it("takes two exact subscriptions, a bounded capacity and two ports", function()
			local function nothing() return true end
			local function refused(why, sources, capacity, receive, on_refused)
				local ok, failure = pcall(Conjunction.new, sources, capacity, receive, on_refused)
				helpers.assert_eq(ok, false, why)
				helpers.assert_contains(tostring(failure), why)
			end
			local good = world().sources
			for _, capacity in ipairs({ 0, -1, 1.5, 4097, "8", math.huge }) do
				refused("Invalid lifecycle conjunction sources or capacity", good, capacity, nothing, nothing)
			end
			for _, sources in ipairs({ "sources", setmetatable({}, {}) }) do
				refused("Invalid lifecycle conjunction sources or capacity", sources, 8, nothing, nothing)
			end
			refused("Missing lifecycle conjunction ports", good, 8, nil, nothing)
			refused("Missing lifecycle conjunction ports", good, 8, nothing, "tell")
			for _, key in ipairs({ "owner", "token", "scope" }) do
				for _, bad in ipairs({ "x", setmetatable({}, {}) }) do
					local sources = world().sources
					sources.system[key] = bad
					refused("Missing exact lifecycle subscription: system", sources, 8, nothing, nothing)
				end
			end
			for _, port in ipairs({ "identity", "current", "detach", "retired" }) do
				local sources = world().sources
				sources.engine.scope[port] = nil
				refused("Missing lifecycle subscription port: " .. port, sources, 8, nothing, nothing)
			end
			Conjunction.new(good, 4096, nothing, nothing)
		end)
	end)
end

--- Registers the contract cases.
--- @param helpers table The driver's test helpers.
function M.register(helpers)
	facts_cases(helpers)
	refusal_cases(helpers)
	observation_cases(helpers)
	authority_cases(helpers)
	retirement_cases(helpers)
	construction_cases(helpers)
end

M.world = world

return M
