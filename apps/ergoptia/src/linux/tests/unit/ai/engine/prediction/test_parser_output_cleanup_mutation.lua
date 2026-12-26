--- tests/unit/ai/engine/prediction/test_parser_output_cleanup_mutation.lua

--- ==============================================================================
--- MODULE: What The Parser Removes From A Model Reply
--- DESCRIPTION:
--- A model wraps its answer in markdown, HTML, French openings and tag variants,
--- and writes decomposed accents or straight typography. Each case pins the exact
--- text left once the parser has cleaned one of these forms, next to a close form
--- that must stay. The thinking filter and the block splitter are pinned the same
--- way, on their exact output.
--- ==============================================================================

local helpers = require("tests.helpers")
local Report = require("tests.support.ai.engine.parser_report")

local Parser, outcome = Report.new()

--- Text left from an untagged reply when nothing precedes the caret.
--- @param block string Model reply.
--- @return string text The typed text, or "refused".
local function cleaned(block)
	local result = Parser.process_prediction("", "", block, nil)
	return result and Report.visible(result.to_type) or "refused"
end

--- Declares one test per { name, reply, expected } row.
--- @param rows table
local function each_cleaned(rows)
	for _, row in ipairs(rows) do
		helpers.it(row[1], function() helpers.assert_eq(cleaned(row[2]), row[3]) end)
	end
end





-- =========================================
-- =========================================
-- ======= 1/ Accents And Typography =======
-- =========================================
-- =========================================

helpers.describe("parser cleanup: decomposed accents", function()
	local GRAVE, ACUTE, CIRCUMFLEX = "\204\128", "\204\129", "\204\130"
	local DIAERESIS, CEDILLA = "\204\136", "\204\167"
	local COMPOSED = {
		{ "a", GRAVE, "à" }, { "a", CIRCUMFLEX, "â" }, { "a", DIAERESIS, "ä" },
		{ "e", GRAVE, "è" }, { "e", ACUTE, "é" }, { "e", CIRCUMFLEX, "ê" }, { "e", DIAERESIS, "ë" },
		{ "i", CIRCUMFLEX, "î" }, { "i", DIAERESIS, "ï" },
		{ "o", CIRCUMFLEX, "ô" }, { "o", DIAERESIS, "ö" },
		{ "u", GRAVE, "ù" }, { "u", CIRCUMFLEX, "û" }, { "u", DIAERESIS, "ü" }, { "c", CEDILLA, "ç" },
		{ "A", GRAVE, "À" }, { "A", CIRCUMFLEX, "Â" }, { "A", DIAERESIS, "Ä" },
		{ "E", GRAVE, "È" }, { "E", ACUTE, "É" }, { "E", CIRCUMFLEX, "Ê" }, { "E", DIAERESIS, "Ë" },
		{ "I", CIRCUMFLEX, "Î" }, { "I", DIAERESIS, "Ï" },
		{ "O", CIRCUMFLEX, "Ô" }, { "O", DIAERESIS, "Ö" },
		{ "U", GRAVE, "Ù" }, { "U", CIRCUMFLEX, "Û" }, { "U", DIAERESIS, "Ü" }, { "C", CEDILLA, "Ç" },
	}
	for _, row in ipairs(COMPOSED) do
		helpers.it("composes " .. row[3] .. " in the reply", function()
			helpers.assert_eq(cleaned("x" .. row[1] .. row[2] .. "y"), "x" .. row[3] .. "y")
		end)
	end

	helpers.it("composes the text before the caret, so an equal word is not retyped", function()
		helpers.assert_eq(outcome("un e" .. ACUTE .. "te" .. ACUTE, "TAIL_CORRECTED: un été\nNEXT_WORDS: chaud"), "delete 0, type [ chaud], new [ chaud], corrected=false, regular=false, rewrite=false, chunks {}")
	end)

	helpers.it("composes the span to rewrite as it composes the text", function()
		helpers.assert_eq(outcome("un e" .. ACUTE .. "te", "REWRITE: étés", nil, "e" .. ACUTE .. "te"), "delete 3, type [étés], new [], corrected=true, regular=false, rewrite=true, chunks {insert:étés}")
	end)
end)

