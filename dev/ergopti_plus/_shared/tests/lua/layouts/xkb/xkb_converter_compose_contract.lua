--- _shared/tests/lua/layouts/xkb/xkb_converter_compose_contract.lua

--- ==============================================================================
--- MODULE: XCompose Contract
--- DESCRIPTION:
--- The XCompose file `layouts.engine.composer.xkb_converter` writes: what each key
--- types inside a dead state, chained dead keys, the order that keeps a short
--- sequence from cutting the ones it starts, and what is reported instead of
--- written (two results for one sequence, a mode Compose cannot hold).
--- ==============================================================================

local M = {}

local Builder = require("tests.lua.layouts.xkb.xkb_layout_builder")

local HEADER = 'include "%L"\n\n'
local E_CIRC = "\195\170"

--- Converts a small layout: the compose text below its include, and the result.
local function compose(helpers, spec, count, changes)
	local Converter = require("layouts.engine.composer.xkb_converter")
	local result, err = Converter.convert(Builder.layout(spec), Builder.options(count, changes))
	helpers.assert_true(result ~= nil, "converts: " .. tostring(err))
	helpers.assert_eq(result.compose_text:sub(1, #HEADER), HEADER, "extends the locale's table")
	return result.compose_text:sub(#HEADER + 1), result
end

--- Compose lines, `T` standing for the keysym of the dead key under test.
local function lines_of(trigger, list)
	local out = {}
	for index, line in ipairs(list) do out[index] = line:gsub("<T>", "<" .. trigger .. ">") end
	return table.concat(out, "\n") .. "\n"
end

--- A layout whose key 1 enters state "s" (sign ^), the other keys typing `actions`.
local function in_state(actions, keys)
	local spec = { maps = { [0] = { { "enter" } } }, actions = { { "enter", { "none", next = "s" } } }, terminators = { s = "^" } }
	for _, action in ipairs(actions) do spec.actions[#spec.actions + 1] = action end
	for index, key in ipairs(keys) do spec.maps[0][index + 1] = key end
	return spec
end

local function describe_state(helpers)
	helpers.it("writes the sign, the compositions, then the sign before any other key", function()
		local text, result = compose(helpers, in_state({ { "e", { "none", output = "e" }, { "s", output = E_CIRC } },
			{ "mute", { "none", output = "m" }, { "s", output = "" } } }, { { "e" }, "x", { "mute" }, "x" }), 5)
		helpers.assert_eq(text, lines_of("dead_circumflex", { "", '<T>\t: "^"', '<T> <e>\t: "' .. E_CIRC .. '"', '<T> <x>\t: "^x"' }))
		helpers.assert_eq(result.conflicts, {})
		helpers.assert_eq(result.unheld_states, {})
	end)

	helpers.it("types no sign before a key in a state without one", function()
		local spec = in_state({ { "e", { "none", output = "e" }, { "s", output = E_CIRC } } }, { { "e" }, "x" })
		spec.terminators = {}
		helpers.assert_eq((compose(helpers, spec, 3)), lines_of("fiveeighths", { "", '<T>\t: ""', '<T> <e>\t: "' .. E_CIRC .. '"' }))
	end)

	helpers.it("writes nothing for a layout without dead keys, nor for a state no key enters", function()
		helpers.assert_eq((compose(helpers, { maps = { [0] = { "a" } } }, 1)), "\n")
		local spec = { maps = { [0] = { { "e" } } }, terminators = { s = "^" },
			actions = { { "e", { "none", output = "e" }, { "s", output = E_CIRC } } } }
		helpers.assert_eq((compose(helpers, spec, 1)), "\n")
	end)

	helpers.it("lists longer texts first, quoted for Compose", function()
		local text = compose(helpers, { maps = { [0] = { 'a"b\\', "cd", "e" } } }, 3, { hints = { keysym_overrides = { { "q", "F12" }, { "q", "F13" } } } })
		helpers.assert_eq(text, '<F13> : "q"\n<fiveeighths> : "a\\"b\\\\"\n<fivesixths> : "cd"\n\n')
	end)

	helpers.it("separates the states, in name order", function()
		local text = compose(helpers, { maps = { [0] = { { "tilde_key" }, { "circ_key" }, { "e" } } }, terminators = { t = "~", c = "^" }, actions = {
			{ "tilde_key", { "none", next = "t" } }, { "circ_key", { "none", next = "c" } },
			{ "e", { "none", output = "e" }, { "t", output = "1" }, { "c", output = "2" } } } }, 3)
		helpers.assert_eq(text, '\n<dead_circumflex>\t: "^"\n<dead_circumflex> <e>\t: "2"\n\n<dead_tilde>\t: "~"\n<dead_tilde> <e>\t: "1"\n')
	end)
end

-- Inside a dead state a key sends what it sends at rest: the sequence ends with the
-- keysym of the key, and only an action no key uses is named after itself.
local function describe_ending(helpers)
	helpers.it("ends a sequence with the keysym the action's key sends", function()
		for _, case in ipairs({
			{ "one-letter id typing another letter", { "a", { "none", output = "z" }, { "s", output = "1" } }, "z" },
			{ "longer text", { "dots", { "none", output = ".." }, { "s", output = "1" } }, "fiveeighths" },
			{ "output beside an empty next state", { "qq", { "none", output = "q", next = "" }, { "s", output = "1" } }, "q" },
			{ "another dead key", { "tilde_key", { "none", next = "t" }, { "s", output = "1" } }, "dead_tilde" },
			{ "a dead key without a sign", { "bare", { "none", next = "u" }, { "s", output = "1" } }, "fiveeighths" },
		}) do
			local spec = in_state({ case[2] }, { { case[2][1] } })
			spec.terminators.t = "~"
			local text = compose(helpers, spec, 2)
			helpers.assert_contains(text, '\n<dead_circumflex>\t: "^"\n<dead_circumflex> <' .. case[3] .. '>\t: "1"\n', case[1])
			helpers.assert_eq(select(2, text:gsub('"1"', "")), 1, case[1] .. " is written once")
		end
	end)

	helpers.it("names an action no key uses after what it would type", function()
		for _, case in ipairs({
			{ "one-letter id", { "b", { "s", output = "1" } }, "b" },
			{ "character without a keysym name", { "\195\159", { "s", output = "1" } }, "U00DF" },
			{ "id that is a keysym name", { "nobreakspace", { "s", output = "1" } }, "nobreakspace" },
			{ "empty output", { "period", { "none", output = "" }, { "s", output = "1" } }, "period" },
			{ "output", { "letter", { "none", output = "q" }, { "s", output = "1" } }, "q" },
			{ "output beside an empty next state", { "qq", { "none", output = "q", next = "" }, { "s", output = "1" } }, "q" },
			{ "sign of a dead key", { "tilde_key", { "none", next = "t" }, { "s", output = "1" } }, "asciitilde" },
			{ "dead key without a sign", { "Multi_key", { "none", next = "u" }, { "s", output = "1" } }, "Multi_key" },
			{ "dead key with an empty sign", { "Multi_key", { "none", next = "v" }, { "s", output = "1" } }, "Multi_key" },
			{ "character a hint gives a keysym", { "h", { "s", output = "1" } }, "F13" },
		}) do
			local spec = in_state({ case[2] }, {})
			spec.terminators.t, spec.terminators.v = "~", ""
			local text = compose(helpers, spec, 1, { hints = { keysym_overrides = { { "h", "F13" } } } })
			helpers.assert_contains(text, '\n<dead_circumflex> <' .. case[3] .. '>\t: "1"\n', case[1])
		end
	end)

	helpers.it("leaves out the keypad action whose character a main key sends", function()
		local text, result = compose(helpers, in_state({ { "main", { "none", output = "x" }, { "s", output = "1" } },
			{ "keypad", { "none", output = "x" }, { "s", output = "2" } } }, { { "main" } }), 2)
		helpers.assert_eq(text, lines_of("dead_circumflex", { "", '<T>\t: "^"', '<T> <x>\t: "1"' }))
		helpers.assert_eq(result.conflicts, {})
	end)

	-- A layout's magic key: the star it types at rest and the letter its other levels
	-- type both reach what the action types in the dead state.
	helpers.it("ends a sequence with both keysyms of a base-level-only key", function()
		local star = "\226\152\133"
		local spec = in_state({ { "k", { "none", output = star }, { "s", output = "1" } } }, { { "k" }, "x" })
		spec.maps[2] = { [2] = { "k" }, [3] = "X" }
		helpers.assert_eq((compose(helpers, spec, 3, { hints = { base_level_only = { star } } })), lines_of("dead_circumflex",
			{ "", '<T>\t: "^"', '<T> <k>\t: "1"', '<T> <U2605>\t: "1"', '<T> <x>\t: "^x"', '<T> <X>\t: "^X"' }))
		helpers.assert_eq((compose(helpers, spec, 3)), lines_of("dead_circumflex",
			{ "", '<T>\t: "^"', '<T> <U2605>\t: "1"', '<T> <x>\t: "^x"', '<T> <X>\t: "^X"' }))
	end)

	helpers.it("keeps the first result of a sequence and reports the other", function()
		local actions = { { "a2", { "none", output = "a" }, { "s", output = "2" } }, { "a1", { "none", output = "a" }, { "s", output = "1" } } }
		local text, result = compose(helpers, in_state(actions, { { "a2" }, { "a1" } }), 3)
		helpers.assert_eq(text, lines_of("dead_circumflex", { "", '<T>\t: "^"', '<T> <a>\t: "1"' }))
		helpers.assert_eq(result.conflicts, { { "<dead_circumflex> <a>", "1", "2" } })
		actions[1][3].output = "1"
		text, result = compose(helpers, in_state(actions, { { "a2" }, { "a1" } }), 3)
		helpers.assert_eq(text, lines_of("dead_circumflex", { "", '<T>\t: "^"', '<T> <a>\t: "1"' }))
		helpers.assert_eq(result.conflicts, {}, "the same result twice is no conflict")
	end)

	helpers.it("orders two results of one action by their text", function()
		local text, result = compose(helpers, in_state({ { "a", { "none", output = "a" }, { "s", output = "2" }, { "s", output = "1" } } },
			{ { "a" } }), 2)
		helpers.assert_contains(text, '<a>\t: "1"\n')
		helpers.assert_eq(result.conflicts, { { "<dead_circumflex> <a>", "1", "2" } })
	end)
end

--- Key 1 enters z (sign ~), y chains z to m, k chains m to a, and e types a digit in each.
local function chained()
	return {
		maps = { [0] = { { "enter" }, { "y" }, { "k" }, { "e" } } }, terminators = { z = "~" },
		actions = {
			{ "enter", { "none", next = "z" } },
			{ "y", { "none", output = "y" }, { "z", next = "m" } }, { "k", { "none", output = "k" }, { "m", next = "a" } },
			{ "e", { "none", output = "e" }, { "z", output = "1" }, { "m", output = "2" }, { "a", output = "3" } },
		},
	}
end

local function describe_chains(helpers)
	-- libxkbcommon 1.13 lets a shorter line written later cut the longer ones: each
	-- sequence stands before the first one it starts, the shortest first.
	helpers.it("writes each sequence before the ones it starts", function()
		helpers.assert_eq((compose(helpers, chained(), 4)), lines_of("dead_tilde", {
			"", '<T>\t: "~"', '<T> <y>\t: ""', '<T> <y> <k>\t: ""', '<T> <y> <k> <e>\t: "3"',
			"", '<T> <y> <e>\t: "2"', "", '<T> <e>\t: "1"', '<T> <k>\t: "~k"',
		}))
	end)

	helpers.it("orders every start of a long sequence, whatever the state names", function()
		local spec = chained()
		spec.terminators = {}
		spec.actions = { { "enter", { "none", next = "s6" } }, { "e", { "none", output = "e" } } }
		spec.maps[0] = { { "enter" }, { "e" } }
		local expected = "\n<fiveeighths>\t:"
		for link = 1, 5 do
			local letter = string.char(96 + link)
			spec.maps[0][link + 2] = { letter == "e" and "x" or letter }
			local id = letter == "e" and "x" or letter
			spec.actions[link + 2] = { id, { "none", output = id }, { "s" .. (7 - link), next = "s" .. (6 - link) } }
			expected = expected .. " <" .. id .. ">"
		end
		for state = 1, 6 do table.insert(spec.actions[2], { "s" .. state, output = tostring(state) }) end
		local text = compose(helpers, spec, 7)
		local heads = {}
		for keys in text:gmatch('([^\n]*)\t: ""\n') do heads[#heads + 1] = select(2, keys:gsub("<", "")) end
		helpers.assert_eq(heads, { 1, 2, 3, 4, 5, 6 }, "every state is written, the shortest first")
	end)

	-- "a" then "eacute" and "ae" then "acute" spell the same letters.
	helpers.it("tells apart two sequences whose keysym names join to the same text", function()
		local spec = chained()
		local letters = { a = "a", ae = "\195\166", eacute = "\195\169", acute = "\194\180" }
		local keysyms = Builder.keysyms()
		for name, letter in pairs(letters) do keysyms[letter] = name end
		spec.actions = {
			{ "enter", { "none", next = "z" } },
			{ "k1", { "none", output = letters.a }, { "z", next = "m1" } }, { "k2", { "none", output = letters.ae }, { "z", next = "m2" } },
			{ "k3", { "none", output = letters.eacute }, { "m1", next = "end" } }, { "k4", { "none", output = letters.acute }, { "m2", next = "end" }, { "end", output = "!" } },
		}
		spec.maps[0] = { { "enter" }, { "k1" }, { "k2" }, { "k3" }, { "k4" } }
		local text = compose(helpers, spec, 5, { keysyms = keysyms })
		helpers.assert_contains(text, '\n<dead_tilde> <a> <eacute> <acute>\t: "!"\n')
		helpers.assert_contains(text, '\n<dead_tilde> <ae> <acute> <acute>\t: "!"\n')
	end)

	helpers.it("lets no unused action shorten the chains", function()
		local spec = chained()
		spec.actions[3] = { "k", { "none", output = "k" }, { "m", next = "a" }, { "z", next = "a" } }
		spec.actions[5] = { "unused", { "a", next = "z" } }
		local text = compose(helpers, spec, 4)
		helpers.assert_contains(text, '\n<dead_tilde> <k> <e>\t: "3"\n')
		helpers.assert_contains(text, '\n<dead_tilde> <y> <k> <e>\t: "3"\n', "nothing loops: the longer way stays")
	end)

	helpers.it("enters a chained state by every dead key that leads to it, once each", function()
		local spec = chained()
		spec.actions[5] = { "enter2", { "none", next = "n" } }
		spec.actions[6] = { "y2", { "none", output = "y" }, { "n", next = "m" }, { "z", next = "m" } }
		spec.terminators.n, spec.maps[0][5], spec.maps[0][6] = "^", { "enter2" }, { "y2" }
		local text = compose(helpers, spec, 6)
		for sequence, count in pairs({ ["<dead_tilde> <y>"] = 1, ["<dead_circumflex> <y>"] = 1, ["<dead_circumflex> <y> <k>"] = 1 }) do
			local _, found = text:gsub("\n" .. sequence .. "\t:", "")
			helpers.assert_eq(found, count, sequence)
		end
		helpers.assert_contains(text, '\n<dead_circumflex> <y> <k> <e>\t: "3"\n')
	end)
end

-- What a sequence cannot follow: a loop, a mode that stays, a way back to rest.
local function describe_chain_ends(helpers)
	helpers.it("stops where two dead keys lead back to each other", function()
		local spec = chained()
		spec.actions[3] = { "k", { "none", output = "k" }, { "m", next = "z" } }
		local text = compose(helpers, spec, 4)
		helpers.assert_contains(text, '\n<dead_tilde> <y> <e>\t: "2"\n')
		helpers.assert_nil(text:find("<y> <k>", 1, true), "no third key")
	end)

	helpers.it("reports a mode that types and stays, which Compose cannot hold", function()
		local spec = chained()
		spec.actions[2] = { "y", { "none", output = "y", next = nil }, { "z", output = "Y", next = "z" }, { "ghost", output = "Y", next = "z" } }
		spec.actions[5] = { "b", { "none", next = "b" } }
		spec.actions[6] = { "stay", { "none", output = "s" }, { "b", output = "S", next = "b" } }
		spec.maps[0][5], spec.maps[0][6] = { "b" }, { "stay" }
		local text, result = compose(helpers, spec, 6)
		helpers.assert_eq(result.unheld_states, { "b", "z" })
		helpers.assert_contains(text, '\n<dead_tilde> <y>\t: "Y"\n')
		helpers.assert_nil(text:find("<y> ", 1, true), "it starts no longer sequence")
	end)

	helpers.it("still chains through an action whose text is a control character", function()
		local spec = chained()
		spec.actions[2] = { "y", { "none", output = "y" }, { "z", output = "\1", next = "m" } }
		spec.actions[4][3].next = "" -- an empty next state leaves the dead key: nothing stays
		local text, result = compose(helpers, spec, 4)
		helpers.assert_contains(text, '\n<dead_tilde> <y> <e>\t: "2"\n')
		helpers.assert_eq(result.unheld_states, {})
	end)

	helpers.it("ends the dead key on an action that goes back to rest", function()
		local spec = chained()
		spec.actions[2] = { "y", { "none", output = "y" }, { "z", next = "none" } }
		helpers.assert_eq((compose(helpers, spec, 4)), lines_of("dead_tilde",
			{ "", '<T>\t: "~"', '<T> <e>\t: "1"', '<T> <k>\t: "~k"' }))
	end)

	-- The actions sort against the chain, so each round finds one more link.
	helpers.it("follows a chain of fifteen links and refuses a sixteenth", function()
		local Converter = require("layouts.engine.composer.xkb_converter")
		local function chain(links)
			local spec = { maps = { [0] = { { "enter" } } }, terminators = {}, actions = { { "enter", { "none", next = "s00" } } } }
			for link = 1, links do
				local letter = string.char(97 + 25 - link)
				spec.maps[0][link + 1] = { letter }
				spec.actions[link + 1] = { letter, { "none", output = letter },
					{ string.format("s%02d", link - 1), next = string.format("s%02d", link) } }
			end
			table.insert(spec.actions[2], { string.format("s%02d", links), output = "!" })
			return Converter.convert(Builder.layout(spec), Builder.options(links + 1))
		end
		helpers.assert_contains(assert(chain(15)).compose_text, '<l> <k> <y>\t: "!"\n')
		local result, err = chain(16)
		helpers.assert_nil(result)
		helpers.assert_contains(tostring(err), "do not terminate")
	end)
end

--- Registers the contract on a driver's test helpers.
--- @param helpers table The driver's test helpers (describe/it/assert_*).
function M.register(helpers)
	helpers.describe("XCompose (shared contract)", function()
		describe_state(helpers)
		describe_ending(helpers)
		describe_chains(helpers)
		describe_chain_ends(helpers)
	end)
end

return M
