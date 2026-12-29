--- _shared/tests/lua/platform/send_input_behaviour_contract.lua

--- ==============================================================================
--- MODULE: Send Input Parameters Behaviour
--- DESCRIPTION:
--- Completes the shared send-input and output-token vectors with the edges they
--- leave open: malformed and boundary UTF-8, control characters, exact token
--- merging, the caller-side errors and the vocabulary readers, over a small
--- vocabulary whose limits are easy to reach.
--- ==============================================================================

local ENTER = { id = "enter", aliases = { "return" } }
local TAB = { id = "tab" }
local LEFT = { id = "left", aliases = {} }
local CTRL = { id = "ctrl", aliases = { "control" } }
local ALT = { id = "alt", aliases = { "option", "opt" } }

--- @param changes table|nil Fields replaced in the vocabulary; false removes one.
--- @return table vocabulary
local function vocabulary(changes)
	local result = { text_max_code_points = 3, output_key_max_repeat = 12,
		keys = { ENTER, TAB, LEFT, { id = "f2" }, { id = "f9" }, { id = "f10" }, { id = "f2x" } },
		modifiers = { CTRL, ALT } }
	for name, value in pairs(changes or {}) do result[name] = value or nil end
	return result
end

local V = vocabulary()

--- Asserts the exact message, raised at this file's line.
--- @param helpers table Test helpers.
--- @param message string Expected message without its position.
--- @param call function Runs the refused call without a tail call.
local function refuses(helpers, message, call)
	local ok, err = pcall(call)
	helpers.assert_eq(ok, false, "must refuse: " .. message)
	local position, text = tostring(err):match("^(.-:%d+): (.*)$")
	helpers.assert_eq(text, message)
	helpers.assert_true(position:find("send_input_behaviour_contract.lua", 1, true) ~= nil, "raised at " .. position)
end

--- @param entry table Vocabulary key.
--- @param count integer Presses.
--- @return table token
local function key(entry, count) return { kind = "key", id = entry.id, entry = entry, count = count } end

--- @param value string Typed text.
--- @return table token
local function text(value) return { kind = "text", value = value } end

--- Asserts the whole parse of one output.
--- @param helpers table Test helpers.
--- @param SendInput table Module under test.
--- @param output string The output.
--- @param tokens table Expected tokens.
--- @param typed string Expected typed text.
local function parses(helpers, SendInput, output, tokens, typed)
	local has_keys = false
	for _, token in ipairs(tokens) do has_keys = has_keys or token.kind == "key" end
	helpers.assert_eq(SendInput.parse_output(output, V), { tokens = tokens, text = typed, has_keys = has_keys }, output)
end

--- The text kind.
--- @param helpers table Test helpers.
--- @param SendInput table Module under test.
local function text_grammar(helpers, SendInput)
	helpers.describe("send input: text", function()
		helpers.it("accepts each UTF-8 width at both ends of its range", function()
			for _, char in ipairs({ " ", "~", "\194\160", "\223\191", "\224\160\128", "\237\159\191", "\238\128\128",
				"\239\191\191", "\240\144\128\128", "\244\143\191\191" }) do
				helpers.assert_eq(SendInput.parse_text(char, V), { text = char, canonical = char })
			end
		end)

		helpers.it("refuses bytes that are not UTF-8", function()
			for _, bytes in ipairs({
				"\128", "\191", "\192\160", "\193\160", "\193\191", "\245\128\128\128", "\255", -- no lead byte
				"\195", "a\226\130", "\240\159\145", -- truncated
				"\195\127", "\195\192", "\226\130\065", "\226\065\130", "\240\159\145\200", -- broken continuation
				"\224\159\191", "\240\143\191\191", -- overlong
				"\237\160\128", "\237\191\191", "\244\144\128\128", -- surrogates, above U+10FFFF
			}) do
				helpers.assert_eq(SendInput.parse_text(bytes, V), nil, helpers.inspect(bytes))
			end
		end)

		helpers.it("refuses each control range at its bounds and nothing beside them", function()
			for _, char in ipairs({ "\0", "\31", "\127", "\194\128", "\194\159" }) do
				helpers.assert_eq(SendInput.parse_text("a" .. char, V), nil, helpers.inspect(char))
				helpers.assert_eq(SendInput.parse_key(char, V), nil, helpers.inspect(char))
			end
			helpers.assert_eq(SendInput.parse_text("a\194\160", V).text, "a\194\160")
		end)

		helpers.it("counts characters against the limit", function()
			helpers.assert_eq(SendInput.parse_text("éé👋", V).text, "éé👋")
			helpers.assert_eq(SendInput.parse_text("éé👋a", V), nil)
			helpers.assert_eq(SendInput.parse_text("", V), nil)
			helpers.assert_eq(SendInput.parse_text(12, V), nil)
		end)
	end)
