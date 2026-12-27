--- tests/unit/diagnostics/ui/test_native_pool_probe_late_deliveries.lua

--- ==============================================================================
--- MODULE: Native Pool Probe Late Deliveries And Retention Controls
--- DESCRIPTION:
--- The evaluations are handed over by reference with the receipt, so an answer
--- the runtime delivers twice must not rewrite them, and a failing publication
--- must not publish again. The retention control taken
--- before closing must not credit a business owner that only a pending finalizer
--- still keeps, or its later collection would prove nothing.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.diagnostics.native_pool_world")

-- The slots stay reachable, as a native registry does: only the finalizer empties them.
local registries = {}

--- Keeps one function only until the next finalizer pass empties its slot.
local function held_until_finalize(value)
	local registry = { value = value }
	registries[#registries + 1] = registry
	setmetatable({}, { __gc = function() registry.value = nil end })
end

--- Runs a probe with the collector paused, so only its own collections run.
local function run(kind, faults)
	collectgarbage("stop")
	local ok, world = pcall(function()
		local started = World.start(kind, faults)
		World.drain(started)
		return started
	end)
	collectgarbage("restart")
	assert(ok, world)
	return world
end

local function watched_business(_, _, seen)
	held_until_finalize(seen.weak.receiver or seen.weak.callback)
end

local RETENTION = {
	layout = { reason = "healthy business retention absent", faults = { snapshot = function(world, session, seen)
		seen.weak.receiver = function() end
		watched_business(world, session, seen)
	end } },
	permission = { reason = "healthy retention absent", faults = { snapshot = function(world, session, seen)
		seen.weak.receiver = function() end
		watched_business(world, session, seen)
	end } },
	picker = { reason = "healthy callback retention control absent", faults = { opened = function(_, session)
		held_until_finalize(session.callback)
		session.callback = nil
	end } },
}

for _, kind in ipairs({ "layout", "permission", "picker" }) do
	helpers.describe(kind .. " pool probe late deliveries", function()
		helpers.it("keeps the published evaluations when an answer is delivered twice", function()
			local world = run(kind)
			helpers.assert_eq(world.receipt.status, "ok", table.concat(world.receipt.errors, " | "))
			local published = #world.evaluations
			helpers.assert_true(#world.completions > 0, "no answer to deliver again")
			for _, deliver in ipairs(world.completions) do deliver() end
			helpers.assert_eq(#world.evaluations, published, "a late answer rewrote the published evaluations")
			helpers.assert_eq(#world.receipt.errors, 0)
		end)

		helpers.it("publishes once when the publication itself raises", function()
			local calls = 0
			run(kind, { done = function()
				return function()
					calls = calls + 1
					error("publication refused")
				end
			end })
			helpers.assert_eq(calls, 1)
		end)

		helpers.it("refuses a business owner that only a finalizer still keeps", function()
			local case = RETENTION[kind]
			local world = run(kind, case.faults)
			helpers.assert_eq(world.receipt.status, "error")
			local said = tostring(world.receipt.errors[1])
			helpers.assert_true(said:find(case.reason, 1, true) ~= nil, said)
		end)
	end)
end

helpers.describe("permission pool probe settings retention", function()
	helpers.it("does not pin the settings callback it is checking", function()
		local world = run("permission", { snapshot = function(_, session)
			-- The product gives the callback up: only a finalizer still keeps it.
			held_until_finalize(session.callback)
			session.callback = nil
		end })
		helpers.assert_eq(world.receipt.status, "error")
		local said = tostring(world.receipt.errors[1])
		helpers.assert_true(said:find("healthy retention absent", 1, true) ~= nil, said)
	end)
end)
