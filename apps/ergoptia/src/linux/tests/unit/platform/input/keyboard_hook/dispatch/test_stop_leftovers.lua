--- tests/unit/platform/input/keyboard_hook/dispatch/test_stop_leftovers.lua

--- ==============================================================================
--- MODULE: What A Stop Or A Departure Leaves To The Next Session
--- DESCRIPTION:
--- An event already read, an overflow mark, a key handed to the hand or an arm
--- belongs to the devices that were open then. Closing them ends it: a later
--- session, or the same keyboard when it comes back, starts from nothing.
--- ==============================================================================

local helpers = require("tests.helpers")
local Dispatch = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_fixture")
local Engines = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_engine")

local assert_eq = helpers.assert_eq
local A, S = 30, 31
local EV_SYN, EV_KEY, EV_REL = Dispatch.EV_SYN, Dispatch.EV_KEY, Dispatch.EV_REL
local KEYBOARD, SECOND, MOUSE = Dispatch.KEYBOARD_SLOT, Dispatch.SECOND_SLOT, Dispatch.MOUSE_SLOT
local BOTH = { Dispatch.KEYBOARD, Dispatch.SECOND }
local UNPLUGGED, DROPPED, FRAME = { fatal = "unplugged" }, { EV_SYN, 3, 0 }, { EV_SYN, 0, 0 }
local HOOK = "platform.input.keyboard_hook"

local function watch(s) for _ = 1, s.hook.DEVICE_CHECK_TICKS do s.hook.check_device() end end

helpers.describe("leftover: an event already read", function()
	helpers.it("is not typed by the session that follows", function()
		local session, restarted
		Dispatch.session({ keyboards = BOTH, start = { onChar = function()
			if restarted then return end
			restarted = true
			session.hook.stop()
			session.hook.start(session.start)
		end } }, function(s)
			session = s
			s.queue(KEYBOARD, { EV_KEY, A, 1, 1000 })
			s.queue(SECOND, { EV_KEY, S, 1, 2000 })
			s.hook.pump()
			s.hook.pump()
			assert_eq({ s.wire, s.hook.isRunning() }, { { "30:1", "30:0" }, true })
		end)
	end)
end)

