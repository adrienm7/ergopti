--- tests/unit/hotstrings/engine/matcher/test_longer_over.lua

--- ==============================================================================
--- MODULE: The Longer Hotstring Takes the Shorter One Back
--- DESCRIPTION:
--- Behaviour of the records kept while a longer hotstring can still complete:
--- what is remembered after an expansion, how each typed key follows it, when a
--- hotstring waits, and how much a longer one erases and writes back.
--- ==============================================================================

local helpers = require("tests.helpers")
local LongerOver = require("hotstrings.engine.matcher.longer_over")

local SHORT = { trigger = "ab", tlen = 2, auto = true }

--- A core state whose catalogue holds one longer hotstring "abc" in `group`.
local function state_with(group, groups)
	local longer = { trigger = "abc", tlen = 3, auto = true, group = group }
	return { mappings_by_tail_char = {}, mappings = { SHORT, longer }, groups = groups, buffer = "X" }
end

--- A state whose catalogue has nothing longer than the completed hotstring.
local function dead_state()
	return { mappings_by_tail_char = {}, mappings = { SHORT }, buffer = "X" }
end

local function edit(extra)
	local out = { mapping = SHORT, text = "ab", covered = 2, stable = 0, shown = "X", boundary = true }
	for key, value in pairs(extra or {}) do out[key] = value end
	return out
end

local function noted(extra)
	return { mapping = SHORT, text = "ab", covered = 2, stable = 5, shown = "XYZ", screen = "XYZ",
		after = "hello XYZ", boundary = false, over_marker = extra }
end

helpers.describe("longer hotstring: what an expansion leaves behind", function()
	helpers.it("remembers the replaced letters while a longer hotstring covers them", function()
		local state = state_with()
		LongerOver.note(state, edit())
		helpers.assert_eq(state.longer_over, { mapping = SHORT, text = "ab", covered = 2, stable = 0,
			boundary = true, shown = "X", screen = "X", after = "X" })
	end)

	helpers.it("keeps nothing when no longer hotstring exists or the corpus was never sorted", function()
		local state = dead_state()
		state.longer_over = { after = "other" }
		LongerOver.note(state, edit())
		helpers.assert_nil(state.longer_over)
		local unsorted = state_with()
		unsorted.mappings_by_tail_char = nil
		LongerOver.note(unsorted, edit())
		helpers.assert_nil(unsorted.longer_over)
	end)

	helpers.it("ignores a longer hotstring whose group is off, and counts any other", function()
		local cases = {
			{ group = "g", groups = { g = { enabled = false } }, kept = false },
			{ group = "g", groups = { g = { enabled = true } }, kept = true },
			{ group = "g", groups = {}, kept = true },
			{ group = "g", groups = nil, kept = true },
			{ group = nil, groups = { g = { enabled = false } }, kept = true },
		}
		for index, case in ipairs(cases) do
			local state = state_with(case.group, case.groups)
			LongerOver.note(state, edit())
			helpers.assert_eq(state.longer_over ~= nil, case.kept, "case " .. index)
		end
	end)

	helpers.it("replaces the record when the expansion erased the longer way", function()
		local state = state_with()
		state.longer_over = noted()
		state.buffer = "X"
		LongerOver.note(state, edit({ text = "hello XYZ", over = {} }))
		helpers.assert_eq(state.longer_over, nil, "the new text covers no longer hotstring")
		state.longer_over = { after = "ab", shown = "a", screen = "a", stable = 0 }
		LongerOver.note(state, edit({ over = {} }))
		helpers.assert_eq(state.longer_over.shown, "X")
		helpers.assert_eq(state.longer_over.text, "ab")
	end)

	helpers.it("starts afresh when the screen was edited since the record", function()
		local state = state_with()
		state.longer_over = noted()
		LongerOver.note(state, edit())
		helpers.assert_eq(state.longer_over.text, "ab")
		helpers.assert_eq(state.longer_over.shown, "X")
	end)
end)

