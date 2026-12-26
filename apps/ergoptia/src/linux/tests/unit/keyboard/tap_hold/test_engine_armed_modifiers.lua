--- tests/unit/keyboard/tap_hold/test_engine_armed_modifiers.lua

--- ==============================================================================
--- MODULE: Armed One-Shot Shift And Sticky Modifiers (Linux)
--- DESCRIPTION:
--- An armed modifier is spent on one key and then gone: what arms it, what
--- clears it, how long it waits, what a lost input owner does to it, and what a
--- hold already down does when the armed key or a tap goes out.
--- ==============================================================================

local helpers = require("tests.helpers")

local Engine = require("tap_hold.engine.engine")

local UP, DOWN, REPEAT = 0, 1, 2
local CAPS, A, B, SHIFT, CTRL, ALT, ENTER = 58, 30, 48, 42, 29, 56, 28

local LAYOUT = { [A] = "a", [B] = "b", [57] = " ", [2] = "" }

local function engine(keys, over)
	local options = { keys = keys or {}, tap_min_ms = 50, lone_tap_max_ms = 0, one_shot_timeout_ms = 2000,
		key_text = function(code) return LAYOUT[code] end,
		plan_text = function(text)
			if text == "A" then return { { keycode = A, mods = { "shift" } } } end
			if text == "B" then return { { keycode = B, mods = { "shift" } } } end
			if text == "-" then return { { keycode = 12, mods = {} } } end
		end,
		one_shot_result = function(text) if text == " " then return "-" end end }
	for name, value in pairs(over or {}) do options[name] = value end
	return Engine.new(options)
end

