--- _shared/tests/lua/metrics/typing/physical_authority_contract.lua

--- ==============================================================================
--- MODULE: Physical Authority Withdrawal Contract
--- DESCRIPTION:
--- Permission to record a key press can be withdrawn by the very code that is
--- being asked about it: a lazy answer, a persistence predicate that closes or
--- completes its own writer. These cases pin that nothing is allowed afterwards.
--- ==============================================================================

local M = {}

local Context = require("metrics.engine.capture.physical_accepted_context")
local Channel = require("metrics.engine.capture.physical_context_observation")

local ALL = { "app", "window", "secure" }

--- A projection whose history answers with `resolve`.
local function projection_over(resolve)
	local projection
	projection = Context.new({}, {
		current = function() return true end,
		revision = function() return 1 end,
		convert = function(ticks) return tonumber(ticks) end,
		resolve_interval = function() return resolve(function() projection.stop() end) end,
		calendar = function() return "2026-11-10 09:08:07.006" end,
		on_refused = function() end,
	})
	return projection
end

--- A table that revokes through `revoke` when the field `key` is first read.
local function lazy(key, value, revoke)
	return setmetatable({}, { __index = function(_, asked)
		if asked ~= key then return nil end
		revoke()
		return value
	end })
end

--- One channel, its receipts and its refusals.
local function channel_world(correlated)
	local w = { now = 0, records = {}, refusals = {} }
	w.channel = Channel.new(64, function() w.now = w.now + 1; return w.now end,
		function(record) w.records[#w.records + 1] = record; return true end,
		function(reason) w.refusals[#w.refusals + 1] = reason end, correlated)
	return w
end

local function state(pid)
	return { active_app_name = "Kate", active_app_bundle = "org.kde.kate", active_app_path = "/Apps/Kate.app",
		active_app_pid = pid or 42, is_private_window = false, is_secure_field = false }
end

--- Begins a writer and gives it the evidence listed in `marks`.
local function opened(w, source, marks)
	local ticket = w.channel.begin(source)
	for _, component in ipairs(marks or ALL) do w.channel.mark(ticket, component, true) end
	return ticket
end

--- An answer that withdraws the permission while it is being read.
local function projection_cases(helpers)
	helpers.describe("metrics.engine.capture.physical_accepted_context: withdrawn by the answer itself", function()
		helpers.it("denies a press whose history stops the projection while its verdict is read", function()
			local calls = 0
			local projection = projection_over(function(stop)
				calls = calls + 1
				if calls == 1 then return { allowed = true, app = { name = "kate" } } end
				return { allowed = true, app = lazy("name", "kate", stop) }
			end)
			helpers.assert_eq(projection.context("1"), { allowed = false })
			local held = projection_over(function(stop) return lazy("allowed", true, stop) end)
			helpers.assert_eq(held.context_interval("1", "2"), { allowed = false })
		end)
	end)
end

--- A persistence predicate that ends the writer it is judging.
local function predicate_cases(helpers)
	helpers.describe("metrics.engine.capture.physical_context_observation: the predicate ends the writer", function()
		helpers.it("publishes one completion when the predicate finishes the writer itself", function()
			local w = channel_world()
			local ticket, depth = opened(w, "activation"), 0
			local inner
			local function persist()
				depth = depth + 1
				if depth == 1 then inner = w.channel.finish(ticket, state(), false, persist) end
				return true
			end
			helpers.assert_eq(w.channel.finish(ticket, state(), false, persist), false)
			helpers.assert_eq({ inner, #w.records }, { true, 2 }, "one boundary, one completion")
		end)

		helpers.it("asks nothing and publishes nothing for complete evidence once closed", function()
			local w = channel_world()
			local ticket = opened(w, "activation")
			w.channel.close()
			local asked = 0
			local function persist() asked = asked + 1; return true end
			helpers.assert_eq(w.channel.finish(ticket, state(), false, persist), false)
			helpers.assert_eq({ asked, #w.records }, { 0, 1 })
		end)
	end)
end

--- What a channel may assume before it has seen it.
local function evidence_cases(helpers)
	helpers.describe("metrics.engine.capture.physical_context_observation: nothing is known in advance", function()
		helpers.it("stays incomplete when a first writer proves all but one piece", function()
			local cases = {
				{ "private", { "window", "secure" }, "the application" },
				{ "secure_field", { "app", "secure" }, "the window" },
				{ "private", { "app", "window" }, "the secure field" },
			}
			for _, case in ipairs(cases) do
				local w = channel_world()
				local ticket = opened(w, case[1], case[2])
				w.channel.finish(ticket, state(), false, function() return true end)
				helpers.assert_eq(w.records[#w.records].complete, false, case[3] .. " was never read")
			end
		end)

		helpers.it("correlates the first process id like any other", function()
			local w = channel_world(true)
			local ticket = opened(w, "activation")
			w.channel.mark_app_pid(ticket, 1)
			w.channel.mark_window_pid(ticket, 1)
			w.channel.finish(ticket, state(1), false, function() return true end)
			helpers.assert_eq({ w.records[#w.records].complete, w.records[#w.records].correlated }, { true, true })
		end)
	end)
end

--- Registers the contract cases.
--- @param helpers table The driver's test helpers.
function M.register(helpers)
	projection_cases(helpers)
	predicate_cases(helpers)
	evidence_cases(helpers)
end

return M
