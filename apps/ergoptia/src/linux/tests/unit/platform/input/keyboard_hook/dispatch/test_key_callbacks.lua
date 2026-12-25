--- tests/unit/platform/input/keyboard_hook/dispatch/test_key_callbacks.lua

--- ==============================================================================
--- MODULE: What Each Key Tells The Daemon
--- DESCRIPTION:
--- One key press may be a physical press, a measured hold, a character, a control
--- key or a shortcut. These tests drive keys through a capture and read which
--- callback heard of it, with what, and what happens to the key when a callback
--- fails or ends the capture.
--- ==============================================================================

local helpers = require("tests.helpers")
local Dispatch = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_fixture")
local Engines = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_engine")

local assert_eq = helpers.assert_eq
local KEY_A, KEY_S, SHIFT, CTRL, ALT, META, CAPS, ENTER, TAB, BACKSPACE = 30, 31, 42, 29, 56, 125, 58, 28, 15, 14
local PLAIN = { has_combinations = false }

--- An engine that turns A into the given key, on a hold of its own.
local function turning(code, physical)
	return Engines.new({ process = function(_, pressed, value)
		if pressed ~= KEY_A then return nil end
		return { { code = code, value = value, holder = "tap-hold", physical = physical } }
	end }, PLAIN)
end

