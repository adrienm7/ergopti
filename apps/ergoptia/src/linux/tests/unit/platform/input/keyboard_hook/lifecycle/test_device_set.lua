--- tests/unit/platform/input/keyboard_hook/lifecycle/test_device_set.lua

--- ==============================================================================
--- MODULE: Following The Keyboards Of The Machine
--- DESCRIPTION:
--- The periodic check moves the capture to the keyboards and mice the machine
--- has now. A key held on a keyboard that leaves must come up, one held on a
--- keyboard that stays must not, and nothing is reopened without a reason.
--- ==============================================================================

local helpers = require("tests.helpers")
local Session = require("tests.support.platform.keyboard_hook_lifecycle.session")

local LEFT, RIGHT, THIRD = "/dev/input/event1", "/dev/input/event2", "/dev/input/event3"
local MOUSE, PAD = "/dev/input/event7", "/dev/input/event8"
local BOTH_LISTEN = { onClick = function() end }

--- The steps of a trail a pattern keeps.
--- @param trail table
--- @param pattern string
--- @return table
local function only(trail, pattern)
	local kept = {}
	for _, step in ipairs(trail) do if step:find(pattern) then kept[#kept + 1] = step end end
	return kept
end





-- ================================
-- ================================
-- ======= 1/ When it looks =======
-- ================================
-- ================================

helpers.describe("keyboard hook: when the device check runs", function()

	helpers.it("runs once per round of ticks and answers only then", function()
		Session.run({}, function(w)
			w.keyboards = { RIGHT }
			for _ = 1, w.hook.DEVICE_CHECK_TICKS - 1 do helpers.assert_eq(w.hook.check_device(), nil) end
			helpers.assert_eq(w.happened(), {}, "nothing before the round is over")
			helpers.assert_eq(w.hook.check_device(), true)
			helpers.assert_eq(w.reader.is_open("keyboard:" .. RIGHT), true)
			w.keyboards = { LEFT }
			for _ = 1, w.hook.DEVICE_CHECK_TICKS - 1 do helpers.assert_eq(w.hook.check_device(), nil) end
			helpers.assert_eq(w.reader.is_open("keyboard:" .. RIGHT), true, "and a new round starts after it")
			helpers.assert_eq(w.hook.check_device(), true)
			helpers.assert_eq(w.reader.is_open("keyboard:" .. RIGHT), false)
		end)
	end)

	helpers.it("never looks for devices once stopped", function()
		Session.run({}, function(w)
			w.hook.stop()
			w.happened()
			helpers.assert_eq(w.check(), nil)
			helpers.assert_eq({ w.happened(), w.hook.isRunning() }, { {}, false })
		end)
	end)

	helpers.it("reopens nothing while the devices are the same, but looks at what they are", function()
		Session.run({ keyboards = { LEFT, RIGHT }, pointers = { MOUSE }, start = BOTH_LISTEN }, function(w)
			local generation = w.hook.physical_source_receipt().generation
			w.virtual[RIGHT] = true
			helpers.assert_eq(w.check(), true)
			helpers.assert_eq({ w.happened(), w.log }, { {}, {} })
			w.virtual[RIGHT] = nil
			helpers.assert_eq(w.hook.physical_source_receipt().generation, generation + 2,
				"the check itself saw the keyboard turn synthetic")
		end)
	end)

end)





-- ==============================
-- ==============================
-- ======= 2/ Another set =======
-- ==============================
-- ==============================

helpers.describe("keyboard hook: moving to another set of keyboards", function()

	helpers.it("takes the new keyboard before it lets the old one go", function()
		for warm, let_go in pairs({ [false] = "retire ", [true] = "close " }) do
			Session.run({ keyboards = { LEFT, RIGHT }, warm_reader = warm }, function(w)
				w.type(LEFT, { 48, 1 }, { 30, 1 })
				w.type(RIGHT, { 30, 1 }, { 46, 1 })
				w.happened()
				w.keyboards = { RIGHT, THIRD }
				w.leds[RIGHT] = { [1] = true }
				helpers.assert_eq(w.check(), true)
				helpers.assert_eq(w.happened(), { "open keyboard:" .. THIRD, "grab keyboard:" .. THIRD, "emit 48:0",
					let_go .. "keyboard:" .. LEFT, "xkb reset", "xkb 58:1", "xkb 58:0" },
					"B comes up with its keyboard, A stays down for the other one")
				helpers.assert_eq({ w.lines("start"), w.lines("success"), w.lines("error") }, { 1, 1, 0 })
				helpers.assert_eq(w.hook.held_forwarded_keys(), { 30, 46 })
				helpers.assert_eq({ w.hook.isRunning(), w.hook.isRecovering() }, { true, false })
			end)
		end
	end)

	helpers.it("treats another order as another set, since the first one lends its lights", function()
		Session.run({ keyboards = { LEFT, RIGHT } }, function(w)
			w.leds[RIGHT] = { [1] = true }
			w.keyboards = { RIGHT, LEFT }
			helpers.assert_eq(w.check(), true)
			helpers.assert_eq(w.happened(), { "xkb reset", "xkb 58:1", "xkb 58:0" })
			helpers.assert_eq(w.hook.caps_lock_on(), true)
		end)
	end)

end)

helpers.describe("keyboard hook: keys held while the keyboards change", function()

	helpers.it("keeps the modifiers held on a keyboard that stays, each role once", function()
		Session.run({ keyboards = { LEFT, RIGHT } }, function(w)
			w.type(LEFT, { 42, 1 }, { 29, 1 }, { 56, 1 })
			w.type(RIGHT, { 42, 1 }, { 100, 1 })
			w.keyboards = { RIGHT, LEFT, THIRD }
			w.happened()
			helpers.assert_eq(w.check(), true)
			helpers.assert_eq(only(w.happened(), "^xkb %d"), { "xkb 42:1", "xkb 29:1", "xkb 56:1", "xkb 100:1" },
				"the fresh layout state learns each held key once, in press order")
			helpers.assert_eq(w.hook.held_text_modifier_codes(), { 42, 100 })
			w.type(LEFT, { 42, 0 }, { 29, 0 }, { 56, 0 })
			helpers.assert_eq(w.hook.held_modifiers(), { shift = true, altgr = true }, "the other keyboard's Shift is still down")
			w.type(RIGHT, { 42, 0 })
			helpers.assert_eq(w.hook.held_modifiers(), { altgr = true })
		end)
	end)

	helpers.it("lets a modifier go with its keyboard", function()
		Session.run({ keyboards = { LEFT, RIGHT } }, function(w)
			w.type(LEFT, { 42, 1 })
			w.happened()
			w.keyboards = { RIGHT }
			helpers.assert_eq(w.check(), true)
			local trail = w.happened()
			helpers.assert_eq(trail, { "emit 42:0", "xkb 42:0", "retire keyboard:" .. LEFT, "xkb reset" })
			helpers.assert_eq(w.hook.held_modifiers(), {})
		end)
	end)

	helpers.it("still swallows a consumed key's end on a keyboard that stays", function()
		local consume = { onConsume = function(detail) return detail.code == 48 end }
		for _, case in ipairs({
			{ { [48] = true }, {}, "it is still down" },
			{ {}, { "emit 48:1" }, "the kernel says it was released meanwhile" },
		}) do
			Session.run({ keyboards = { LEFT, RIGHT }, start = consume }, function(w)
				w.type(LEFT, { 48, 1 })
				w.held[LEFT] = case[1]
				w.keyboards = { LEFT }
				helpers.assert_eq(w.check(), true)
				w.happened()
				w.start_options.onConsume = nil
				w.type(LEFT, { 48, 2 }, { 48, 0 })
				helpers.assert_eq(only(w.happened(), "^emit"), {}, "the application never saw it go down: " .. case[3])
			end)
		end
	end)

	helpers.it("keeps the debt of a consumed key when the kernel cannot be asked, and says so once", function()
		Session.run({ keyboards = { LEFT, RIGHT }, start = { onConsume = function() return true end } }, function(w)
			w.type(LEFT, { 48, 1 }, { 30, 1 })
			w.on.pressed_keys = function() return nil, "query failed" end
			w.keyboards = { LEFT }
			helpers.assert_eq(w.check(), true)
			helpers.assert_eq(w.lines("warn"), 1, "one line for the keyboard, not one per key")
			w.happened()
			w.type(LEFT, { 48, 0 }, { 30, 0 })
			helpers.assert_eq(only(w.happened(), "^emit"), {})
		end)
	end)

end)





-- =========================================
-- =========================================
-- ======= 3/ No keyboard, only mice =======
-- =========================================
-- =========================================

helpers.describe("keyboard hook: the mice change alone", function()

	helpers.it("follows the mice without touching the keyboards", function()
		for _, keyboards in ipairs({ { LEFT }, {} }) do
			Session.run({ pointers = { MOUSE }, start = BOTH_LISTEN, managed = true }, function(w)
				w.keyboards, w.pointers = keyboards, { PAD }
				helpers.assert_eq(w.check(), true)
				helpers.assert_eq(w.happened(), { "open pointer:" .. PAD, "retire pointer:" .. MOUSE })
				helpers.assert_eq(w.check(), true)
				helpers.assert_eq(w.happened(), {}, "the new set is the one it keeps")
				w.pointers = {}
				helpers.assert_eq(w.check(), true)
				helpers.assert_eq(w.happened(), { "retire pointer:" .. PAD })
				helpers.assert_eq(w.reader.is_grabbed("keyboard:" .. LEFT), true)
			end)
		end
	end)

	helpers.it("opens a mouse again when its device closed", function()
		for _, keyboards in ipairs({ { LEFT }, {} }) do
			Session.run({ pointers = { MOUSE }, start = BOTH_LISTEN }, function(w)
				w.keyboards = keyboards
				w.reader.close("pointer:" .. MOUSE)
				w.happened()
				helpers.assert_eq(w.check(), true)
				helpers.assert_eq(w.happened(), { "open pointer:" .. MOUSE })
			end)
		end
	end)

	helpers.it("ignores the mice when nobody listens", function()
		Session.run({ pointers = { MOUSE } }, function(w)
			w.pointers = { PAD }
			helpers.assert_eq(w.check(), true)
			helpers.assert_eq(w.happened(), {})
		end)
	end)

	helpers.it("keeps the captured keyboards when none is found, and says so once", function()
		Session.run({}, function(w)
			w.keyboards = {}
			helpers.assert_eq({ w.check(), w.check(), w.lines("warn") }, { true, true, 1 })
			helpers.assert_eq({ w.happened(), w.hook.isRunning() }, { {}, true })
			w.keyboards = { LEFT }
			helpers.assert_eq({ w.check(), w.lines("warn") }, { true, 1 })
			w.keyboards = {}
			helpers.assert_eq({ w.check(), w.lines("warn") }, { true, 2 }, "a new absence is news")
		end)
	end)

end)





-- =======================================
-- =======================================
-- ======= 4/ A set it cannot take =======
-- =======================================
-- =======================================

helpers.describe("keyboard hook: a keyboard that cannot be taken", function()

	helpers.it("keeps the previous set and tries again at every check", function()
		for _, port in ipairs({ "open", "grab" }) do
			Session.run({}, function(w)
				w.refused[port]["keyboard:" .. RIGHT] = true
				w.keyboards = { LEFT, RIGHT }
				w.type(LEFT, { 42, 1 })
				w.happened()
				for round = 1, 2 do
					helpers.assert_eq(w.check(), true, port)
					helpers.assert_eq(w.lines("error"), round, port .. ": a permission problem stays visible")
				end
				helpers.assert_eq(w.reader.is_open("keyboard:" .. RIGHT), false, port)
				helpers.assert_eq({ w.hook.isRunning(), w.hook.isRecovering() }, { true, false }, port)
				helpers.assert_eq(w.hook.held_modifiers(), { shift = true }, port .. ": the held Shift is not lost")
				w.refused[port] = {}
				helpers.assert_eq(w.check(), true, port)
				helpers.assert_eq(w.reader.is_grabbed("keyboard:" .. RIGHT), true, port)
			end)
		end
	end)

	helpers.it("stops a managed capture, since nothing may type past its owner", function()
		Session.run({ managed = true }, function(w)
			w.refused.open["keyboard:" .. RIGHT] = true
			w.keyboards = { LEFT, RIGHT }
			helpers.assert_eq(w.check(), false)
			helpers.assert_eq(w.hook.last_stop().reason, "capture_retired")
			helpers.assert_eq(w.hook.last_stop().deliberate, false)
			helpers.assert_eq(w.reader.is_open("keyboard:" .. LEFT), false)
		end)
	end)

	helpers.it("recovers a keyboard whose device died, on the same or another node", function()
		for _, node in ipairs({ LEFT, RIGHT }) do
			Session.run({ warm_reader = true }, function(w)
				w.on.read_event = function(_, slot)
					w.on.read_event = nil
					w.reader.close(slot)
					return nil, "fatal", "no such device"
				end
				w.hook.pump()
				helpers.assert_eq({ w.hook.isRunning(), w.hook.isRecovering() }, { false, true })
				w.keyboards = {}
				helpers.assert_eq(w.check(), true, "it waits while the keyboard is away")
				helpers.assert_eq({ w.hook.isRunning(), w.hook.isRecovering() }, { false, true })
				w.keyboards = { node }
				helpers.assert_eq(w.check(), true)
				helpers.assert_eq({ w.hook.isRunning(), w.hook.isRecovering() }, { true, false })
				helpers.assert_eq(w.hook.physical_source_receipt().ready, true)
				w.happened()
				w.type(node, { 30, 1 })
				helpers.assert_eq(w.happened(), { "xkb 30:1", "emit 30:1" }, "and types again")
			end)
		end
	end)

end)