helpers.describe("parser cleanup: French typography", function()
	each_cleaned({
		{ "curls a straight apostrophe", "c'est l'eau", "c’est l’eau" },
		{ "puts a narrow space before a question mark", "quoi ? oui", "quoi<nnbsp>? oui" },
		{ "puts a narrow space before an exclamation mark", "oh ! oui", "oh<nnbsp>! oui" },
		{ "puts a narrow space before a semicolon", "a ; b", "a<nnbsp>; b" },
		{ "puts a no-break space before a colon", "a : b", "a<nbsp>: b" },
		{ "puts no-break spaces inside guillemets", "a « b » c", "a «<nbsp>b<nbsp>» c" },
		{ "leaves glued punctuation glued", "a? b! c; d: e «f» g", "a? b! c; d: e «f» g" },
	})

	helpers.it("applies to the corrected tail and to the next words", function()
		helpers.assert_eq(outcome("on va ou", "TAIL_CORRECTED: on va où ?\nNEXT_WORDS: ici : là"), "delete 1, type [ù<nnbsp>? ici<nbsp>: là], new [<nnbsp>? ici<nbsp>: là], corrected=true, regular=true, rewrite=false, chunks {equal:o|insert:ù}")
	end)

	helpers.it("reads a straight apostrophe before the caret as a curly one", function()
		helpers.assert_eq(outcome("c'est", "TAIL_CORRECTED: c’est\nNEXT_WORDS: bon"), "delete 0, type [ bon], new [ bon], corrected=false, regular=false, rewrite=false, chunks {}")
	end)

	helpers.it("reads a straight apostrophe in the span to rewrite as a curly one", function()
		helpers.assert_eq(outcome("ok c'est", "REWRITE: c’était", nil, "c'est"), "delete 5, type [c’était], new [], corrected=true, regular=false, rewrite=true, chunks {insert:c’était}")
	end)
end)





-- ======================================
-- ======================================
-- ======= 2/ Markup And Openings =======
-- ======================================
-- ======================================

helpers.describe("parser cleanup: markup", function()
	each_cleaned({
		{ "removes bold markers", "un **mot** gras", "un mot gras" },
		{ "keeps a single star", "2 * 3", "2 * 3" },
		{ "removes backquotes", "un `mot` code", "un mot code" },
		{ "removes straight double quotes", "un \"mot\" cité", "un mot cité" },
		{ "decodes entities before removing quotes", "a &quot;b&quot; &amp; \\u00e9", "a b & é" },
		{ "removes a plain tag and its closing tag", "un <b>mot</b> gras", "un mot gras" },
		{ "removes a self-closing tag", "a<br/>b<br />c", "abc" },
		{ "removes a closing tag with a space", "a</b >c", "ac" },
		{ "removes a tag name with a digit, a dash, a colon and an underscore", "a<x-1:y_z>b", "ab" },
		{ "removes a tag with attributes", "a<a href=z title=t>b</a>c", "abc" },
		{ "removes a closing tag with attributes", "a</a x=1>c", "ac" },
		{ "stops a tag with attributes at its first closing bracket", "a<i x>b > c", "ab > c" },
		{ "does not join two opening brackets into one tag", "a <i b <c d> e", "a <i b  e" },
		{ "keeps comparisons", "a < b > c", "a < b > c" },
		{ "keeps a bracketed number", "a <1> c", "a <1> c" },
		{ "removes the end of an HTML page", "a</body> \n</html>", "a" },
	})
end)

helpers.describe("parser cleanup: openings", function()
	each_cleaned({
		{ "removes Voici la suite with a colon", "Voici la suite : a", "a" },
		{ "removes Voici la suite without a colon", "Voici la suite a", "a" },
		{ "keeps Voici la suite inside a sentence", "ah Voici la suite a", "ah Voici la suite a" },
		{ "removes Je propose with a colon", "Je propose : a", "a" },
		{ "removes Je propose without a colon", "Je propose a", "a" },
		{ "keeps Je propose inside a sentence", "ah Je propose a", "ah Je propose a" },
		{ "removes Suite finale and its punctuation", "Suite finale :.- a", "a" },
		{ "removes suite Finale", "suite Finale a", "a" },
		{ "removes Suite finale behind a space", " Suite finale : a", "a" },
		{ "removes suite Finale without punctuation behind a space", " suite Finale a", "a" },
		{ "removes a doubled Suite finale", "Suite finale : Suite finale : a", "a" },
		{ "keeps suite finale inside a sentence", "la suite finale a", "la suite finale a" },
		{ "removes a SUITE label", "SUITE : a", "a" },
		{ "removes a suite label behind a space", " suite: a", "a" },
		{ "removes a capital suite label behind a space", " SUITE : a", "a" },
		{ "removes a doubled suite label", "Suite: suite : a", "a" },
		{ "keeps a suite label inside a sentence", "la suite: a", "la suite: a" },
		{ "keeps the word suite without its colon", "suite a", "suite a" },
		{ "removes a NEXT label", "NEXT: a", "a" },
		{ "removes a bracketed next label", "[next] : a", "a" },
		{ "keeps next inside a sentence", "le next a", "le next a" },
	})

	helpers.it("removes an opening put before the tags of a reply", function()
		helpers.assert_eq(outcome("a", "Voici la suite : [NEXT_WORDS] b"), "delete 0, type [ b], new [ b], corrected=false, regular=false, rewrite=false, chunks {}")
	end)
end)





-- ==================================
-- ==================================
-- ======= 3/ Thinking Blocks =======
-- ==================================
-- ==================================

