--- tests/unit/menu/engine/test_wrap_mutation_mut.lua

--- ==============================================================================
--- MODULE: Wrap Preference Mutation Behaviour
--- DESCRIPTION:
--- The detached candidate, the view during a save, each refusal reason and the
--- restoration of exactly the fields still held by the candidate.
--- ==============================================================================

local helpers = require("tests.helpers")
local Mutation = require("menu.engine.wrap_mutation")
local Errors = require("diagnostics._generated.adapter_errors")

local function fresh()
	return { wrap_symbol_states = { a = true }, custom_wrap_symbols = { { left = "(", right = ")" } }, other = 1 }
end

local function yes() return true end

helpers.describe("wrap mutation", function()
	helpers.it("publishes a detached candidate after a literal acknowledgement", function()
		local state = fresh()
		local prior_states, prior_custom = state.wrap_symbol_states, state.custom_wrap_symbols
		local during = {}
		local ok, reason = Mutation.commit(state, function(candidate)
			helpers.assert_true(candidate.wrap_symbol_states ~= prior_states)
			candidate.wrap_symbol_states.b = false
			candidate.custom_wrap_symbols[1].left = "["
			helpers.assert_eq(state.wrap_symbol_states, { a = true })
			return true
		end, function()
			during.pending = Mutation.pending(state)
			during.view = Mutation.view(state)
			during.state = state.wrap_symbol_states
			return true
		end)
		helpers.assert_eq(ok, true)
		helpers.assert_nil(reason)
		helpers.assert_eq(during.pending, true)
		helpers.assert_eq(during.view.wrap_symbol_states, { a = true })
		helpers.assert_eq(during.view.custom_wrap_symbols, { { left = "(", right = ")" } })
		helpers.assert_true(during.view.wrap_symbol_states ~= prior_states)
		helpers.assert_eq(during.state, { a = true, b = false })
		helpers.assert_eq(state.wrap_symbol_states, { a = true, b = false })
		helpers.assert_eq(state.custom_wrap_symbols, { { left = "[", right = ")" } })
		helpers.assert_eq(prior_custom[1].left, "(")
		helpers.assert_eq(state.other, 1)
		helpers.assert_eq(Mutation.pending(state), false)
		helpers.assert_true(Mutation.view(state) == state)
	end)

	helpers.it("gives empty candidates for absent fields", function()
		local state = {}
		local seen
		helpers.assert_eq(Mutation.commit(state, function(candidate)
			seen = { candidate.wrap_symbol_states, candidate.custom_wrap_symbols }
			return true
		end, yes), true)
		helpers.assert_eq(seen, { {}, {} })
		helpers.assert_eq(state, { wrap_symbol_states = {}, custom_wrap_symbols = {} })
	end)

	helpers.it("refuses missing capabilities and invalid fields", function()
		for _, args in ipairs({ { nil, yes, yes }, { {}, nil, yes }, { {}, yes, "s" } }) do
			helpers.assert_eq({ Mutation.commit(args[1], args[2], args[3]) }, { false, "missing mutation capability" })
		end
		for _, field in ipairs({ "wrap_symbol_states", "custom_wrap_symbols" }) do
			local state = fresh()
			state[field] = "bad"
			local called = false
			helpers.assert_eq({ Mutation.commit(state, function() called = true; return true end, yes) },
				{ false, "invalid wrap preference fields" })
			helpers.assert_eq(called, false)
			helpers.assert_eq(Mutation.pending(state), false)
		end
	end)

	helpers.it("refuses a second owner while one holds the publication", function()
		local state = fresh()
		local inner
		Mutation.commit(state, function()
			inner = { Mutation.commit(state, yes, yes) }
			return true
		end, yes)
		helpers.assert_eq(inner, { false, "wrap publication already owned" })
	end)
end)

helpers.describe("wrap mutation", function()
	helpers.it("releases the claim when the mutation cancels or raises", function()
		for _, case in ipairs({
			{ function() return false end, Errors.WRAP_MUTATION_CANCELLED },
			{ function() return "yes" end, Errors.WRAP_MUTATION_CANCELLED },
			{ function() error("x") end, Errors.WRAP_MUTATION_FAILED },
		}) do
			local state = fresh()
			local prior = state.wrap_symbol_states
			local saved = false
			local ok, reason = Mutation.commit(state, case[1], function() saved = true; return true end)
			helpers.assert_eq(ok, false)
			helpers.assert_eq(reason, case[2])
			helpers.assert_eq(saved, false)
			helpers.assert_true(state.wrap_symbol_states == prior)
			helpers.assert_eq(Mutation.pending(state), false)
		end
	end)

	helpers.it("refuses a candidate field that is no longer a table", function()
		for _, field in ipairs({ "wrap_symbol_states", "custom_wrap_symbols" }) do
			local state = fresh()
			local prior = state[field]
			local ok, reason = Mutation.commit(state, function(candidate) candidate[field] = 3; return true end, yes)
			helpers.assert_eq({ ok, reason }, { false, "invalid wrap candidate" })
			helpers.assert_true(state[field] == prior)
			helpers.assert_eq(Mutation.pending(state), false)
		end
	end)

	helpers.it("refuses a state replaced during candidate construction", function()
		for _, field in ipairs({ "wrap_symbol_states", "custom_wrap_symbols" }) do
			local state = fresh()
			local replacement = {}
			local saved = false
			local ok, reason = Mutation.commit(state, function() state[field] = replacement; return true end,
				function() saved = true; return true end)
			helpers.assert_eq({ ok, reason }, { false, "wrap state changed during candidate construction" })
			helpers.assert_true(state[field] == replacement)
			helpers.assert_eq(saved, false)
			helpers.assert_eq(Mutation.pending(state), false)
		end
	end)

	helpers.it("restores prior fields when the save refuses or raises", function()
		for _, case in ipairs({
			{ function() return false end, "preference save refused" },
			{ function() return 1 end, "preference save refused" },
			{ function() error("disk") end, "preference save failed" },
		}) do
			local state = fresh()
			local prior_states, prior_custom = state.wrap_symbol_states, state.custom_wrap_symbols
			local ok, reason = Mutation.commit(state, yes, case[1])
			helpers.assert_eq({ ok, reason }, { false, case[2] })
			helpers.assert_true(state.wrap_symbol_states == prior_states)
			helpers.assert_true(state.custom_wrap_symbols == prior_custom)
			helpers.assert_eq(Mutation.pending(state), false)
		end
	end)

	helpers.it("keeps a successor published by another owner during a failed save", function()
		local state = fresh()
		local prior_custom, successor = state.custom_wrap_symbols, { z = true }
		Mutation.commit(state, yes, function() state.wrap_symbol_states = successor; return false end)
		helpers.assert_true(state.wrap_symbol_states == successor)
		helpers.assert_true(state.custom_wrap_symbols == prior_custom)
	end)

	helpers.it("reports lost ownership after an acknowledged save", function()
		for _, field in ipairs({ "wrap_symbol_states", "custom_wrap_symbols" }) do
			local state = fresh()
			local successor = {}
			local ok, reason = Mutation.commit(state, yes, function() state[field] = successor; return true end)
			helpers.assert_eq({ ok, reason }, { false, "wrap candidate ownership changed" })
			helpers.assert_true(state[field] == successor)
			helpers.assert_eq(Mutation.pending(state), false)
		end
	end)
end)
