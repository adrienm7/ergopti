--- tests/unit/platform/input/keyboard_hook/state/test_queue_recovery.lua

--- ==============================================================================
--- MODULE: The Keyboard After A Lost Queue
--- DESCRIPTION:
--- When the kernel drops queued events, the hook asks it which keys and locks
--- are really down and rebuilds everything from that answer: the desktop, the
--- layout's modifiers, the holds it measures and the keys a consumer took. A
--- kernel or a layout that cannot answer ends the capture with its cause.
--- ==============================================================================

local helpers = require("tests.helpers")
local Engine = require("tests.support.platform.input.keyboard_hook.keyboard_hook_state_engine")

local EV_SYN, SYN_DROPPED, SYN_REPORT = 0, 3, 0
local DOWN, UP = 1, 0
local A, B, CTRL, SHIFT, ALTGR, CAPS, NUM, SCROLL = 30, 48, 29, 42, 100, 58, 69, 70
local LOST, RECOVERED = { SYN_DROPPED, 0, nil, EV_SYN }, { SYN_REPORT, 0, nil, EV_SYN }

--- Drives rows over a fresh hook whose layout double logs every transition.
--- @param rows table
--- @param callbacks table|nil
--- @return table result { wire, captured, stop }
local function recover(rows, callbacks)
	local result = { captured = {} }
	Engine.with_hook(function(hook)
		local selected = { captureEvent = function(code, value) result.captured[#result.captured + 1] = code .. ":" .. value end }
		for name, callback in pairs(callbacks or {}) do selected[name] = callback end
		result.wire = Engine.drive(hook, rows, selected)
		result.stop = hook.last_stop()
	end)
	result.captured = table.concat(result.captured, " ")
	return result
end

helpers.describe("keyboard hook: the desktop after a lost queue", function()

	helpers.it("holds what the kernel holds and nothing else", function()
		local lost_up = recover({ { A, DOWN }, LOST, { A, UP }, RECOVERED, { A, UP } }, { keyState = Engine.bits({}) })
		helpers.assert_eq(lost_up.wire, "30:1 30:0", "the release lost with the queue is made up, once")
		local lost_down = recover({ LOST, { A, DOWN }, RECOVERED, { A, UP } }, { keyState = Engine.bits({ A }) })
		helpers.assert_eq(lost_down.wire, "30:1 30:0", "the press lost with the queue is made up, once")
		local kept = recover({ { A, DOWN }, LOST, RECOVERED, { A, UP } }, { keyState = Engine.bits({ A }) })
		helpers.assert_eq(kept.wire, "30:1 30:0", "a key held throughout is pressed and released once")
		helpers.assert_eq(kept.stop, nil, "the capture goes on")
	end)

	helpers.it("ignores what arrives between the loss and the recovery", function()
		local result = recover({ LOST, { A, DOWN }, { A, UP }, { B, DOWN }, RECOVERED, { B, UP } }, { keyState = Engine.bits({}) })
		helpers.assert_eq(result.wire, "", "events of an incomplete queue are not typed")
	end)

	helpers.it("sends nothing without the grab", function()
		Engine.with_hook(function(hook)
			local wire = Engine.drive(hook, { LOST, RECOVERED }, { keyState = Engine.bits({ A }) }, true)
			helpers.assert_eq(wire, "", "the desktop reads the keyboard itself")
			helpers.assert_eq(hook.last_stop(), nil)
		end)
	end)

end)

helpers.describe("keyboard hook: the layout after a lost queue", function()

	helpers.it("receives the held modifiers first, then the keys, each group by code", function()
		local result = recover({ LOST, RECOVERED }, { keyState = Engine.bits({ B, ALTGR, A, SHIFT, CTRL }) })
		helpers.assert_eq(result.captured, "29:1 42:1 100:1 30:1 48:1")
	end)

	helpers.it("reads the locks from their LEDs, never from a held lock key", function()
		local result = recover({ LOST, RECOVERED }, { keyState = Engine.bits({ CAPS, NUM, SCROLL }), ledState = Engine.bits({ 1 }) })
		helpers.assert_eq(result.captured, "58:1 58:0", "one tap for the lit CapsLock")
		result = recover({ LOST, RECOVERED }, { keyState = Engine.bits({}), ledState = Engine.bits({ 0, 1, 2, 3 }) })
		helpers.assert_eq(result.captured, "69:1 69:0 58:1 58:0 70:1 70:0", "NumLock, CapsLock and ScrollLock, no other LED")
	end)

	helpers.it("knows the held modifiers again", function()
		local mods, stale
		Engine.with_hook(function(hook)
			Engine.drive(hook, { { CTRL, DOWN }, LOST, RECOVERED, { A, DOWN } }, { keyState = Engine.bits({ SHIFT }),
				onPhysical = function(code) if code == A then mods = hook.held_modifiers() end end })
			Engine.drive(hook, { { SHIFT, DOWN }, LOST, RECOVERED, { A, DOWN } }, { keyState = Engine.bits({}),
				onPhysical = function(code) if code == A then stale = hook.held_modifiers() end end })
		end)
		helpers.assert_eq(mods, { shift = true }, "Ctrl went up and Shift went down unseen")
		helpers.assert_eq(stale, {}, "a modifier released unseen is held no longer")
	end)

end)

helpers.describe("keyboard hook: a hold measured across a lost queue", function()

	--- Holds A across a loss and returns every hold reported.
	local function holds(admission)
		local seen = {}
		Engine.with_hook(function(hook, clock)
			clock.now_ms = 100
			Engine.drive(hook, { { A, DOWN }, LOST, RECOVERED, { A, UP } }, {
				keyState = function(count) clock.now_ms = 400; return Engine.bits({ A })(count) end,
				captureEvent = function(code, value) if code == A and value == UP then clock.now_ms = 460 end end,
				onHold = function(code, held_ms) seen[#seen + 1] = { code, held_ms } end,
				onHoldAdmission = admission,
			})
		end)
		return seen
	end

	helpers.it("counts from the recovery, the last time the press is known", function()
		helpers.assert_eq(holds(nil), { { A, 60 } })
	end)

	helpers.it("reports nothing under an admission policy, which never saw that press", function()
		local token = {}
		helpers.assert_eq(holds(function() return token end), {})
	end)

end)

helpers.describe("keyboard hook: a lost queue that cannot be rebuilt", function()

	helpers.it("ends the capture and names the cause", function()
		local cases = {
			{ "the kernel's keys", { keyState = function() return nil end }, "state query failed" },
			{ "the kernel's LEDs", { ledState = function() return nil end }, "state query failed" },
			{ "the layout, for a held key", { keyState = Engine.bits({ A }),
				captureEvent = function(code) if code == A then return nil, nil, "no such key" end end }, "no such key" },
			{ "the layout, for a lock pressed", { ledState = Engine.bits({ 1 }),
				captureEvent = function(_, value) if value == DOWN then return nil, nil, "lock press refused" end end }, "lock press refused" },
			{ "the layout, for a lock released", { ledState = Engine.bits({ 1 }),
				captureEvent = function(_, value) if value == UP then return nil, nil, "lock release refused" end end }, "lock release refused" },
		}
		for _, case in ipairs(cases) do
			local result = recover({ LOST, RECOVERED, { B, DOWN } }, case[2])
			helpers.assert_true(result.stop ~= nil, "refused by " .. case[1])
			helpers.assert_eq(result.stop.deliberate, false)
			helpers.assert_contains(result.stop.detail, case[3])
			helpers.assert_eq((result.wire or ""):find("48:1", 1, true), nil, "nothing is typed after it")
		end
	end)

	helpers.it("ends the capture when the desktop refuses the made-up edge", function()
		for name, case in pairs({
			press = { rows = { LOST, RECOVERED }, held = { A }, refused = "30:1" },
			release = { rows = { { A, DOWN }, LOST, RECOVERED }, held = {}, refused = "30:0" },
		}) do
			local asked = {}
			local result = recover(case.rows, { keyState = Engine.bits(case.held), onEmitRaw = function(code, value)
				asked[#asked + 1] = code .. ":" .. value
				return asked[#asked] ~= case.refused
			end })
			helpers.assert_eq(asked[#asked], case.refused, name .. ": the refused edge is the last one tried")
			helpers.assert_true(result.stop ~= nil and result.stop.deliberate == false, name .. ": the capture ends")
		end
	end)

end)

helpers.describe("keyboard hook: the engine's keys after a lost queue", function()

	--- An engine that takes A, and logs what it is asked.
	local function taking_engine()
		local engine = Engine.new({ handles = function(_, code) return code == A end })
		local process = engine.process
		engine.process = function(self, code, value, ...)
			process(self, code, value, ...)
			return code == A and {} or nil
		end
		return engine
	end

	local function drive(rows, held)
		local wire, engine = nil, taking_engine()
		Engine.with_hook(function(hook)
			hook.set_remapper(engine, function() end)
			wire = Engine.drive(hook, rows, { keyState = Engine.bits(held) })
			helpers.assert_eq(hook.last_stop(), nil)
		end)
		return wire, engine
	end

	helpers.it("keeps a key it handles off the desktop until that key goes up", function()
		local wire, engine = drive({ LOST, RECOVERED, { A, 2 }, { A, UP }, { A, DOWN } }, { A })
		helpers.assert_eq(wire, "", "the held key is never replayed as itself")
		helpers.assert_eq(#engine.events, 1, "its repeats and its release are swallowed, its next press is the engine's")
		helpers.assert_eq(engine.events[1].value, DOWN)
	end)

	helpers.it("forgets a key it had taken when the kernel says it went up", function()
		local _, engine = drive({ LOST, RECOVERED, LOST, RECOVERED, { A, DOWN } }, {})
		helpers.assert_eq(#engine.events, 1, "the next press is new")
	end)

	helpers.it("replays the keys it does not handle", function()
		helpers.assert_eq((drive({ LOST, RECOVERED, { B, UP } }, { A, B })), "48:1 48:0")
	end)

	helpers.it("ends the capture when the engine cannot be activated again", function()
		Engine.with_hook(function(hook)
			local activations = 0
			hook.set_remapper(Engine.new({ activate = function() activations = activations + 1; return activations == 1 end }))
			Engine.drive(hook, { LOST, RECOVERED }, { keyState = Engine.bits({}) })
			helpers.assert_contains(hook.last_stop().detail, "activation refused")
		end)
	end)

end)
