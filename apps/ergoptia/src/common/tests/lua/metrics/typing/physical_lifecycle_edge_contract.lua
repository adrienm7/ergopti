--- common/tests/lua/metrics/typing/physical_lifecycle_edge_contract.lua

--- ==============================================================================
--- MODULE: Lifecycle Writer Observation Edge Contract
--- DESCRIPTION:
--- What a lifecycle observer asks for nothing once it cannot publish, what it
--- hands on untouched to a writer it does not watch, and what a failed clock or
--- snapshot is never believed for.
--- ==============================================================================

local M = {}

local Base = require("tests.lua.metrics.typing.physical_lifecycle_contract")
local Observation = require("metrics.engine.capture.physical_lifecycle_observation")

local world, fields = Base.world, Base.fields

--- A snapshot that counts how often it is read.
local function counted(w)
	local seen = { reads = 0 }
	seen.read = function() seen.reads = seen.reads + 1 return fields(w.domain) end
	return seen
end

local function clock_cases(helpers)
	helpers.describe("metrics.engine.capture.physical_lifecycle_observation: a failed clock", function()
		helpers.it("is never believed, whatever its error holds", function()
			for _, clock in ipairs({ function() error(99) end, function() return 2.5 end }) do
				local w = world()
				w.clock = clock
				local _, reason = w.bind()
				helpers.assert_eq({ reason, #w.records, w.refusals },
					{ "Lifecycle bootstrap refused", 0, { "Invalid or unordered native lifecycle clock" } })
			end
		end)

		helpers.it("lets no snapshot be read, at the start or after a writer", function()
			local w = world()
			local seen = counted(w)
			w.clock = function() return 1 end
			w.bind(64, seen.read)
			helpers.assert_eq(seen.reads, 0, "initial observation")
			for _, finish in ipairs({ false, true }) do
				w = world()
				seen = counted(w)
				w.bind()
				if finish then
					local ticket = w.actor.begin("start")
					w.clock = function() return 1 end
					helpers.assert_eq(w.actor.finish(ticket, seen.read, true), false)
				else
					w.actor.run("start", function() w.clock = function() return 1 end return true end, seen.read)
				end
				helpers.assert_eq(seen.reads, 0, tostring(finish))
			end
		end)

		helpers.it("reads nothing once the budget is spent", function()
			for _, finish in ipairs({ false, true }) do
				local w = world()
				local seen = counted(w)
				w.bind(2)
				local asked = w.now
				if finish then
					local ticket = w.actor.begin("start")
					asked = w.now
					w.actor.finish(ticket, seen.read, true)
				else
					w.actor.run("start", function() asked = w.now return true end, seen.read)
				end
				helpers.assert_eq({ seen.reads, w.now - asked }, { 0, 0 }, tostring(finish))
			end
		end)

		helpers.it("is not asked for a subscription that ended during the writer", function()
			for _, finish in ipairs({ false, true }) do
				local w = world()
				w.bind()
				local asked
				local function leave()
					w.actor.unbind(w.owner, w.token)
					asked = w.now
					return true
				end
				if finish then
					local ticket = w.actor.begin("start")
					leave()
					helpers.assert_eq(w.actor.finish(ticket, w.snapshot(), true), false)
				else
					w.actor.run("start", leave, w.snapshot())
				end
				helpers.assert_eq(w.now, asked, tostring(finish))
			end
		end)
	end)
end

local function returns(...) return ... end

local function writer_cases(helpers)
	helpers.describe("metrics.engine.capture.physical_lifecycle_observation: what a writer keeps", function()
		helpers.it("hands a writer its arguments when it reenters", function()
			local w = world()
			w.bind()
			local got
			w.actor.run("start", function() got = { w.actor.run("stop", returns, w.snapshot(), "a", "b") } return true end,
				w.snapshot())
			helpers.assert_eq(got, { "a", "b" })
			w = world()
			w.bind()
			local receive, answered = w.receive, nil
			w.receive = function(record)
				if not answered then answered = true answered = { w.actor.run("stop", returns, w.snapshot(), "c", "d") } end
				return receive(record)
			end
			w.actor.run("start", returns, w.snapshot())
			helpers.assert_eq(answered, { "c", "d" })
			w = world()
			w.bind()
			local inner
			w.actor.run("start", function()
				w.actor.unbind(w.owner, w.token)
				w.bind(64, nil, {})
				inner = { w.actor.run("stop", returns, w.snapshot(), "e", "f") }
				return true
			end, w.snapshot())
			helpers.assert_eq(inner, { "e", "f" })
		end)

		helpers.it("hands a writer its arguments while a binding is published", function()
			local w = world()
			local receive, got = w.receive, nil
			w.receive = function(record)
				got = got or { w.actor.run("stop", returns, w.snapshot(), "g", "h") }
				return receive(record)
			end
			w.bind()
			helpers.assert_eq(got, { "g", "h" })
		end)

		helpers.it("leaves its place to the subscriber that took it during the first notice", function()
			local w = world()
			local heir, receive, given_up = {}, w.receive, false
			w.receive = function(record, token)
				if given_up then return receive(record) end
				given_up = true
				helpers.assert_eq(w.actor.unbind(w.owner, token), true)
				w.bind(64, nil, heir)
				return true
			end
			helpers.assert_nil((w.bind()))
			helpers.assert_eq({ w.actor.bind({}, 64, receive) }, { nil, "Lifecycle observer already owned" })
			helpers.assert_eq(w.actor.unbind(heir, w.token), true)
		end)

		helpers.it("says the budget is spent before an initial observation", function()
			local w = world()
			w.bind(1, w.snapshot())
			helpers.assert_eq(w.refusals, { "Lifecycle receipt budget exhausted" })
		end)
	end)
end

local function writer_more_cases(helpers)
	helpers.describe("metrics.engine.capture.physical_lifecycle_observation: what a writer keeps", function()
		helpers.it("takes a writer of the same source for a reentry unless the event is bridged", function()
			local w = world()
			w.bind()
			w.actor.run("start", function() w.run("start", true) return true end, w.snapshot())
			helpers.assert_eq(w.refusals, { "Lifecycle writer reentered" })
			w = world("system")
			w.bind()
			local event = Observation.system_event({ screensDidUnlock = 6 }, 6)
			w.actor.bridge(event, returns, function()
				w.actor.run(event, returns, w.snapshot())
				return fields("system")
			end, true)
			helpers.assert_eq(w.refusals, { "Lifecycle writer reentered" }, "the child is taken only while the writer runs")
		end)

		helpers.it("does not count a child that failed, whatever it raised", function()
			local w = world("system")
			w.bind()
			local event = Observation.system_event({ screensDidUnlock = 6 }, 6)
			w.actor.bridge(event, function()
				pcall(w.actor.run, event, function() error(true, 0) end, w.snapshot())
				return true
			end, w.snapshot())
			helpers.assert_eq(w.last().complete, false)
		end)

		helpers.it("keeps a bridged subscription unretired while its writer runs", function()
			local w = world()
			w.bind()
			local during
			w.actor.bridge("start", function()
				w.actor.unbind(w.owner, w.token)
				during = w.scope.retired(w.owner, w.token)
				return true
			end, w.snapshot())
			helpers.assert_eq({ during, w.scope.retired(w.owner, w.token) }, { false, true })
		end)

		helpers.it("reports nothing for a completion reentered after the subscription ended", function()
			local w = world()
			w.bind()
			local ticket = w.actor.begin("start")
			local nested
			w.actor.finish(ticket, function()
				w.actor.unbind(w.owner, w.token)
				nested = w.actor.finish(ticket, w.snapshot(), true)
				return fields("engine")
			end, true)
			helpers.assert_eq({ nested, w.refusals, w.observed }, { false, {}, {} })
		end)

		helpers.it("believes no snapshot that raised or answered no table", function()
			local answers = { function() error(fields("engine")) end, function() return "state" end }
			for index, answer in ipairs(answers) do
				local w = world()
				w.bind()
				w.actor.run("start", function() return true end, answer)
				helpers.assert_eq({ w.last().fields_complete, w.refusals }, { false, {} }, index)
				helpers.assert_eq(w.actor.finish(w.actor.begin("stop"), answer, true), true)
				helpers.assert_eq({ w.last().fields_complete, w.refusals }, { false, {} }, index)
			end
		end)
	end)
end

--- Registers the contract cases.
--- @param helpers table The driver's test helpers.
function M.register(helpers)
	clock_cases(helpers)
	writer_cases(helpers)
	writer_more_cases(helpers)
end

return M