end

--- The key and shortcut kinds, and the dispatch by kind.
--- @param helpers table Test helpers.
--- @param SendInput table Module under test.
local function key_grammar(helpers, SendInput)
	helpers.describe("send input: key and shortcut", function()
		helpers.it("trims every ASCII blank and lowers names only", function()
			helpers.assert_eq(SendInput.parse_key(" \t\r\n\v\fEnTer\f\v\n\r\t ", V), { named = "enter", canonical = "enter" })
			helpers.assert_eq(SendInput.parse_key("RETURN", V), { named = "enter", canonical = "enter" })
			local unnamed = vocabulary({ keys = { { id = "enter", aliases = { "" } } } })
			helpers.assert_nil(SendInput.parse_key(" ", unnamed), "nothing typed names no key")
			helpers.assert_eq(SendInput.parse_key(" Z ", V), { char = "Z", canonical = "Z" })
			helpers.assert_eq(SendInput.parse_key("Z", V, true), { char = "z", canonical = "z" })
			helpers.assert_eq(SendInput.parse_key("É", V, true), { char = "É", canonical = "É" })
		end)

		helpers.it("refuses a key that is blank, long, malformed or no text", function()
			for _, value in ipairs({ "", " \n", "ab", "\195", 4 }) do
				helpers.assert_eq(SendInput.parse_key(value, V), nil, helpers.inspect(value))
			end
		end)

		helpers.it("orders the modifiers as the vocabulary does", function()
			helpers.assert_eq(SendInput.parse_shortcut(" Opt + CONTROL + A ", V),
				{ char = "a", mods = { "ctrl", "alt" }, canonical = "ctrl+alt+a" })
			helpers.assert_eq(SendInput.parse_shortcut("alt+Return", V),
				{ named = "enter", mods = { "alt" }, canonical = "alt+enter" })
		end)

		helpers.it("reads a doubled plus as the plus key", function()
			helpers.assert_eq(SendInput.parse_shortcut("ctrl++", V), { char = "+", mods = { "ctrl" }, canonical = "ctrl++" })
			helpers.assert_eq(SendInput.parse_shortcut("alt+ctrl++", V),
				{ char = "+", mods = { "ctrl", "alt" }, canonical = "ctrl+alt++" })
		end)

		helpers.it("refuses a shortcut without modifiers, key or distinct known names", function()
			for _, value in ipairs({ "", "  ", "a", "+", "++", "+a", "ctrl+", "ctrl+ab", "shift+a", "ctrl+control+a",
				"ctrl++a", "ctrl+++", 7 }) do
				helpers.assert_eq(SendInput.parse_shortcut(value, V), nil, helpers.inspect(value))
			end
		end)

		helpers.it("dispatches each kind to its own grammar", function()
			helpers.assert_eq(SendInput.KINDS, { text = true, key = true, shortcut = true })
			helpers.assert_eq(SendInput.parse("text", " Z ", V), { text = " Z ", canonical = " Z " })
			helpers.assert_eq(SendInput.parse("key", " Z ", V), { char = "Z", canonical = "Z" })
			helpers.assert_eq(SendInput.parse("shortcut", "ctrl+Z", V), { char = "z", mods = { "ctrl" }, canonical = "ctrl+z" })
			refuses(helpers, "send_input: no parameter kind 'mouse'", function()
				local parsed = SendInput.parse("mouse", "a", V)
				return parsed
			end)
		end)
	end)
