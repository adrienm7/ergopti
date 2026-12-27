--- tests/unit/keyboard/test_waiting_key_costs.lua

--- ==============================================================================
--- MODULE: What A Waiting Key Must Not Cost
--- DESCRIPTION:
--- A key struck while another waits for its partner is typed even when the
--- settings are saved at that very moment: the waiting key alone is dropped. And
--- the first keys struck after the AI switch moved already follow it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.unit.keyboard.combination_engine_desk")
local Input = require("tests.support.core.input_owner_fixture")

local assert_eq = helpers.assert_eq
local CAPS, TAB, A = Desk.CAPS, Desk.TAB, Desk.A
local SETTINGS = "[mod_combos]\nsimultaneous_threshold_ms = 100\nsymmetric = true\n"
	.. '[mod_combos.config.tab_then_caps_lock]\ncombo = "copy"\n'

--- Strikes CapsLock then A through the real hook, the settings file being saved
--- at its `at_read`-th read of A.
--- @return string typed, integer reads
local function typed_when_saved(at_read)
	local reads, striking, rows = 0, false, {}
	Input.with_manager_session({ before_manager = function(session) session.bytes = SETTINGS end, on_guard = function(session)
		if not striking then return end
		reads = reads + 1
		if reads == at_read then session.bytes = SETTINGS:gsub("100", "101") end
	end }, function(session)
		session.rows = {}
		session.edge("a", CAPS, 1, 1000)
		striking = true
		session.edge("a", A, 1, 1050)
		striking = false
		for _, row in ipairs(session.rows) do rows[#rows + 1] = row[1] .. ":" .. row[2] end
	end)
	return table.concat(rows, " "), reads
end

helpers.describe("waiting key: the key struck after it", function()
	helpers.it("is typed when the first one is dropped while it is given back", function()
		Desk.with({ altered = true }, function(desk)
			desk.key(CAPS, 1, 0)
			desk.during = function() desk.settings = false end
			local answer = desk.key(A, 1, 40)
			assert_eq({ answer.frame.replay, answer.frame.ack(true) }, { true, true })
		end)
	end)

	helpers.it("is typed through the real hook when the settings are saved meanwhile", function()
		assert_eq(typed_when_saved(0), "29:1 30:1", "nothing saved: the hold, then the key")
		for at_read = 1, 11 do assert_eq(typed_when_saved(at_read), "30:1", "saved at read " .. at_read) end
	end)
end)

helpers.describe("waiting key: the AI switch", function()
	helpers.it("is followed by the first keys struck after it moved", function()
		local name = "ai.engine.prediction.engine"
		local previous, on = package.loaded[name], true
		package.loaded[name] = { is_enabled = function() return on end }
		local ok, failure = pcall(Desk.with, { options = { chords = { caps_lock_then_tab = "llm_generate_prediction" } } }, function(desk)
			local function together(at_ms)
				desk.key(CAPS, 1, at_ms)
				local answer = desk.key(TAB, 1, at_ms + 10)
				if answer.frame then answer.frame.ack(true) end
				desk.key(TAB, 0, at_ms + 20)
				desk.key(CAPS, 0, at_ms + 30)
				return answer.action
			end
			assert_eq(together(0), "llm_generate_prediction")
			on = false
			assert_eq(together(1000), nil, "the AI is off: the keys are their own")
			on = true
			assert_eq(together(2000), "llm_generate_prediction")
		end)
		package.loaded[name] = previous
		if not ok then error(failure, 0) end
	end)
end)
