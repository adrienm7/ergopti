--- tests/unit/metrics/engine/privacy/focus/test_focus_guard_destinations.lua

--- ==============================================================================
--- MODULE: Where Generated Text May Still Go
--- DESCRIPTION:
--- An expansion or a prediction erases and types after the key that asked for
--- it. The destination it retains must lapse the moment the field, the window,
--- the rules or the worker's answer change, or text lands somewhere else.
--- ==============================================================================

local helpers = require("tests.helpers")
local it = helpers.it

local World = require("tests.support.metrics.engine.privacy.guard_world")
local Timings = require("core.timing.engine.timings")

local TARGET = "atspi::1.7:/a"

local function joined(options)
	local guard, state = World.new(options)
	if options and options.mode == "sync" then guard.refresh(true) else state.join() end
	return guard, state
end

--- Changes that must each retire whatever named the old field.
local CHANGES = {
	{ "another field", function(state) state.field.path = "/b" end },
	{ "another bus", function(state) state.field.bus = ":1.9" end },
	{ "another role", function(state) state.field.role = 62 end },
	{ "no field", function(state) state.field = nil end },
	{ "a password role", function(state) state.field.role = World.PASSWORD end },
	{ "a navigation", function(_, guard) guard.invalidate() end },
	{ "a navigation joined again", function(state, guard) guard.invalidate(); guard.refresh(true); state.join() end },
	{ "a new detector epoch", function(state) state.epoch = state.epoch + 1 end },
	{ "a stop", function(_, guard) guard.stop() end },
	{ "rules that now protect it", function(state) state.protected = true end },
}

helpers.describe("The exact field named for generated text", function()
	it("names the joined field, after a fresh answer within the short budget", function()
		local guard, state = joined()
		state.barriers = {}
		helpers.assert_eq(guard.focused_text_identity(), TARGET)
		helpers.assert_eq(state.barriers[1], Timings.ms("privacy", "focus_barrier_timeout_ms"))
		state.barriers = {}
		helpers.assert_eq(guard.focused_text_identity(7), TARGET)
		helpers.assert_eq(state.barriers[1], 7)
		helpers.assert_eq(guard.admitted_text_identity(), TARGET)
		helpers.assert_eq(#state.barriers, 1, "the admitted receipt is read from memory")
	end)

	it("names it on the synchronous desktop too", function()
		helpers.assert_eq(joined({ mode = "sync" }).focused_text_identity(), TARGET)
	end)

	for _, change in ipairs(CHANGES) do
		it("names nothing after " .. change[1], function()
			local guard, state = joined()
			state.notify = false
			assert(guard.focused_text_identity() == TARGET)
			change[2](state, guard)
			state.barriers = {}
			local named = guard.focused_text_identity()
			if change[1] == "a navigation joined again" then
				helpers.assert_eq(named, TARGET, "the new join names the field anew")
			else
				helpers.assert_nil(named)
			end
		end)
	end

	it("names nothing without a join, a watcher or a context", function()
		helpers.assert_nil(World.new().focused_text_identity())
		helpers.assert_nil(World.new({ mode = "watch" }).focused_text_identity())
		helpers.assert_nil(World.new({ mode = "probe" }).focused_text_identity())
		local guard, state = World.new()
		guard.refresh(true)
		helpers.assert_nil(guard.focused_text_identity(), "the helper has not answered")
		helpers.assert_eq(#state.barriers, 1)
	end)

	it("names nothing when the field changes under the fresh answer itself", function()
		for _, change in ipairs(CHANGES) do
			local guard, state = joined()
			state.notify = false
			state.on_barrier = function()
				state.on_barrier = nil
				change[2](state, guard)
			end
			helpers.assert_nil(guard.focused_text_identity(), change[1])
		end
	end)

	it("answers one question at a time", function()
		local guard, state = joined()
		local inner
		state.on_barrier = function()
			state.on_barrier = nil
			inner = { guard.focused_text_identity(), guard.admitted_text_identity() }
		end
		helpers.assert_eq(guard.focused_text_identity(), TARGET)
		helpers.assert_nil(inner[1])
		helpers.assert_nil(inner[2])
		helpers.assert_eq(guard.focused_text_identity(), TARGET, "and is free again")
	end)

	it("names nothing when the answer throws", function()
		local guard, state = joined()
		state.on_pump = function() error("no") end
		helpers.assert_nil(guard.focused_text_identity())
		state.on_pump = nil
		helpers.assert_eq(guard.focused_text_identity(), TARGET)
	end)
end)

helpers.describe("The receipt of the key just admitted", function()
	local function admitted()
		local guard, state = joined()
		helpers.assert_eq(guard.blocks_text(), false)
		helpers.assert_eq(guard.admitted_text_identity(), TARGET)
		return guard, state
	end

	it("lapses on a navigation, a stop, a new epoch or another field", function()
		for _, change in ipairs({
			function(guard) guard.invalidate() end,
			function(guard) guard.stop() end,
			function(_, state) state.epoch = state.epoch + 1 end,
			function(_, state) state.field.path = "/b"; state.listener(state.field) end,
			function(guard, state) guard.invalidate(); state.join() end,
		}) do
			local guard, state = admitted()
			change(guard, state)
			helpers.assert_nil(guard.admitted_text_identity())
		end
	end)

	it("is never given for a protected or a password field", function()
		local guard, state = joined()
		state.protected = true
		guard.blocks_text()
		helpers.assert_nil(guard.admitted_text_identity())
		local other, two = joined()
		two.secure_answer = function() return false end
		two.field.role = World.PASSWORD
		two.notify = false
		other.blocks_text()
		helpers.assert_nil(other.admitted_text_identity())
	end)

	it("is not given by a later check that refuses", function()
		local guard, state = admitted()
		state.secure_answer = function() return true end
		guard.blocks_text()
		helpers.assert_nil(guard.admitted_text_identity())
	end)
end)
