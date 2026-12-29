--- tests/unit/hotstrings/engine/dynamic/rules_engine/test_interceptor_gates.lua

--- ==============================================================================
--- MODULE: Dynamic rules interceptor gates
--- DESCRIPTION:
--- What the magic key may resolve, and what each refusal leaves behind: the key
--- goes on to the application and nothing is written, recorded or logged.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.dynamic_rules_world")

--- A started world holding one rule "zz" whose resolver counts its readings.
local function with_rule(body)
	World.run(function(world, engine)
		World.start(world, engine)
		world.reads = 0
		assert(engine.add_rule("zz", "mine", function()
			world.reads = world.reads + 1
			return "value-" .. world.reads
		end))
		body(world, engine)
	end)
end

--- Shows the rule's row and makes the keymap own it.
local function show(world, buffer, boundary)
	local shown, token = world.provider(buffer or "zz", boundary)
	world.owns = function(owned, asked) return owned == token and asked == (buffer or "zz") end
	return shown, token
end

helpers.describe("dynamic rules: which keystrokes are looked at", function()
	helpers.it("consumes the magic key over a matching suffix and reads it from the context", function()
		with_rule(function(world)
			helpers.assert_eq(World.press(world, "xzz", { elapsed = 0.25 }), "consume")
			helpers.assert_eq(World.calls(world, "inject")[1][2], "value-1")
			local delay = World.calls(world, "within_delay")[1]
			helpers.assert_eq(delay[1], "mine")
			helpers.assert_eq(delay[2], 0.25)
		end)
	end)

	helpers.it("reads flags and characters from the event without a context", function()
		with_rule(function(world)
			local event = {
				getFlags = function() return {} end,
				getCharacters = function(_, clean)
					helpers.assert_eq(clean, false)
					return World.MAGIC
				end,
			}
			helpers.assert_eq(world.interceptor(event, "zz"), "consume")
		end)
	end)

	helpers.it("passes a command or control chord and any other character", function()
		with_rule(function(world)
			helpers.assert_nil(World.press(world, "zz", { flags = { cmd = true } }))
			helpers.assert_nil(World.press(world, "zz", { flags = { ctrl = true } }))
			helpers.assert_nil(World.press(world, "zz", nil, "a"))
			local silent = {
				getFlags = function() return {} end,
				getCharacters = function() return nil end,
			}
			helpers.assert_nil(world.interceptor(silent, "zz"))
			helpers.assert_eq(world.reads, 0)
			helpers.assert_eq(#World.calls(world, "user_request"), 0)
		end)
	end)

	helpers.it("passes a key without characters even under a magic key spelled as a word", function()
		with_rule(function(world, engine)
			-- A silent key reads as no text at all, never as some placeholder
			-- word a multi-letter magic key could equal.
			local silent = {
				getFlags = function() return {} end,
				getCharacters = function() return nil end,
			}
			for _, magic in ipairs({ "magic", "mutated" }) do
				helpers.assert_true(engine.set_trigger_char(magic))
				helpers.assert_nil(world.interceptor(silent, "zz"), magic)
			end
			helpers.assert_eq(world.reads, 0)
		end)
	end)
end)

helpers.describe("dynamic rules: which groups, sections and languages answer", function()
	helpers.it("answers nothing while the whole group is off", function()
		with_rule(function(world)
			world.group_on = false
			helpers.assert_nil(World.press(world, "zz"))
			helpers.assert_nil(world.provider("zz", true))
			helpers.assert_eq(world.reads, 0)
			helpers.assert_eq(World.calls(world, "is_group_enabled")[1][1], "dynamichotstrings")
		end)
	end)

	helpers.it("answers for a keymap that cannot tell whether the group is on", function()
		World.run(function(world, engine)
			world.keymap.is_group_enabled = nil
			world.keymap.is_section_enabled = nil
			World.start(world, engine)
			engine.add_rule("zz", "mine", function() return "kept" end)
			helpers.assert_eq(world.provider("zz"), "kept")
			helpers.assert_eq(World.press(world, "zz"), "consume")
		end)
	end)

	helpers.it("skips a section turned off and a language not running here", function()
		with_rule(function(world)
			world.disabled.mine = true
			helpers.assert_nil(World.press(world, "zz"))
			world.disabled.mine = nil
			world.language_runs = false
			helpers.assert_nil(World.press(world, "zz"))
			helpers.assert_nil(world.provider("zz"))
			helpers.assert_eq(world.reads, 0)
			helpers.assert_eq(World.calls(world, "language_runs")[1][1], false)
		end)
	end)
end)

helpers.describe("dynamic rules: what stops a resolution", function()
	helpers.it("lets an expired rule fire nothing", function()
		with_rule(function(world)
			world.within_delay = false
			helpers.assert_nil(World.press(world, "zz"))
			helpers.assert_eq(#World.calls(world, "inject"), 0)
			helpers.assert_true(World.logged(world, "debug", "'zz' expired"))
			helpers.assert_true(World.logged(world, "debug", "section=mine"))
		end)
	end)

	helpers.it("treats a missing buffer as empty", function()
		with_rule(function(world)
			helpers.assert_nil(World.press(world, nil))
			helpers.assert_eq(World.calls(world, "user_request")[1][1], "")
		end)
	end)

	helpers.it("refuses a resolution that outlived a change made by the resolver", function()
		World.run(function(world, engine)
			World.start(world, engine)
			engine.add_rule("zz", "mine", function()
				assert(engine.set_trigger_char("!"))
				return "stale"
			end)
			helpers.assert_nil(World.press(world, "zz"))
			helpers.assert_eq(#World.calls(world, "inject"), 0)
		end)
	end)

	helpers.it("refuses a preview that outlived a change made by the resolver", function()
		World.run(function(world, engine)
			World.start(world, engine)
			engine.add_rule("zz", "mine", function()
				assert(engine.set_trigger_char("!"))
				return "stale"
			end)
			helpers.assert_nil(world.provider("zz", true))
		end)
	end)

	helpers.it("refuses a match whose section is turned off before the output", function()
		with_rule(function(world)
			world.keymap.dynamic_rule_within_delay = function()
				world.disabled.mine = true
				return true
			end
			helpers.assert_nil(World.press(world, "zz"))
			helpers.assert_eq(#World.calls(world, "inject"), 0)
		end)
	end)
end)

helpers.describe("dynamic rules: the programmable fallback", function()
	helpers.it("consumes only when the user code takes the request", function()
		with_rule(function(world)
			world.user_answer = false
			helpers.assert_nil(World.press(world, "ab"))
			world.user_answer = true
			helpers.assert_eq(World.press(world, "ab"), "consume")
			helpers.assert_eq(World.calls(world, "user_request")[2][1], "ab")
		end)
	end)

	helpers.it("is not asked when personal rules do not run here", function()
		with_rule(function(world)
			world.user_answer = true
			world.user_preview = "described"
			world.language_runs = false
			helpers.assert_nil(World.press(world, "ab"))
			helpers.assert_nil(world.provider("ab"))
			helpers.assert_eq(#World.calls(world, "user_request"), 0)
			helpers.assert_eq(#World.calls(world, "user_preview"), 0)
			local asked = World.calls(world, "language_runs")
			helpers.assert_eq(asked[#asked][1], true)
		end)
	end)

	helpers.it("previews declared text literally and nothing without a description", function()
		with_rule(function(world)
			helpers.assert_nil(world.provider("ab"))
			world.user_preview = "described"
			local shown = world.provider("ab")
			helpers.assert_eq(shown.text, "described")
			helpers.assert_eq(shown.literal, true)
		end)
	end)
end)

helpers.describe("dynamic rules: the shown value and its single use", function()
	helpers.it("types the shown value once, then reads again", function()
		with_rule(function(world)
			local shown, token = show(world)
			helpers.assert_eq(shown, "value-1")
			helpers.assert_eq(World.press(world, "zz"), "consume")
			helpers.assert_eq(World.calls(world, "owns_visible")[1][1], token)
			helpers.assert_eq(World.press(world, "zz"), "consume")
			helpers.assert_eq(World.calls(world, "inject")[2][2], "value-2")
		end)
	end)

	helpers.it("forgets the shown value after a chord or another character", function()
		for _, interruption in ipairs({ { { flags = { cmd = true } } }, { nil, "a" } }) do
			with_rule(function(world)
				show(world)
				World.press(world, "zz", interruption[1], interruption[2])
				World.press(world, "zz")
				helpers.assert_eq(World.calls(world, "inject")[1][2], "value-2")
			end)
		end
	end)

	helpers.it("forgets the shown value when the group was off meanwhile", function()
		with_rule(function(world)
			show(world)
			world.group_on = false
			World.press(world, "zz")
			world.group_on = true
			World.press(world, "zz")
			helpers.assert_eq(World.calls(world, "inject")[1][2], "value-2")
		end)
	end)
end)

helpers.describe("dynamic rules: when a shown value is not reused", function()
	helpers.it("reads again for another buffer or an unowned row", function()
		with_rule(function(world)
			show(world)
			World.press(world, "azz")
			helpers.assert_eq(World.calls(world, "inject")[1][2], "value-2")
			world.provider("zz")
			world.owns = function() return "yes" end
			World.press(world, "zz")
			helpers.assert_eq(World.calls(world, "inject")[2][2], "value-4")
		end)
	end)

	helpers.it("reads again when the lease check fails, and says so", function()
		with_rule(function(world)
			show(world)
			world.owns = function() error("lease broke", 0) end
			helpers.assert_eq(World.press(world, "zz"), "consume")
			helpers.assert_eq(World.calls(world, "inject")[1][2], "value-2")
			helpers.assert_true(World.logged(world, "error", "lease check failed: lease broke"))
		end)
	end)

	helpers.it("never types a shown value whose section was turned off", function()
		with_rule(function(world)
			show(world)
			world.disabled.mine = true
			helpers.assert_nil(World.press(world, "zz"))
			helpers.assert_eq(#World.calls(world, "owns_visible"), 0)
		end)
	end)

	helpers.it("keeps the word-start rule on the shown value of a builtin", function()
		World.run(function(world, engine)
			World.start(world, engine)
			local _, token = world.provider("td", true)
			world.owns = function(owned) return owned == token end
			helpers.assert_nil(World.press(world, "td", { start_is_word_boundary = false }))
			helpers.assert_eq(#World.calls(world, "owns_visible"), 0)
			world.provider("td", true)
			_, token = world.provider("td", true)
			world.owns = function(owned) return owned == token end
			helpers.assert_eq(World.press(world, "td"), "consume")
			helpers.assert_eq(#World.calls(world, "owns_visible"), 1)
		end)
	end)

	helpers.it("previews a builtin only at a word start", function()
		World.run(function(world, engine)
			World.start(world, engine)
			helpers.assert_nil(world.provider("td", false))
			helpers.assert_eq(world.provider("td", true), os.date("%Y_%m_%d"))
		end)
	end)

	helpers.it("types nothing while its own output is being written", function()
		with_rule(function(world)
			local nested = "unset"
			local inject = world.keymap.inject_dynamic
			world.keymap.inject_dynamic = function(...)
				nested = World.press(world, "zz")
				return inject(...)
			end
			helpers.assert_eq(World.press(world, "zz"), "consume")
			helpers.assert_nil(nested)
			helpers.assert_eq(#World.calls(world, "inject"), 1)
			helpers.assert_eq(World.press(world, "zz"), "consume")
		end)
	end)
end)

return true
