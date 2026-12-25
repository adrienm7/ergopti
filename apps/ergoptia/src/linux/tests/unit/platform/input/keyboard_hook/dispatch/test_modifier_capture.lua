--- tests/unit/platform/input/keyboard_hook/dispatch/test_modifier_capture.lua

--- ==============================================================================
--- MODULE: What The Layout State Hears Of Modifiers
--- DESCRIPTION:
--- The layout state follows the desktop's one keyboard: a modifier held on two
--- keyboards goes down once and up once. Caps Lock and AltGr can be a layout's
--- own held key, and then nobody else sees them. A layout that cannot answer is
--- reported once, until it answers a press in full.
--- ==============================================================================

local helpers = require("tests.helpers")
local Dispatch = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_fixture")
local Engines = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_engine")

local assert_eq = helpers.assert_eq
local KEY_A, KEY_S, SHIFT, CTRL, CAPS, ALTGR = 30, 31, 42, 29, 58, 100
local BOTH = { Dispatch.KEYBOARD, Dispatch.SECOND }

helpers.describe("modifier capture: two keyboards", function()
	helpers.it("hears one press, the repeats and one release of a modifier both hold", function()
		Dispatch.session({ keyboards = BOTH }, function(s)
			local function second(value)
				s.queue(Dispatch.SECOND_SLOT, { Dispatch.EV_KEY, SHIFT, value })
				s.hook.pump()
			end
			s.type({ CTRL, 1 }, { SHIFT, 1 })
			second(1)
			s.type({ SHIFT, 2 }, { SHIFT, 0 })
			assert_eq(s.captures, { "29:1", "42:1", "42:2" }, "the second keyboard still holds Shift")
			second(0)
			s.type({ CTRL, 0 })
			assert_eq({ s.captures[4], s.captures[5], #s.captures }, { "42:0", "29:0", 5 })
			assert_eq(s.wire, { "29:1", "42:1", "42:2", "42:0", "29:0" })
		end)
	end)
end)

helpers.describe("modifier capture: a modifier the engine lifts for a while", function()
	local function handing(code, state, value)
		return Engines.new({ process = function(_, pressed)
			if pressed == KEY_A then return { { code = code, value = value, handoff = state, physical = code == ALTGR } } end
		end }, { has_combinations = false })
	end

	helpers.it("is lifted on the wire and in the layout, not released by the hand", function()
		Dispatch.session({ engine = handing(SHIFT, "suspended", 0) }, function(s)
			s.type({ SHIFT, 1 }, { KEY_A, 1 })
			assert_eq({ s.wire, s.captures }, { { "42:1", "42:0" }, { "42:1", "42:0" } })
			assert_eq({ s.hook.held_text_modifiers(), #s.physical }, { { "shift" }, 1 })
		end)
	end)

	helpers.it("stops the capture when the layout refuses it", function()
		Dispatch.session({ engine = handing(SHIFT, "suspended", 0) }, function(s)
			s.type({ SHIFT, 1 })
			s.on.layout.process = function() return nil, nil, "no keymap" end
			s.type({ KEY_A, 1 })
			assert_eq(s.hook.isRunning(), false)
		end)
	end)

	helpers.it("is no press of the layout's own held key", function()
		local asked = 0
		Dispatch.session({ engine = handing(ALTGR, "restored", 1), start = { onHeldModifierKey = function() asked = asked + 1 end } }, function(s)
			s.type({ ALTGR, 1 })
			asked = 0
			s.type({ KEY_A, 1 })
			assert_eq(asked, 0)
		end)
	end)
end)

helpers.describe("modifier capture: the layout's own held key", function()
	--- Runs one capture whose Caps Lock and AltGr the layout may hold.
	local function held(answer, body, options)
		options = options or {}
		local heard = {}
		local function receipt(detail)
			heard[#heard + 1] = "press " .. detail.code
			if answer then return answer(detail, heard) end
			return { consume = true, repeat_callback = function(event) heard[#heard + 1] = "repeat " .. event.value; return true end,
				release_callback = function(event) heard[#heard + 1] = "release " .. event.value end }
		end
		options.start = { onHeldModifierKey = receipt }
		Dispatch.session(options, function(s) body(s, heard) end)
	end

	helpers.it("is seen by its layout only, from the press to the release", function()
		for _, code in ipairs({ CAPS, ALTGR }) do
			held(nil, function(s, heard)
				s.type({ code, 1 }, { code, 2 }, { code, 0 }, { code, 1 })
				assert_eq(heard, { "press " .. code, "repeat 2", "release 0", "press " .. code })
				assert_eq({ s.wire, s.captures, s.physical }, { {}, {}, {} })
			end)
		end
	end)

	helpers.it("may name no release owner", function()
		held(function() return { consume = true, repeat_callback = function() return true end } end, function(s)
			s.type({ CAPS, 1 }, { CAPS, 0 })
			assert_eq({ s.wire, s.hook.isRunning() }, { {}, true })
		end)
	end)

	helpers.it("keeps its role when the layout holds nothing there", function()
		held(function() return nil end, function(s, heard)
			s.type({ CAPS, 1 }, { CAPS, 2 }, { CAPS, 0 }, { KEY_A, 1 }, { SHIFT, 1 })
			assert_eq(heard, { "press " .. CAPS }, "asked of the press only, and of no other key")
			assert_eq(s.wire, { "58:1", "58:2", "58:0", "30:1", "42:1" })
		end)
	end)

	helpers.it("is not asked while observing, nor of a key the engine made", function()
		held(nil, function(s, heard) s.type({ CAPS, 1 }); assert_eq(heard, {}) end, { observe = true })
		for _, whole in ipairs({ true, false }) do
			local engine = Engines.new({ process = function(_, _, value) return { { code = CAPS, value = value, physical = whole } } end },
				{ has_combinations = false })
			held(nil, function(s, heard)
				s.type({ KEY_A, 1 })
				assert_eq({ #heard, s.wire }, { whole and 1 or 0, whole and {} or { "58:1" } })
			end, { engine = engine })
		end
	end)

	helpers.it("stops the capture on an answer that is no receipt, or a failure", function()
		held(function() return true end, function(s)
			s.type({ CAPS, 1 })
			assert_eq({ s.wire, s.hook.isRunning() }, { {}, false }, "the key is not typed twice")
		end)
		held(function() error("layout died") end, function(s)
			s.type({ CAPS, 1 })
			assert_eq(s.hook.isRunning(), false)
		end)
	end)
end)

helpers.describe("modifier capture: a layout that cannot answer", function()
	helpers.it("is reported once, and as back only by a press it answers in full", function()
		Dispatch.session(nil, function(s)
			s.on.layout.process = function() return nil, nil, "no keymap" end
			s.type({ KEY_A, 1 }, { KEY_A, 0 }, { KEY_S, 1 })
			assert_eq({ s.logged("error"), s.wire, s.chars }, { 1, { "30:1", "30:0", "31:1" }, {} }, "the keys still reach the application")
			s.on.layout.process = nil
			local informed = s.logged("info")
			s.type({ KEY_S, 0 })
			assert_eq(s.logged("info"), informed, "a release proves nothing")
			s.on.layout.modifier_role = function() return nil, "no keymap" end
			s.type({ KEY_A, 1 })
			assert_eq(s.logged("info"), informed, "nor does a press whose role is unknown")
			s.on.layout.modifier_role = nil
			s.type({ KEY_A, 0 }, { KEY_A, 1 })
			assert_eq(s.logged("info"), informed + 1)
			s.on.layout.process = function() return nil, nil, "no keymap" end
			s.type({ KEY_S, 1 })
			assert_eq(s.logged("error"), 2, "a new failure is reported again")
		end)
	end)

	helpers.it("leaves a key its usual role while the layout cannot name one", function()
		Dispatch.session(nil, function(s)
			s.on.layout.modifier_role = function() return nil, "no keymap" end
			s.type({ CTRL, 1 }, { KEY_A, 1 })
			assert_eq(s.first(s.keys), { "shortcut" })
		end)
	end)
end)

helpers.describe("modifier capture: the role of the press before", function()
	helpers.it("is told to the consumer, whatever repeats or lifts in between", function()
		local roles = {}
		Dispatch.session({ start = { onConsume = function(detail) roles[#roles + 1] = tostring(detail.prior_role) end } }, function(s)
			s.type({ KEY_A, 1 }, { KEY_A, 0 }, { ALTGR, 1 }, { ALTGR, 2 }, { KEY_A, 1 }, { KEY_A, 0 }, { KEY_S, 1 })
			assert_eq(roles, { "nil", "altgr", "false" })
		end)
	end)
end)