local function spell(rows)
	if rows == nil then return "pass" end
	local out = {}
	for _, row in ipairs(rows) do out[#out + 1] = row.code .. ({ [UP] = "^", [DOWN] = "v", [REPEAT] = "r" })[row.value] end
	return table.concat(out, " ")
end

local function send(e, code, value, at) return spell((e:process(code, value, at))) end

local function yes() return true end

local function one_shot_cases()
	helpers.it("arms only with a clock, a layout and the input owner's consent", function()
		local e = engine()
		for _, now in ipairs({ "1000", 0 / 0, math.huge, -math.huge }) do helpers.assert_eq(e:arm_one_shot(now, yes), false) end
		for _, name in ipairs({ "key_text", "plan_text", "one_shot_result" }) do
			helpers.assert_eq(engine(nil, { [name] = false }):arm_one_shot(1000, yes), false, name)
		end
		for _, guard in ipairs({ false, "yes", function() return false end, function() return 1 end,
			function() error("gone") end }) do
			helpers.assert_eq(e:arm_one_shot(1000, guard), false)
		end
		helpers.assert_eq(e:arm_one_shot(1000), false)
		helpers.assert_eq({ e.one_shot_until, e:input_arm_state() }, {})
		helpers.assert_eq(e:arm_one_shot(1000, yes), true)
		helpers.assert_eq({ e.one_shot_until, e:input_arm_state() }, { 3000, "armed" })
	end)

	helpers.it("clears an unspent arm, and keeps a spent one until its key is up", function()
		local e = engine()
		helpers.assert_eq(e:clear_input_arm(), true)
		e:arm_one_shot(1000, yes)
		helpers.assert_eq({ e:clear_input_arm(), e.one_shot_until, e:input_arm_state() }, { true })
		e:arm_one_shot(1000, yes)
		helpers.assert_eq(send(e, A, DOWN, 1100), "42v 30v")
		helpers.assert_eq({ e:input_arm_state(), e:clear_input_arm(), e:arm_one_shot(1200, yes) }, { "consumed", false, false })
		helpers.assert_eq(e:input_arm_state(), "consumed")
		helpers.assert_eq(send(e, A, UP, 1300), "30^ 42^")
		helpers.assert_eq({ e:input_arm_state(), e:arm_one_shot(1400, yes) }, { nil, true })
	end)

	helpers.it("spends the arm on a key up to its last instant, never after", function()
		local e = engine()
		e:arm_one_shot(1000, yes)
		helpers.assert_eq(send(e, A, DOWN, 3000), "42v 30v")
		local late = engine()
		late:arm_one_shot(1000, yes)
		helpers.assert_eq({ send(late, A, DOWN, 3001), late.one_shot_until, late:input_arm_state() }, { "pass" })
	end)

	helpers.it("keeps the arm over a modifier or a key that types nothing, and spends it on Enter", function()
		local e = engine()
		e:arm_one_shot(1000, yes)
		for _, code in ipairs({ SHIFT, CTRL, 58, 2, 105 }) do
			helpers.assert_eq({ send(e, code, DOWN, 1100), send(e, code, UP, 1110) }, { "pass", "pass" })
		end
		helpers.assert_eq(e:input_arm_state(), "armed")
		helpers.assert_eq(send(e, ENTER, DOWN, 1200), "pass")
		helpers.assert_eq({ e.one_shot_until, e:input_arm_state() }, {})
	end)

	helpers.it("types the shared result and swallows the rest of that press", function()
		local e = engine()
		e:arm_one_shot(1000, yes)
		helpers.assert_eq(send(e, 57, DOWN, 1100), "12v 12^")
		helpers.assert_eq({ send(e, 57, REPEAT, 1150), e:input_arm_state() }, { "", "consumed" })
		helpers.assert_eq({ send(e, 57, UP, 1200), e:input_arm_state() }, { "" })
		helpers.assert_eq(send(e, 57, DOWN, 1300), "pass")
	end)

	helpers.it("drops the arm when the input owner is gone at any point of the key", function()
		for _, after in ipairs({ 1, 2, 3, 4 }) do
			local calls = 0
			local e = engine()
			e:arm_one_shot(1000, function() calls = calls + 1 return calls <= after end)
			local row = send(e, A, DOWN, 1100)
			if after < 4 then
				helpers.assert_eq({ row, e.one_shot_until, e:input_arm_state() }, { "pass" }, "gone after " .. after)
			else
				helpers.assert_eq(row, "42v 30v")
			end
		end
	end)

	helpers.it("types nothing of a result once the owner is gone", function()
		for _, after in ipairs({ 4, 5, 6 }) do
			local calls = 0
			local e = engine()
			e:arm_one_shot(1000, function() calls = calls + 1 return calls <= after end)
			helpers.assert_eq(send(e, 57, DOWN, 1100), after < 6 and "" or "12v 12^", "gone after " .. after)
		end
	end)
end

local function sticky_cases()
	helpers.it("arms only with a clock, known modifiers and a willing owner", function()
		local e = engine()
		for _, bad in ipairs({ { "1", { CTRL } }, { 0 / 0, { CTRL } }, { math.huge, { CTRL } }, { 1000, {} }, { 1000, CTRL },
			{ 1000, { CTRL, A } }, { 1000, { CTRL }, "yes" }, { 1000, { CTRL }, function() return false end },
			{ 1000, { CTRL }, function() error("gone") end } }) do
			helpers.assert_eq(e:arm_sticky(bad[1], bad[2], bad[3]), false)
		end
		helpers.assert_eq(e:sticky_armed(), nil)
	end)

	helpers.it("toggles each modifier on its own, in the order they go down", function()
		local e = engine()
		helpers.assert_eq(e:arm_sticky(1000, { SHIFT, CTRL }), true)
		helpers.assert_eq(e:sticky_armed(), { CTRL, SHIFT })
		e:arm_sticky(1000, { ALT, SHIFT })
		helpers.assert_eq(e:sticky_armed(), { CTRL, ALT })
		e:sticky_armed()[1] = 0
		helpers.assert_eq(e:sticky_armed(), { CTRL, ALT })
		helpers.assert_eq(e:arm_sticky(1000, { CTRL, ALT }), true)
		helpers.assert_eq({ e:sticky_armed(), e.sticky }, {})
	end)

	helpers.it("wraps one key, in order, with its repeats and release", function()
		local e = engine()
		e:arm_sticky(1000, { SHIFT, CTRL })
		helpers.assert_eq(send(e, ALT, DOWN, 1100), "pass", "a modifier does not spend it")
		send(e, ALT, UP, 1110)
		helpers.assert_eq(send(e, A, DOWN, 3000), "29v 42v 30v")
		helpers.assert_eq({ send(e, A, REPEAT, 3100), send(e, A, UP, 3200) }, { "30r", "30^ 42^ 29^" })
		helpers.assert_eq({ send(e, A, DOWN, 3300), send(e, A, UP, 3310), next(e.key_refs) }, { "pass", "pass" })
	end)

	helpers.it("expires, and obeys an owner that left", function()
		local e = engine()
		e:arm_sticky(1000, { CTRL })
		helpers.assert_eq({ send(e, A, DOWN, 3001), e.sticky }, { "pass" })
		local current = true
		local owned = engine()
		owned:arm_sticky(1000, { CTRL }, function() return current end)
		current = false
		helpers.assert_eq(send(owned, A, DOWN, 1100), "pass")
		current = 1
		owned:arm_sticky(1000, { CTRL }, function() return true end)
		helpers.assert_eq(send(owned, B, DOWN, 1200), "29v 48v")
	end)

	helpers.it("wraps the key a tap types, and lifts them again", function()
		local e = engine({ caps_lock = { tap_action = "enter", hold_modifier = "alt", time_activation_seconds = 0.2 } })
		e:arm_sticky(1000, { SHIFT, CTRL })
		helpers.assert_eq({ send(e, CAPS, DOWN, 1000), send(e, CAPS, UP, 1100) },
			{ "56v", "194v 194^ 56^ 29v 42v 28v 28^ 42^ 29^" })
		helpers.assert_eq(e.sticky, nil)
	end)
end

helpers.describe("armed one-shot Shift (engine-armed)", one_shot_cases)
helpers.describe("sticky modifiers (engine-armed)", sticky_cases)
