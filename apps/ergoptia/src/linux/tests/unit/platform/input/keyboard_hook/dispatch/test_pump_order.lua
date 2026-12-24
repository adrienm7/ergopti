--- tests/unit/platform/input/keyboard_hook/dispatch/test_pump_order.lua

--- ==============================================================================
--- MODULE: How The Pump Drains Its Sources
--- DESCRIPTION:
--- One pump merges every keyboard and pointer in the order the kernel stamped
--- their events, handles a bounded number of them, and keeps what is left for the
--- next one. It never runs inside itself, survives a fault, and tells the engine
--- the time only once nothing is left to read.
--- ==============================================================================

local helpers = require("tests.helpers")
local Dispatch = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_fixture")
local Engines = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_engine")

local assert_eq = helpers.assert_eq
local KEY_A, KEY_S, KEY_B, LEFT = 30, 31, 48, 0x110
local EV_KEY, EV_SYN = Dispatch.EV_KEY, Dispatch.EV_SYN
local BOTH = { Dispatch.KEYBOARD, Dispatch.SECOND }

helpers.describe("pump: order", function()
	--- The presses of two keyboards and a mouse, in the order they were handled.
	local function order(first, second, mouse)
		local handled = {}
		Dispatch.session({ keyboards = BOTH, pointers = { Dispatch.MOUSE }, start = {
			onPhysical = function(code) handled[#handled + 1] = code end,
			onClick = function(code) handled[#handled + 1] = code end,
		} }, function(s)
			if first then s.queue(Dispatch.KEYBOARD_SLOT, { EV_KEY, KEY_A, 1, first }) end
			if second then s.queue(Dispatch.SECOND_SLOT, { EV_KEY, KEY_S, 1, second }) end
			if mouse then s.queue(Dispatch.MOUSE_SLOT, { EV_KEY, LEFT, 1, mouse }) end
			s.hook.pump()
		end)
		return handled
	end

	helpers.it("handles the event the kernel stamped first, whatever its source", function()
		assert_eq(order(3000, 1000, 2000), { KEY_S, LEFT, KEY_A })
		assert_eq(order(1000, 3000, 2000), { KEY_A, LEFT, KEY_S })
	end)

	helpers.it("puts a click before a key of the same instant, and keyboards in path order", function()
		assert_eq(order(1000, 1000, 1000), { LEFT, KEY_A, KEY_S })
	end)

	helpers.it("handles an event without a stamp before the stamped ones", function()
		assert_eq(order(5, 0, 5), { KEY_S, LEFT, KEY_A })
		Dispatch.session({ keyboards = BOTH }, function(s)
			s.queue(Dispatch.KEYBOARD_SLOT, { EV_KEY, KEY_A, 1, "late" })
			s.queue(Dispatch.SECOND_SLOT, { EV_KEY, KEY_S, 1, 1 })
			s.hook.pump()
			assert_eq(s.wire, { "30:1", "31:1" }, "a stamp that is no number counts as none")
		end)
	end)

	helpers.it("reads an empty source once more before it calls the queues empty", function()
		Dispatch.session({ keyboards = BOTH }, function(s)
			s.on_wire = function(code)
				if code == KEY_A then s.queue(Dispatch.SECOND_SLOT, { EV_KEY, KEY_S, 1 }) end
			end
			s.type({ KEY_A, 1 })
			assert_eq(s.wire, { "30:1", "31:1" })
		end)
	end)
end)

helpers.describe("pump: bound", function()
	helpers.it("handles a bounded number of events and keeps the rest for the next pump", function()
		local engine = Engines.new({}, { has_combinations = false })
		Dispatch.session({ engine = engine }, function(s)
			local bound = s.reader.MAX_EVENTS_PER_DRAIN
			local edges = {}
			for index = 1, bound + 2 do edges[index] = { KEY_A, index % 2 } end
			s.type(unpack(edges))
			assert_eq(#s.wire, bound)
			assert_eq(Engines.count(engine, "tick"), bound, "no time is told while events wait")
			assert_eq({ s.hook.idle_wait(5) }, { true, true }, "an event already read must not sleep")
			s.hook.pump()
			assert_eq(#s.wire, bound + 2, "none was lost")
			assert_eq(Engines.count(engine, "tick"), bound + 3)
		end)
	end)

	helpers.it("counts what it did", function()
		local engine = Engines.new({}, { has_combinations = false })
		Dispatch.session({ engine = engine, pointers = { Dispatch.MOUSE }, start = { onClick = true } }, function(s)
			local before = s.perf.snapshot()
			s.queue(Dispatch.MOUSE_SLOT, { EV_KEY, LEFT, 1 })
			s.type({ KEY_A, 1 }, { KEY_A, 0 })
			local after = s.perf.snapshot()
			for name, expected in pairs({ ["input.pump_calls"] = 1, ["input.events"] = 3, ["input.key_events"] = 2, ["input.pointer_events"] = 1, ["taphold.processed"] = 2 }) do
				assert_eq(after.counts[name] - before.counts[name], expected, name)
			end
			for _, name in ipairs({ "input.dispatch", "taphold.process" }) do
				assert_eq(after.spans[name].n - before.spans[name].n, 2, name)
			end
		end)
	end)
end)

helpers.describe("pump: re-entrance and ends", function()
	helpers.it("does nothing when a callback pumps again", function()
		local nested
		Dispatch.session({ start = { onPhysical = function(code)
			if code == KEY_A then
				local hook = package.loaded["platform.input.keyboard_hook"]
				hook.pump()
				nested = #nested
			end
		end } }, function(s)
			nested = s.physical
			s.type({ KEY_A, 1 }, { KEY_S, 1 })
			assert_eq(nested, 1, "the key behind it waited for its turn")
			assert_eq(s.wire, { "30:1", "31:1" })
		end)
	end)

	helpers.it("reads nothing once stopped, or while the keyboards are being re-read", function()
		Dispatch.session(nil, function(s)
			s.queue(Dispatch.KEYBOARD_SLOT, { EV_KEY, KEY_A, 1 })
			s.on.finder.find_devices = function(base)
				s.hook.pump()
				assert_eq(#s.queues[Dispatch.KEYBOARD_SLOT], 1, "a pump inside the watchdog waits")
				assert_eq(s.hook.idle_wait(5), nil, "and no wait is possible")
				return base()
			end
			for _ = 1, s.hook.DEVICE_CHECK_TICKS do s.hook.check_device() end
			s.hook.stop()
			s.hook.pump()
			assert_eq({ s.wire, #s.queues[Dispatch.KEYBOARD_SLOT] }, { {}, 1 })
		end)
	end)

	helpers.it("handles no more events once a callback ended or replaced the capture", function()
		for _, restart in ipairs({ false, true }) do
			for _, source in ipairs({ "onPhysical", "onClick" }) do
				local s_hook
				Dispatch.session({ pointers = { Dispatch.MOUSE }, start = { onClick = true, onPhysical = true, [source] = function()
					if s_hook then local s = s_hook; s_hook = nil; s.hook.stop(); if restart then s.hook.start(s.start) end end
				end } }, function(s)
					s_hook = s
					local slot = source == "onClick" and Dispatch.MOUSE_SLOT or Dispatch.KEYBOARD_SLOT
					s.queue(slot, { EV_KEY, source == "onClick" and LEFT or KEY_A, 1, 1 }, { EV_KEY, source == "onClick" and LEFT or KEY_A, 0, 2 })
					s.hook.pump()
					assert_eq(#s.queues[slot], 1, source .. ": the next event was not read")
					assert_eq(s.hook.isRunning(), restart)
				end)
			end
		end
	end)
end)

helpers.describe("pump: sources that are gone", function()
	helpers.it("discards an event read while the capture ended or was replaced", function()
		for _, restart in ipairs({ false, true }) do
			Dispatch.session(nil, function(s)
				s.on.reader.read_event = function(base, slot)
					local event, status = base(slot)
					s.on.reader.read_event = nil
					s.hook.stop()
					if restart then s.hook.start(s.start) end
					return event, status
				end
				s.type({ KEY_A, 1 })
				assert_eq({ s.wire, s.hook.isRunning() }, { {}, restart })
			end)
		end
	end)

	helpers.it("ignores the mouse when nobody asked for it", function()
		Dispatch.session({ pointers = { Dispatch.MOUSE } }, function(s)
			assert_eq(s.slots[Dispatch.MOUSE_SLOT], nil)
			s.keyboard({ EV_SYN, 0, 0 })
			assert_eq(s.hook.isRunning(), true)
		end)
	end)

	helpers.it("goes on without a mouse that was closed", function()
		Dispatch.session({ pointers = { Dispatch.MOUSE }, start = { onClick = true } }, function(s)
			s.slots[Dispatch.MOUSE_SLOT] = nil
			s.type({ KEY_B, 1 })
			assert_eq({ s.wire, s.clicks }, { { "48:1" }, {} })
		end)
	end)
end)

helpers.describe("pump: the time told to the engine", function()
	helpers.it("runs with the daemon's clock from the last event, never ahead of it", function()
		local told = {}
		local engine = Engines.new({ tick = function(_, now) told[#told + 1] = now; return {} end }, { has_combinations = false })
		Dispatch.session({ engine = engine }, function(s)
			s.hook.pump()
			assert_eq(told, {}, "no time before the first event")
			s.type({ KEY_A, 1, 50000 })
			s.now = s.now + 30
			s.hook.pump()
			s.resolution, s.now = 20, s.now + 5
			s.hook.pump()
			s.resolution = 100
			s.hook.pump()
			assert_eq(told, { 50, 50, 80, 65, 50 })
		end)
	end)

	helpers.it("takes the time of a pointer's event too", function()
		local told = {}
		local engine = Engines.new({ tick = function(_, now) told[#told + 1] = now; return {} end }, { has_combinations = false })
		Dispatch.session({ engine = engine, pointers = { Dispatch.MOUSE }, start = { onClick = true } }, function(s)
			s.mouse({ Dispatch.EV_REL, 0, 1, 90000 })
			assert_eq(told, { 90 })
		end)
	end)
end)
