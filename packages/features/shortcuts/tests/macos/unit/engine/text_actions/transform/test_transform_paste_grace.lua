--- tests/unit/shortcuts/engine/text_actions/transform/test_transform_paste_grace.lua

--- ==============================================================================
--- MODULE: Transform Paste Grace Settlement
--- DESCRIPTION:
--- A handed-off paste keeps its clipboard for the rest of its delay even when the
--- action is quiesced, through one retained timer; before the handoff nothing is
--- owed.
--- ==============================================================================

local helpers = require("tests.helpers")

--- Installs the settlement hook on a fresh owner with recording ports.
--- @param owner_fields table|nil Initial owner state.
local function grace(owner_fields)
	local world = { clock = 0, cancelled = {}, refuse = {}, natives = 0, scheduled = {}, settles = 0,
		armed = true, returns_entry = true, registers = false }
	local owner = { timers = {}, clipboard_owned = true, synthetic_pending = false }
	for key, value in pairs(owner_fields or {}) do owner[key] = value end
	world.owner = owner
	local ports = {
		now = function() return world.clock end,
		cancel = function(entry)
			world.cancelled[#world.cancelled + 1] = entry.id
			if world.on_cancel then world.on_cancel() end
			return world.refuse[entry.id] ~= true
		end,
		cancel_native = function(tx)
			world.natives = world.natives + 1
			world.native_tx = tx
			if world.native_stops then owner.synthetic_pending = false end
		end,
		schedule = function(delay, callback)
			local entry = { id = 100 + #world.scheduled }
			world.scheduled[#world.scheduled + 1] = { delay = delay, callback = callback, entry = entry }
			if world.registers then owner.timers[entry.id] = entry end
			return world.armed, nil, world.returns_entry and entry or nil
		end,
		settle = function() world.settles = world.settles + 1 end,
	}
	require("shortcuts.engine.actions.text_transform_grace").install(owner, ports)
	return world
end

--- @return table Both results of one quiesce, absent ones included.
local function quiesce(world)
	return table.pack(world.owner.on_quiesce(world.owner))
end

local function assert_waiting(world, label)
	local result = quiesce(world)
	helpers.assert_eq(result[1], true, label)
	helpers.assert_eq(result[2], false, label)
end

local function assert_free(world, label)
	local result = quiesce(world)
	helpers.assert_eq(result.n, 1, label)
	helpers.assert_eq(result[1], false, label)
	helpers.assert_nil(world.owner.transform_restore_after, label)
end

helpers.describe("transform grace: nothing handed off", function()
	helpers.it("leaves the ordinary settlement in charge", function()
		for index, deadline in ipairs({ false, -1, 0 }) do
			local world = grace({ transform_restore_after = deadline or nil })
			world.owner.timers[1] = { id = 1 }
			assert_free(world, "deadline case " .. index)
			helpers.assert_eq(#world.cancelled, 0)
			helpers.assert_eq(world.natives, 0)
			helpers.assert_eq(#world.scheduled, 0)
		end
	end)

	helpers.it("waits for a native payload that refuses to stop, then retries", function()
		local tx = {}
		local world = grace({ synthetic_pending = true, synthetic_tx = tx })
		assert_waiting(world, "first")
		assert_waiting(world, "second")
		helpers.assert_eq(world.natives, 2)
		helpers.assert_true(world.native_tx == tx)
		world.native_stops = true
		assert_free(world, "stopped payload")
		helpers.assert_eq(#world.scheduled, 0)
	end)
end)

helpers.describe("transform grace: after the paste handoff", function()
	helpers.it("cancels every business timer and arms one cleanup for the remainder", function()
		local world = grace({ transform_restore_after = 0.4 })
		local grace_entry = { id = 9 }
		world.owner.timers = { [1] = { id = 1 }, [2] = { id = 2 }, [3] = { id = 3 }, [9] = grace_entry }
		world.owner.transform_grace_entry = grace_entry
		assert_waiting(world, "armed grace")
		table.sort(world.cancelled)
		helpers.assert_eq(world.cancelled, { 1, 2, 3 }, "the grace timer itself survives")
		helpers.assert_eq(world.owner.completion_only, true)
		helpers.assert_eq(#world.scheduled, 0, "the retained grace entry is reused")
		helpers.assert_eq(world.natives, 0)
		helpers.assert_eq(world.owner.transform_restore_after, 0.4)
	end)

	helpers.it("schedules the remaining delay once and settles when it fires", function()
		for _, shape in ipairs({
			{ name = "armed", armed = true },
			{ name = "retained although refused", armed = false, registers = true },
		}) do
			local world = grace({ transform_restore_after = 1.4 })
			world.clock = 1
			world.armed, world.registers = shape.armed, shape.registers
			assert_waiting(world, shape.name)
			assert_waiting(world, shape.name)
			helpers.assert_eq(#world.scheduled, 1, shape.name)
			helpers.assert_true(math.abs(world.scheduled[1].delay - 0.4) < 1e-9, shape.name)
			helpers.assert_true(world.owner.transform_grace_entry == world.scheduled[1].entry, shape.name)
			world.scheduled[1].callback()
			helpers.assert_eq(world.settles, 1)
			world.clock = 1.4
			assert_free(world, shape.name)
		end
	end)

	helpers.it("retries a grace timer the scheduler never retained", function()
		for _, returns_entry in ipairs({ true, false }) do
			local world = grace({ transform_restore_after = 0.4 })
			world.armed, world.returns_entry = false, returns_entry
			assert_waiting(world, "refused")
			helpers.assert_nil(world.owner.transform_grace_entry)
			assert_waiting(world, "refused again")
			helpers.assert_eq(#world.scheduled, 2)
		end
	end)

	helpers.it("arms nothing while a business timer refuses to stop", function()
		local world = grace({ transform_restore_after = 0.4 })
		world.owner.timers = { [1] = { id = 1 } }
		world.refuse[1] = true
		assert_waiting(world, "refused timer")
		assert_waiting(world, "refused timer again")
		helpers.assert_eq(#world.scheduled, 0)
		helpers.assert_eq(#world.cancelled, 2)
		helpers.assert_nil(world.owner.completion_only)
		world.refuse[1] = nil
		assert_waiting(world, "stopped")
		helpers.assert_eq(#world.scheduled, 1)
	end)

	helpers.it("owes no delay without a borrowed clipboard or time left", function()
		local unowned = grace({ transform_restore_after = 0.4, clipboard_owned = false })
		assert_free(unowned, "unowned clipboard")
		local elapsed = grace({ transform_restore_after = 0, synthetic_pending = true })
		elapsed.native_stops = true
		assert_free(elapsed, "elapsed delay")
		helpers.assert_eq(#elapsed.scheduled, 0)
		local never = grace({ synthetic_pending = true })
		never.native_stops = true
		assert_free(never, "no handoff")
		helpers.assert_eq(#never.scheduled, 0)
	end)
end)

helpers.describe("transform grace: after the paste handoff, part 2", function()
	helpers.it("settles again for a later handoff after it was free", function()
		local world = grace({ transform_restore_after = 0.4 })
		world.owner.transform_restore_after = 0
		world.owner.synthetic_pending, world.native_stops = true, true
		assert_free(world, "first handoff")
		world.owner.transform_restore_after = 0.4
		assert_waiting(world, "second handoff")
		helpers.assert_eq(#world.scheduled, 1)
	end)

	helpers.it("answers a re-entrant quiesce without starting over", function()
		local world = grace({ transform_restore_after = 0.4 })
		world.owner.timers = { [1] = { id = 1 } }
		local inner
		world.on_cancel = function() inner = inner or quiesce(world) end
		assert_waiting(world, "outer")
		helpers.assert_eq(inner[1], true)
		helpers.assert_eq(inner[2], false)
		helpers.assert_eq(#world.cancelled, 1, "the inner call cancels nothing")
	end)
end)
