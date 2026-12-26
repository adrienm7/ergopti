--- tests/unit/keyboard/test_pair_input_authority.lua

--- ==============================================================================
--- MODULE: Who May Arm the One-Shot Shift Through a Pair
--- DESCRIPTION:
--- A pair may run the one-shot Shift or a sticky modifier, which change the next
--- key typed. The right to arm it belongs to one engine, in one configuration,
--- for the frame of the action under way: a receipt kept from an earlier
--- configuration, a copied object or another action must arm nothing, or a
--- letter would be capitalized for a pair that is no longer there.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.unit.keyboard.combination_engine_fixture")
local Native = require("keyboard.engine.keys.combination_engine")
local Engine = require("tap_hold.engine.engine")

local PAIR = "caps_lock_then_tab"
local UP, DOWN = 0, 1
local KEY_A = 30
local SHIFTED_A = "42:1 30:1"
local ONE_SHOT = "one_shot_shift"

local function yes() return true end

--- A session whose pair arms the one-shot Shift, on a layout where the capital
--- of A is that key under Shift.
local function session(spec)
	spec = spec or {}
	spec.taps, spec.tap_holds = spec.taps or { [PAIR] = ONE_SHOT }, {}
	spec.engine = { key_text = function(code) return code == KEY_A and "a" or nil end, one_shot_result = function() return nil end,
		plan_text = function() return { { keycode = KEY_A, mods = { "shift" } } } end }
	local state = Fixture.new(spec)
	return state, Native.capture_input_owner(state.native)
end

--- Every use of a receipt that is no longer current.
local function assert_dead(receipt, reason)
	helpers.assert_eq(Native.input_owner_current(receipt), false, reason)
	helpers.assert_eq(Native.arm_one_shot(receipt, 0, yes), false, reason)
	helpers.assert_eq(Native.arm_sticky(receipt, 0, { Engine.STICKY_MODIFIER_CODES.shift }, yes), false, reason)
	helpers.assert_nil(Native.capture_input_guard(receipt, {}, ONE_SHOT), reason)
end

--- Strikes the pair and runs `body` as its action, with the frame.
local function acting(state, body)
	state:settle("caps_lock", DOWN, 0)
	local _, action, frame = state:settle("tab", DOWN, 10)
	assert(frame.run(function() body(frame, action) end, Fixture.receipt()), "the action must run")
	return frame
end

local function release_pair(state)
	state:settle("tab", UP, 20)
	state:settle("caps_lock", UP, 30)
end




helpers.describe("pair input authority: arming the one-shot Shift", function()

	helpers.it("shifts the next letter once", function()
		local state, receipt = session()
		helpers.assert_nil(Native.input_owner_state(receipt), "nothing is armed yet")
		acting(state, function(frame, action)
			local guard = Native.capture_input_guard(receipt, frame, action)
			helpers.assert_eq(guard(), true)
			helpers.assert_eq(Native.arm_one_shot(receipt, 10, guard), true)
		end)
		helpers.assert_eq(Native.input_owner_state(receipt), "armed")
		state.native:process(KEY_A, DOWN, 40, nil)
		helpers.assert_eq(Native.input_owner_state(receipt), "consumed")
		helpers.assert_eq(Native.clear_input_arm(receipt), false, "a Shift already typed is not taken back here")
	end)

	helpers.it("arms sticky modifiers for the next key", function()
		local state, receipt = session()
		helpers.assert_eq(Native.arm_sticky(receipt, 0, { Engine.STICKY_MODIFIER_CODES.shift }, yes), true)
		helpers.assert_eq((state:send(KEY_A, DOWN, 10)), SHIFTED_A)
		helpers.assert_eq((state:send(KEY_A, UP, 20)), "30:0 42:0")
	end)

	helpers.it("arms nothing without a guard", function()
		local _, receipt = session()
		for _, guard in ipairs({ false, "guard", {} }) do
			helpers.assert_eq(Native.arm_one_shot(receipt, 0, guard), false)
			helpers.assert_eq(Native.arm_sticky(receipt, 0, { Engine.STICKY_MODIFIER_CODES.shift }, guard), false)
		end
	end)

	helpers.it("forgets the arm when it is cleared", function()
		local state, receipt = session()
		helpers.assert_true(Native.arm_one_shot(receipt, 0, yes))
		helpers.assert_eq(Native.clear_input_arm(receipt), true)
		helpers.assert_nil(Native.input_owner_state(receipt))
		helpers.assert_eq((state:send(KEY_A, DOWN, 10)), "pass")
	end)

end)




