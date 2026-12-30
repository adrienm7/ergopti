--- tests/unit/platform/input/keyboard_hook/lifecycle/test_restart.lua

--- ==============================================================================
--- MODULE: A Capture That Starts Again
--- DESCRIPTION:
--- A stop forgets everything the hand held: the next capture sees no modifier,
--- owes no callback for a key of the former one, and reads a new press as new.
--- ==============================================================================

local helpers = require("tests.helpers")
local Dispatch = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_fixture")

local assert_eq = helpers.assert_eq
local A, SHIFT, CTRL, ALTGR, META, CAPS = 30, 42, 29, 100, 125, 58

--- Runs `before` in one capture and `after` in the next one of the same hook.
local function restarted(options, before, after)
	Dispatch.session(options, function(s)
		before(s)
		s.hook.stop()
		assert_eq(s.hook.isRunning(), false)
		s.captures, s.wire, s.device.down = {}, {}, {}
		s.hook.start(s.start)
		assert_eq(s.hook.isRunning(), true, "the hook starts again")
		s.captures = {}
		after(s)
	end)
end

helpers.describe("keyboard hook: held modifiers across a restart", function()
	helpers.it("are forgotten, whichever they were", function()
		for _, code in ipairs({ SHIFT, CTRL, ALTGR, META, 56 }) do
			restarted({}, function(s) s.type({ code, 1 }) end, function(s)
				assert_eq({ s.hook.held_modifiers(), s.hook.held_shift_side() }, { {} }, "key " .. code)
				assert_eq(#s.hook.held_shortcut_modifier_codes(), 0, "key " .. code)
				s.type({ A, 1 }, { A, 0 })
				assert_eq(s.first(s.chars), { "a" }, "the next letter is a plain one after key " .. code)
			end)
		end
	end)

	helpers.it("are read by the layout when they are pressed again", function()
		restarted({}, function(s) s.type({ SHIFT, 1 }) end, function(s)
			s.type({ SHIFT, 1 }, { A, 1 })
			assert_eq(s.captures, { "42:1", "30:1" })
			assert_eq(s.first(s.chars), { "A" })
		end)
	end)

	helpers.it("are no role before the first press", function()
		local roles = {}
		restarted({ start = { onConsume = function(detail) roles[#roles + 1] = { detail.prior_role }; return false end } },
			function(s) s.type({ ALTGR, 1 }, { A, 1 }) end,
			function(s) s.type({ 31, 1 }) end)
		assert_eq(roles, { { "altgr" }, {} })
	end)
end)

helpers.describe("keyboard hook: held keys across a restart", function()
	helpers.it("report no hold that began in the former capture", function()
		restarted({}, function(s) s.type({ A, 1 }) end, function(s)
			s.type({ A, 0 })
			assert_eq(#s.holds, 0)
		end)
	end)

	helpers.it("owe their consumer nothing more", function()
		local told = {}
		local function note(name) return function() told[#told + 1] = name; return true end end
		restarted({ start = {
			onConsume = function(detail)
				return detail.code == A and { consume = true, repeat_callback = note("repeat"), release_callback = note("release") } or false
			end,
			onHeldModifierKey = function() return { consume = true, repeat_callback = note("caps repeat"), release_callback = note("caps release") } end,
		} }, function(s) s.type({ A, 1 }, { CAPS, 1 }) end, function(s)
			told = {}
			s.type({ A, 2 }, { A, 0 }, { CAPS, 2 }, { CAPS, 0 })
			assert_eq(told, {})
		end)
	end)
end)

helpers.describe("keyboard hook: repeats of a held modifier", function()
	helpers.it("are neither text, nor a shortcut, nor a release", function()
		for _, code in ipairs({ SHIFT, CTRL }) do
			Dispatch.session({}, function(s)
				s.type({ code, 1 }, { code, 1 }, { code, 2 }, { code, 2 })
				assert_eq({ #s.keys, #s.chars }, { 0, 0 }, "key " .. code)
				local held = s.hook.held_modifiers()
				assert_eq(held.shift or held.ctrl, true, "key " .. code .. " is still down")
			end)
		end
	end)
end)
