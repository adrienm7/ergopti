--- _shared/tests/lua/metrics/typing/physical_coordinator_end_contract.lua

--- ==============================================================================
--- MODULE: History Coordinator Binding and Retirement Contract
--- DESCRIPTION:
--- What the coordinator is built from, what a writer that cannot be bound leaves,
--- and how it lets go: every owner must acknowledge before it is retired.
--- ==============================================================================

local M = {}

local World = require("tests.lua.metrics.typing.physical_history_world")
local Coordinator = require("metrics.engine.capture.physical_history_coordinator")

local PREPARATION = "History binding preparation failed"
local function raise() error("gone", 0) end
local function no() return false end

--- What construction demands.
local function construction_cases(helpers)
	local function failed(why, ...)
		local ok, failure = pcall(Coordinator.new, ...)
		helpers.assert_eq(ok, false, why)
		helpers.assert_contains(tostring(failure), why)
	end
	local function dependencies() return World.new().dependencies end

	helpers.describe("metrics.engine.capture.physical_history_coordinator: construction", function()
		helpers.it("takes an owner, a bounded capacity and every port", function()
			local ownership = "Invalid physical history coordinator ownership or budget"
			local good = dependencies()
			helpers.assert_eq(Coordinator.MAX_HISTORY, 4096)
			failed(ownership, "owner", 8, good)
			failed(ownership, setmetatable({}, {}), 8, good)
			for _, capacity in ipairs({ 0, -1, 1.5, 4097, "8" }) do failed(ownership, {}, capacity, good) end
			Coordinator.new({}, 4096, dependencies())
			Coordinator.new({}, 1, dependencies())
			failed("Missing physical history coordinator ports", {}, 8, "ports")
			local bad = dependencies()
			bad.binders = "binders"
			failed("Missing physical history coordinator ports", {}, 8, bad)
			for _, scope in ipairs({ "capture", "clock" }) do
				bad = dependencies()
				bad[scope] = "scope"
				failed("Missing exact history subscription", {}, 8, bad)
			end
			local names = { capture = { "identity", "current", "settled" },
				clock = { "identity", "current", "read", "detach", "retired" } }
			for scope, list in pairs(names) do
				for _, name in ipairs(list) do
					bad = dependencies()
					bad[scope][name] = nil
					failed("Missing history subscription port: " .. name, {}, 8, bad)
				end
			end
			for _, name in ipairs({ "projection", "on_refused" }) do
				bad = dependencies()
				bad[name] = nil
				failed("Missing history projection or refusal observer", {}, 8, bad)
			end
			for _, name in ipairs(World.SOURCES) do
				bad = dependencies()
				bad.binders[name] = nil
				failed("Missing history writer binder: " .. name, {}, 8, bad)
			end
		end)
	end)
end

local function construction_more_cases(helpers)
	helpers.describe("metrics.engine.capture.physical_history_coordinator: construction", function()
		helpers.it("is left refused by a writer it cannot bind", function()
			for _, name in ipairs(World.SOURCES) do
				for index, answer in ipairs({ raise, function() return nil end, function() return {} end,
					function() return "token", nil, {} end,
					function()
						local token = {}
						return token, nil, { identity = function() return {} end, current = raise, detach = no, retired = no }
					end }) do
					local w = World.new({ port = { [name .. ".bind"] = answer } })
					helpers.assert_eq({ w.state(), w.reason() }, { "refused", PREPARATION }, name .. " " .. index)
				end
			end
		end)

		helpers.it("refuses a writer that hands a scope but no token", function()
			local token = {}
			local w = World.new({ port = { ["configuration.bind"] = function()
				return nil, nil, { identity = function() return token end, current = function() return true end,
					detach = no, retired = no }
			end } })
			helpers.assert_eq(w.reason(), PREPARATION, "a writer that returns no token is not acquired")
		end)

		helpers.it("is left refused by a borrowed identity or a projection that is not there", function()
			for index, port in ipairs({ { ["capture.identity"] = function() return "capture" end },
				{ ["clock.identity"] = function() return "clock" end }, { ["capture.current"] = no },
				{ projection = function() return nil end }, { projection = raise },
				{ projection = function() return {} end } }) do
				local w = World.new({ port = port })
				helpers.assert_eq(w.state(), "refused", index)
			end
			local w = World.new({ port = { ["projection.identity"] = function() return "token" end } })
			helpers.assert_eq(w.reason(), PREPARATION)
		end)
	end)
end