helpers.describe("key callbacks: physical keys", function()
	helpers.it("tells each press and release, a control or modifier key by name, and no repeat", function()
		Dispatch.session({ observe = true }, function(s)
			s.type({ 0, 1 }, { 0, 0 }, { 1, 1 }, { KEY_A, 1 }, { KEY_A, 2 }, { KEY_A, 0 }, { SHIFT, 1 })
			local heard = {}
			for index, call in ipairs(s.physical) do heard[index] = { call[1], call[2] or false, call[3] or false, call[4], call[5] } end
			local kb = Dispatch.KEYBOARD
			assert_eq(heard, { { 1, "KEY_ESCAPE", false, 1, kb }, { KEY_A, false, "a", 1, kb }, { KEY_A, false, false, 0, kb },
				{ SHIFT, "KEY_LEFTSHIFT", false, 1, kb } })
		end)
	end)

	helpers.it("names the keyboard an engine's key belongs to until that key is up", function()
		Dispatch.session({ engine = turning(CTRL), keyboards = { Dispatch.KEYBOARD, Dispatch.SECOND } }, function(s)
			local function from(path, value)
				s.queue("keyboard:" .. path, { Dispatch.EV_KEY, KEY_A, value })
				s.hook.pump()
				return s.physical[#s.physical][5]:sub(-#path) == path
			end
			assert_eq({ from(Dispatch.KEYBOARD, 1), from(Dispatch.SECOND, 1) }, { true, false }, "one hold has one keyboard")
			assert_eq(from(Dispatch.SECOND, 0), false)
			assert_eq(s.wire, { "29:1", "29:0" }, "it goes up with the first release")
			assert_eq(from(Dispatch.SECOND, 1), true, "the next hold belongs to its own keyboard")
		end)
	end)

	helpers.it("still writes the key when the callback dies, as a whole tap", function()
		local dead = false
		Dispatch.session({ start = { onPhysical = function() if dead then error("consumer died") end end } }, function(s)
			dead = true
			s.type({ KEY_A, 1 })
			assert_eq({ s.wire, s.hook.isRunning(), s.chars }, { { "30:1", "30:0" }, false, {} })
		end)
		Dispatch.session({ start = { onPhysical = function() if dead then error("consumer died") end end } }, function(s)
			dead = false
			s.type({ KEY_A, 1 })
			dead = true
			s.type({ KEY_A, 0 })
			assert_eq(s.wire, { "30:1", "30:0" }, "a release is not written as a new tap")
		end)
	end)
end)

helpers.describe("key callbacks: a capture that ends inside one", function()
	--- The wire and the later callbacks when `name` ends the capture on A.
	local function ended(name, how)
		local seen
		local finish
		local start = { onConsume = function() if seen then seen.consumed = true end end }
		local own = start[name]
		start[name] = function(...)
			if finish then local run = finish; finish = nil; run(...) end
			if own then return own(...) end
		end
		Dispatch.session({ start = start }, function(s)
			seen = {}
			if name == "onHold" then s.type({ KEY_A, 1 }) end
			local before = #s.wire
			finish = function()
				s.hook.stop()
				if how == "replaced" then s.hook.start(s.start) end
				if how == "failed" then error("consumer died") end
			end
			seen = {}
			s.type({ KEY_A, name == "onHold" and 0 or 1 })
			seen.wire = { unpack(s.wire, before + 1) }
			seen.chars, seen.running = s.first(s.chars), s.hook.isRunning()
		end)
		return seen
	end

	helpers.it("writes nothing more of a press the ended capture owned", function()
		for _, how in ipairs({ "stopped", "replaced", "failed" }) do
			assert_eq(ended("onPhysical", how), { wire = {}, chars = {}, running = how == "replaced" }, "physical, " .. how)
			assert_eq(ended("onConsume", how).wire, {}, "consumer, " .. how)
			assert_eq(ended("onHold", how).wire, { "30:0" }, "hold, " .. how .. ": the end of the capture lifted the key, once")
		end
	end)
end)

helpers.describe("key callbacks: how long a key was held", function()
	--- The holds measured for some keys of an engine.
	local function holds(engine, code, wait)
		local measured = {}
		Dispatch.session({ engine = engine, observe = code == 0 }, function(s)
			s.type({ code, 1 })
			s.now = s.now + (wait or 40)
			s.type({ code, 0 }, { code, 0 })
			for index, call in ipairs(s.holds) do measured[index] = { call[1], call[2] } end
		end)
		return measured
	end

	helpers.it("measures a key and a modifier once, within a plausible bound", function()
		assert_eq(holds(nil, KEY_A), { { KEY_A, 40 } })
		assert_eq(holds(nil, SHIFT, 7), { { SHIFT, 7 } })
		assert_eq(holds(nil, 1), { { 1, 40 } })
		assert_eq(holds(nil, KEY_A, 10001), { { KEY_A, 10000 } }, "a suspend is no hold")
		assert_eq(holds(nil, KEY_A, -5), { { KEY_A, 0 } }, "nor is a clock that stepped back")
		assert_eq(holds(nil, 0), {}, "a reserved code is no key")
	end)

	helpers.it("measures an engine's key, but not the modifier or lock it holds for the hand", function()
		assert_eq(holds(turning(KEY_S), KEY_A), { { KEY_S, 40 } })
		assert_eq(holds(turning(CTRL), KEY_A), {})
		assert_eq(holds(turning(CAPS), KEY_A), {})
		assert_eq(holds(turning(CTRL, true), KEY_A), { { CTRL, 40 } }, "a key handed back whole is the hand's")
	end)

	helpers.it("measures nothing without an owner", function()
		local owner
		Dispatch.session({ start = { onHoldAdmission = function() return owner end } }, function(s)
			s.type({ KEY_A, 1 }, { KEY_A, 0 })
			assert_eq(s.holds, {}, "nobody owned the press")
			owner = {}
			s.type({ KEY_A, 1 }, { KEY_A, 0 })
			assert_eq(#s.holds, 1)
		end)
		Dispatch.session({ start = { onHold = false } }, function(s)
			s.type({ KEY_A, 1 }, { KEY_A, 0 })
			assert_eq({ s.wire, s.hook.isRunning() }, { { "30:1", "30:0" }, true })
		end)
	end)

	helpers.it("writes the release when the measuring callback dies", function()
		Dispatch.session({ start = { onHold = function() error("metrics died") end } }, function(s)
			s.type({ KEY_A, 1 }, { KEY_A, 0 })
			assert_eq({ s.wire[1], s.wire[2], s.hook.isRunning() }, { "30:1", "30:0", false })
		end)
	end)
end)

helpers.describe("key callbacks: text, controls and shortcuts", function()
	helpers.it("types Enter and Tab as text, and names them under a shortcut modifier", function()
		Dispatch.session(nil, function(s)
			s.type({ ENTER, 1 }, { TAB, 1 }, { TAB, 0 }, { CTRL, 1 }, { ENTER, 2 }, { TAB, 1 })
			assert_eq({ s.chars[1][1], s.chars[1][2], s.chars[2][1], s.chars[2][2], #s.chars }, { "\n", ENTER, "\t", TAB, 2 })
			assert_eq(s.keys, { { n = 2, "enter", { mods = { ctrl = true }, repeated = true } }, { n = 2, "tab", { mods = { ctrl = true } } } })
		end)
	end)

	helpers.it("names a control key with its modifiers and whether it repeats", function()
		Dispatch.session(nil, function(s)
			s.type({ BACKSPACE, 1 }, { BACKSPACE, 2 }, { BACKSPACE, 0 })
			assert_eq(s.keys, { { n = 2, "backspace", { mods = {} } }, { n = 2, "backspace", { mods = {}, repeated = true } } })
			assert_eq(s.chars, {})
		end)
	end)

	helpers.it("names a shortcut by the key's identity, else by its text", function()
		Dispatch.session(nil, function(s)
			s.on.layout.process = function(base, code, value)
				if code == KEY_S and value ~= 0 then return "text only", nil end
				return base(code, value)
			end
			s.type({ CTRL, 1 }, { SHIFT, 1 }, { KEY_A, 1 }, { KEY_A, 2 }, { KEY_A, 0 }, { KEY_S, 1 })
			local mods = { ctrl = true, shift = true }
			assert_eq(s.keys, { { n = 2, "shortcut", { key = "a", mods = mods } }, { n = 2, "shortcut", { key = "a", mods = mods, repeated = true } },
				{ n = 2, "shortcut", { key = "text only", mods = mods } } })
			assert_eq(s.chars, {}, "a shortcut is no text")
		end)
	end)

	helpers.it("lets the layout name the control key, unless it failed", function()
		for _, failed in ipairs({ false, true }) do
			Dispatch.session(nil, function(s)
				s.on.layout.process = function() return nil, nil, failed and "no keymap" or nil, "escape" end
				s.type({ BACKSPACE, 1 })
				assert_eq(s.first(s.keys), { failed and "backspace" or "escape" })
			end)
		end
	end)

	helpers.it("works with nobody listening", function()
		Dispatch.session({ start = { onChar = false, onKey = false, onPhysical = false } }, function(s)
			s.type({ KEY_A, 1 }, { ENTER, 1 }, { BACKSPACE, 1 }, { CTRL, 1 }, { KEY_S, 1 })
			assert_eq({ #s.wire, s.hook.isRunning() }, { 5, true })
		end)
	end)

	helpers.it("types no character for a key that adds nothing to the wire", function()
		Dispatch.session({ keyboards = { Dispatch.KEYBOARD, Dispatch.SECOND } }, function(s)
			s.type({ KEY_A, 1 })
			s.queue(Dispatch.SECOND_SLOT, { Dispatch.EV_KEY, KEY_A, 1 })
			s.hook.pump()
			assert_eq({ s.wire, s.first(s.chars) }, { { "30:1" }, { "a" } })
			assert_eq(s.captures, { "30:1" }, "nor does the layout hear a second press")
		end)
	end)
end)

helpers.describe("key callbacks: a chord held by the tap-hold engine", function()
	--- Whether the shortcut S under `code`, held by A or by the hand, is a tap-hold's.
	local function tap_hold(code, engine, hand)
		local detail
		Dispatch.session({ engine = engine }, function(s)
			if hand then s.type({ hand, 1 }) end
			if engine then s.type({ KEY_A, 1 }) else s.type({ code, 1 }) end
			s.type({ KEY_S, 1 }, { BACKSPACE, 1 })
			detail = { s.keys[#s.keys - 1][2].tap_hold or false, s.keys[#s.keys][2].tap_hold or false }
		end)
		return detail
	end

	helpers.it("is one with a Ctrl, Alt or Super the engine holds, not with the hand's", function()
		for _, code in ipairs({ CTRL, ALT, META }) do
			assert_eq(tap_hold(code, turning(code)), { true, true }, "engine " .. code)
			assert_eq(tap_hold(code), { false, false }, "hand " .. code)
		end
		assert_eq(tap_hold(SHIFT, turning(SHIFT), CTRL), { false, false }, "the engine's Shift under the hand's Ctrl")
	end)

	helpers.it("is one when the key itself is the engine's", function()
		for _, physical in ipairs({ true, false }) do
			Dispatch.session({ engine = turning(BACKSPACE, physical) }, function(s)
				s.type({ KEY_A, 1 })
				assert_eq(s.keys[1][2].tap_hold, not physical or nil, "handed back whole: " .. tostring(physical))
			end)
		end
	end)
end)
