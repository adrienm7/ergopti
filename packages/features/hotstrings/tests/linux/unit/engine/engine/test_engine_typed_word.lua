--- tests/unit/hotstrings/engine/engine/test_engine_typed_word.lua

--- ==============================================================================
--- MODULE: What the Linux engine lets the last word typed be read from
--- DESCRIPTION:
--- The engine over the real typed-word memory: where the caret is after each
--- kind of reset, what is withheld, and what the memory and the AI context
--- refuse.
--- ==============================================================================

local helpers = require("tests.helpers")
local TypedWord = require("hotstrings.engine.catalogue.typed_word")

local NOW = 1000000

local function new_engine()
	return helpers.load_module("hotstrings.engine.engine").new()
end

local function new_memory()
	return TypedWord.new({ now_ms = function() return NOW end, after = function() end })
end

--- An engine with a memory, and a function typing text into it.
local function world()
	local engine = new_engine()
	engine:attach_typed_word(new_memory())
	local function typed(text)
		for char in text:gmatch(".") do engine:on_char(char, { typed_at_ms = NOW }) end
	end
	return engine, typed
end

--- Checks that `call` refuses with `message`, blaming the line that made the call.
local function refused(message, call)
	local ok, problem = pcall(call)
	helpers.assert_true(not ok, "the call must be refused")
	helpers.assert_contains(tostring(problem), message)
	local line = debug.getinfo(call, "S").linedefined
	helpers.assert_contains(tostring(problem), ":" .. line .. ":")
end

helpers.describe("the engine takes its observers once (linux-engine-wrapper)", function()
	helpers.it("refuses an AI context that is not a table, or a second one, at the caller", function()
		local engine = new_engine()
		refused("the AI context must be a table", function() engine:attach_ai_context("context") end)
		engine:attach_ai_context({})
		refused("already attached", function() engine:attach_ai_context({}) end)
	end)

	helpers.it("refuses a memory that is not a table, or a second one, at the caller", function()
		local engine = new_engine()
		refused("the typed-word memory must be a table", function() engine:attach_typed_word("memory") end)
		engine:attach_typed_word(new_memory())
		refused("a typed-word memory is already attached", function() engine:attach_typed_word(new_memory()) end)
	end)

	helpers.it("has no word to read or forget without a memory", function()
		local engine = new_engine()
		engine.forget_typed_word()
		helpers.assert_nil(engine:typed_word())
	end)
end)

helpers.describe("the last word follows the caret (linux-engine-wrapper)", function()
	helpers.it("reads the word of the buffer", function()
		local engine, typed = world()
		typed("hello")
		helpers.assert_eq(engine:typed_word(), "hello")
	end)

	helpers.it("does not continue a word across a reset of unknown meaning", function()
		local engine, typed = world()
		typed("hello")
		engine:reset()
		typed("world")
		helpers.assert_eq(engine:typed_word(), "world")
	end)

	helpers.it("continues the word across a pause, and across that reset only", function()
		local engine, typed = world()
		typed("hello")
		helpers.assert_true(engine:reset_after_pause())
		typed("world")
		helpers.assert_eq(engine:typed_word(), "helloworld")
		engine:reset()
		typed("after")
		helpers.assert_eq(engine:typed_word(), "after")
	end)

	helpers.it("stops continuing a word once the screen no longer reads the buffer", function()
		local engine, typed = world()
		typed("hello")
		engine:reset(nil, nil, nil, "here")
		typed("lost")
		engine:reset(nil, nil, nil, "gone")
		typed("world")
		helpers.assert_eq(engine:typed_word(), "world")
	end)

	helpers.it("reads a restored text at the time it was restored", function()
		local engine = world()
		engine:restore("hello", true, NOW)
		helpers.assert_eq(engine:typed_word(), "hello")
	end)
end)

helpers.describe("a withheld buffer is never the last word (linux-engine-wrapper)", function()
	helpers.it("reads nothing from it, a text typed without a time included", function()
		local engine = world()
		engine:on_char("x")
		engine:withhold_typed_word()
		helpers.assert_nil(engine:typed_word())
		engine:reset()
		helpers.assert_nil(engine:typed_word())
	end)

	helpers.it("stands between the word before it and what is typed next", function()
		local engine, typed = world()
		typed("hello")
		engine:reset(nil, nil, nil, "here")
		engine:withhold_typed_word()
		typed("secret")
		engine:reset(nil, nil, nil, "here")
		typed("world")
		helpers.assert_eq(engine:typed_word(), "world")
	end)
end)

helpers.describe("the engine mirrors incomplete edits exactly (linux-engine-wrapper)", function()
	local function told()
		local engine, seen = new_engine(), {}
		engine:attach_ai_context({ replaced = function(_, deletes, text) seen[#seen + 1] = { deletes, text } end })
		return engine, seen
	end

	helpers.it("reports nothing erased and nothing produced for an expansion naming neither", function()
		local engine, seen = told()
		engine:apply_expansion({ backspace_count = 0, replacement = "" })
		engine:apply_expansion({ end_char = true })
		helpers.assert_eq(seen, { { 0, "" }, { 0, "" } })
	end)

	helpers.it("keeps the last character of a one-character secret classified", function()
		local engine = new_engine()
		engine:apply_expansion({ backspace_count = 0, replacement = "7", is_private = true })
		helpers.assert_true(engine:derives_from_private(nil))
		helpers.assert_true(not engine:derives_from_private(1))
	end)
end)
