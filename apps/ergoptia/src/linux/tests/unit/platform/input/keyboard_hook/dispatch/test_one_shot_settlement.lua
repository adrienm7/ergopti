--- tests/unit/platform/input/keyboard_hook/dispatch/test_one_shot_settlement.lua

--- ==============================================================================
--- MODULE: Settling A One-Shot Shift Withdrawn In The Middle Of Its Key
--- DESCRIPTION:
--- The arm is withdrawn after Shift went down for the next key and before that
--- key did. The capture ends and lifts Shift. The engine is let go only when
--- each key it still counts as held was either lifted or never written, by the
--- very rows it had handed over; otherwise it stays installed and answerable.
--- ==============================================================================

local helpers = require("tests.helpers")
local Dispatch = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_fixture")
local Engines = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_engine")

local assert_eq = helpers.assert_eq
local A, S, D, SHIFT, ARM = 30, 31, 32, 42, "one_shot_shift"

--- One key-up the engine counts as owed.
local function owed(code, holder) return { code = code, value = 0, holder = holder or "shot" } end

--- Spends an arm on S, withdrawn once Shift is on the wire, then removes the
--- engine.
--- @param case table { held = the engine's owed rows, answers?, rows?,
---   before?(session), start?, runs_on?, owned?, until_up?, noted?(session), ended?(session), written?(rows, held, session) }
--- @return table { engine removed, its acknowledgements }
--- @return table wire
--- @return integer asks How often it was asked to acknowledge by then.
local function settled(case)
	local session, allowed = nil, true
	local held, acknowledged = {}, {}
	local rows = case.rows or { { code = SHIFT, value = 1, holder = "shot" }, { code = S, value = 1, holder = "shot" }, owed(SHIFT) }
	local answers = { release_all = function() return held end,
		ack_retirement = function(_, accepted, rows)
			acknowledged[#acknowledged + 1] = tostring(accepted) .. " " .. #rows
			if accepted then for index = #rows, 1, -1 do rows[index] = nil end end
			return true
		end }
	for name, answer in pairs(case.answers or {}) do answers[name] = function(...) return answer(held, ...) end end
	answers.process = function(_, code, value)
		if code == S and value == 1 then
			session.owner_state = "consumed"
			for index, row in ipairs(case.held or {}) do held[index] = row end
			if not case.owned then return rows end
			local delivery = Engines.step(nil, {}, case.owned ~= true and case.owned or nil)
			delivery.owned = true
			return rows, nil, nil, delivery
		end
		if code ~= A or value ~= 1 then return {} end
		local frame = Engines.step(nil, {}, { fresh = false, run = function(callback) return callback(ARM, "pair") end })
		frame.owned = true
		return {}, ARM, "pair", frame
	end
	local result, wire, asks
	local engine = Engines.new(answers)
	Dispatch.session({ engine = engine, on_tap = function(action)
		if action == "note" then case.noted(session) end
		return ARM
	end, before = function(s)
		session, s.engine = s, engine
		s.on.issuer.capture_input_guard = function() return function() return allowed and not s.stale end end
		if case.before then case.before(s) end
	end, start = case.start }, function(s)
		s.type({ A, 1, 5000 })
		s.on_wire = function(code, value)
			if code ~= SHIFT or value ~= (case.until_up and 0 or 1) then return end
			allowed = false
			if case.written then case.written(rows, held, s) end
		end
		s.type({ S, 1 })
		wire = s.written()
		assert_eq(s.hook.isRunning(), case.runs_on == true)
		if case.ended then case.ended(s) end
		result = { s.hook.set_remapper(nil), { unpack(acknowledged) } }
		asks = Engines.count(engine, "ack_retirement")
	end)
	return result, wire, asks
end

local KEPT = { false, {} }

--- An engine let go after acknowledging `count` keys, then that none is left.
local function let_go(count) return { true, { "true " .. count, "true 0" } } end

helpers.describe("one-shot settlement: what the engine still counts as held", function()
	helpers.it("is settled when each key was lifted or never went down", function()
		for name, held in pairs({ ["the Shift"] = { owed(SHIFT) }, ["and the key that was cancelled"] = { owed(SHIFT), owed(S) }, ["nothing"] = {} }) do
			local result, wire = settled({ held = held })
			assert_eq(result, let_go(#held), name)
			assert_eq(wire, { "42:1", "42:0" }, name .. ": Shift does not stay down")
		end
	end)

	helpers.it("is settled when the engine names its holders apart from its rows", function()
		local result = settled({ held = { { code = SHIFT, value = 0 }, { code = S, value = 0 } },
			rows = { { code = SHIFT, value = 1 }, { code = S, value = 1 }, { code = SHIFT, value = 0 } },
			answers = { output_holder = function() return "shot" end } })
		assert_eq(result, let_go(2))
	end)

	helpers.it("is not settled with a key nobody can account for", function()
		local cases = {
			["a key it never handed over"] = { owed(SHIFT), owed(D) },
			["the cancelled key under another holder"] = { owed(S, "other") },
			["the Shift under another holder"] = { owed(SHIFT, "other") },
			["a key it wants pressed"] = { { code = SHIFT, value = 1, holder = "shot" } },
			["a key without a holder"] = { { code = SHIFT, value = 0 } },
		}
		for name, held in pairs(cases) do assert_eq(settled({ held = held }), KEPT, name) end
	end)
end)

--- An engine whose nth list of owed rows goes through `alter(held)`.
local function answering(nth, alter)
	local asked = 0
	return { release_all = function(held)
		asked = asked + 1
		return asked == nth and alter(held) or asked ~= nth and held or nil
	end }
end

helpers.describe("one-shot settlement: an engine that changes its mind", function()
	helpers.it("is not settled when the rows it handed over were altered", function()
		local alterations = {
			["another key"] = function(rows) rows[2].code = D end,
			["another value"] = function(rows) rows[2].value = 0 end,
			["another holder"] = function(rows) rows[2].holder = "other" end,
			["another row"] = function(rows) rows[2] = { code = S, value = 1, holder = "shot" } end,
		}
		for name, written in pairs(alterations) do
			assert_eq(settled({ held = { owed(S) }, written = written }), KEPT, name)
		end
	end)

	helpers.it("is not settled when a row before the owed one was altered", function()
		local function three()
			return { { code = SHIFT, value = 1, holder = "shot" }, { code = D, value = 1, holder = "shot" }, { code = S, value = 1, holder = "shot" } }
		end
		assert_eq(settled({ held = { owed(S) }, rows = three() }), let_go(1), "the rows it handed over")
		local alterations = {
			["only its key"] = function(rows) rows[2].code = A end,
			["only its value"] = function(rows) rows[2].value = 0 end,
			["only its holder"] = function(rows) rows[2].holder = "other" end,
		}
		for name, written in pairs(alterations) do
			assert_eq(settled({ held = { owed(S) }, rows = three(), written = written }), KEPT, name)
		end
	end)

	helpers.it("is not settled when it fails to say what it holds", function()
		assert_eq(settled({ held = { owed(SHIFT) }, answers = answering(1, function() return nil end) }), KEPT, "no list")
		assert_eq(settled({ held = { owed(SHIFT) }, answers = answering(1, function() error("engine fault") end) }), KEPT, "a failure")
	end)

	helpers.it("is not settled when what it holds changes while the capture ends", function()
		local changes = {
			["another key"] = function(held) held[1].code = D; return held end,
			["another value"] = function(held) held[1].value = 1; return held end,
			["another holder"] = function(held) held[1].holder = "other"; return held end,
			["another row"] = function(held) held[1] = owed(SHIFT); return held end,
			["one key more"] = function(held) held[2] = owed(D); return held end,
		}
		for name, change in pairs(changes) do
			assert_eq(settled({ held = { owed(SHIFT) }, answers = answering(2, change) }), KEPT, name)
		end
	end)
end)

helpers.describe("one-shot settlement: an engine asked again", function()
	helpers.it("is settled later when its last answer is not the rows it gave first", function()
		assert_eq(settled({ held = { owed(SHIFT) }, answers = answering(3, function() return { owed(SHIFT) } end) }), let_go(1), "a copy")
		assert_eq(settled({ held = { owed(SHIFT) }, answers = answering(3, function() error("engine fault") end) }), let_go(1), "a failure")
	end)

	helpers.it("is asked again when it acknowledged nothing the first time", function()
		local asked = 0
		local result = settled({ held = { owed(SHIFT) }, answers = { ack_retirement = function()
			asked = asked + 1
			return asked > 1
		end } })
		assert_eq({ result[1], asked }, { true, 3 })
	end)

	helpers.it("is settled without a word once its virtual keyboard is closed", function()
		local result = settled({ held = { owed(SHIFT), owed(D) }, ended = function(s) assert(s.writer.close_owned(s.output)) end })
		assert_eq(result, let_go(2))
	end)

	helpers.it("is not settled while the output holds a key back", function()
		assert_eq(settled({ held = { owed(SHIFT) }, answers = answering(3, function() return nil end), ended = function(s)
			local broker = require("platform.input.modifier_broker").for_channel(s.writer)
			assert(broker.edge({}, D, 1, s.writer.emit).ok and broker.handoff(D, "suspended", s.writer.emit).ok)
		end }), KEPT)
	end)

	helpers.it("is not settled by another capture", function()
		assert_eq(settled({ held = { owed(SHIFT) }, answers = answering(3, function() return nil end), ended = function(s)
			s.on_wire = nil
			s.hook.start(s.start)
			assert(s.hook.isRunning(), "the next capture runs")
		end }), KEPT)
	end)

	helpers.it("is not settled by a closed virtual keyboard when it fails to answer", function()
		local function closed(answers) return settled({ held = { owed(SHIFT), owed(D) }, answers = answers,
			ended = function(s) assert(s.writer.close_owned(s.output)) end }) end
		assert_eq(closed(answering(3, function() return nil end)), KEPT, "no list")
		assert_eq(closed(answering(3, function() return "text" end)), KEPT, "no table")
		assert_eq(closed(answering(3, function() error("engine fault") end)), KEPT, "a failure")
		local asked = 0
		local later, _, asks = closed({ ack_retirement = function() asked = asked + 1; return asked > 1 end })
		assert_eq({ later[1], asks }, { false, 1 }, "a refusal is not asked twice at once")
		for name, answer in pairs({ refused = function() return false end, failed = function() error("engine fault") end }) do
			assert_eq(closed({ ack_retirement = answer }), KEPT, name)
		end
	end)

	helpers.it("still ends the capture when the engine forgot the arm it spent", function()
		local result, wire = settled({ held = { owed(SHIFT) }, written = function(_, _, s) s.owner_state = nil end })
		assert_eq({ result, wire }, { let_go(1), { "42:1", "42:0" } })
	end)

	helpers.it("is asked what it holds through the function it was installed with", function()
		local other = 0
		local result = settled({ held = { owed(SHIFT) }, written = function(_, _, s)
			s.engine.release_all = function() other = other + 1; return {} end
		end })
		assert_eq({ result, other }, { KEPT, 0 })
	end)
end)

helpers.describe("one-shot settlement: an engine that changes its mind, part 2", function()
	helpers.it("is not settled when it does not acknowledge", function()
		for name, answer in pairs({ refused = function() return false end, unclear = function() return "yes" end,
			failed = function() error("engine fault") end }) do
			assert_eq(settled({ held = { owed(SHIFT) }, answers = { ack_retirement = answer } }), KEPT, name)
		end
	end)
end)

--- One key-down the engine answers for.
local function down(code) return { code = code, value = 1, holder = "shot" } end

helpers.describe("one-shot settlement: a batch withdrawn before its end", function()
	--- Withdraws the arm as the engine opens its delivery.
	local function at_once(case)
		local session
		case.before = function(s) session = s end
		case.answers = case.answers or {}
		case.answers.begin_delivery = function() session.stale = session.owner_state == "consumed"; return {} end
		return settled(case)
	end

	helpers.it("counts a key that went down and up as written", function()
		local result, wire = settled({ rows = { down(SHIFT), owed(SHIFT), down(S) }, held = { owed(SHIFT) }, until_up = true })
		assert_eq({ result, wire }, { KEPT, { "42:1", "42:0" } })
	end)

	helpers.it("counts its first key as cancelled when it was withdrawn before it", function()
		local result, wire = at_once({ rows = { down(S), owed(S) }, held = { owed(S) } })
		assert_eq({ result, wire }, { let_go(1), {} })
	end)

	helpers.it("proves nothing when the engine did not take the rest back", function()
		local function refuse() return false end
		assert_eq(at_once({ rows = { down(S) }, held = { owed(S) }, answers = { end_delivery = refuse } }), KEPT)
	end)

	helpers.it("counts the key after an action that withdrew it as cancelled", function()
		local result, wire = settled({ rows = { { tap = "note" }, down(S) }, held = { owed(S) }, noted = function(s) s.stale = true end })
		assert_eq({ result, wire }, { let_go(1), {} })
	end)

	helpers.it("does not hold up the next engine once it is settled", function()
		settled({ held = { owed(SHIFT) }, answers = answering(3, function() error("engine fault") end), ended = function(s)
			assert_eq({ s.hook.set_remapper(nil), s.hook.set_remapper(Engines.new()) }, { true, true })
		end })
	end)
end)

helpers.describe("one-shot settlement: an owned frame", function()
	--- Spends the arm in one owned frame; what the engine heard of it.
	local function heard(rows, fields, written)
		local answers = {}
		fields.ack = function(accepted) answers[#answers + 1] = accepted; return accepted and fields.agrees ~= false end
		local detail
		local _, wire = settled({ rows = rows, held = {}, owned = fields, written = written, before = fields.before, ended = function(s)
			detail = s.hook.last_stop().detail
		end })
		return { answers, wire, detail }
	end
	local WITHDRAWN = "input-owner logical delivery was withdrawn"

	helpers.it("is refused when the arm was withdrawn by its last key", function()
		assert_eq(heard({ down(SHIFT) }, {}), { { false }, { "42:1", "42:0" }, WITHDRAWN })
	end)

	helpers.it("is refused before its first key when the arm was withdrawn before it", function()
		local session
		assert_eq(heard({ down(S) }, { before = function(s) session = s end, fresh = function() session.stale = true; return true end }),
			{ { false }, {}, WITHDRAWN })
	end)

	helpers.it("ends the capture when the engine does not agree that it was written", function()
		assert_eq(heard({ down(S) }, { agrees = false }), { { true }, { "31:1", "31:0" }, "owned input delivery acknowledgment refused" })
	end)
end)

helpers.describe("one-shot settlement: the devices and the output", function()
	helpers.it("are all closed with the capture, and again with the next one", function()
		settled({ held = { owed(SHIFT) }, before = function(s)
			s.keyboards, s.pointers = { Dispatch.KEYBOARD, Dispatch.SECOND }, { Dispatch.MOUSE }
			s.on.reader.reconcile_sources = nil
		end, start = { onClick = true }, ended = function(s)
			assert_eq(next(s.slots), nil, "no keyboard stays grabbed")
			s.on_wire = nil
			assert(s.hook.set_remapper(nil))
			s.hook.start(s.start)
			assert(s.hook.isRunning() and s.slots[Dispatch.KEYBOARD_SLOT] and s.slots[Dispatch.MOUSE_SLOT])
			s.hook.stop()
			assert_eq(next(s.slots), nil, "nor in the next capture")
		end })
	end)

	helpers.it("are left to the new engine, but the output is closed, when one is installed meanwhile", function()
		for name, successor in pairs({ ["another engine"] = function() return Engines.new() end, ["the same one"] = function(s) return s.engine end }) do
			local retired
			settled({ held = {}, written = function(_, _, s) assert(s.hook.set_remapper(successor(s))) end, ended = function(s)
				retired = require("platform.input.modifier_broker").for_channel(s.writer).output_retired()
			end, runs_on = true, owned = true })
			assert_eq(retired, true, name)
		end
	end)
end)

helpers.describe("one-shot settlement: a key a busy output refused in an earlier capture", function()
	helpers.it("is not settled, and ends the capture without a fault", function()
		local session, allowed, owes = nil, true, false
		local engine = Engines.new({ release_all = function() return owes and { owed(D) } or {} end, process = function(_, code, value)
			if code == D and value == 1 then return { down(D) } end
			if code == S and value == 1 then
				session.owner_state, owes = "consumed", true
				return { down(SHIFT), down(S), owed(SHIFT) }
			end
			if code ~= A or value ~= 1 then return {} end
			local frame = Engines.step(nil, {}, { fresh = false, run = function(callback) return callback(ARM, "pair") end })
			frame.owned = true
			return {}, ARM, "pair", frame
		end })
		Dispatch.session({ engine = engine, on_tap = function() return ARM end, before = function(s)
			session = s
			s.on.issuer.capture_input_guard = function() return function() return allowed end end
		end }, function(s)
			local injection = assert(require("platform.input.modifier_broker").for_channel(s.writer).begin())
			s.type({ D, 1 })
			assert(injection.finish())
			assert_eq({ s.wire, s.hook.isRunning() }, { {}, false }, "the output was not the hook's to write")
			s.hook.start(s.start)
			s.type({ A, 1, 5000 })
			s.on_wire = function() allowed = false end
			s.type({ S, 1 })
			assert_eq({ s.wire, s.hook.isRunning(), s.hook.set_remapper(nil) }, { { "42:1", "42:0" }, false, false })
		end)
	end)
end)

helpers.describe("one-shot settlement: a key the engine held before, from another keyboard", function()
	helpers.it("is found on the keyboard it was pressed on", function()
		local CTRL = 29
		local first = { { code = CTRL, value = 1, holder = "caps" } }
		local owned = { owed(CTRL, "caps"), owed(SHIFT) }
		local session, allowed, held, answered = nil, true, {}, 0
		local engine = Engines.new({ release_all = function() return held end,
			ack_retirement = function(_, _, rows)
				answered = answered + 1
				for index = #rows, 1, -1 do rows[index] = nil end
				return true
			end,
			process = function(_, code, value)
				if code == D and value == 1 then return first end
				if code == S and value == 1 then
					session.owner_state, held[1], held[2] = "consumed", owned[1], owned[2]
					return { { code = SHIFT, value = 1, holder = "shot" }, { code = S, value = 1, holder = "shot" }, owed(SHIFT) }
				end
				if code ~= A or value ~= 1 then return {} end
				local frame = Engines.step(nil, {}, { fresh = false, run = function(callback) return callback(ARM, "pair") end })
				frame.owned = true
				return {}, ARM, "pair", frame
			end })
		Dispatch.session({ engine = engine, keyboards = { Dispatch.KEYBOARD, Dispatch.SECOND }, on_tap = function() return ARM end,
			before = function(s)
				session = s
				s.on.issuer.capture_input_guard = function() return function() return allowed end end
			end }, function(s)
			s.queue(Dispatch.SECOND_SLOT, { Dispatch.EV_KEY, D, 1 })
			s.hook.pump()
			s.type({ A, 1, 5000 })
			s.on_wire = function(code) if code == SHIFT then allowed = false end end
			s.type({ S, 1 })
			assert_eq({ s.wire[1], s.wire[2], #s.wire }, { "29:1", "42:1", 4 }, "both keys went up")
			assert_eq({ s.hook.set_remapper(nil), answered }, { true, 2 })
		end)
	end)
end)
