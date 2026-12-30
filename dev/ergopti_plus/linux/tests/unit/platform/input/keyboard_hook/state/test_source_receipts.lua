--- tests/unit/platform/input/keyboard_hook/state/test_source_receipts.lua

--- ==============================================================================
--- MODULE: What The Engine Learns Of Each Key
--- DESCRIPTION:
--- With every event the engine receives the keyboard it came from, the moment it
--- happened and every key really down at that moment: a rule blocked by a held
--- key must see a key held on another keyboard, and never one the daemon itself
--- presses.
--- ==============================================================================

local helpers = require("tests.helpers")
local Engine = require("tests.support.platform.input.keyboard_hook.keyboard_hook_state_engine")
local Session = require("tests.support.core.input_owner_fixture")

local A, B, C = 30, 48, 46
local DOWN, UP = 1, 0

--- The codes of a physical_down table, sorted, as words.
local function codes_of(down)
	local codes = {}
	for code, held in pairs(down) do if held then codes[#codes + 1] = code end end
	table.sort(codes)
	return table.concat(codes, " ")
end

--- An engine with key combinations: the hook gives it whole receipts.
local function combining_engine(fields)
	local own = {
		has_combinations = function() return true end,
		begin_delivery = function() return {} end,
		end_delivery = function() return true end,
		ack_retirement = function(_, accepted) return accepted == true end,
	}
	for name, value in pairs(fields or {}) do own[name] = value end
	return Engine.new(own)
end

--- Installs an engine in a two-keyboard session.
local function with_engine(engine, options, body)
	Session.with_session(options, function(s)
		assert(s.hook.set_remapper(engine, function() end))
		body(s)
		s.hook.set_remapper(nil)
	end)
end

helpers.describe("keyboard hook: when a key event happened", function()

	helpers.it("is the kernel's stamp, else the time it was read", function()
		Engine.with_hook(function(hook, clock)
			local engine = Engine.new()
			hook.set_remapper(engine, function() end)
			clock.now_ms = 77
			Engine.drive(hook, { { A, DOWN, 1500.5 }, { A, UP } })
			helpers.assert_eq(engine.events[1].at_ms, 1500.5, "microseconds of the kernel, in milliseconds")
			helpers.assert_eq(engine.events[2].at_ms, 77, "an unstamped event is timed on reading it")
			Engine.drive(hook, { { A, DOWN, at_ms = 12 } })
			helpers.assert_eq(engine.events[3].at_ms, 12, "a replayed stream names its own reading time")
		end)
	end)

	helpers.it("sets the time the engine ticks on while no key moves", function()
		local engine = Engine.new()
		with_engine(engine, nil, function(s)
			s.edge("a", A, DOWN, 100)
			engine.ticks = {}
			s.pump_at(140)
			helpers.assert_eq(engine.ticks, { 140 }, "40 ms after the key, by the daemon's own clock")
		end)
	end)

end)

helpers.describe("keyboard hook: the keys down when an event happened", function()

	helpers.it("are the physical ones of every keyboard, the released one left out", function()
		for _, engine in ipairs({ Engine.new(), combining_engine() }) do
			with_engine(engine, nil, function(s)
				s.edge("a", A, DOWN, 10)
				s.edge("b", B, DOWN, 20)
				s.edge("a", C, DOWN, 30)
				s.edge("b", B, UP, 40)
				s.edge("a", A, UP, 50)
			end)
			local seen = {}
			for index, event in ipairs(engine.events) do seen[index] = codes_of(event.receipt.physical_down) end
			helpers.assert_eq(seen, { "30", "30 48", "30 46 48", "30 46", "46" })
		end
	end)

	helpers.it("keep a key both keyboards hold until the last one lets go", function()
		local engine = Engine.new()
		with_engine(engine, nil, function(s)
			s.edge("a", A, DOWN, 10)
			s.edge("b", A, DOWN, 20)
			s.edge("a", A, UP, 30)
			s.edge("b", A, UP, 40)
		end)
		helpers.assert_eq(codes_of(engine.events[3].receipt.physical_down), "30", "still held on the other keyboard")
		helpers.assert_eq(codes_of(engine.events[4].receipt.physical_down), "")
	end)

	helpers.it("leave out what the engine itself presses", function()
		local engine = Engine.new()
		local record = engine.process
		engine.process = function(self, code, value, ...)
			record(self, code, value, ...)
			if code == A then return { { code = 29, value = value } } end
			return nil
		end
		with_engine(engine, nil, function(s)
			s.edge("a", A, DOWN, 10)
			s.edge("a", B, DOWN, 20)
			helpers.assert_eq(s.rows, { { 29, 1 }, { 48, 1 } }, "the engine did press Ctrl")
			s.edge("a", B, UP, 30)
			s.edge("a", A, UP, 40)
		end)
		helpers.assert_eq(codes_of(engine.events[2].receipt.physical_down), "30 48", "Ctrl is not a finger")
	end)

	helpers.it("include a key a former engine had taken, across a lost queue", function()
		local former = Engine.new({ handles = function() return true end })
		former.process = function() return {} end
		local engine = combining_engine()
		Session.with_session({ position_bits = true }, function(s)
			assert(s.hook.set_remapper(former, function() end))
			s.edge("a", A, DOWN, 10)
			assert(s.hook.set_remapper(nil))
			s.event("a", 0, 3, 0, 20)
			s.event("a", 0, 0, 0, 30)
			helpers.assert_true(s.hook.isRunning())
			assert(s.hook.set_remapper(engine, function() end))
			s.edge("a", B, DOWN, 40)
			s.hook.set_remapper(nil)
		end)
		helpers.assert_eq(codes_of(engine.events[1].receipt.physical_down), "30 48")
	end)

end)

helpers.describe("keyboard hook: the keyboard an event came from", function()

	helpers.it("is named with its opening and its generation", function()
		local engine = combining_engine()
		with_engine(engine, nil, function(s)
			s.edge("a", A, DOWN, 10)
			s.edge("b", B, DOWN, 20)
			local first, second = engine.events[1].receipt, engine.events[2].receipt
			helpers.assert_eq({ first.source, second.source }, { s.paths.a, s.paths.b })
			helpers.assert_eq({ first.ready, first.physical, first.source_current }, { true, true, true })
			helpers.assert_eq(first.generation, s.hook.physical_source_receipt().generation)
			helpers.assert_true(type(first.source_owner) == "table" and first.source_owner ~= second.source_owner,
				"each keyboard has its own opening")
			s.edge("a", A, UP, 30)
			helpers.assert_true(rawequal(engine.events[3].receipt.source_owner, first.source_owner),
				"the same opening keeps its identity")
		end)
	end)

	helpers.it("is not physical once the inventory says it is virtual", function()
		local engine = combining_engine()
		with_engine(engine, nil, function(s)
			s.edge("a", A, DOWN, 10)
			s.virtual = true
			s.edge("a", A, UP, 20)
			local before, after = engine.events[1].receipt, engine.events[2].receipt
			helpers.assert_eq({ after.ready, after.physical }, { false, false })
			helpers.assert_true(after.generation > before.generation, "a changed inventory is a new generation")
		end)
	end)

	helpers.it("keeps its identity while its opening lives, and gets a new one when it is opened again", function()
		local engine = combining_engine()
		with_engine(engine, nil, function(s)
			local owners = {}
			local function press(at_ms)
				s.edge("a", A, DOWN, at_ms)
				owners[#owners + 1] = engine.events[#engine.events].receipt.source_owner
				s.edge("a", A, UP, at_ms + 1)
			end
			press(10)
			s.hook.stop()
			s.hook.start(s.start_options)
			assert(s.hook.isRunning())
			press(20)
			helpers.assert_true(owners[1] ~= nil and owners[2] ~= nil and not rawequal(owners[1], owners[2]),
				"a keyboard opened again is a new owner")
		end)
	end)

end)