local OWNERS = { "projection.detach", "projection.retired", "engine.detach", "engine.retired", "system.detach",
	"system.retired", "configuration.detach", "configuration.retired", "context.detach", "context.retired",
	"pause.detach", "pause.retired", "clock.detach", "clock.retired", "capture.settled" }

local function stopped()
	local w = World.new()
	w.grant()
	w.coordinator.stop()
	return w
end

--- Letting go.
local function retirement_cases(helpers)
	helpers.describe("metrics.engine.capture.physical_history_coordinator: retirement", function()
		helpers.it("is retired only once stopped and every owner acknowledged", function()
			local w = World.new()
			w.grant()
			helpers.assert_eq(w.coordinator.retired(), false, "still running")
			helpers.assert_eq(w.calls["clock.detach"], nil)
			for _, key in ipairs(OWNERS) do
				w = stopped()
				for _, answer in ipairs({ no, raise, function() return "yes" end }) do
					w.port[key] = answer
					helpers.assert_eq(w.coordinator.retired(), false, key)
				end
				w.port[key] = nil
				helpers.assert_eq(w.coordinator.retired(), true, key)
				helpers.assert_eq(w.state(), "retired")
				helpers.assert_eq(w.coordinator.status().retained_count, 0)
				local asked = w.calls["clock.retired"]
				helpers.assert_eq(w.coordinator.retired(), true)
				helpers.assert_eq(w.calls["clock.retired"], asked, "retirement is final")
			end
		end)

		helpers.it("is not retired from inside one of its questions", function()
			for _, key in ipairs({ "projection.retired", "context.retired", "capture.settled" }) do
				local w, inner = stopped(), nil
				w.port[key] = function()
					w.port[key] = nil
					inner = w.coordinator.retired()
					return true
				end
				helpers.assert_eq(w.coordinator.retired(), false, key)
				helpers.assert_eq(inner, false)
				helpers.assert_eq(w.coordinator.retired(), true, key)
			end
		end)
	end)
end

local function retirement_more_cases(helpers)
	helpers.describe("metrics.engine.capture.physical_history_coordinator: retirement", function()
		helpers.it("waits for a receipt still being delivered", function()
			local w = World.new()
			w.grant()
			local inner
			w.port["projection.context"] = function()
				w.coordinator.stop()
				inner = w.coordinator.retired()
				return { allowed = true }
			end
			helpers.assert_eq(w.decide(), { allowed = false })
			helpers.assert_eq(inner, false)
			helpers.assert_eq(w.coordinator.retired(), true)
		end)

		helpers.it("retires what was bound before a failed binding", function()
			local w = World.new({ port = { ["engine.bind"] = raise } })
			helpers.assert_eq(w.coordinator.retired(), true)
			helpers.assert_eq(w.calls["configuration.retired"], 1)
		end)

		helpers.it("registers one completion hint with every source, once", function()
			local function hint() end
			local w = World.new()
			local ok, failure = pcall(w.coordinator.on_retirement_hint, "hint")
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(failure), "Missing history retirement hint")
			helpers.assert_eq(w.coordinator.on_retirement_hint(hint), true)
			for _, name in ipairs({ "configuration", "context", "engine", "system", "pause", "clock", "projection" }) do
				helpers.assert_eq(w.calls[name .. ".on_retired"], 1, name)
			end
			helpers.assert_eq(w.coordinator.on_retirement_hint(hint), false)
			helpers.assert_eq(w.calls["clock.on_retired"], 1)
		end)

		helpers.it("says when a source did not take the hint", function()
			for _, key in ipairs({ "configuration", "pause", "clock", "projection" }) do
				for _, answer in ipairs({ no, raise, function() return "yes" end }) do
					local w = World.new({ port = { [key .. ".on_retired"] = answer } })
					helpers.assert_eq(w.coordinator.on_retirement_hint(function() end), false, key)
					helpers.assert_eq(w.calls["clock.on_retired"], 1, "every other source is still asked")
				end
			end
			local w = World.new({ edit = function(d) d.clock.on_retired = nil end })
			helpers.assert_eq(w.coordinator.on_retirement_hint(function() end), false)
			w = World.new({ port = { ["engine.bind"] = raise } })
			helpers.assert_eq(w.coordinator.on_retirement_hint(function() end), true, "only what was bound")
			w = stopped()
			w.coordinator.retired()
			helpers.assert_eq(w.coordinator.on_retirement_hint(function() end), false, "already retired")
		end)
	end)
end

--- Registers the contract cases.
--- @param helpers table The driver's test helpers.
function M.register(helpers)
	construction_cases(helpers)
	construction_more_cases(helpers)
	retirement_cases(helpers)
	retirement_more_cases(helpers)
end

return M
