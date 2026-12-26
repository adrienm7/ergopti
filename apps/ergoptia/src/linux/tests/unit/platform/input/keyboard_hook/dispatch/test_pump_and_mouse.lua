--- tests/unit/platform/input/keyboard_hook/dispatch/test_pump_and_mouse.lua

--- ==============================================================================
--- MODULE: What One Pump Owes A Mouse, A Lost Keyboard And The Clock
--- DESCRIPTION:
--- The keys a mouse's wheel becomes are the engine's own words and never go back
--- to it. A capture replaced in the middle of a hand-back is left alone, an event
--- read for the old one is not given to the new one, and events of one instant
--- keep one order whatever order their keyboards were found in.
--- ==============================================================================

local helpers = require("tests.helpers")
local Dispatch = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_fixture")
local Engines = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_engine")
local Rows = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_rows")

local assert_eq = helpers.assert_eq
local A, S, VOLUME_UP, LEFT, WHEEL = 30, 31, 115, 0x110, 8
local EV_KEY, EV_REL = Dispatch.EV_KEY, Dispatch.EV_REL
local KEYBOARD, MOUSE = Dispatch.KEYBOARD_SLOT, Dispatch.MOUSE_SLOT
local BOTH = { Dispatch.KEYBOARD, Dispatch.SECOND }
local UNPLUGGED = { fatal = "unplugged" }

local function yes() return true end

--- Runs a capture whose layer binds the mouse while `s.bound` is true.
--- @param options table|nil { fields?, start?, release? }
local function layered(options, body)
	options = options or {}
	local bound = { value = true }
	local fields = { has_combinations = false, pointer_bound = function() return bound.value end }
	for name, field in pairs(options.fields or {}) do fields[name] = field end
	local start = options.start or {}
	start.onEmitRelative, start.onReleasePointer = yes, options.release
	local engine = Engines.new(nil, fields)
	Dispatch.session({ engine = engine, pointers = { Dispatch.MOUSE }, start = start }, function(s)
		s.bound, s.engine = bound, engine
		s.type({ A, 1 }, { A, 0 })
		s.device.grabs, s.wire, s.physical = {}, {}, s.physical
		body(s)
	end)
end

--- How often one line was logged.
local function said(s, text)
	local count = 0
	for _, line in ipairs(s.logs) do if line.text == text then count = count + 1 end end
	return count
end

helpers.describe("layer pointer: what the log says of it", function()
	local TOOK, GAVE = "The navigation layer took the mouse.", "The navigation layer gave the mouse back."

	helpers.it("notes the mouse once when it is taken and once when it is given back", function()
		for name, release in pairs({ ["with an output to retire"] = yes, ["without one"] = false }) do
			layered({ release = release or nil }, function(s)
				s.type({ S, 1 }, { S, 0 })
				assert_eq({ said(s, TOOK), said(s, GAVE) }, { 1, 0 }, name)
				s.bound.value = false
				s.type({ S, 1 }, { S, 0 })
				assert_eq({ said(s, TOOK), said(s, GAVE), s.logged("warn") }, { 1, 1, 0 }, name)
			end)
		end
	end)

	helpers.it("notes nothing for a mouse it could not take", function()
		layered(nil, function(s)
			local taken = said(s, TOOK)
			s.bound.value = false
			s.type({ S, 1 }, { S, 0 })
			s.bound.value, s.on.reader.grab = true, function() return false end
			s.type({ S, 1 }, { S, 0 })
			assert_eq(said(s, TOOK), taken)
		end)
	end)
end)