helpers.describe("pair input authority: the guard of the action", function()

	helpers.it("gives a guard only to the action under way", function()
		local state, receipt = session()
		local late
		late = acting(state, function(frame, action)
			helpers.assert_nil(Native.capture_input_guard(receipt, frame, "copy"), "another action")
			helpers.assert_nil(Native.capture_input_guard(receipt, {}, action), "a frame it never made")
			helpers.assert_nil(Native.capture_input_guard({}, frame, action), "a receipt it never made")
		end)
		helpers.assert_nil(Native.capture_input_guard(receipt, late, ONE_SHOT), "the action is over")
	end)

	helpers.it("gives no guard to another kind of action", function()
		local state, receipt = session({ taps = { [PAIR] = "copy" } })
		acting(state, function(frame, action)
			helpers.assert_nil(Native.capture_input_guard(receipt, frame, action))
		end)
	end)

	for name, withdraw in pairs({
		["the action's proof goes"] = function(state) state.action = false end,
		["the engine is retired"] = function(state) state.native:release_all() end,
	}) do
		helpers.it("withdraws the guard when " .. name, function()
			local state, receipt = session()
			local guard
			acting(state, function(frame, action)
				guard = Native.capture_input_guard(receipt, frame, action)
				helpers.assert_eq(guard(), true)
				withdraw(state)
				helpers.assert_eq(guard(), false)
			end)
			helpers.assert_eq(guard(), false)
		end)
	end

	helpers.it("gives no guard once the action retired its own engine", function()
		local state, receipt = session()
		acting(state, function(frame, action)
			state.native:release_all()
			helpers.assert_nil(Native.capture_input_guard(receipt, frame, action))
		end)
	end)

	helpers.it("lets the action write no output of its own while it arms", function()
		local state, receipt = session()
		acting(state, function(frame, action)
			local token = state.native:begin_delivery({})
			helpers.assert_nil(token, "the engine's output waits for the action")
			helpers.assert_true(Native.capture_input_guard(receipt, frame, action) ~= nil)
		end)
	end)

	helpers.it("gives no guard for a frame of the configuration before", function()
		local state = session()
		local old = acting(state, function() end)
		release_pair(state)
		helpers.assert_true(state.native:activate())
		local receipt = Native.capture_input_owner(state.native)
		acting(state, function(frame, action)
			helpers.assert_nil(Native.capture_input_guard(receipt, old, action))
			helpers.assert_true(Native.capture_input_guard(receipt, frame, action) ~= nil)
		end)
	end)

	helpers.it("keeps the guard after the action, until the engine restarts", function()
		local state, receipt = session()
		local guard
		acting(state, function(frame, action) guard = Native.capture_input_guard(receipt, frame, action) end)
		release_pair(state)
		helpers.assert_eq(guard(), true, "the same engine, the same configuration")
		helpers.assert_true(state.native:activate())
		helpers.assert_eq(guard(), false)
	end)

end)




