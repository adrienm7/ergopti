--- tests/unit/hotstrings/engine/expander/owners/test_engine_state_delays.lua

--- ==============================================================================
--- MODULE: Typing Engine State Rules
--- DESCRIPTION:
--- What a fresh engine holds, what an expansion leaves behind and how long a
--- hotstring stays live after the preceding key.
--- ==============================================================================

local helpers = require("tests.helpers")

local function engine(delays_default)
	local State = require("hotstrings.engine.expander.state")
	return State.new({ trigger_char = "*", expansion_delay = 0.4 }, delays_default or {})
end

helpers.describe("typing engine at construction", function()
	helpers.it("refuses defaults that are no tables", function()
		local State = require("hotstrings.engine.expander.state")
		local ok, failure = pcall(State.new, "x", {})
		helpers.assert_eq(ok, false)
		helpers.assert_contains(failure, "state.new(): defaults must be a table (got string).")
		ok, failure = pcall(State.new, { trigger_char = "*" }, 3)
		helpers.assert_eq(ok, false)
		helpers.assert_contains(failure, "state.new(): delays_default must be a table (got number).")
	end)

	helpers.it("has seen no key, no rescan window and no layer", function()
		local state = engine()
		helpers.assert_eq(state.last_key_time, 0)
		helpers.assert_eq(state.last_key_was_complex, false)
		helpers.assert_eq(state.no_rescan_keeps_buffer, false)
		helpers.assert_eq(state.nav_layer_active, false)
		helpers.assert_eq(state.tap_hold_command_pending, false)
		helpers.assert_eq(state.cascade_complex_mult, 1)
	end)
end)

helpers.describe("what an expansion leaves behind", function()
	helpers.it("empties the buffer and the AI context and opens a new word", function()
		helpers.with_fresh_modules({ "hotstrings.engine.expander.state", "core.events.timer_scheduler" }, function()
			package.loaded["core.events.timer_scheduler"] = { hotstring_time = function() return 100 end }
			local state = engine()
			state.buffer, state.llm_buffer, state.llm_private_mark = "abc", "abc", "secret"
			state.start_is_word_boundary, state.start_is_line_start = false, true
			state.suppress_rescan(0.5)
			helpers.assert_eq(state.no_rescan_until, 100.5)
			helpers.assert_eq(state.buffer, "")
			helpers.assert_eq(state.llm_buffer, "")
			helpers.assert_eq(state.llm_private_mark, "")
			helpers.assert_eq(state.start_is_word_boundary, true)
			helpers.assert_eq(state.start_is_line_start, false)
		end)
	end)

	helpers.it("keeps the AI text when the field gives its own context", function()
		local state = engine()
		state.llm_context_text, state.llm_buffer = "from the field", "kept"
		state.suppress_rescan(0.5)
		helpers.assert_eq(state.llm_buffer, "kept")
	end)
end)

helpers.describe("how long a hotstring stays live", function()
	helpers.it("answers the base delay for no mapping and the group delay without a user change", function()
		local state = engine({ rolls = 0.5 })
		helpers.assert_eq(state.resolve_mapping_delay(nil), 0.4)
		helpers.assert_eq(state.resolve_mapping_delay({ group = "rolls" }), 0.5)
	end)

	helpers.it("stretches a complex key except for an autocorrection", function()
		local state = engine({ autocorrection = 0.5, rolls = 0.5 })
		local allowed = state.mapping_delay_remaining({ group = "rolls" }, 0.8, 2)
		helpers.assert_eq(allowed, true)
		allowed = state.mapping_delay_remaining({ group = "autocorrection" }, 0.8, 2)
		helpers.assert_eq(allowed, false)
	end)

	helpers.it("times a delay of one millisecond and fails closed without an elapsed time", function()
		local state = engine({ rolls = 0.001 })
		local allowed, remaining = state.mapping_delay_remaining({ group = "rolls" }, 1)
		helpers.assert_eq(allowed, false)
		helpers.assert_eq(remaining, 0)
		allowed, remaining = state.mapping_delay_remaining({ group = "rolls" }, nil)
		helpers.assert_eq(allowed, false)
		helpers.assert_eq(remaining, 0)
		allowed, remaining = state.mapping_delay_remaining({ group = "rolls" }, 0 / 0)
		helpers.assert_eq(allowed, false)
		helpers.assert_eq(remaining, 0)
	end)
end)
