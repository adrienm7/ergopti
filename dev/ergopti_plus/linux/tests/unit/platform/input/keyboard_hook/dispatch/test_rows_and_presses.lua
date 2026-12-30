--- tests/unit/platform/input/keyboard_hook/dispatch/test_rows_and_presses.lua

--- ==============================================================================
--- MODULE: Whose Press Each Engine Row Belongs To
--- DESCRIPTION:
--- A key the engine took is its own until its release, whatever is installed
--- meanwhile, and one it left to the hand stays the hand's. The rows it gives
--- back are reported on the keyboard they came from, once, and none is reported
--- after the capture that asked for them ended.
--- ==============================================================================

local helpers = require("tests.helpers")
local Dispatch = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_fixture")
local Engines = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_engine")

local assert_eq = helpers.assert_eq
local A, S, CTRL = 30, 31, 29
local HOOK = "platform.input.keyboard_hook"
local PLAIN = { has_combinations = false }
local BOTH = { Dispatch.KEYBOARD, Dispatch.SECOND }
local CTRL_DOWN, CTRL_UP = { code = CTRL, value = 1, holder = "pair" }, { code = CTRL, value = 0, holder = "pair" }

local function hook() return package.loaded[HOOK] end

--- The keyboard of the last reported key.
local function last_keyboard(s)
	local source = s.physical[#s.physical][5]
	return source:match("/dev/input/%w+$")
end

--- An engine that owes `batch` at its first tick after a press.
local function owing(batch, answers)
	local pressed = false
	answers = answers or {}
	local process = answers.process or function() return {} end
	answers.process = function(...) pressed = true; return process(...) end
	answers.tick = function()
		if not pressed or not batch then return {} end
		local owed = batch
		batch = nil
		return type(owed) == "function" and owed() or owed
	end
	return Engines.new(answers, answers.fields)
end

helpers.describe("engine press: whose key it is", function()
	helpers.it("stays the hand's when the engine only took its repeats", function()
		local engine = Engines.new({ process = function(_, _, value) if value == 2 then return {} end end }, PLAIN)
		Dispatch.session({ engine = engine }, function(s)
			s.type({ A, 1 }, { A, 2 })
			s.hook.set_remapper(nil)
			s.type({ A, 0 })
			assert_eq(s.wire, { "30:1", "30:0" }, "the key does not stay down")
		end)
	end)

	helpers.it("is the hand's again once a frame or a journal replayed it", function()
		for _, journal in ipairs({ false, true }) do
			local replayed = false
			local engine = Engines.new({ process = function()
				if replayed then return nil end
				replayed = true
				local frame = journal and Engines.journal({}, { replay = true }) or Engines.step(nil, {}, { replay = true })
				frame.owned = true
				return {}, nil, nil, frame
			end })
			Dispatch.session({ engine = engine }, function(s)
				s.type({ A, 1 })
				s.hook.set_remapper(nil)
				s.type({ A, 0 })
				assert_eq(s.wire, { "30:1", "30:0" }, "journal " .. tostring(journal))
			end)
		end
	end)

	helpers.it("is not reported once the engine that wrote it in its own name left", function()
		local held = {}
		local engine = Engines.new({ process = function(_, _, value)
			if value == 1 then held = { { code = A, value = 1, physical = false, holder = "engine" } } end
			return {}
		end }, { has_combinations = false,
			take_custody = function() local rows = held; held = {}; return rows end })
		Dispatch.session({ engine = engine }, function(s)
			s.type({ A, 1 })
			s.hook.set_remapper(nil)
			local reported, read = #s.physical, #s.captures
			s.type({ A, 0 })
			assert_eq({ #s.physical, #s.captures }, { reported, read }, "that release has nothing to end")
		end)
	end)

	helpers.it("cannot be kept once its event is over", function()
		local at
		local engine = Engines.new({ process = function(_, _, _, at_ms) at = at_ms end })
		Dispatch.session({ engine = engine }, function(s)
			s.type({ A, 1, 5000 })
			assert_eq(s.hook.capture_buffered_input(engine, A, at), nil)
		end)
	end)
end)

helpers.describe("engine row: the keyboard it is reported on", function()
	helpers.it("is the first one for a due hold whose key is up again", function()
		local owed
		local engine = Engines.new({ process = function() return {} end, tick = function() local batch = owed or {}; owed = nil; return batch end })
		Dispatch.session({ engine = engine, keyboards = BOTH }, function(s)
			s.queue(Dispatch.SECOND_SLOT, { Dispatch.EV_KEY, S, 1 }, { Dispatch.EV_KEY, S, 0 })
			s.hook.pump()
			owed = { { code = CTRL, value = 1, owner = S, holder = "hold" } }
			s.hook.pump()
			assert_eq(last_keyboard(s), Dispatch.KEYBOARD)
		end)
	end)

	helpers.it("is that of the buffered press for a due frame", function()
		local token
		local engine = owing(function() return { { owned_rows = { CTRL_DOWN }, frame = Engines.step(token, {}, { fresh = false }) } } end,
			{ process = function(engine, code, value, at_ms)
				if value == 1 then token = hook().capture_buffered_input(engine, code, at_ms) end
				return {}
			end })
		Dispatch.session({ engine = engine, keyboards = BOTH }, function(s)
			s.queue(Dispatch.SECOND_SLOT, { Dispatch.EV_KEY, S, 1 })
			s.hook.pump()
			assert_eq({ s.wire, last_keyboard(s) }, { { "29:1" }, Dispatch.SECOND })
		end)
	end)

	helpers.it("is the first one for a due frame without a press", function()
		local engine = owing({ { owned_rows = { CTRL_DOWN }, frame = Engines.step(nil, {}, { fresh = false }) } })
		Dispatch.session({ engine = engine }, function(s)
			s.type({ A, 1 })
			assert_eq({ s.wire, last_keyboard(s) }, { { "29:1" }, Dispatch.KEYBOARD })
		end)
	end)

	helpers.it("is the one each key is held on when a removed engine lifts them", function()
		local lifts = { { code = S, value = 0 }, { code = A, value = 0 } }
		for _, rows in ipairs({ lifts, { lifts[2], lifts[1] }, { lifts[1] }, { lifts[2] } }) do
			local engine = Engines.new({}, PLAIN)
			Dispatch.session({ engine = engine, keyboards = BOTH }, function(s)
				s.type({ A, 1 })
				s.queue(Dispatch.SECOND_SLOT, { Dispatch.EV_KEY, S, 1 })
				s.hook.pump()
				local reported = #s.physical
				engine.answers.release_all = function() engine.answers.release_all = nil; return rows end
				assert_eq(s.hook.set_remapper(nil), true)
				for index, row in ipairs(rows) do
					local source = s.physical[reported + index][5]:match("/dev/input/%w+$")
					assert_eq(source, row.code == S and Dispatch.SECOND or Dispatch.KEYBOARD, "row " .. index .. " of " .. #rows)
				end
			end)
		end
	end)

	helpers.it("is the hand's when a due key is given back whole", function()
		local engine = owing({ { code = S, value = 1, physical = true, owner = A } }, { fields = PLAIN })
		Dispatch.session({ engine = engine }, function(s)
			s.type({ A, 1 })
			assert_eq({ s.physical[1][5], s.first(s.chars) }, { Dispatch.KEYBOARD, { "s" } })
		end)
	end)
end)

helpers.describe("engine row: after the capture ended", function()
	--- Presses A for these rows; the action or the first key stops the hook.
	local function reported_after_stop(rows, frame)
		local engine = Engines.new({ process = function() return rows, nil, nil, frame end }, not frame and PLAIN or nil)
		local ended, after
		Dispatch.session({ engine = engine, on_tap = function() hook().stop() end }, function(s)
			s.type({ A, 1 })
			ended, after = not s.hook.isRunning(), #s.physical
		end)
		return { ended, after }
	end

	helpers.it("is neither written nor reported", function()
		local rows = { { tap = "stop" }, CTRL_DOWN }
		local frame = Engines.step(nil, {}, { fresh = false })
		frame.owned = true
		assert_eq(reported_after_stop(rows), { true, 0 }, "a plain row")
		assert_eq(reported_after_stop(rows, frame), { true, 0 }, "a row of an owned frame")
	end)

	helpers.it("is refused without a word when the engine is removed later", function()
		for _, observe in ipairs({ false, true }) do
			local acknowledged = {}
			local engine = Engines.new({ release_all = function() return { CTRL_UP } end,
				ack_retirement = function(_, accepted) acknowledged[#acknowledged + 1] = accepted; return accepted end })
			Dispatch.session({ engine = engine, observe = observe }, function(s)
				if not observe then
					engine.answers.release_all = nil
					s.hook.stop()
					engine.answers.release_all, acknowledged = function() return { CTRL_UP } end, {}
				end
				local reported = #s.physical
				assert_eq({ s.hook.set_remapper(nil), acknowledged }, { false, { false } })
				assert_eq({ #s.physical, s.wire }, { reported, {} }, "observe " .. tostring(observe))
				engine.answers = {}
			end)
		end
	end)
end)

helpers.describe("engine row: after a due action ended or renewed the engine", function()
	helpers.it("is neither written nor reported", function()
		local cases = {
			["the hook stopped as time passed"] = { owing({ { tap = "stop" }, CTRL_DOWN }), function() hook().stop() end },
			["the same engine came back in an owned frame"] = { nil, function(engine) assert(hook().set_remapper(engine)) end },
		}
		for name, case in pairs(cases) do
			local frame = Engines.step(nil, {}, { fresh = false })
			frame.owned = true
			local engine = case[1] or Engines.new({ process = function() return { { tap = "again" }, CTRL_DOWN }, nil, nil, frame end })
			Dispatch.session({ engine = engine, on_tap = function() case[2](engine) end }, function(s)
				s.type({ A, 1 })
				assert_eq({ s.wire, #s.physical }, { {}, 0 }, name)
			end)
		end
	end)
end)

helpers.describe("engine row: a frame refused as its output closed", function()
	helpers.it("lets the engine go, since nothing it held can still be down", function()
		for _, due in ipairs({ false, true }) do
			local session, token
			local acknowledged = {}
			local answers = Engines.holding({ CTRL_UP }, acknowledged)
			local function frame()
				local step = Engines.step(token, {}, { ack = function() assert(session.writer.close_owned(session.output)); return false end })
				step.owned = true
				return step
			end
			answers.process = function(engine, code, value, at_ms)
				if value ~= 1 then return {} end
				token = hook().capture_buffered_input(engine, code, at_ms)
				if due then return {} end
				return {}, nil, nil, frame()
			end
			local engine = due and owing(function() return { { owned_rows = {}, frame = frame() } } end, answers) or Engines.new(answers)
			Dispatch.session({ engine = engine }, function(s)
				session = s
				s.type({ A, 1 })
				assert_eq({ s.hook.set_remapper(nil), acknowledged }, { true, { true } }, "due " .. tostring(due))
			end)
		end
	end)
end)

helpers.describe("engine row: a frame that was refused", function()
	helpers.it("tells the engine so when a row could not be read", function()
		local heard
		local frame = Engines.step(nil, {}, { fresh = false, ack = function(accepted) heard = accepted; return accepted end })
		frame.owned = true
		local engine = Engines.new({ process = function() return { { code = S, value = 1, holder = "pair" } }, nil, nil, frame end })
		Dispatch.session({ engine = engine }, function(s)
			s.on.layout.process = function() error("layout fault") end
			pcall(s.type, { A, 1 })
			s.on.layout.process = nil
			assert_eq(heard, false)
		end)
	end)

	helpers.it("goes on when an unbuffered due frame is not acknowledged", function()
		local engine = owing({ { owned_rows = {}, frame = Engines.step(nil, {}, { ack = function() return false end }) } })
		Dispatch.session({ engine = engine }, function(s)
			s.type({ A, 1 })
			assert_eq(s.hook.isRunning(), true)
			engine.answers.process = nil
			s.type({ S, 1 })
			assert_eq(s.wire, { "31:1" })
		end)
	end)

	helpers.it("leaves an action nobody listens to out of an owned frame", function()
		local frame = Engines.step(nil, {}, { fresh = false })
		frame.owned = true
		local engine = Engines.new({ process = function(_, code) if code == A then return { { tap = "copy" }, CTRL_DOWN }, nil, nil, frame end end })
		Dispatch.session({ engine = engine }, function(s)
			s.type({ A, 1 })
			assert_eq({ s.wire, s.hook.isRunning() }, { { "29:1" }, true })
		end)
	end)
end)

helpers.describe("engine removal: the keys in its custody", function()
	helpers.it("are lifted after the ones it still held", function()
		local custody = { { code = S, value = 0, holder = "custody" } }
		local engine = Engines.new({ process = function() return { CTRL_DOWN, { code = S, value = 1, holder = "custody" } } end,
			release_all = function() return { { code = CTRL, value = 0, holder = "pair" } } end },
			{ take_custody = function(self) if not self.leaving then return {} end; local rows = custody; custody = {}; return rows end })
		Dispatch.session({ engine = engine }, function(s)
			s.type({ A, 1 })
			engine.leaving = true
			assert_eq(s.hook.set_remapper(nil), true)
			engine.answers = {}
			assert_eq(s.wire, { "29:1", "31:1", "29:0", "31:0" })
		end)
	end)
end)

helpers.describe("engine lost while time passes, before the key", function()
	helpers.it("does not fail the pump", function()
		local token, pressed = nil, 0
		local engine
		engine = Engines.new({ process = function(own, code, value, at_ms)
			pressed = pressed + 1
			token = hook().capture_buffered_input(own, code, at_ms)
			return {}
		end, tick = function()
			if pressed ~= 1 or not engine.owes then return {} end
			engine.owes = false
			local step = Engines.step(token, {}, { ack = function() assert(hook().set_remapper(nil)); return true end })
			return { { owned_rows = {}, frame = Engines.journal({ step }) } }
		end })
		Dispatch.session({ engine = engine }, function(s)
			s.type({ A, 1 })
			engine.owes = true
			s.queue(Dispatch.KEYBOARD_SLOT, { Dispatch.EV_KEY, S, 1 })
			assert_eq({ pcall(s.hook.pump) }, { true })
			assert_eq(pressed, 1, "the removed engine hears no other key")
		end)
	end)

	helpers.it("retires the output of the capture it was replaced in", function()
		local broker = require("platform.input.modifier_broker")
		local other = broker.controlled()
		local session
		local engine = owing({ { tap = "restart" }, CTRL_DOWN })
		Dispatch.session({ engine = engine, on_tap = function()
			session.hook.stop()
			session.start.outputBroker = other
			session.hook.start(session.start)
		end }, function(s)
			session = s
			local own = require("platform.input.modifier_broker").for_channel(s.writer)
			s.type({ A, 1 })
			assert_eq({ s.hook.isRunning(), own.output_retired(), s.wire }, { true, true, {} })
		end)
	end)
end)