end

--- The parse of a hotstring output into tokens.
--- @param helpers table Test helpers.
--- @param SendInput table Module under test.
local function output_grammar(helpers, SendInput)
	helpers.describe("send input: hotstring output", function()
		helpers.it("merges neighbouring text and keeps keys apart", function()
			parses(helpers, SendInput, "", {}, "")
			parses(helpers, SendInput, "ab", { text("ab") }, "ab")
			parses(helpers, SendInput, "a{{}b{}}c", { text("a{b}c") }, "a{b}c")
			parses(helpers, SendInput, "{U+41}bc", { text("Abc") }, "Abc")
			parses(helpers, SendInput, "a{Left 2}{left}b", { text("a"), key(LEFT, 2), key(LEFT, 1), text("b") }, "ab")
			parses(helpers, SendInput, "{return}x{nope}y", { key(ENTER, 1), text("x{nope}y") }, "x{nope}y")
		end)

		helpers.it("turns line breaks and tabs into keys", function()
			parses(helpers, SendInput, "a\r\nb", { text("a"), key(ENTER, 1), text("b") }, "ab")
			parses(helpers, SendInput, "\r\r\n\n", { key(ENTER, 1), key(ENTER, 1), key(ENTER, 1) }, "")
			parses(helpers, SendInput, "\r", { key(ENTER, 1) }, "")
			parses(helpers, SendInput, "\n\r", { key(ENTER, 1), key(ENTER, 1) }, "")
			parses(helpers, SendInput, "\tx\t", { key(TAB, 1), text("x"), key(TAB, 1) }, "x")
		end)

		helpers.it("keeps a brace that opens no group and reads what follows it", function()
			parses(helpers, SendInput, "{", { text("{") }, "{")
			parses(helpers, SendInput, "{left", { text("{left") }, "{left")
			parses(helpers, SendInput, "{{left}", { text("{"), key(LEFT, 1) }, "{")
			parses(helpers, SendInput, "{}", { text("{}") }, "{}")
			parses(helpers, SendInput, "{a\nb}", { text("{a"), key(ENTER, 1), text("b}") }, "{ab}")
		end)

		helpers.it("bounds the repeat count", function()
			parses(helpers, SendInput, "{left 1}", { key(LEFT, 1) }, "")
			parses(helpers, SendInput, "{left 12}", { key(LEFT, 12) }, "")
			for _, group in ipairs({ "{left 13}", "{left 0}", "{left 01}", "{left  2}", "{left x}", "{left 2 }", "{ left}",
				"{_left}", "{le-ft}" }) do
				parses(helpers, SendInput, group, { text(group) }, group)
			end
		end)
	end)
end