helpers.describe("leftover: a mouse's lost queue", function()
	helpers.it("is over once the mouse was closed and opened again", function()
		local kinds = {}
		Dispatch.session({ pointers = { Dispatch.MOUSE }, start = { onPointerEvent = function(kind) kinds[#kinds + 1] = kind end } }, function(s)
			s.mouse(DROPPED)
			s.pointers = {}
			watch(s)
			s.pointers = { Dispatch.MOUSE }
			watch(s)
			s.mouse({ EV_REL, 0, 1 })
			assert_eq(kinds, { "dropped", "reset", "motion" })
		end)
	end)

	helpers.it("ends with the callback that failed on it", function()
		Dispatch.session({ pointers = { Dispatch.MOUSE }, start = { onPointerEvent = function(kind)
			if kind == "reset" then error("listener died", 0) end
		end } }, function(s)
			s.pointers = {}
			watch(s)
			assert_eq(s.hook.last_stop().detail, "pointer event callback failed")
		end)
	end)

	helpers.it("is not told to a session started as the mouse closed", function()
		local kinds = {}
		Dispatch.session({ pointers = { Dispatch.MOUSE }, start = { onPointerEvent = function(kind) kinds[#kinds + 1] = kind end } }, function(s)
			for _, port in ipairs({ "close", "retire_source" }) do
				s.on.reader[port] = function(base, ...)
					s.on.reader.close, s.on.reader.retire_source = nil, nil
					local answer = base(...)
					s.hook.stop()
					kinds = {}
					s.hook.start(s.start)
					return answer
				end
			end
			s.hook.stop()
			assert_eq({ s.hook.isRunning(), kinds }, { true, {} })
		end)
	end)
end)

helpers.describe("leftover: a key the hand held as its keyboard left", function()
	helpers.it("is the engine's from its next press on", function()
		local engine = Engines.new({ process = function() return {} end }, { has_combinations = false })
		Dispatch.session({ keyboards = BOTH }, function(s)
			s.type({ A, 1 })
			s.queue(SECOND, { EV_KEY, S, 1 })
			s.hook.pump()
			s.hook.set_remapper(engine)
			s.queue(KEYBOARD, UNPLUGGED)
			s.hook.pump()
			s.queue(SECOND, { EV_KEY, S, 0 })
			s.hook.pump()
			assert_eq({ s.wire[#s.wire], Engines.count(engine, "process") }, { "31:0", 0 }, "the other keyboard's key is still the hand's")
			watch(s)
			s.type({ A, 1 })
			assert_eq(Engines.count(engine, "process"), 1)
		end)
	end)

	helpers.it("is not pressed again when the other keyboard's state is read", function()
		Dispatch.session({ keyboards = BOTH }, function(s)
			s.type({ A, 1 })
			s.queue(KEYBOARD, UNPLUGGED)
			s.hook.pump()
			s.wire = {}
			s.queue(SECOND, DROPPED, FRAME)
			s.hook.pump()
			assert_eq(s.wire, {})
		end)
	end)

	helpers.it("is not pressed again either when no keyboard has a lease", function()
		Dispatch.session({ keyboards = BOTH, before = function(s)
			s.on.reader.capture_source_owner = function() return nil end
		end }, function(s)
			s.type({ A, 1 })
			s.queue(KEYBOARD, UNPLUGGED)
			s.hook.pump()
			s.wire = {}
			s.queue(SECOND, DROPPED, FRAME)
			s.hook.pump()
			assert_eq({ s.wire, s.hook.isRunning() }, { {}, true })
		end)
	end)

	helpers.it("is lifted under the engine's name when the engine lost count of it", function()
		local engine = Engines.new({ process = function(_, code, value) if code == A and value == 1 then return { { code = 29, value = 1, holder = "a" } } end end },
			{ has_combinations = false })
		Dispatch.session({ keyboards = BOTH, engine = engine }, function(s)
			s.type({ A, 1 })
			assert_eq(s.hook.held_modifiers(), { ctrl = true })
			s.queue(KEYBOARD, UNPLUGGED)
			s.hook.pump()
			assert_eq({ s.wire[#s.wire], s.hook.held_modifiers() }, { "29:0", {} })
		end)
	end)

	helpers.it("lifts a modifier for the layout only when no keyboard holds it any more", function()
		for _, shared in ipairs({ true, false }) do
			Dispatch.session({ keyboards = BOTH }, function(s)
				s.type({ 42, 1 })
				s.queue(SECOND, { EV_KEY, shared and 42 or 54, 1 })
				s.hook.pump()
				s.captures = {}
				s.queue(KEYBOARD, UNPLUGGED)
				s.hook.pump()
				assert_eq(s.captures, shared and {} or { "42:0" }, "shared " .. tostring(shared))
			end)
		end
	end)
end)

helpers.describe("leftover: a kept press of another device set", function()
	helpers.it("does not keep a mouse opened since from being closed", function()
		local engine = Engines.new({ process = function(own, code, value, at_ms)
			if value == 1 then package.loaded[HOOK].capture_buffered_input(own, code, at_ms) end
			return {}
		end })
		Dispatch.session({ engine = engine, start = { onClick = true } }, function(s)
			s.type({ A, 1 })
			s.keyboards, s.pointers = BOTH, { Dispatch.MOUSE }
			watch(s)
			assert(s.slots[SECOND] and s.slots[MOUSE], "both came")
			s.hook.stop()
			assert_eq(next(s.slots), nil)
		end)
	end)
end)

helpers.describe("stop leftovers: the keys that were down", function()
	local ENDINGS = { stop = function(s) s.hook.stop() end, ["emergency stop"] = function(s) s.hook.emergency_stop("test") end }

	helpers.it("are down no more", function()
		for name, ending in pairs(ENDINGS) do
			Dispatch.session(nil, function(s)
				s.type({ A, 1 })
				ending(s)
				assert_eq({ s.wire, s.hook.held_forwarded_keys() }, { { "30:1", "30:0" }, {} }, name)
			end)
		end
	end)

	helpers.it("are not swallowed in the next capture when an engine lets one go during the end", function()
		for name, ending in pairs(ENDINGS) do
			local session
			local engine = Engines.buffering(A, function(token)
				local frame = Engines.step(token, {}, { fresh = false, orphans = { token }, ack = function() ending(session); return true end })
				frame.owned = true
				return {}, nil, nil, frame
			end)
			Dispatch.session({ engine = engine }, function(s)
				session = s
				s.type({ A, 1 })
				assert_eq({ s.hook.isRunning(), s.wire }, { false, {} }, name)
				s.hook.start(s.start)
				s.type({ A, 1 }, { A, 0 })
				assert_eq(s.wire, { "30:1", "30:0" }, name)
			end)
		end
	end)
end)
