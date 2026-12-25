--- tests/unit/platform/input/keyboard_hook/dispatch/test_layer_pointer_custody.lua

--- ==============================================================================
--- MODULE: When The Navigation Layer Takes And Returns A Mouse
--- DESCRIPTION:
--- While the held layer binds the wheel or a button, the hook grabs each mouse
--- it can relay in full and that has nothing pressed. It gives them back once the
--- layer ends and no relayed button is down. A mouse it could not return, or a
--- capture that ended meanwhile, never leaves a grab behind.
--- ==============================================================================

local helpers = require("tests.helpers")
local Dispatch = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_fixture")
local Engines = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_engine")

local assert_eq = helpers.assert_eq
local KEY_A, LEFT = 30, 0x110
local SLOT = Dispatch.MOUSE_SLOT
local EV_KEY = Dispatch.EV_KEY
local SYN, KEY, REL, MSC = 1, 2, 4, 16

local function yes() return true end

--- Runs a capture with one mouse and an engine whose layer binds the pointer
--- while `s.bound` is true.
local function session(options, body)
	options = options or {}
	local relative, engine = {}, nil
	local bound = { value = true }
	engine = Engines.new({}, { has_combinations = false, pointer_bound = function() return bound.value end })
	Dispatch.session({ engine = options.no_engine ~= true and engine or nil, pointers = { Dispatch.MOUSE }, observe = options.observe, start = {
		onClick = true,
		onEmitRelative = function(axis, value) relative[#relative + 1] = axis .. ":" .. value; return true end,
		onReleasePointer = options.release or function() relative[#relative + 1] = "released"; return true end,
	} }, function(s)
		s.relative, s.bound = relative, bound
		body(s)
	end)
end

--- One key press, after which the hook decides who owns the mouse.
local function decide(s) s.type({ KEY_A, 1 }, { KEY_A, 0 }) end

helpers.describe("layer pointer: which mouse it takes", function()
	helpers.it("takes a mouse once, for as long as the layer binds it", function()
		session(nil, function(s)
			decide(s)
			decide(s)
			assert_eq(s.device.grabs, { "grab " .. SLOT })
			s.bound.value = false
			decide(s)
			decide(s)
			assert_eq(s.device.grabs, { "grab " .. SLOT, "ungrab " .. SLOT })
			assert_eq(s.relative, { "released" }, "the virtual pointer goes with the mouse")
			s.bound.value = true
			decide(s)
			assert_eq(#s.device.grabs, 3, "and the next hold takes it again")
		end)
	end)

	helpers.it("takes only a device it can relay in full", function()
		local mouse = SYN + KEY + REL
		local cases = {
			{ "a plain mouse", mouse, true }, { "no buttons", SYN + REL, false }, { "no axis", SYN + KEY, false },
			{ "absolute axes", mouse + 2 ^ 3, false }, { "switches", mouse + 2 ^ 5, false }, { "lights", mouse + 2 ^ 17, false },
			{ "a power key", mouse + 2 ^ 22, false }, { "the last event type", mouse + 2 ^ 31, false },
			{ "scan codes", mouse + MSC, true, 0x10 }, { "silent extras", mouse + MSC, true, 0 },
			{ "other extras", mouse + MSC, false, 0x04 }, { "scan codes and others", mouse + MSC, false, 0x14 },
		}
		for _, case in ipairs(cases) do
			session(nil, function(s)
				s.device.masks[SLOT], s.device.misc = case[2], case[4]
				decide(s)
				assert_eq(#s.device.grabs, case[3] and 1 or 0, case[1])
				assert_eq(s.hook.isRunning(), true, case[1])
			end)
		end
	end)

	helpers.it("leaves a device whose event types or extras cannot be read", function()
		for _, unreadable in ipairs({ "types", "extras" }) do
			session(nil, function(s)
				s.device.masks[SLOT] = SYN + KEY + REL + MSC
				s.on.reader.event_capabilities = function(base, slot, event_type)
					if (event_type == 4) == (unreadable == "extras") then return nil end
					return base(slot, event_type)
				end
				decide(s)
				assert_eq(s.device.grabs, {}, unreadable)
			end)
		end
	end)
end)

helpers.describe("layer pointer: when it leaves the mouse alone", function()
	helpers.it("waits while a button is held or its state is unknown", function()
		session(nil, function(s)
			s.device.down[SLOT] = { [LEFT] = true }
			decide(s)
			s.on.reader.pressed_keys = function() return nil end
			decide(s)
			assert_eq(s.device.grabs, {})
			s.on.reader.pressed_keys, s.device.down[SLOT] = nil, {}
			decide(s)
			assert_eq(#s.device.grabs, 1)
		end)
	end)

	helpers.it("takes none when the layer, the output or the grab is missing", function()
		session({ no_engine = true }, function(s) decide(s); assert_eq(s.device.grabs, {}) end)
		session({ observe = true }, function(s) decide(s); assert_eq(s.device.grabs, {}) end)
		session(nil, function(s) s.bound.value = "wheel"; decide(s); assert_eq(s.device.grabs, {}) end)
		session(nil, function(s)
			s.slots[SLOT] = nil
			decide(s)
			assert_eq(s.device.grabs, {}, "a mouse that is no longer open")
		end)
	end)

	helpers.it("returns at once a mouse that was pressed while it was being taken", function()
		for _, after in ipairs({ "pressed", "unknown" }) do
			session(nil, function(s)
				local reads = 0
				s.on.reader.pressed_keys = function()
					reads = reads + 1
					if reads % 2 == 1 then return {} end
					return after == "pressed" and { [LEFT] = true } or nil
				end
				s.type({ KEY_A, 1 })
				assert_eq(s.device.grabs, { "grab " .. SLOT, "ungrab " .. SLOT }, after)
				assert_eq(s.hook.isRunning(), true)
			end)
		end
	end)

	helpers.it("warns and leaves the mouse when the grab is refused", function()
		session(nil, function(s)
			s.on.reader.grab = function() return false end
			s.type({ KEY_A, 1 })
			assert_eq({ s.logged("warn"), s.hook.isRunning() }, { 1, true })
		end)
	end)
end)

helpers.describe("layer pointer: giving the mouse back", function()
	helpers.it("waits for the last relayed button", function()
		session(nil, function(s)
			decide(s)
			s.mouse({ EV_KEY, LEFT, 1 })
			s.bound.value = false
			decide(s)
			assert_eq(#s.device.grabs, 1, "the button is still down on the virtual device")
			s.mouse({ EV_KEY, LEFT, 0 })
			assert_eq(s.device.grabs[2], "ungrab " .. SLOT)
			assert_eq({ s.wire[3], s.wire[#s.wire] }, { "272:1", "272:0" })
		end)
	end)

	helpers.it("does not ungrab a mouse that was closed meanwhile", function()
		session(nil, function(s)
			decide(s)
			s.slots[SLOT], s.bound.value = nil, false
			decide(s)
			assert_eq(#s.device.grabs, 1)
			assert_eq({ s.relative, s.hook.isRunning() }, { { "released" }, true })
		end)
	end)

	helpers.it("warns when the virtual pointer stays, and keeps the capture", function()
		for name, release in pairs({ refused = function() return false end, failed = function() error("busy") end }) do
			session({ release = release }, function(s)
				decide(s)
				s.bound.value = false
				decide(s)
				assert_eq({ s.logged("warn"), s.hook.isRunning() }, { 1, true }, name)
			end)
		end
	end)

	helpers.it("stops the capture when the mouse cannot be released", function()
		for _, when in ipairs({ "after a press", "after the layer" }) do
			session(nil, function(s)
				if when == "after a press" then
					local reads = 0
					s.on.reader.pressed_keys = function() reads = reads + 1; return reads > 1 and { [LEFT] = true } or {} end
				else
					decide(s)
					s.bound.value = false
				end
				s.on.reader.ungrab = function() return false end
				decide(s)
				assert_eq(s.hook.isRunning(), false, when)
				assert_eq(s.relative, {}, when .. ": the pointer output is not said to be retired")
			end)
		end
	end)
end)

helpers.describe("layer pointer: a capture that ends while it takes the mouse", function()
	--- Ends or replaces the capture inside the `turn`th call of one reader port.
	local function ended(port, turn, restart)
		local after = {}
		session(nil, function(s)
			s.device.masks[SLOT] = SYN + KEY + REL + MSC
			local calls = 0
			s.on.reader[port] = function(base, slot, extra)
				local answer = base(slot, extra)
				if slot ~= SLOT or port == "event_capabilities" and extra ~= 4 then return answer end
				calls = calls + 1
				if calls == turn then
					s.heal()
					s.hook.stop()
					if restart then s.hook.start(s.start) end
					s.device.grabs = {}
				end
				return answer
			end
			s.queue(Dispatch.KEYBOARD_SLOT, { EV_KEY, KEY_A, 1 })
			s.hook.pump()
			after = { grabs = { unpack(s.device.grabs) }, running = s.hook.isRunning() }
			if restart then
				decide(s)
				after.later = s.device.grabs
			end
		end)
		return after
	end

	helpers.it("takes nothing more, whether the capture ended or was replaced", function()
		for _, case in ipairs({ { "event_capabilities", 1 }, { "pressed_keys", 1 }, { "grab", 1 }, { "pressed_keys", 2 } }) do
			local name = case[1] .. " " .. case[2]
			assert_eq(ended(case[1], case[2], false), { grabs = {}, running = false }, name)
			local replaced = ended(case[1], case[2], true)
			assert_eq({ replaced.grabs, replaced.running }, { {}, true }, name .. " with a successor")
			assert_eq(replaced.later, { "grab " .. SLOT }, name .. ": the successor takes the mouse itself")
		end
	end)

	helpers.it("keeps a refused mouse apart from the next one", function()
		local second = "/dev/input/mouse1"
		local engine = Engines.new({}, { has_combinations = false, pointer_bound = yes })
		Dispatch.session({ engine = engine, pointers = { Dispatch.MOUSE, second }, start = { onEmitRelative = yes } }, function(s)
			s.device.masks[SLOT] = SYN + KEY + REL + MSC
			s.device.misc = 4
			decide(s)
			assert_eq(s.device.grabs, { "grab pointer:" .. second })
		end)
	end)
end)