helpers.describe("parser cleanup: thinking blocks of a whole reply", function()
	local ROWS = {
		{ "removes a block and the space after it", "a <think>b</think> \n c", "a c" },
		{ "removes each block alone", "<think>a</think>b<think>c</think>d", "bd" },
		{ "removes a lone closing tag and the space after it", "a</think>  b", "ab" },
		{ "keeps a lone opening tag", "a<think>b", "a<think>b" },
	}
	for _, row in ipairs(ROWS) do
		helpers.it(row[1], function() helpers.assert_eq(Parser.strip_thinking(row[2]), row[3]) end)
	end

	helpers.it("answers an empty text for a missing reply", function()
		helpers.assert_eq(Parser.strip_thinking(nil), "")
		helpers.assert_eq(Parser.strip_thinking(12), "")
	end)
end)

--- Feeds chunks and returns what each call let through, then the flush.
--- @param chunks table
--- @return table emitted
local function emitted(chunks)
	local filter, answers = Parser.new_thinking_filter(), {}
	for index = 1, #chunks do answers[index] = filter:feed(chunks[index]) end
	answers[#answers + 1] = filter:flush()
	return answers
end

helpers.describe("parser cleanup: thinking blocks of a stream", function()
	local ROWS = {
		{ "emits plain text at once", { "abc" }, { "abc", "" } },
		{ "emits one character at once", { "a" }, { "a", "" } },
		{ "withholds one bracket until the next chunk", { "a<", "b" }, { "a", "<b", "" } },
		{ "withholds only the bracket when nothing precedes it", { "<", "b" }, { "", "<b", "" } },
		{ "withholds the longest start of a tag", { "a<think", ">b</think>c" }, { "a", "c", "" } },
		{ "withholds a start behind another bracket", { "<<thi", "x" }, { "<", "<thix", "" } },
		{ "emits a withheld start when the stream ends", { "a<thin" }, { "a", "<thin" } },
		{ "emits the text on both sides of a block in one chunk", { "a<think>b</think>c" }, { "ac", "" } },
		{ "emits one character before a block", { "a<think>" }, { "a", "" } },
		{ "drops a block that starts the stream", { "<think>b</think>c" }, { "c", "" } },
		{ "drops an empty block", { "<think></think>c" }, { "c", "" } },
		{ "drops two blocks", { "<think>b</think>c<think>d</think>e" }, { "ce", "" } },
		{ "drops the chunks of an open block", { "a<think>b", "c", "d</think>e" }, { "a", "", "e", "" } },
		{ "recognises a closing tag cut in two", { "<think>b</thin", "k>c" }, { "", "c", "" } },
		{ "recognises a closing tag cut before its last character", { "<think>b</think", ">c" }, { "", "c", "" } },
		{ "recognises a closing tag cut after its first character", { "<think>b<", "/think>c" }, { "", "c", "" } },
		{ "drops a false closing start inside a block", { "<think>b</th", "x</think>c" }, { "", "c", "" } },
		{ "drops the withheld end of an open block", { "<think>b</thin" }, { "", "" } },
	}
	for _, row in ipairs(ROWS) do
		helpers.it(row[1], function() helpers.assert_eq(emitted(row[2]), row[3]) end)
	end
end)

helpers.describe("parser cleanup: state of a stream", function()
	helpers.it("ignores a missing or an empty chunk", function()
		local filter = Parser.new_thinking_filter()
		helpers.assert_eq(filter:feed("a<"), "a")
		helpers.assert_eq(filter:feed(nil), "")
		helpers.assert_eq(filter:feed(12), "")
		helpers.assert_eq(filter:feed(""), "")
		helpers.assert_eq(filter:feed("b"), "<b")
	end)

	helpers.it("does not emit a withheld end twice", function()
		local filter = Parser.new_thinking_filter()
		helpers.assert_eq(filter:feed("a<"), "a")
		helpers.assert_eq(filter:flush(), "<")
		helpers.assert_eq(filter:flush(), "")
		helpers.assert_eq(filter:feed("b"), "b")
	end)

	helpers.it("keeps two streams apart", function()
		local first, second = Parser.new_thinking_filter(), Parser.new_thinking_filter()
		helpers.assert_eq(first:feed("<think>a"), "")
		helpers.assert_eq(second:feed("b"), "b")
		helpers.assert_eq(first:feed("</think>c"), "c")
	end)
end)





-- ================================
-- ================================
-- ======= 4/ Batch Replies =======
-- ================================
-- ================================

helpers.describe("parser cleanup: blocks of a batch reply", function()
	local ROWS = {
		{ "keeps a reply without a separator", "a b", { "a b" } },
		{ "splits at each separator and trims", " a \n===\n b\n=== c ", { "a", "b", "c" } },
		{ "drops empty blocks", "===a======b===", { "a", "b" } },
		{ "keeps two equal signs", "a == b", { "a == b" } },
		{ "answers the raw reply when every block is empty", " === ", { " === " } },
		{ "answers an empty reply as one empty block", "", { "" } },
	}
	for _, row in ipairs(ROWS) do
		helpers.it(row[1], function() helpers.assert_eq(Parser.split_blocks(row[2]), row[3]) end)
	end
end)
