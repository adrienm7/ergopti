--- tests/unit/ai/adapters/test_native_python_probe_reentrancy.lua

--- ==============================================================================
--- MODULE: Retained Python Header Probe Reentrancy And Late Deadlines
--- DESCRIPTION:
--- Pins the probe against native observers that fire synchronously or late,
--- against deadlines or clock failures that happen between two of its steps,
--- and against a cached proof being reused for another request.
--- ==============================================================================

local helpers = require("tests.helpers")
local Probe = require("tests.support.ai.native_probe_fixture")
local NAMESPACE = Probe.NAMESPACE
local CANDIDATE = Probe.CANDIDATE
local ARM_HEADER = Probe.ARM_HEADER
local with_probe = Probe.with_hooked_probe

local function get(probe, candidate, namespace, architecture)
	return probe.get(candidate or CANDIDATE, namespace or NAMESPACE, architecture or "arm64")
end

local function finish(world, index)
	local handle = world.spawns[index or #world.spawns]
	handle.settled = true
	handle.done(0, ARM_HEADER, "")
end

--- Settles a pending probe whose clock moves during the settlement re-read.
local function settle_with(change)
	local path, spawns
	with_probe(function(probe, world)
		get(probe)
		world.resolve_hook = function() change(world) end
		finish(world)
		world.resolve_hook, world.clock = nil, 101
		path = get(probe)
		spawns = #world.spawns
	end)
	return path, spawns
end

local OTHER = NAMESPACE .. "bin/python3"

--- Proves the default request, then expects `request` to start a new probe.
local function reprobes(request, label)
	with_probe(function(probe, world)
		world.resolved[CANDIDATE], world.resolved[OTHER] = CANDIDATE, CANDIDATE
		get(probe)
		finish(world)
		helpers.assert_eq(get(probe), CANDIDATE)
		local path, state = request(probe, world)
		helpers.assert_nil(path, label)
		helpers.assert_eq(state, "pending", label)
		helpers.assert_eq(#world.spawns, 2, label)
	end)
end

helpers.describe("native header probe synchronous observers", function()
	helpers.it("does not settle a task observed as settled while it is still being acquired", function()
		with_probe(function(probe, world)
			world.born_settled, world.observe_at_once = true, true
			local released
			world.after_hook = function() released = probe._active_tasks[world.spawns[1]] ~= true end
			get(probe)
			helpers.assert_eq(released, false, "the task stays pinned until acquisition finishes")
			helpers.assert_eq(world.started, 1)
			helpers.assert_nil(next(probe._active_tasks))
		end)
	end)

	helpers.it("ignores the timer notification raised by its own cancellation", function()
		with_probe(function(probe, world)
			get(probe)
			world.cancel_notifies = true
			local notified = 0
			probe.onSettled(function() notified = notified + 1 end)
			finish(world)
			helpers.assert_eq(world.timers[1].cancels, 1)
			helpers.assert_eq(notified, 1)
		end)
	end)

	helpers.it("ignores a late observer of a retired probe while its successor is pending", function()
		with_probe(function(probe, world)
			get(probe)
			local first = world.spawns[1]
			probe.cancel()
			finish(world)
			helpers.assert_eq(select(2, get(probe)), "pending")
			helpers.assert_eq(#world.spawns, 2)
			local notified = 0
			probe.onSettled(function() notified = notified + 1 end)
			first.observer()
			helpers.assert_eq(notified, 0)
			helpers.assert_eq(probe._active_tasks[world.spawns[2]], true)
		end)
	end)
end)

helpers.describe("native header probe late deadline", function()
	helpers.it("caches nothing when the deadline is reached during the settlement re-read", function()
		for _, clock in ipairs({ 130, 131, false }) do
			local path, spawns = settle_with(function(world) world.clock = clock end)
			helpers.assert_nil(path)
			helpers.assert_eq(spawns, 2, "an expired proof is probed again: " .. tostring(clock))
		end
		local path, spawns = settle_with(function(world) world.clock = 129 end)
		helpers.assert_eq(path, CANDIDATE)
		helpers.assert_eq(spawns, 1)
	end)

	helpers.it("answers no path for a file that vanished before settlement", function()
		with_probe(function(probe, world)
			get(probe)
			world.vanished = true
			local notified = 0
			probe.onSettled(function() notified = notified + 1 end)
			finish(world)
			helpers.assert_eq(notified, 1)
			world.vanished = false
			helpers.assert_nil(get(probe))
			helpers.assert_eq(#world.spawns, 1)
		end)
	end)

	helpers.it("spawns nothing when the deadline passes while the file is read", function()
		for _, clock in ipairs({ 130, false }) do
			with_probe(function(probe, world)
				world.resolve_hook = function() world.clock = clock end
				helpers.assert_nil(get(probe))
				helpers.assert_eq(#world.spawns, 0, tostring(clock))
			end)
		end
	end)

	helpers.it("does not return a cached proof once the deadline passed reading the file", function()
		with_probe(function(probe, world)
			get(probe)
			finish(world)
			world.resolve_hook = function() world.clock = 130 end
			helpers.assert_nil(get(probe))
		end)
	end)
end)

helpers.describe("native header probe deadline before start", function()
	helpers.it("arms no timer and starts nothing when no time is left after construction", function()
		for _, clock in ipairs({ 130, 140, false }) do
			with_probe(function(probe, world)
				world.spawn_hook = function() world.clock = clock end
				get(probe)
				helpers.assert_eq(#world.timers, 0, tostring(clock))
				helpers.assert_eq(world.started, 0, tostring(clock))
				helpers.assert_eq(world.terminated, 1, tostring(clock))
			end)
		end
	end)

	helpers.it("starts nothing when the deadline passes while the timer is armed", function()
		for _, clock in ipairs({ 130, 140, false }) do
			with_probe(function(probe, world)
				world.after_hook = function() world.clock = clock end
				get(probe)
				helpers.assert_eq(world.started, 0, tostring(clock))
				helpers.assert_eq(world.terminated, 1, tostring(clock))
			end)
		end
	end)

	helpers.it("refuses an admission budget that is not a finite positive number", function()
		for _, budget in ipairs({ math.huge, -1, "30" }) do
			with_probe(function(probe, world)
				helpers.assert_nil(get(probe))
				helpers.assert_eq(#world.spawns, 0, tostring(budget))
			end, { budget = budget })
		end
	end)
end)

helpers.describe("native header probe cache identity", function()
	helpers.it("never reuses a proof for another architecture, candidate, root or target", function()
		reprobes(function(probe) return get(probe, nil, nil, "x86_64") end, "architecture")
		reprobes(function(probe) return get(probe, OTHER) end, "candidate")
		reprobes(function(probe) return get(probe, nil, "/home/me/python/") end, "namespace")
		reprobes(function(probe, world)
			world.resolved[CANDIDATE] = NAMESPACE .. "bin/replaced"
			return get(probe)
		end, "resolved target")
	end)
end)

return true