--- The code points, plain outputs and refusals of a hotstring output.
--- @param helpers table Test helpers.
--- @param SendInput table Module under test.
local function output_refusals(helpers, SendInput)
	helpers.describe("send input: hotstring output code points", function()
		helpers.it("encodes a code point at every UTF-8 width boundary", function()
			for hex, char in pairs({ ["20"] = " ", ["7E"] = "~", ["A0"] = "\194\160", ["100"] = "\196\128", ["7ff"] = "\223\191",
				["800"] = "\224\160\128", ["20AC"] = "€", ["D7FF"] = "\237\159\191", ["E000"] = "\238\128\128",
				["FFFF"] = "\239\191\191", ["10000"] = "\240\144\128\128", ["01F44B"] = "👋",
				["3FFFF"] = "\240\191\191\191", ["40000"] = "\241\128\128\128", ["10FFFF"] = "\244\143\191\191" }) do
				parses(helpers, SendInput, "{U+" .. hex .. "}", { text(char) }, char)
				parses(helpers, SendInput, "{u+" .. hex .. "}", { text(char) }, char)
			end
		end)

		helpers.it("leaves a code point it refuses as text", function()
			for _, group in ipairs({ "{U+1F}", "{U+7F}", "{U+80}", "{U+9F}", "{U+D800}", "{U+DFFF}", "{U+110000}",
				"{U+0000041}", "{U+}", "{U+4G}", "{xU+41}", "{U41}" }) do
				parses(helpers, SendInput, group, { text(group) }, group)
			end
		end)

		helpers.it("tells a plain output from one to parse", function()
			for output, expected in pairs({ [""] = false, ["plain }"] = false, ["a{"] = true, ["a\r"] = true, ["\n"] = true,
				["a\tb"] = true }) do
				helpers.assert_eq(SendInput.output_needs_parsing(output), expected, helpers.inspect(output))
			end
		end)

		helpers.it("refuses an output that is no text and a vocabulary without its limit", function()
			refuses(helpers, "send_input: an output must be a string", function()
				local parsed = SendInput.parse_output(nil, V)
				return parsed
			end)
			refuses(helpers, "send_input: the vocabulary has no output_key_max_repeat", function()
				local parsed = SendInput.parse_output("a", vocabulary({ output_key_max_repeat = false }))
				return parsed
			end)
		end)
	end)
end

--- The readers of the vocabulary.
--- @param helpers table Test helpers.
--- @param SendInput table Module under test.
local function vocabulary_readers(helpers, SendInput)
	helpers.describe("send input: vocabulary", function()
		helpers.it("every reader refuses a vocabulary of another shape at its caller", function()
			for _, broken in ipairs({ "text", vocabulary({ keys = false }), vocabulary({ modifiers = false }),
				vocabulary({ text_max_code_points = false }) }) do
				for name, arguments in pairs({ parse_output = { "a", broken }, parse_text = { "a", broken },
					parse_key = { "a", broken }, parse_shortcut = { "ctrl+a", broken }, describe_keys = { broken },
					entry = { broken, "keys", "tab" } }) do
					refuses(helpers, "send_input: the vocabulary is not the decoded send_keys.json", function()
						local result = SendInput[name](arguments[1], arguments[2], arguments[3])
						return result
					end)
				end
			end
		end)

		helpers.it("describes the keys with the function keys as one run at the end", function()
			-- f2x is a name of its own, not a function key.
			helpers.assert_eq(SendInput.describe_keys(V), "enter, tab, left, f2x, f2…f10")
			helpers.assert_eq(SendInput.describe_keys(vocabulary({ keys = { TAB, LEFT } })), "tab, left")
		end)

		helpers.it("finds an entry by id or alias in its own family", function()
			helpers.assert_eq(rawequal(SendInput.entry(V, "keys", "return"), ENTER), true)
			helpers.assert_eq(rawequal(SendInput.entry(V, "modifiers", "opt"), ALT), true)
			for _, case in ipairs({ { "keys", "ctrl" }, { "modifiers", "tab" }, { "mice", "left" } }) do
				refuses(helpers, "send_input: no " .. case[1] .. " entry '" .. case[2] .. "'", function()
					local entry = SendInput.entry(V, case[1], case[2])
					return entry
				end)
			end
		end)
	end)
end

return function(helpers)
	local SendInput = require("platform.input.send_input")

	text_grammar(helpers, SendInput)
	key_grammar(helpers, SendInput)
	output_grammar(helpers, SendInput)
	output_refusals(helpers, SendInput)
	vocabulary_readers(helpers, SendInput)
end