helpers.describe("pair input authority: a receipt lives as long as its configuration", function()

	helpers.it("is current on the engine that gave it", function()
		local _, receipt = session()
		helpers.assert_eq(Native.input_owner_current(receipt), true)
		helpers.assert_eq(receipt, {}, "it tells nothing of itself")
	end)

	for name, change in pairs({
		["a restart"] = function(state) return state.native:activate() end,
		["a configuration"] = function(state) return state.native:configure(state.options) end,
	}) do
		helpers.it("dies with " .. name .. " and arms and clears nothing", function()
			local state, receipt = session()
			helpers.assert_true(Native.arm_one_shot(receipt, 0, yes))
			helpers.assert_true(change(state))
			assert_dead(receipt, name)
			helpers.assert_nil(Native.input_owner_state(receipt))
			helpers.assert_eq(Native.clear_input_arm(receipt), false)
			helpers.assert_eq(state.base:input_arm_state(), "armed", "the arm is the new owner's to settle")
		end)
	end

	helpers.it("dies when the tap-holds are switched off, even switched on again", function()
		local state, receipt = session()
		helpers.assert_true(state.native:set_tap_holds_enabled(false))
		assert_dead(receipt, "switched off")
		helpers.assert_true(state.native:set_tap_holds_enabled(true))
		assert_dead(receipt, "switched on again")
	end)

	helpers.it("never comes back, whatever the engine went through", function()
		local state, receipt = session()
		state.native:release_all()
		assert_dead(receipt, "retired")
		helpers.assert_nil(Native.capture_input_owner(state.native), "a retired engine gives no receipt")
		helpers.assert_true(state.native:ack_retirement(true))
		assert_dead(receipt, "settled")
		helpers.assert_nil(Native.capture_input_owner(state.native), "nor a stopped one")
		helpers.assert_true(state.native:activate())
		assert_dead(receipt, "started again")
		for _ = 1, 3 do
			helpers.assert_true(state.native:configure(state.options))
			assert_dead(receipt, "configured")
		end
		helpers.assert_true(Native.input_owner_current(Native.capture_input_owner(state.native)))
	end)

	helpers.it("stays dead two restarts later", function()
		local state, receipt = session()
		helpers.assert_true(state.native:activate())
		helpers.assert_true(state.native:configure(state.options))
		state.native:release_all()
		helpers.assert_true(state.native:ack_retirement(true))
		helpers.assert_true(state.native:activate())
		assert_dead(receipt, "two restarts later")
	end)

end)




helpers.describe("pair input authority: a receipt is not copied, changed or kept", function()

	helpers.it("refuses what no engine gave", function()
		local state = session()
		for _, foreign in ipairs({ {}, setmetatable({}, { __index = state.native }), "owner" }) do
			helpers.assert_nil(Native.capture_input_owner(foreign))
			assert_dead(foreign, "foreign")
			helpers.assert_nil(Native.input_owner_state(foreign))
			helpers.assert_eq(Native.clear_input_arm(foreign), false)
		end
	end)

	helpers.it("dies when it is written to", function()
		local state, receipt = session()
		receipt.current = true
		assert_dead(receipt, "a field was added")
		local other = Native.capture_input_owner(state.native)
		setmetatable(other, {})
		assert_dead(other, "a metatable was added")
	end)

	for _, field in ipairs({ "one_shot_timeout_ms", "key_text", "plan_text", "one_shot_result" }) do
		helpers.it("dies when the engine's " .. field .. " is replaced", function()
			local state, receipt = session()
			local original = state.base[field]
			state.base[field] = field == "one_shot_timeout_ms" and 5 or function() return nil end
			assert_dead(receipt, field)
			state.base[field] = original
			helpers.assert_true(Native.input_owner_current(receipt))
		end)
	end

	helpers.it("is forgotten with the last reference to it", function()
		local state = session()
		local seen = setmetatable({}, { __mode = "k" })
		seen[Native.capture_input_owner(state.native)] = true
		collectgarbage()
		collectgarbage()
		helpers.assert_nil(next(seen), "a session of days would keep one receipt per action")
	end)

end)




