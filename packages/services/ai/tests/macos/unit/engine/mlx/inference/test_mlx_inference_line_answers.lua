--- tests/unit/ai/engine/mlx/inference/test_mlx_inference_line_answers.lua

--- ==============================================================================
--- MODULE: MLX request engine — what survives the stop list of a line
--- DESCRIPTION:
--- A raw model answers a line completion, and the server cuts its text at the
--- first stop sequence sent. An answer opening with a line break, holding quotes
--- or holding a dash must still reach the user.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.mlx_inference_world")

--- Cuts a model's text as the server does: at the earliest stop sequence.
local function served(text, stops)
	local cut = #text
	for _, sequence in ipairs(stops) do
		local at = text:find(sequence, 1, true)
		if at and at - 1 < cut then cut = at - 1 end
	end
	return text:sub(1, cut)
end

--- Completes one line and returns what each success offers to type, and the
--- number of failures.
local function complete(generated)
	local typed, failures
	World.inference(function(world)
		local post = world.post()
		post.answer(200, World.body({ text = served(generated, post.payload.stop) }))
		typed, failures = world.typed(), world.failures
	end)
	for index, text in ipairs(typed) do typed[index] = text:match("^%s*(.-)%s*$") end
	return typed, failures
end

helpers.describe("MLX line answers past the stop list", function()
	for _, case in ipairs({
		{ label = "an answer opening with a line break", generated = "\nfoo", typed = "foo" },
		-- The shared parser drops the quote marks themselves
		{ label = "an answer with quotes", generated = 'say "hi" now', typed = "say hi now" },
		{ label = "an answer with a dash", generated = "a - b", typed = "a - b" },
		{ label = "the first line of an answer that goes on", generated = "foo\nbar", typed = "foo" },
		{ label = "an answer followed by a template token", generated = "foo<|im_end|>bar", typed = "foo" },
	}) do
		helpers.it("keeps " .. case.label, function()
			local typed, failures = complete(case.generated)
			helpers.assert_eq({ typed, failures }, { { case.typed }, 0 })
		end)
	end
end)

return true
