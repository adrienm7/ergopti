--- tests/unit/keyboard/test_pair_delivery_frame.lua

--- ==============================================================================
--- MODULE: Ordered Pair Delivery Frame
--- DESCRIPTION:
--- A pair hands its output and its action over as one frame: the output is
--- acknowledged once, then the action runs under the proof it was taken with,
--- then the lifted first key is put back. A frame that is late, foreign or
--- withdrawn must run nothing and restore nothing, or an action would run for a
--- window or a configuration that is no longer there.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.unit.keyboard.combination_engine_fixture")

local PAIR = "caps_lock_then_tab"
local CTRL_UP, CTRL_DOWN = "29:0", "29:1"

--- Holds CapsLock and strikes Tab, whose pair copies.
local function taken(spec)
	spec = spec or {}
	spec.taps = spec.taps or { [PAIR] = "copy" }
	local state = Fixture.new(spec)
	state:send("caps_lock", 1, 0)
	local text, action, frame, binding = state:send("tab", 1, 10)
	return state, frame, text, action, binding
end

--- The same pair, its output acknowledged.
local function acknowledged(spec)
	local state, frame = taken(spec)
	helpers.assert_true(frame.ack(true))
	return state, frame
end




helpers.describe("ordered pairs: the output is acknowledged once", function()

	helpers.it("lifts the first hold, then asks for the pair's action", function()
		local _, frame, text, action, binding = taken()
		helpers.assert_eq(text, CTRL_UP)
		helpers.assert_eq(action, "copy")
		helpers.assert_eq(binding, "combination__" .. PAIR)
		helpers.assert_true(frame.owned)
		helpers.assert_true(frame.delivery_current(), "the output may leave")
	end)

	helpers.it("accepts one acknowledgment and no refusal", function()
		local _, frame = taken()
		for _, refused in ipairs({ false, 1, "true" }) do helpers.assert_eq(frame.ack(refused), false) end
		helpers.assert_eq(frame.ack(nil), false)
		helpers.assert_true(frame.delivery_current(), "a refusal leaves the output to deliver")
		helpers.assert_true(frame.ack(true))
		helpers.assert_eq(frame.delivery_current(), false, "delivered once")
		helpers.assert_eq(frame.ack(true), false, "a second acknowledgment is refused")
	end)

	helpers.it("refuses an acknowledgment after a retirement", function()
		local state, frame = taken()
		state.native:release_all()
		helpers.assert_eq(frame.delivery_current(), false)
		helpers.assert_eq(frame.ack(true), false)
	end)

	helpers.it("waits for the delivery under way to end", function()
		local state, frame = taken()
		local token = state.native:begin_delivery({})
		helpers.assert_eq(frame.ack(true), false)
		helpers.assert_true(state.native:end_delivery(token))
		helpers.assert_true(frame.ack(true))
	end)

	helpers.it("lets no earlier frame acknowledge the next one", function()
		local state, first = acknowledged()
		local _, _, second = state:send("tab", 2, 40)
		helpers.assert_eq(first.ack(true), false)
		helpers.assert_eq(first.delivery_current(), false)
		helpers.assert_true(second.delivery_current(), "the repeat still waits for its own")
		helpers.assert_true(second.ack(true))
	end)

	helpers.it("withdraws the output with the action's proof", function()
		local state, frame = taken()
		state.action = false
		helpers.assert_eq(frame.delivery_current(), false)
	end)

	helpers.it("holds a frame with nothing to run when the action was refused", function()
		local state = Fixture.new({ taps = { [PAIR] = "copy" } })
		state.action = nil
		state:send("caps_lock", 1, 0)
		local text, action, frame, binding = state:send("tab", 1, 10)
		helpers.assert_eq(text, "", "the first hold is not lifted for an action that will not run")
		helpers.assert_nil(action)
		helpers.assert_nil(binding)
		helpers.assert_eq(frame.delivery_current(), false)
		helpers.assert_true(frame.ack(true))
		helpers.assert_eq(frame.admit(Fixture.receipt()), false)
	end)

	helpers.it("runs nothing when the action's proof is already false", function()
		local state = Fixture.new({ taps = { [PAIR] = "copy" } })
		state.action = false
		state:send("caps_lock", 1, 0)
		local text, action, _, binding = state:send("tab", 1, 10)
		helpers.assert_eq(text, "")
		helpers.assert_nil(action)
		helpers.assert_nil(binding)
	end)

end)




