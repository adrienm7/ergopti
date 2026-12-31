--- tests/unit/ai/engine/streaming/test_streaming_handler_repeated_texts.lua

--- ==============================================================================
--- MODULE: Streaming Handler Repeated Texts
--- DESCRIPTION:
--- The same text is offered once, whatever word it is and wherever it comes
--- from: an older row, a finished answer or a candidate still streaming. The
--- validation shortcut is shown as it was given.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.engine.api.streaming_handler_fixture")

local eq = helpers.assert_eq
local texts, prediction = Fixture.texts, Fixture.prediction

--- Ordinary answers, some of which are words a program could give a meaning to.
local ANSWERS = { "merci", "none", "nil", "false", "0", "mutated", "deux mots" }

helpers.describe("streaming handler: one text is offered once", function()
	for _, answer in ipairs(ANSWERS) do
		helpers.it("replaces an older row with the new answer: " .. answer, function()
			Fixture.with_handler(nil, function(f)
				f.visible.value = true
				f.pending.value = { prediction(answer, { marker = true }), prediction("older") }
				f.success({ prediction(answer) }, 5, false)
				eq(texts(f.pending.value), answer .. "|older")
				eq(f.pending.value[1].marker, nil, "the new answer replaces its older twin")
			end)
		end)

		helpers.it("keeps the first of two older twins: " .. answer, function()
			Fixture.with_handler(nil, function(f)
				f.visible.value = true
				f.pending.value = { prediction(answer), prediction(answer, { marker = true }) }
				f.success({ prediction("new") }, 5, false)
				eq(texts(f.pending.value), "new|" .. answer)
				eq(f.pending.value[2].marker, nil)
			end)
		end)

		helpers.it("drops a streaming row that repeats a finished answer: " .. answer, function()
			Fixture.with_handler(nil, function(f)
				f.partial(answer, { concurrent = true })
				f.success({ prediction(answer) }, 5, false)
				eq(texts(f.pending.value), answer)
				eq(f.pending.value[1]._is_stream_placeholder, nil, "the finished answer is the one that stays")
			end)
		end)

		helpers.it("offers two streaming rows showing the same text once: " .. answer, function()
			Fixture.with_handler(nil, function(f)
				f.hooks.parse = function(block) return { to_type = block, nw = answer } end
				f.partial("first", { concurrent = true })
				f.partial("second", { concurrent = true })
				eq(texts(f.pending.value), "first|second")
				f.success({ prediction("finished") }, 5, false)
				eq(texts(f.pending.value), "finished|first")
			end)
		end)
	end
end)

helpers.describe("streaming handler: the validation shortcut", function()
	for _, modifier in ipairs({ "none", "", "alt", "mutated" }) do
		helpers.it("shows a single modifier as it was given: '" .. modifier .. "'", function()
			Fixture.with_handler({ context = { validation_mods = { modifier } } }, function(f)
				f.success({ prediction("one") }, 5, true)
				eq(f.last_show().shortcut_modifier, modifier)
			end)
		end)
	end
end)

return true
