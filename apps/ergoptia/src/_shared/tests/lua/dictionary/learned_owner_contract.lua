--- _shared/tests/lua/dictionary/learned_owner_contract.lua

--- The learned words while typing answer _shared/tests/corpus/dictionary/learned_typing_vectors.json,
--- which Windows replays too.
local helpers = require("tests.helpers")
local Computer = require("tests.lua.dictionary.learned_computer")
local Owner = require("dictionary.engine.learned_owner")
local Typing = require("dictionary.engine.learned_typing")
local Written = require("dictionary.engine.written")

local CASES = {
	{ "reads what comes before a word", function()
		Computer.start()
		for _, case in ipairs(Computer.VECTORS.contexts) do
			local before, starts = Owner.context_of(case.text)
			helpers.assert_eq(before, case.before, "before « " .. case.text .. " »")
			helpers.assert_eq(starts, case.starts_sentence, "sentence « " .. case.text .. " »")
		end
	end },
	{ "reads what is written as every system does", function()
		for _, case in ipairs(Computer.VECTORS.judged) do
			helpers.assert_eq(Written.judged(case[1]), case[2], "judged « " .. case[1] .. " »")
		end
		for _, case in ipairs(Computer.VECTORS.digits) do
			helpers.assert_eq(Written.has_digit(case[1]), case[2], "a digit in « " .. case[1] .. " »")
		end
		for _, case in ipairs(Computer.VECTORS.words_files) do
			helpers.assert_eq(Written.is_words_file(case[1], case[2], case[3]), case[4], "words of " .. case[2] .. ": " .. case[1])
		end
	end },
	{ "answers the steps every system replays", function()
		Computer.start()
		for at, step in ipairs(Computer.VECTORS.steps) do
			local label = "step " .. at
			if step["do"] == "left" then Typing.left(step.text, step.word, step["end"])
			elseif step["do"] == "keep" then helpers.assert_eq(Owner.keep(step.value), step.want, label)
			elseif step["do"] == "forget" then Owner.forget(step.value)
			elseif step["do"] == "forget_all" then helpers.assert_eq(Owner.forget_all(), true, label)
			elseif step.ask == "owns" then helpers.assert_eq(Owner.owns(step.value), step.want, label)
			elseif step.ask == "list" then helpers.assert_eq(Owner.list(), step.want, label)
			elseif step.ask == "ending" then
				local got = Typing.ending(step.value, Computer.CONSTANTS)
				helpers.assert_eq(got and { output = got.output, suffix = got.suffix, erase = got.erase } or nil,
					type(step.want) == "table" and step.want or nil, label)
				if got then
					helpers.assert_eq(got.section, Computer.CONSTANTS.ledger.completion_section, label)
					helpers.assert_eq(got.category, Computer.CONSTANTS.ledger.category, label)
					helpers.assert_eq(got.accept_label_key, Computer.CONSTANTS.ledger.accept_label_key, label)
				end
			else error("unknown step " .. at) end
		end
	end },
	{ "tells its listener the user's own choices alone", function()
		Computer.start()
		local heard = {}
		Owner.follow(function(word, kept) heard[#heard + 1] = { word or "every word", kept } end)
		Computer.twice("zorblax")
		Owner.keep("wibbly")
		Owner.keep("a1")
		Owner.forget("zorblax")
		Owner.forget_all()
		helpers.assert_eq(heard, { { "wibbly", true }, { "zorblax", false }, { "every word", false } })
	end },
	{ "offers a word typed as often as the user asks", function()
		Computer.start({ times = 3 })
		Computer.twice("zorblax")
		helpers.assert_eq({ Owner.ending("zorb"), Owner.owns("zorblax") }, { nil, false }, "chosen before the start")
		Owner.set_times(2)
		helpers.assert_eq(Owner.ending("zorb"), "zorblax", "a change applies to the words already typed")
	end },
	{ "never offers a word the user hides, and still owns it", function()
		Computer.start()
		Computer.twice("zorblax")
		helpers.assert_eq({ Owner.ending("zorb"), Owner.next_word("my ") }, { "zorblax", "zorblax" })
		Owner.hide({ zorblax = true })
		helpers.assert_eq({ Owner.ending("zorb"), Owner.next_word("my ") }, {})
		helpers.assert_eq(Owner.owns("zorblax"), true)
		Computer.twice("zorbium")
		helpers.assert_eq(Owner.ending("zorb"), "zorbium", "the next one is offered")
	end },
	{ "keeps what a file brings, and never offers a word the user never wants", function()
		local computer = Computer.start()
		Computer.twice("zorblax")
		helpers.assert_eq(Owner.bring("# learned words, version 1\nzorbium\t9\n!machin\n"), "")
		helpers.assert_eq({ Owner.ending("zorb"), Owner.never(), computer.writes }, { "zorbium", { "machin" }, 1 })
		helpers.assert_eq(Owner.bring(""), "empty")
		helpers.assert_eq(computer.writes, 1, "a refused file writes nothing")
		Owner.bring("!wibbly")
		Computer.twice("wibbly")
		helpers.assert_eq({ Owner.ending("wibb"), Owner.owns("wibbly") }, { nil, true }, "typed, never offered, never corrected")
		helpers.assert_eq({ Owner.proposes("le machin"), Owner.proposes("le gadget") }, { false, true })
		Owner.keep("wibbly")
		helpers.assert_eq(Owner.ending("wibb"), "wibbly", "the user added it")
		Owner.allow("machin")
		helpers.assert_eq({ Owner.never(), Owner.ban("two words"), Owner.ban("Truc"), Owner.never() }, { {}, false, true, { "truc" } })
	end },
}

helpers.describe("learned words while typing", function()
	for _, case in ipairs(CASES) do helpers.it(case[1], case[2]) end
end)

Owner._reset_for_tests()