helpers.describe("longer hotstring: an expansion on top of the shorter one", function()
	--- Fires on the shorter one's text and returns the updated record.
	local function on_top(stable, shown)
		local state = dead_state()
		local record = noted()
		state.longer_over, state.buffer = record, "NEW"
		LongerOver.note(state, { mapping = SHORT, text = "hello XYZ", stable = stable, shown = shown })
		helpers.assert_true(state.longer_over == record, "only the screen changed")
		return record
	end

	helpers.it("rewrites only the end of what the shorter one wrote", function()
		local record = on_top(#"hello XYZ" - 2, "12")
		helpers.assert_eq(record.shown, "X12")
		helpers.assert_eq(record.screen, "X12")
		helpers.assert_eq(record.after, "NEW")
		helpers.assert_eq(record.stable, 5)
	end)

	helpers.it("can replace exactly all of it", function()
		local record = on_top(#"hello XYZ" - 3, "123")
		helpers.assert_eq(record.shown, "123")
		helpers.assert_eq(record.screen, "123")
		helpers.assert_eq(record.stable, 5)
	end)

	helpers.it("eats into the untouched text when it reaches further back", function()
		local record = on_top(#"hello XYZ" - 5, "12")
		helpers.assert_eq(record.shown, "12")
		helpers.assert_eq(record.screen, "12")
		helpers.assert_eq(record.stable, 3)
	end)

	helpers.it("appends when nothing on screen was replaced by the edit", function()
		local record = on_top(#"hello XYZ", "!")
		helpers.assert_eq(record.shown, "XYZ!")
		helpers.assert_eq(record.stable, 5)
	end)
end)

helpers.describe("longer hotstring: following the typed keys", function()
	helpers.it("answers the record only for the buffer it left", function()
		local record = noted()
		helpers.assert_true(LongerOver.current({ longer_over = record }, "hello XYZ") == record)
		helpers.assert_nil(LongerOver.current({ longer_over = record }, "hello XY"))
		helpers.assert_nil(LongerOver.current({}, "hello XYZ"))
	end)

	helpers.it("adds the typed key to the letters and the screen", function()
		local record = noted()
		local state = { longer_over = record, buffer = "hello XYZ★" }
		helpers.assert_true(LongerOver.follow(state, "★", 1) == record)
		helpers.assert_eq(record.text, "ab★")
		helpers.assert_eq(record.covered, 3)
		helpers.assert_eq(record.shown, "XYZ★")
		helpers.assert_eq(record.screen, "XYZ★")
		helpers.assert_eq(record.after, "hello XYZ★")
	end)

	helpers.it("forgets the letters once the buffer reads something else", function()
		local state = { longer_over = noted(), buffer = "hello XY" }
		helpers.assert_nil(LongerOver.follow(state, "c", 1))
		helpers.assert_nil(state.longer_over)
		helpers.assert_nil(LongerOver.follow(state, "c", 1))
	end)

	helpers.it("drops the letters only when no longer hotstring can complete", function()
		local state = state_with()
		state.longer_over = { mapping = SHORT, text = "ab", covered = 2, boundary = true }
		local kept = state.longer_over
		LongerOver.drop_when_impossible(state)
		helpers.assert_true(state.longer_over == kept)
		kept.text = "zz"
		LongerOver.drop_when_impossible(state)
		helpers.assert_nil(state.longer_over)
		LongerOver.drop_when_impossible(state)
		helpers.assert_nil(state.longer_over)
	end)
end)

helpers.describe("longer hotstring: a result that waits", function()
	local function waiting()
		return { mapping = SHORT, plain = "ab", covered = 2, back = "", boundary = true }
	end

	helpers.it("waits with the buffer and no typed key yet", function()
		local state = state_with()
		state.buffer = "ab"
		local record = waiting()
		helpers.assert_eq(LongerOver.wait(state, record), true)
		helpers.assert_true(state.longer_wait == record)
		helpers.assert_eq(record.text, "ab")
		helpers.assert_eq(record.keys, "")
	end)

	helpers.it("fires at once when another record holds or nothing longer exists", function()
		local state = state_with()
		state.buffer, state.longer_over = "ab", { after = "ab" }
		helpers.assert_eq(LongerOver.wait(state, waiting()), false)
		helpers.assert_nil(state.longer_wait)
		local dead = dead_state()
		dead.buffer = "ab"
		helpers.assert_eq(LongerOver.wait(dead, waiting()), false)
		helpers.assert_nil(dead.longer_wait)
	end)

	helpers.it("hands the waiting hotstring the typed key and lets it go", function()
		local state = state_with()
		local record = waiting()
		record.text, record.keys = "ab", ""
		state.longer_wait, state.buffer = record, "ab★"
		helpers.assert_true(LongerOver.follow_waiting(state, "★", 1) == record)
		helpers.assert_nil(state.longer_wait)
		helpers.assert_eq(record.text, "ab★")
		helpers.assert_eq(record.keys, "★")
		helpers.assert_eq(record.covered, 3)
	end)

	helpers.it("answers nothing when none waits or the text was edited", function()
		local state = state_with()
		state.buffer = "abc"
		helpers.assert_nil(LongerOver.follow_waiting(state, "c", 1))
		local record = waiting()
		record.text, record.keys = "zz", ""
		state.longer_wait = record
		helpers.assert_nil(LongerOver.follow_waiting(state, "c", 1))
		helpers.assert_nil(state.longer_wait)
		helpers.assert_eq(record.keys, "")
	end)

	helpers.it("goes back to waiting only while a longer one is still possible", function()
		local state = state_with()
		local record = { mapping = SHORT, text = "ab", covered = 2, boundary = true }
		helpers.assert_eq(LongerOver.waits_on(state, record), true)
		helpers.assert_true(state.longer_wait == record)
		state.longer_wait = nil
		record.text = "ax"
		helpers.assert_eq(LongerOver.waits_on(state, record), false)
		helpers.assert_nil(state.longer_wait)
	end)
end)

helpers.describe("longer hotstring: what it takes back", function()
	local record = { stable = #"ét ", shown = "OUT★", text = "ét ab" }

	helpers.it("erases the output and nothing before it when it starts inside the replaced letters", function()
		local erase, first = LongerOver.reach(record, #"ét a", "★")
		helpers.assert_eq(first, #"ét " + 1)
		helpers.assert_eq(erase, 3)
	end)

	helpers.it("also erases the untouched characters it reaches back over, counted as characters", function()
		local erase, first = LongerOver.reach(record, 1, "★")
		helpers.assert_eq(first, 1)
		helpers.assert_eq(erase, 3 + 3)
		local partial, from = LongerOver.reach(record, #"é" + 1, "★")
		helpers.assert_eq(from, #"é" + 1)
		helpers.assert_eq(partial, 3 + 2)
	end)
end)