helpers.describe("layer pointer: the keys of a notch", function()
	local function wheel(rows)
		return { wheel_binding = yes, wheel = function() return rows end, output_holder = function() return "other" end }
	end
	local TURN = { { code = VOLUME_UP, value = 1, holder = "wheel" }, { code = VOLUME_UP, value = 0, holder = "wheel" } }

	helpers.it("are not handed to the engine again, and keep the holder it named", function()
		layered({ fields = wheel(TURN) }, function(s)
			local asked, reported = Engines.count(s.engine, "process"), #s.physical
			s.mouse({ EV_REL, WHEEL, 1 })
			assert_eq({ Engines.count(s.engine, "process") - asked, #s.wire }, { 0, 2 })
			assert(s.physical[reported + 1][5]:find(":wheel:", 1, true), "reported under " .. s.physical[reported + 1][5])
		end)
	end)

	helpers.it("stop with the capture their first one ended", function()
		local reported, armed = 0, false
		layered({ fields = wheel(TURN), start = { onPhysical = function()
			reported = reported + 1
			if armed then package.loaded["platform.input.keyboard_hook"].stop() end
		end } }, function(s)
			reported, armed = 0, true
			s.mouse({ EV_REL, WHEEL, 1 })
			armed = false
			assert_eq({ reported, s.hook.isRunning() }, { 1, false })
		end)
	end)
end)

helpers.describe("layer pointer: a repeated button", function()
	helpers.it("is still down, so the mouse is not given back", function()
		layered(nil, function(s)
			s.mouse({ EV_KEY, LEFT, 1 }, { EV_KEY, LEFT, 2 })
			s.bound.value = false
			s.type({ S, 1 }, { S, 0 })
			assert_eq(s.device.grabs, {})
			s.mouse({ EV_KEY, LEFT, 0 })
			assert_eq(s.device.grabs, { "ungrab " .. MOUSE })
		end)
	end)
end)

helpers.describe("pointer reports: a mouse with keys", function()
	helpers.it("says nothing of a key whose number is a frame's or a lost queue's", function()
		Dispatch.session({ pointers = { Dispatch.MOUSE }, start = { onPointerEvent = true } }, function(s)
			s.mouse({ EV_KEY, 3, 1 }, { EV_KEY, 3, 0 }, { 4, 3, 0 }, { 4, 0, 0 })
			assert_eq(#s.reports, 0)
		end)
	end)
end)

helpers.describe("lost keyboard: what else it touches", function()
	helpers.it("says nothing of the mouse, and a lost mouse needs no listener", function()
		Dispatch.session({ keyboards = BOTH, pointers = { Dispatch.MOUSE }, start = { onPointerEvent = true } }, function(s)
			s.queue(KEYBOARD, UNPLUGGED)
			s.hook.pump()
			assert_eq({ #s.reports, s.hook.isRunning(), s.hook.idle_wait(5) }, { 0, true, nil }, "nor does the loop sleep on what is left")
		end)
		Dispatch.session({ pointers = { Dispatch.MOUSE }, start = { onClick = true } }, function(s)
			s.mouse(UNPLUGGED)
			assert_eq(s.hook.isRunning(), true)
		end)
	end)

	helpers.it("waits for the next one, whatever the number row says, when no mouse is held", function()
		Rows.session(nil, function(s, rows)
			rows.on.close = function() return false end
			s.slots[KEYBOARD] = nil
			s.hook.pump()
			rows.on.close = nil
			assert_eq({ s.hook.isRecovering(), s.hook.last_stop() }, { true, nil })
		end)
	end)

	helpers.it("leaves alone the mouse of a capture started during the hand-back", function()
		for _, place in ipairs({ "the lift", "the check" }) do
			layered(nil, function(s)
				s.mouse({ EV_KEY, LEFT, 1 })
				local function restart()
					s.on_wire = nil
					s.heal()
					s.hook.stop()
					s.hook.start(s.start)
					s.device.grabs = {}
				end
				if place == "the lift" then s.on_wire = function(code) if code == LEFT then restart() end end
				else s.on.reader.is_open = function(base, slot)
					local open = base(slot)
					if slot == MOUSE then restart() end
					return open
				end end
				s.queue(KEYBOARD, { EV_KEY, S, 1 })
				s.queue(KEYBOARD, UNPLUGGED)
				if place == "the check" then s.queues[KEYBOARD] = {}; s.slots[KEYBOARD] = nil end
				s.hook.pump()
				assert_eq({ s.hook.isRunning(), s.hook.isRecovering(), s.device.grabs }, { true, false, {} }, place)
			end)
		end
	end)
end)

helpers.describe("pump: events and their order", function()
	helpers.it("gives an event read for the old capture to nobody", function()
		Dispatch.session(nil, function(s)
			s.queue(KEYBOARD, { EV_KEY, A, 1 })
			s.on.reader.read_event = function(base, slot)
				local event, status = base(slot)
				s.heal()
				s.hook.stop()
				s.hook.start(s.start)
				return event, status
			end
			s.hook.pump()
			s.wire = {}
			s.type({ S, 1 })
			assert_eq(s.wire, { "31:1" })
		end)
	end)

	helpers.it("takes keyboards of one instant in the order of their paths", function()
		for _, keyboards in ipairs({ BOTH, { Dispatch.SECOND, Dispatch.KEYBOARD } }) do
			Dispatch.session({ keyboards = keyboards }, function(s)
				s.queue(Dispatch.SECOND_SLOT, { EV_KEY, S, 1, 7000 })
				s.queue(KEYBOARD, { EV_KEY, A, 1, 7000 })
				s.hook.pump()
				assert_eq(s.wire, { "30:1", "31:1" }, "found " .. keyboards[1] .. " first")
			end)
		end
	end)

	helpers.it("takes an event without a number for its stamp as the earliest", function()
		for _, keyboards in ipairs({ BOTH, { Dispatch.SECOND, Dispatch.KEYBOARD } }) do
			Dispatch.session({ keyboards = keyboards }, function(s)
				s.queue(Dispatch.SECOND_SLOT, { EV_KEY, S, 1 })
				s.queues[Dispatch.SECOND_SLOT][1].timestamp_us = "never"
				s.queue(KEYBOARD, { EV_KEY, A, 1, 1 })
				s.hook.pump()
				assert_eq(s.wire, { "31:1", "30:1" })
			end)
		end
	end)

	helpers.it("compares what the last pump left with what came since", function()
		Dispatch.session({ keyboards = BOTH }, function(s)
			local bound = s.reader.MAX_EVENTS_PER_DRAIN
			for index = 1, bound do s.queue(KEYBOARD, { EV_KEY, A, index % 2, index * 1000 }) end
			s.queue(KEYBOARD, { EV_KEY, S, 1, 90000 })
			s.hook.pump()
			assert_eq(#s.wire, bound)
			s.queue(Dispatch.SECOND_SLOT, { EV_KEY, VOLUME_UP, 1, 50000 })
			s.hook.pump()
			assert_eq({ s.wire[bound + 1], s.wire[bound + 2] }, { "115:1", "31:1" })
		end)
	end)

	helpers.it("reads a quiet keyboard twice per pump, however much the other one types", function()
		Dispatch.session({ keyboards = BOTH }, function(s)
			local reads = 0
			s.on.reader.read_event = function(base, slot) if slot == Dispatch.SECOND_SLOT then reads = reads + 1 end; return base(slot) end
			s.type({ A, 1 }, { A, 0 }, { S, 1 }, { S, 0 })
			assert_eq(reads, 2)
		end)
	end)
end)

helpers.describe("pump: without a capture or a clock", function()
	helpers.it("does not take a stopped hook for one that lost its keyboard", function()
		Dispatch.session(nil, function(s)
			s.hook.stop()
			s.hook.pump()
			assert_eq({ s.hook.isRecovering(), s.logged("warn") }, { false, 0 })
		end)
	end)

	helpers.it("tells the engine no time before the first event gave one", function()
		local times = 0
		Dispatch.session({ engine = Engines.new({ tick = function() times = times + 1; return {} end }) }, function(s)
			s.hook.pump()
			assert_eq(times, 0)
			s.type({ A, 1 })
			s.hook.pump()
			assert_eq(times, 3, "before the key, after it and in the idle pump")
		end)
	end)
end)
