--- tests/unit/platform/input/keyboard_hook/state/test_shared_wire.lua

--- ==============================================================================
--- MODULE: Keys The Layout, The Wire And The Hand Do Not See Alike
--- DESCRIPTION:
--- The layout state hears a key exactly when the desktop's own does: not a
--- second time for a modifier pressed twice, nor for a key an injection let go
--- of, nor for the end of one the engine already lifted. A key kept from the
--- application is withdrawn from the Compose sequence only if it entered it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Dispatch = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_fixture")
local Engines = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_engine")

local assert_eq = helpers.assert_eq
local A, S, SHIFT, CAPS = 30, 31, 42, 58

--- The custody of the session's virtual keyboard.
local function broker_of(s)
	return require("platform.input.modifier_broker").for_channel(s.writer)
end

helpers.describe("layout state: a modifier", function()
	helpers.it("pressed twice without a release is heard once, and is never offered as a key", function()
		local offered = {}
		Dispatch.session({ start = { onConsume = function(detail) offered[#offered + 1] = detail.code end } }, function(s)
			s.type({ SHIFT, 1 }, { SHIFT, 1 }, { A, 1 })
			assert_eq({ s.captures, offered, s.first(s.chars) }, { { "42:1", "30:1" }, { A }, { "A" } })
			assert_eq(s.wire, { "42:1", "30:1" })
		end)
	end)

	helpers.it("held when the capture ends is not held in the next one", function()
		for _, code in ipairs({ SHIFT, 100, 125 }) do
			Dispatch.session(nil, function(s)
				s.type({ code, 1 })
				s.device.down = {}
				s.hook.stop()
				s.hook.start(s.start)
				s.captures = {}
				assert_eq({ s.hook.held_text_modifiers(), s.hook.held_modifiers() }, { {}, {} }, "key " .. code)
				s.type({ code, 1 }, { code, 0 })
				assert_eq(s.captures, { code .. ":1", code .. ":0" }, "key " .. code .. " is a new press")
			end)
		end
	end)
end)

helpers.describe("layout state: a modifier whose release was lost", function()
	helpers.it("is up once the keys are read again, and its next press is a new one", function()
		for _, code in ipairs({ SHIFT, 100, 125 }) do
			Dispatch.session(nil, function(s)
				s.type({ code, 1 })
				s.device.down = {}
				s.keyboard({ Dispatch.EV_SYN, 3, 0 }, { Dispatch.EV_SYN, 0, 0 })
				assert_eq({ s.hook.held_text_modifiers(), s.hook.held_modifiers() }, { {}, {} }, "key " .. code)
				s.captures = {}
				s.type({ code, 1 })
				assert_eq(s.captures, { code .. ":1" }, "key " .. code)
			end)
		end
	end)
end)

helpers.describe("layout state: a key held on the wire", function()
	helpers.it("hears no release of a key that was never pressed", function()
		Dispatch.session(nil, function(s)
			s.type({ A, 0 })
			assert_eq({ s.captures, s.wire }, { {}, {} })
		end)
	end)

	helpers.it("hears no repeat of a key an injection let go of, but still its release", function()
		Dispatch.session(nil, function(s)
			s.type({ A, 1 })
			local injection = assert(broker_of(s).begin())
			assert(injection.emit(A, 0) and injection.finish())
			s.type({ A, 2 }, { A, 0 })
			assert_eq({ s.captures, s.first(s.chars) }, { { "30:1", "30:0" }, { "a" } })
			assert_eq(s.wire, { "30:1", "30:0" }, "the desktop saw it go up once")
		end)
	end)

	helpers.it("hears no repeat of a spent key that another keyboard presses again", function()
		Dispatch.session({ keyboards = { Dispatch.KEYBOARD, Dispatch.SECOND } }, function(s)
			s.type({ A, 1 })
			local injection = assert(broker_of(s).begin())
			assert(injection.emit(A, 0) and injection.finish())
			s.queue(Dispatch.SECOND_SLOT, { Dispatch.EV_KEY, A, 1 })
			s.hook.pump()
			s.type({ A, 2 })
			assert_eq({ s.captures, s.first(s.chars) }, { { "30:1", "30:1" }, { "a", "a" } })
		end)
	end)

	helpers.it("hears the end of a key once when the engine lifted it first", function()
		local engine = Engines.new({ process = function(_, code, value)
			if code == S and value == 1 then return { { code = A, value = 0, handoff = "suspended" } } end
		end }, { has_combinations = false })
		Dispatch.session({ engine = engine }, function(s)
			s.type({ A, 1 }, { S, 1 }, { A, 0 })
			assert_eq({ s.captures, s.wire }, { { "30:1", "30:0" }, { "30:1", "30:0" } })
		end)
	end)
end)

helpers.describe("Compose sequence: a consumed key", function()
	--- Consumes A, whose press the layout answers with `mark`.
	local function consumed(mark, body)
		Dispatch.session({ start = { onConsume = function() return true end } }, function(s)
			local withdrawn = 0
			s.on.layout.process = function(base, code, value)
				local text, identity = base(code, value)
				return text, identity, nil, nil, mark
			end
			s.on.layout.restore_compose = function() withdrawn = withdrawn + 1; return true end
			s.type({ A, 1 })
			body(s, withdrawn)
		end)
	end

	helpers.it("is withdrawn from it without a complaint, and only if it entered it", function()
		consumed({}, function(s, withdrawn) assert_eq({ withdrawn, s.logged("error") }, { 1, 0 }) end)
		consumed(nil, function(s, withdrawn) assert_eq({ withdrawn, s.logged("error") }, { 0, 0 }) end)
	end)
end)

helpers.describe("a key the engine hands back whole", function()
	helpers.it("is told to the consumer as the engine's, not as a physical press", function()
		local physical = {}
		local engine = Engines.new({ process = function(_, code, value)
			if code == A then return { { code = A, value = value, physical = true } } end
		end }, { has_combinations = false })
		Dispatch.session({ engine = engine, start = { onConsume = function(detail) physical[detail.code] = detail.physical end } }, function(s)
			s.hook.physical_source_receipt()
			s.type({ A, 1 }, { S, 1 })
			assert_eq({ physical[A], physical[S] }, { false, true })
		end)
	end)
end)

helpers.describe("a modifier key another feature holds", function()
	helpers.it("tells its repeats, not a second press without a release", function()
		local repeats, releases = 0, 0
		Dispatch.session({ start = { onHeldModifierKey = function()
			return { consume = true, repeat_callback = function() repeats = repeats + 1 end, release_callback = function() releases = releases + 1 end }
		end } }, function(s)
			s.type({ CAPS, 1 }, { CAPS, 1 })
			assert_eq(repeats, 0)
			s.type({ CAPS, 2 }, { CAPS, 0 })
			assert_eq({ repeats, releases, s.wire }, { 1, 1, {} })
		end)
	end)
end)

helpers.describe("two observed keyboards", function()
	helpers.it("keep the Shift of one while the other's lost events are read again", function()
		Dispatch.session({ observe = true, keyboards = { Dispatch.KEYBOARD, Dispatch.SECOND } }, function(s)
			s.queue(Dispatch.SECOND_SLOT, { Dispatch.EV_KEY, SHIFT, 1 })
			s.hook.pump()
			s.keyboard({ Dispatch.EV_SYN, 3, 0 }, { Dispatch.EV_SYN, 0, 0 })
			s.type({ A, 1 })
			assert_eq({ s.hook.held_text_modifiers(), s.first(s.chars) }, { { "shift" }, { "A" } })
		end)
	end)
end)

helpers.describe("a write the virtual keyboard refuses", function()
	--- Presses A, whose nth write from then on is refused before the wire.
	local function refusing(nth, edges)
		local seen
		Dispatch.session({ before = function(s)
			local broker = assert(require("platform.input.modifier_broker").attach(s.writer))
			local base, writes = broker.edge, 0
			broker.edge = function(...)
				if not s.refusing then return base(...) end
				writes = writes + 1
				if writes == nth then return { ok = false, native_writes = 0, disposition = "refused" } end
				return base(...)
			end
		end }, function(s)
			s.type({ A, 1 })
			s.refusing = true
			s.type(unpack(edges))
			seen = { s.written(), s.hook.isRunning() }
		end)
		return seen
	end

	helpers.it("ends the capture, which lifts the key all the same", function()
		assert_eq(refusing(1, { { A, 0 } }), { { "30:1", "30:0" }, false }, "a refused release")
		assert_eq(refusing(1, { { A, 2 } }), { { "30:1", "30:0" }, false }, "a refused repeat")
		assert_eq(refusing(1, { { S, 1 } }), { { "30:1", "30:0" }, false }, "a refused press of another key")
	end)
end)

helpers.describe("a Shift an owned combination lifts for its own key", function()
	--- Presses A under Shift, whose combination answers with these rows.
	local function combined(rows)
		local acknowledged
		local engine = Engines.new({ process = function(_, code, value)
			if code ~= A or value ~= 1 then return nil end
			local frame = Engines.step(nil, {}, { ack = function(accepted) acknowledged = accepted; return true end })
			frame.owned = true
			return rows, nil, nil, frame
		end })
		local wire
		Dispatch.session({ engine = engine }, function(s)
			s.type({ SHIFT, 1 }, { A, 1 })
			wire = s.written()
		end)
		return { acknowledged, wire }
	end

	helpers.it("is acknowledged when it was lifted and given back, and not when it was not held", function()
		local key = { { code = S, value = 1, holder = "pair" }, { code = S, value = 0, holder = "pair" } }
		local lifted = { code = SHIFT, value = 0, handoff = "suspended" }
		assert_eq(combined({ lifted, key[1], key[2], { code = SHIFT, value = 1, handoff = "restored" } }),
			{ true, { "42:1", "42:0", "31:1", "31:0", "42:1" } })
		local refused = combined({ { code = 54, value = 0, handoff = "suspended" }, key[1], key[2] })
		assert_eq({ refused[1], refused[2][1], #refused[2] >= 1 }, { false, "42:1", true })
	end)
end)
