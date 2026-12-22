--- _shared/tests/lua/keyboard/tap_dance_contract.lua

--- ==============================================================================
--- MODULE: Tap-Dance Corpus Contract
--- DESCRIPTION:
--- Replays _shared/tests/corpus/tap_dance/vectors.json through a tap-dance
--- machine and compares every step's decisions and deadline with the corpus,
--- then checks the shared maximum of taps and one past it. The Lua drivers hand
--- it the shared machine; the Windows suite replays the same file through its
--- AutoHotkey port and pins the same count.
--- ==============================================================================

local M = {}

-- The case count, pinned so a truncated corpus fails instead of shrinking the
-- contract. windows/tests/meta/keyboard/tap_hold/test_corpus_tap_dance.ahk pins it too.
M.CASE_COUNT = 40

local OPS = { down = true, up = true, other_down = true, tick = true, cancel = true }





-- =====================================
-- =====================================
-- ======= 1/ Reading the corpus =======
-- =====================================
-- =====================================

--- The machine spec of a corpus dance: every listed count gets an action named
--- after its slot, and count 1 always has its tap.
--- @param dance table The case's `dance`.
--- @param max_count integer The shared maximum of taps.
--- @return table spec As tap_dance.new takes it.
function M.spec(dance, max_count)
	local taps, holds = { [1] = "tap_1" }, {}
	for _, count in ipairs(dance.taps) do taps[count] = "tap_" .. count end
	for _, count in ipairs(dance.holds) do holds[count] = "hold_" .. count end
	for _, count in ipairs(dance.same_hold or {}) do holds[count] = holds[1] end
	local early = {}
	for _, count in ipairs(dance.early or {}) do early[count] = true end
	return { taps = taps, early = early, holds = holds, term_ms = dance.term_ms, interrupt = dance.interrupt,
		max_count = max_count, at_once = dance.at_once, lone_tap_ms = dance.lone_tap_ms, tap_min_ms = dance.tap_min_ms }
end

--- Spells decisions as the corpus does.
--- @param decisions table
--- @return string
function M.spell(decisions)
	local parts = {}
	for index, decision in ipairs(decisions) do
		parts[index] = decision.kind .. ":" .. tostring(decision.count)
	end
	return table.concat(parts, " ")
end

local function check_case(helpers, case)
	helpers.assert_true(type(case.id) == "string" and case.id ~= "", "a case has no id")
	helpers.assert_true(type(case.dance) == "table", case.id .. ": no dance")
	helpers.assert_true(type(case.is_dance) == "boolean", case.id .. ": no is_dance")
	local last = -math.huge
	for index, step in ipairs(case.steps) do
		helpers.assert_true(OPS[step[1]] == true, case.id .. ": step " .. index .. " has no known op")
		helpers.assert_true(type(step[2]) == "number" and step[2] >= last, case.id .. ": step " .. index .. " goes back in time")
		helpers.assert_true(type(step[3]) == "string", case.id .. ": step " .. index .. " has no out")
		last = step[2]
	end
end




-- =====================================
-- =====================================
-- ======= 2/ Replay ===================
-- =====================================
-- =====================================

--- Runs one step on a machine.
--- @return table decisions
local function run(machine, step)
	return machine[step[1]](machine, step[2])
end

--- Replays one case and asserts each step.
--- @param helpers table Driver test helpers.
--- @param case table One corpus case.
--- @param TapDance table A module with shape, is_dance and new, as the shared one.
--- @param max_count integer The shared maximum of taps.
local function replay_case(helpers, case, TapDance, max_count)
	check_case(helpers, case)
	local spec = M.spec(case.dance, max_count)
	helpers.assert_eq(TapDance.is_dance(TapDance.shape(spec)), case.is_dance, case.id .. ": is_dance")
	local machine = TapDance.new(spec)
	for index, step in ipairs(case.steps) do
		local where = string.format("%s step %d (%s at %d)", case.id, index, step[1], step[2])
		helpers.assert_eq(M.spell(run(machine, step)), step[3], where .. ": decisions")
		local options = step[4] or {}
		if options.deadline ~= nil then
			-- JSON has no nil a decoder keeps: "none" is no deadline.
			local expected = options.deadline
			if expected == "none" then expected = nil end
			helpers.assert_eq(machine:deadline(), expected, where .. ": deadline")
		end
	end
end

--- Declares one test per case, plus the pinned case count.
--- @param helpers table Driver test helpers.
--- @param driver string "linux" or "macos", for the suite title.
--- @param corpus table The decoded vectors.json.
--- @param TapDance table A module with shape, is_dance and new, as the shared one.
--- @param max_count integer The shared maximum of taps, as the driver loads it.
function M.run(helpers, driver, corpus, TapDance, max_count)
	helpers.describe("tap-dance corpus (" .. driver .. ")", function()
		helpers.it("holds the pinned number of cases", function()
			helpers.assert_eq(#corpus.cases, M.CASE_COUNT, "vectors.json changed size: update CASE_COUNT with the corpus")
		end)
		local seen = {}
		for _, case in ipairs(corpus.cases) do
			helpers.it("(tap-dance-vector) " .. tostring(case.id), function()
				helpers.assert_true(not seen[case.id], tostring(case.id) .. " is listed twice")
				seen[case.id] = true
				replay_case(helpers, case, TapDance, max_count)
			end)
		end
		helpers.it("(tap-dance-max) counts up to the shared maximum and refuses one past it", function()
			local function spec_at(count)
				return M.spec({ taps = { count }, holds = {}, term_ms = 200, interrupt = "hold" }, max_count)
			end
			local machine = TapDance.new(spec_at(max_count))
			for press = 1, max_count do
				local at = press * 100
				helpers.assert_eq(M.spell(machine:down(at)), press == max_count and "tap:" .. max_count or "",
					"key-down " .. press)
				helpers.assert_eq(M.spell(machine:up(at + 40)), "", "release " .. press)
			end
			helpers.assert_throws(function() TapDance.new(spec_at(max_count + 1)) end)
		end)
	end)
end

return M
