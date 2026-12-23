--- _shared/tests/lua/shortcuts/release_chord_contract.lua

--- Two modifiers pressed together and let go (ADR 013): the shared corpus
--- through the recognizer, then what the session does with a recognized chord.

--- The recognizer over the shared corpus.
local function corpus_cases(helpers, corpus)
	local ReleaseChord = require("shortcuts.engine.sequences.release_chord")
	helpers.describe("release chord: the shared corpus", function()
		for _, vector in ipairs(corpus.vectors) do
			helpers.it("(release-chord) " .. vector.id, function()
				local chord = ReleaseChord.new(vector.pairs, corpus.press_max_ms)
				for index, event in ipairs(vector.events) do
					local at, edge, key, expected = event[1], event[2], event[3], event[4]
					local pair
					if edge == "spoil" then chord:spoil() else pair = chord[edge](chord, key, at) end
					helpers.assert_eq(pair and table.concat(pair, "+") or "none",
						expected and table.concat(expected, "+") or "none", vector.id .. " event " .. index)
				end
			end)
		end
	end)
end

--- The session around the recognizer.
local function session_cases(helpers, harness)
	local BOUND = { { trigger = "release-left_ctrl-left_shift", action = "palette" } }
	--- Plays { at, "+left_ctrl" | "-left_ctrl" | "key" } steps.
	local function play(h, steps)
		for _, step in ipairs(steps) do
			h.advance(step[1])
			if step[2] == "key" then h.session:key_down()
			else h.session:physical_modifier(step[2]:sub(2), step[2]:sub(1, 1) == "+", step[3]) end
		end
	end
	helpers.describe("shortcut sequence session: two modifiers let go together", function()
		helpers.it("(release-chord) runs the action once, at the release, whatever the order", function()
			local h = harness(BOUND)
			play(h, { { 0, "+left_shift" }, { 30, "+left_ctrl" } })
			helpers.assert_eq(h.fired, {}, "nothing while they are held")
			play(h, { { 90, "-left_shift" }, { 110, "-left_ctrl" } })
			helpers.assert_eq(h.fired, { "palette@sequence__release-left_ctrl-left_shift" })
			play(h, { { 500, "+left_ctrl" }, { 530, "+left_shift" }, { 590, "-left_shift" }, { 610, "-left_ctrl" } })
			helpers.assert_eq(#h.fired, 2)
		end)
		helpers.it("(release-chord) Ctrl+Shift+T and Ctrl+Shift+click run nothing", function()
			local h = harness(BOUND)
			play(h, { { 0, "+left_ctrl" }, { 30, "+left_shift" }, { 60, "key" }, { 90, "-left_shift" }, { 110, "-left_ctrl" } })
			helpers.assert_eq(h.fired, {})
		end)
		helpers.it("(release-chord) its keys are no first step, and the tap-holds learn the pair", function()
			local h = harness(BOUND)
			helpers.assert_eq(h.session:first_steps(), {})
			helpers.assert_eq(h.session:release_pairs(), { { "left_ctrl", "left_shift" } })
			helpers.assert_true(not h.session:is_candidate("shift"))
		end)
		helpers.it("(release-chord) a scope that excludes the application runs nothing", function()
			local h = harness({ { trigger = "release-left_ctrl-left_shift", action = "palette",
				scope = { mode = "except", apps = { "game" } } } })
			play(h, { { 0, "+left_ctrl" }, { 30, "+left_shift" }, { 90, "-left_shift" }, { 110, "-left_ctrl", { app = "game" } } })
			helpers.assert_eq(h.fired, {})
			play(h, { { 500, "+left_ctrl" }, { 530, "+left_shift" }, { 590, "-left_shift" }, { 610, "-left_ctrl", { app = "word" } } })
			helpers.assert_eq(#h.fired, 1)
		end)
		helpers.it("(release-chord) says nothing while a sequence waits for its next key", function()
			local h = harness({ BOUND[1], { trigger = "seq-primary_k-s", action = "a1" } })
			h.session:press("primary_k")
			play(h, { { 10, "+left_ctrl" }, { 30, "+left_shift" }, { 90, "-left_shift" }, { 110, "-left_ctrl" } })
			helpers.assert_eq(h.fired, {})
		end)
	end)
end

--- @param helpers table The driver's assertion helpers.
--- @param corpus table release_chord_vectors.json, decoded.
--- @param harness function (bindings, overrides) -> the session harness.
return function(helpers, corpus, harness)
	assert(corpus.version == 1 and #corpus.vectors >= 15, "the release chord corpus must keep its inventory")
	corpus_cases(helpers, corpus)
	session_cases(helpers, harness)
end
