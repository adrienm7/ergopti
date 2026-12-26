--- tests/unit/ai/engine/api/test_context_marks_and_blame.lua

--- ==============================================================================
--- MODULE: AI Typing Context — Empty Marks And Error Positions
--- DESCRIPTION:
--- A context that was never marked private hides nothing, whatever its text
--- starts with, and a refused input names the call that sent it.
--- ==============================================================================

local helpers = require("tests.helpers")
helpers.load_with_stubs("core.logger.engine.logger")
local Context = require("ai.engine.api.context")

-- A text no sentinel mark may eat into.
local TEXT = "mutated words"

--- The message of a call that must raise.
local function raised(fn)
	local ok, err = pcall(fn)
	helpers.assert_eq(ok, false)
	return tostring(err)
end

local function assert_unmarked(state, visible)
	helpers.assert_eq({ state.llm_buffer, state.llm_context_mark }, { visible, "" })
end

helpers.describe("context without a private mark", function()
	helpers.it("hides nothing of a seeded, appended or edited text", function()
		local state = {}
		Context.seed(state, TEXT)
		assert_unmarked(state, TEXT)
		local appended = {}
		Context.append(appended, TEXT)
		assert_unmarked(appended, TEXT)
		local erased = { llm_context_text = TEXT .. "!" }
		Context.backspace(erased)
		assert_unmarked(erased, TEXT)
		local replaced = { llm_context_text = "mutated word" }
		Context.replace_tail(replaced, 0, "s")
		assert_unmarked(replaced, TEXT)
	end)

	helpers.it("is left by a reset", function()
		local state = {}
		Context.seed(state, TEXT, TEXT)
		Context.reset(state)
		assert_unmarked(state, "")
	end)

	helpers.it("is left once the window has cut the whole mark off", function()
		local state = {}
		local window = require("ai.engine.policy.context_buffer").CAPACITY_CODEPOINTS
		local kept = TEXT .. string.rep("a", window - #TEXT)
		Context.seed(state, "xx" .. kept, "x")
		assert_unmarked(state, kept)
	end)
end)

helpers.describe("context refusals", function()
	helpers.it("names the context module for a text that is not UTF-8", function()
		local message = raised(function() Context.seed({}, "\255") end)
		helpers.assert_true(message:find("context%.lua:%d+: invalid UTF%-8 AI context") ~= nil, message)
	end)

	helpers.it("names the caller of a tail edit it refuses", function()
		for reason, call in pairs({
			["invalid UTF-8 AI context"] = function() Context.replace_tail({ llm_context_text = "\255" }, 0, "a") end,
			["invalid AI context deletion"] = function() Context.replace_tail({}, -1, "a") end,
			["replacement must be a string"] = function() Context.replace_tail({}, 0, nil) end,
		}) do
			local message = raised(call)
			helpers.assert_true(message:find("test_context_marks_and_blame.lua:", 1, true) ~= nil
				and message:find(reason, 1, true) ~= nil, message)
		end
	end)
end)

return true
