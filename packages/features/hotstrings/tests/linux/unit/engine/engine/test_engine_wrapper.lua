--- tests/unit/hotstrings/engine/engine/test_engine_wrapper.lua

--- ==============================================================================
--- MODULE: What the Linux engine adds to the shared matcher
--- DESCRIPTION:
--- The AI context mirrors the edits of the word buffer and nothing else, a
--- match is counted once, and a secret-derived buffer stays classified.
--- ==============================================================================

local helpers = require("tests.helpers")
local Perf = require("core.logger.engine.perf_counters")

local RULE = { trigger = "btw", replacement = "by the way", auto_expand = true, is_word = false }

--- A fresh engine with one rule and a context that records what it is told.
local function world()
	local engine = helpers.load_module("hotstrings.engine.engine").new()
	assert(engine:load_mappings({ RULE }))
	local told = {}
	local context = {}
	for _, name in ipairs({ "typed", "backspaced", "replaced", "reset", "navigated" }) do
		context[name] = function(_, ...)
			local args = {}
			for index = 1, select("#", ...) do args[#args + 1] = tostring((select(index, ...))) end
			told[#told + 1] = name .. "(" .. table.concat(args, ",") .. ")"
		end
	end
	local function said()
		local text = table.concat(told, " ")
		told = {}
		return text
	end
	return engine, context, said
end

local function type_text(engine, text)
	local result
	for char in text:gmatch(".") do result = engine:on_char(char) end
	return result
end

--- How many matches the permanent counter has seen.
local function matches()
	return Perf.snapshot().counts["hotstring.matches"]
end

helpers.describe("the engine the daemon drives (linux-engine-wrapper)", function()
	helpers.it("takes one AI context, a table, once", function()
		local engine, context = world()
		helpers.assert_nil(engine:ai_context())
		helpers.assert_true(not pcall(engine.attach_ai_context, engine, "context"))
		engine:attach_ai_context(context)
		helpers.assert_true(engine:ai_context() == context)
		local ok, problem = pcall(engine.attach_ai_context, engine, context)
		helpers.assert_true(not ok)
		helpers.assert_contains(tostring(problem), "already attached")
	end)

	helpers.it("counts a match, and only a match", function()
		local engine = world()
		local before = matches()
		helpers.assert_nil(type_text(engine, "bt"))
		helpers.assert_eq(matches(), before)
		helpers.assert_true(engine:on_char("w") ~= nil)
		helpers.assert_eq(matches(), before + 1)
	end)

	helpers.it("tells the AI each edit of the text", function()
		local engine, context, said = world()
		engine:attach_ai_context(context)
		local result = type_text(engine, "btw")
		helpers.assert_eq(said(), "typed(b) typed(t) typed(w)")
		engine:on_char("")
		helpers.assert_eq(said(), "")
		engine:apply_expansion(result)
		helpers.assert_eq(said(), "replaced(" .. result.backspace_count .. ",by the way,false)")
		engine:apply_expansion({ backspace_count = 1, replacement = "x", end_char = true, terminator = " " })
		helpers.assert_eq(said(), "replaced(1,x ,nil)")
		engine:apply_expansion({ backspace_count = 1, replacement = "x", end_char = true, terminator = " ",
			consume_terminator = true, is_private = true })
		helpers.assert_eq(said(), "replaced(1,x,true)")
		engine:backspace()
		helpers.assert_eq(said(), "backspaced()")
		engine:replaced(2, "yes", false)
		helpers.assert_eq(said(), "replaced(2,yes,false)")
		engine:forget_ai_context()
		helpers.assert_eq(said(), "reset()")
		engine:navigated()
		helpers.assert_eq(said(), "navigated()")
	end)

	helpers.it("tells the AI what a reset means", function()
		local engine, context, said = world()
		engine:attach_ai_context(context)
		engine:reset()
		helpers.assert_eq(said(), "reset()")
		engine:reset(nil, nil, "keep")
		helpers.assert_eq(said(), "")
		engine:reset(nil, nil, "navigation")
		helpers.assert_eq(said(), "navigated()")
		engine:reset_after_text(0, "typed by the driver")
		helpers.assert_eq(said(), "", "the context is told apart, by replaced()")
		engine:restore("abc", true, false)
		helpers.assert_eq(said(), "reset()")
	end)

	helpers.it("works without any AI context", function()
		local engine = world()
		local result = type_text(engine, "btw")
		engine:apply_expansion(result)
		engine:backspace()
		engine:replaced(1, "a")
		engine:forget_ai_context()
		engine:navigated()
		engine:restore("abc", true, false)
		engine:reset()
		helpers.assert_eq(engine:current_buffer(), "")
	end)

end)

helpers.describe("the engine keeps a secret classified (linux-engine-wrapper)", function()
	helpers.it("keeps a secret-derived buffer classified until it empties", function()
		local engine = world()
		local function secret()
			engine:reset()
			type_text(engine, "#")
			engine:apply_expansion({ backspace_count = 1, replacement = "0612", is_private = true })
		end
		secret()
		helpers.assert_eq(engine:current_buffer(), "0612")
		helpers.assert_true(engine:derives_from_private(0))
		helpers.assert_true(engine:derives_from_private(3))
		helpers.assert_true(not engine:derives_from_private(4), "nothing of the secret is left")
		helpers.assert_true(engine:derives_from_private(nil))
		engine:reset()
		helpers.assert_true(not engine:derives_from_private(0))
		type_text(engine, "public")
		helpers.assert_true(not engine:derives_from_private(0))
		secret()
		engine:restore("0612", true, false)
		helpers.assert_true(not engine:derives_from_private(0), "restored text is what was typed")
	end)
end)