helpers.describe("ordered pairs: the action runs under its own proof", function()

	helpers.it("admits the acknowledged frame on its own keyboard", function()
		local _, frame = acknowledged()
		helpers.assert_eq(frame.admit(Fixture.receipt()), true)
	end)

	for name, receipt in pairs({
		["another keyboard"] = Fixture.receipt("other"),
		["a later connection of the keyboard"] = Fixture.receipt(nil, Fixture.GENERATION + 1),
		["no keyboard"] = false,
		["an unready event"] = { physical = true, source = Fixture.SOURCE, generation = Fixture.GENERATION },
		["a synthetic event"] = { ready = true, source = Fixture.SOURCE, generation = Fixture.GENERATION },
		["a source with no name"] = { ready = true, physical = true, source = "", generation = Fixture.GENERATION },
		["a source that is no text"] = { ready = true, physical = true, source = 1, generation = Fixture.GENERATION },
		["a connection with no number"] = { ready = true, physical = true, source = Fixture.SOURCE, generation = "7" },
	}) do
		helpers.it("refuses the frame for " .. name, function()
			local _, frame = acknowledged()
			helpers.assert_eq(frame.admit(receipt), false)
		end)
	end

	for name, withdraw in pairs({
		["a retirement"] = function(state) state.native:release_all() end,
		["a delivery under way"] = function(state) state.native:begin_delivery({}) end,
		["a withdrawn proof"] = function(state) state.action = false end,
		["the next frame of the same key"] = function(state) state:settle("tab", 2, 40) end,
		["an unacknowledged next frame"] = function(state) state:send("tab", 2, 40) end,
	}) do
		helpers.it("refuses the frame after " .. name, function()
			local state, frame = acknowledged()
			withdraw(state)
			local ran = false
			helpers.assert_eq(frame.admit(Fixture.receipt()), false)
			helpers.assert_eq(frame.run(function() ran = true end, Fixture.receipt()), false)
			local rows, successor = frame.restore(Fixture.receipt())
			helpers.assert_eq(Fixture.text(rows), "", "nothing is restored")
			helpers.assert_nil(successor)
			helpers.assert_eq(ran, false, "nothing runs")
		end)
	end

	helpers.it("runs the action once with its name and its binding", function()
		local _, frame = acknowledged()
		local seen, nested = {}, nil
		helpers.assert_true(frame.run(function(action, binding)
			seen = { action, binding }
			nested = frame.admit(Fixture.receipt())
		end, Fixture.receipt()))
		helpers.assert_eq(seen, { "copy", "combination__" .. PAIR })
		helpers.assert_eq(nested, false, "the action cannot start itself again")
	end)

	helpers.it("reports an action that raises or refuses, and goes on", function()
		local _, frame = acknowledged()
		helpers.assert_eq(frame.run(function() error("the action failed") end, Fixture.receipt()), false)
		helpers.assert_eq(frame.run(function() return false end, Fixture.receipt()), false)
		local rows, successor = frame.restore(Fixture.receipt())
		helpers.assert_eq(Fixture.text(rows), CTRL_DOWN, "Ctrl comes back whatever the action did")
		helpers.assert_true(successor.ack(true))
	end)

	helpers.it("runs nothing before the acknowledgment", function()
		local _, frame = taken()
		local ran = false
		helpers.assert_eq(frame.run(function() ran = true end, Fixture.receipt()), false)
		helpers.assert_eq(ran, false)
	end)

	helpers.it("runs nothing for a pair that only holds", function()
		local _, frame = acknowledged({ holds = { [PAIR] = "shift" }, taps = {} })
		local ran = false
		helpers.assert_eq(frame.run(function() ran = true end, Fixture.receipt()), false)
		helpers.assert_eq(ran, false)
	end)

end)




helpers.describe("ordered pairs: the first key comes back after the action", function()

	helpers.it("restores the lifted hold under a frame of its own", function()
		local _, frame = acknowledged()
		local rows, successor = frame.restore(Fixture.receipt())
		helpers.assert_eq(Fixture.text(rows), CTRL_DOWN)
		helpers.assert_true(successor.delivery_current())
		helpers.assert_true(successor.ack(true))
		helpers.assert_eq(successor.admit(Fixture.receipt()), true)
		helpers.assert_eq(frame.admit(Fixture.receipt()), false, "the first frame is over")
	end)

	helpers.it("leaves nothing to deliver when nothing was lifted", function()
		local state, frame = acknowledged({ tap_holds = {} })
		local rows, successor = frame.restore(Fixture.receipt())
		helpers.assert_eq(rows, {})
		helpers.assert_nil(successor, "no frame waits, so the next key is typed")
		helpers.assert_eq(state:send(30, 1, 50), "pass")
	end)

	helpers.it("restores nothing before the acknowledgment", function()
		local _, frame = taken()
		local rows, successor = frame.restore(Fixture.receipt())
		helpers.assert_eq(rows, {})
		helpers.assert_nil(successor)
	end)

end)
