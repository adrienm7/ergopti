--- _shared/tests/lua/shortcuts/sequence_grammar_contract.lua

--- ==============================================================================
--- MODULE: Shortcut Sequence Grammar Contract
--- DESCRIPTION:
--- The reason each refused step, trigger or leader is given, the parsed steps of
--- an accepted one and the chords each system reserves. The shared corpus lists
--- the accepted and refused ids; macOS and Linux register these answers.
--- ==============================================================================

--- A refusal answers nothing and the reason, both.
local function refused(helpers, reason, value, got)
	helpers.assert_nil(value, reason)
	helpers.assert_eq(got, reason)
end

local TRIGGER_REASONS = {
	{ "", "not a string" },
	{ "foo-shift-a", "unknown kind foo" },
	{ "double-shift-a", "a repeated tap has exactly one step" },
	{ "seq-primary_k", "a sequence has 2 to 4 steps" },
	{ "seq-primary_k-a-b-c-d", "a sequence has 2 to 4 steps" },
	{ "tap6-shift", "a key counts up to 5 taps" },
	{ "double-leader", "the leader only starts a sequence" },
	{ "seq-primary_k-leader", "the leader only starts a sequence" },
	{ "double-s", "a bare key cannot start a trigger: it would fire while typing" },
	{ "seq-primary_k-shift", "a lone modifier only starts a trigger" },
	{ "double-escape", "the cancel key is never a step" },
	{ "release-left_ctrl", "two keys are released together" },
	{ "release-left_ctrl-right_ctrl", "unknown released key right_ctrl" },
	{ "release-left_shift-left_ctrl", "released keys out of order or repeated" },
}

--- Steps and triggers.
local function parse_cases(helpers, Grammar)
	helpers.describe("shortcut sequence grammar: what it answers", function()
		helpers.it("(sequence-grammar) every refused trigger says why", function()
			for _, case in ipairs(TRIGGER_REASONS) do refused(helpers, case[2], Grammar.parse(case[1])) end
			refused(helpers, "not a string", Grammar.parse(nil))
			refused(helpers, "not a string", Grammar.parse(7))
		end)

		helpers.it("(sequence-grammar) every refused step says why", function()
			refused(helpers, "empty step", Grammar.parse_step(""))
			refused(helpers, "empty step", Grammar.parse_step(5))
			refused(helpers, "unknown step nope_k: unknown role nope", Grammar.parse_step("nope_k"))
			refused(helpers, "unknown key f13", Grammar.parse_step("primary_f13"))
		end)

		helpers.it("(sequence-grammar) an accepted trigger carries its parsed steps", function()
			helpers.assert_eq(Grammar.parse("seq-primary_k-s").parts, {
				{ kind = "slot", step = "primary_k", roles = { "primary" }, key = "k" },
				{ kind = "key", step = "s", key = "s" },
			})
			helpers.assert_eq(Grammar.parse("release-left_ctrl-left_shift").parts, {
				{ kind = "physical", step = "left_ctrl", key = "left_ctrl" },
				{ kind = "physical", step = "left_shift", key = "left_shift" },
			})
		end)

		helpers.it("(sequence-grammar) only a tap head counts too many taps", function()
			helpers.assert_eq(Grammar.too_many_taps("tap6-shift"), true)
			helpers.assert_eq(Grammar.too_many_taps("tap5-shift"), false)
			helpers.assert_eq(Grammar.too_many_taps("abc7-shift"), false)
			helpers.assert_eq(Grammar.too_many_taps(nil), false)
		end)
	end)
end

--- Building, leaders, expansion and reserved chords.
local function build_cases(helpers, Grammar)
	helpers.describe("shortcut sequence grammar: building and resolving", function()
		helpers.it("(sequence-grammar) an id that cannot be built says why", function()
			refused(helpers, "unknown kind nope or number of taps nil", Grammar.id("nope", { "shift" }))
			refused(helpers, "unknown kind taps or number of taps 9", Grammar.id("taps", { "shift" }, 9))
			refused(helpers, "steps required", Grammar.id("taps", nil, 2))
			refused(helpers, "a bare key cannot start a trigger: it would fire while typing",
				Grammar.id("taps", { "s" }, 2))
		end)

		helpers.it("(sequence-grammar) a key is no leader", function()
			refused(helpers, "the leader is a shortcut or a lone modifier, not key", Grammar.leader("s"))
		end)

		helpers.it("(sequence-grammar) the leader token takes the leader's place, or is refused", function()
			local parsed = Grammar.parse("seq-leader-s")
			helpers.assert_eq(Grammar.expand(parsed, "primary_k"), { "primary_k", "s" })
			refused(helpers, "no leader", Grammar.expand(parsed, nil))
		end)

		helpers.it("(sequence-grammar) each system reserves its own chords", function()
			helpers.assert_eq(Grammar.os_reserved("linux", "meta_space"), true)
			helpers.assert_eq(Grammar.os_reserved("linux", "primary_k"), false)
			helpers.assert_eq(Grammar.os_reserved("macos", "primary_q"), true)
			local ok, message = pcall(Grammar.os_reserved, "beos", "meta_l")
			helpers.assert_eq(ok, false)
			helpers.assert_contains(message, "sequences: unknown driver beos")
		end)
	end)
end

--- @param helpers table Actual driver assertion helpers.
--- @param Grammar table The shared grammar.
return function(helpers, Grammar)
	parse_cases(helpers, Grammar)
	build_cases(helpers, Grammar)
end