helpers.describe("pair input authority: the functions it was given with", function()

	--- Replaces one field, reads whether the receipt is current, and restores it.
	local function current_with(state, receipt, object, field, value)
		local original = rawget(object, field)
		rawset(object, field, value)
		local current = Native.input_owner_current(receipt)
		local issued = Native.capture_input_owner(state.native)
		rawset(object, field, original)
		helpers.assert_nil(issued, "no new receipt is given either")
		assert(Native.input_owner_current(receipt), "the restored function is accepted")
		return current
	end

	for _, name in ipairs({ "process", "tick", "activity", "activate", "configure", "set_tap_holds_enabled", "begin_delivery",
		"end_delivery", "release_all", "ack_retirement", "take_custody", "output_holder" }) do
		helpers.it("refuses a replaced " .. name .. " of the pair engine", function()
			local state, receipt = session()
			helpers.assert_eq(current_with(state, receipt, state.native, name, yes), false)
		end)
	end

	for _, name in ipairs({ "process", "tick", "activity", "handles", "release_all", "take_custody", "output_holder",
		"combination_hold", "combination_release", "combination_interrupt", "combination_first_available", "combination_lift",
		"combination_restore", "arm_one_shot", "input_arm_state", "clear_input_arm", "set_roll_origin_capture",
		"commit_roll_origin", "take_roll_origins" }) do
		helpers.it("refuses a replaced " .. name .. " of the tap-hold engine", function()
			local state, receipt = session()
			helpers.assert_eq(current_with(state, receipt, state.base, name, yes), false, "on this engine")
			helpers.assert_eq(current_with(state, receipt, Engine, name, yes), false, "on every engine")
		end)
	end

	helpers.it("refuses another tap-hold module or class", function()
		local state, receipt = session()
		helpers.assert_eq(current_with(state, receipt, package.loaded, "tap_hold.engine.engine", {}), false)
		helpers.assert_eq(current_with(state, receipt, getmetatable(state.base), "__index", {}), false)
		helpers.assert_eq(current_with(state, receipt, getmetatable(state.native), "__index", {}), false)
		for _, object in ipairs({ state.base, state.native }) do
			local original = getmetatable(object)
			setmetatable(object, { __index = original.__index })
			helpers.assert_eq(Native.input_owner_current(receipt), false)
			helpers.assert_nil(Native.capture_input_owner(state.native))
			setmetatable(object, original)
		end
		helpers.assert_true(Native.input_owner_current(receipt))
	end)

	helpers.it("gives no receipt over a copy of the tap-hold engine", function()
		local state = session()
		local copy = {}
		for name, value in pairs(Engine) do copy[name] = value end
		setmetatable(state.base, { __index = copy })
		local pair = Native.new(state.base, state.options)
		helpers.assert_nil(Native.capture_input_owner(pair))
	end)

	helpers.it("gives the tap-hold engine's custody and holders as they are", function()
		local state = Fixture.new({ taps = { [PAIR] = "copy" } })
		local rows = state.native:process(Fixture.CODES.caps_lock, DOWN, 0, Fixture.receipt())
		helpers.assert_eq(state.native:output_holder(rows[1]), "hold")
		helpers.assert_nil(state.native:output_holder({ code = rows[1].code, value = rows[1].value }), "a copied row")
		state:send(29, DOWN, 10)
		local custody = state.native:take_custody()
		helpers.assert_eq(#custody, 1, "the hand's Ctrl is held by the engine already")
		helpers.assert_eq(custody[1].code, 29)
	end)

end)




helpers.describe("pair input authority: the press being kept", function()

	helpers.it("names the one press the engine asks to keep, while it asks", function()
		local state = Fixture.new({ tap_holds = { space = { hold_modifier = "shift", time_activation_seconds = 0.3 } },
			roll_keys = { "space" }, buffered = true, roll = true })
		local space, asked, answers = Fixture.CODES.space, 0, nil
		local function current(code, at_ms) return Native.buffered_request_current(state.native, code, at_ms) end
		state.on_capture = function(code, at_ms)
			asked = asked + 1
			answers = { current(code, at_ms), current(KEY_A, at_ms), current(code, at_ms + 1),
				Native.buffered_request_current({}, code, at_ms) }
			if asked == 2 then
				state.native:release_all()
				answers[#answers + 1] = current(code, at_ms)
			end
		end
		helpers.assert_eq(current(space, 0), false, "nothing is asked yet")
		state:send("space", DOWN, 0)
		helpers.assert_eq(answers, { true, false, false, false })
		helpers.assert_eq(current(space, 0), false, "the press is kept")
		state:send("tab", DOWN, 10)
		helpers.assert_eq(answers, { true, false, false, false, false }, "a retirement ends the request")
	end)

end)
