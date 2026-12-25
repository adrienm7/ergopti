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
--- @param case table { held = the engine's owed rows, answers?, rows?, written?(rows, held) }
--- @return table { engine removed, its acknowledgements }
--- @return table wire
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
			return rows
		end
		if code ~= A or value ~= 1 then return {} end
		local frame = Engines.step(nil, {}, { fresh = false, run = function(callback) return callback(ARM, "pair") end })
		frame.owned = true
		return {}, ARM, "pair", frame
	end
	local result, wire
	Dispatch.session({ engine = Engines.new(answers), on_tap = function() return ARM end, before = function(s)
		session = s
		s.on.issuer.capture_input_guard = function() return function() return allowed end end
	end }, function(s)
		s.type({ A, 1, 5000 })
		s.on_wire = function(code, value)
			if code ~= SHIFT or value ~= 1 then return end
			allowed = false
			if case.written then case.written(rows, held) end
		end
		s.type({ S, 1 })
		wire = s.written()
		assert_eq(s.hook.isRunning(), false)
		result = { s.hook.set_remapper(nil), acknowledged }
	end)
	return result, wire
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

	--- An engine whose nth list of owed rows goes through `alter(held)`.
	local function answering(nth, alter)
		local asked = 0
		return { release_all = function(held)
			asked = asked + 1
			return asked == nth and alter(held) or asked ~= nth and held or nil
		end }
	end

	helpers.it("is not settled when it fails to say what it holds", function()
		assert_eq(settled({ held = { owed(SHIFT) }, answers = answering(1, function() return nil end) }), KEPT, "no list")
		assert_eq(settled({ held = { owed(SHIFT) }, answers = answering(1, function() error("engine fault") end) }), KEPT, "a failure")
	end)

	helpers.it("is not settled when it does not acknowledge", function()
		for name, answer in pairs({ refused = function() return false end, unclear = function() return "yes" end,
			failed = function() error("engine fault") end }) do
			assert_eq(settled({ held = { owed(SHIFT) }, answers = { ack_retirement = answer } }), KEPT, name)
		end
	end)
end)
