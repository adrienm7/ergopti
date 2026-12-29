--- _shared/tests/lua/shortcuts/keep_awake_text_target_contract.lua

--- ==============================================================================
--- MODULE: Text Target Contract
--- DESCRIPTION:
--- What the shared text target answers: which characters a byte string holds,
--- what two captions compare as, their edit distance, and which run of
--- recognized words is the hit of a target.
--- ==============================================================================

local M = {}

local Json = require("core.text.engine.json")
local TextTarget = require("shortcuts.engine.keep_awake.text_target")

local MODULE_NAME = "shortcuts.engine.keep_awake.text_target"

local function assert_refuses(helpers, fn, fragment, label)
	local ok, err = pcall(fn)
	helpers.assert_eq(ok, false, label .. " is refused")
	helpers.assert_true(tostring(err):find(fragment, 1, true) ~= nil,
		label .. " says « " .. fragment .. " », got: " .. tostring(err))
end

--- One recognized word, 10 pixels a letter.
local function word(text, x, line, extra)
	local out = { text = text, x = x, y = 100 * line, width = 10 * #text, height = 20, line = line }
	for key, value in pairs(extra or {}) do out[key] = value end
	return out
end

--- Words of one line, one after the other.
local function line(number, ...)
	local out, x = {}, 0
	for index, text in ipairs({ ... }) do
		out[index] = word(text, x, number)
		x = x + 10 * #text + 10
	end
	return out
end

local function together(...)
	local out = {}
	for _, list in ipairs({ ... }) do
		for _, entry in ipairs(list) do out[#out + 1] = entry end
	end
	return out
end

local function find(words, variants, max_distance)
	return TextTarget.find(words, { id = "t", variants = variants, max_distance = max_distance or 0 })
end

local function described(hit)
	if not hit then return "none" end
	return string.format("%s|%s|%d|%d,%d %dx%d", hit.variant, hit.text, hit.distance, hit.x, hit.y, hit.width, hit.height)
end

local function characters(helpers)
	local function split(text) return table.concat(TextTarget.characters(text), "|") end

	helpers.it("text target: a string splits into its UTF-8 characters", function()
		local whole = {
			"a", "\127", "\194\160", "\223\191", "\224\160\128", "\239\191\191", "\240\144\128\128",
			"\244\143\191\191", "\195\128", "\195\191",
		}
		helpers.assert_eq(split(table.concat(whole)), table.concat(whole, "|"), "one of each size and bound")
		helpers.assert_eq(split("é"), "é", "a character ending the string")
		helpers.assert_eq(split(""), "", "nothing")
	end)

	helpers.it("text target: a malformed byte stands alone", function()
		helpers.assert_eq(split("\128a"), "\128|a", "a stray continuation byte")
		helpers.assert_eq(split("\193\128"), "\193|\128", "no character starts with 0xC1")
		helpers.assert_eq(split("\195\127"), "\195|\127", "0x7F continues nothing")
		helpers.assert_eq(split("\195\192\128"), "\195|\192|\128", "0xC0 continues nothing")
		helpers.assert_eq(split("\226\128"), "\226|\128", "cut short at the end")
		helpers.assert_eq(split("\226\128a"), "\226|\128|a", "cut short by a letter")
		helpers.assert_eq(split("\245\128\128\128"), "\245\128\128|\128", "0xF5 opens no four-byte character")
	end)
end

local function normalisation(helpers)
	helpers.it("text target: letters are lowered, digits kept, the rest reads as one space", function()
		helpers.assert_eq(TextTarget.normalize("09AZaz"), "09azaz", "the ends of each range")
		for _, sign in ipairs({ "/", ":", "@", "[", "`", "{", "\t", "!" }) do
			helpers.assert_eq(TextTarget.normalize("a" .. sign .. "b"), "a b", "sign " .. sign)
		end
		helpers.assert_eq(TextTarget.normalize("  Allow ,, once!  "), "allow once", "trimmed and single-spaced")
		helpers.assert_eq(TextTarget.normalize("Éàç"), "eac", "accents fold")
		helpers.assert_eq(TextTarget.normalize("中"), "中", "what does not fold stays")
	end)

	helpers.it("text target: every typographic space, quote and dash separates", function()
		for _, sign in ipairs({ "\194\160", "\226\128\175", "\226\128\137", "\226\128\166", "\194\171", "\194\187",
			"\226\128\152", "\226\128\153", "\226\128\156", "\226\128\157", "\226\128\147", "\226\128\148",
			"\226\128\139", "\226\128\140", "\226\128\141", "\239\187\191" }) do
			local bytes = sign:gsub(".", function(c) return "\\" .. c:byte() end)
			helpers.assert_eq(TextTarget.normalize("a" .. sign .. "b"), "a b", "separator " .. bytes)
		end
	end)

	helpers.it("text target: it refuses what is no text, and works only once the folding table is bound", function()
		assert_refuses(helpers, function() TextTarget.normalize(5) end, "a text target is a string", "a number")
		assert_refuses(helpers, function() TextTarget.set_fold("x") end, "the folding table is a map", "a string fold")
		local saved = package.loaded[MODULE_NAME]
		package.loaded[MODULE_NAME] = nil
		local fresh = require(MODULE_NAME)
		package.loaded[MODULE_NAME] = saved
		assert_refuses(helpers, function() fresh.normalize("a") end,
			"the folding table is not bound (text_target.set_fold)", "an unbound module")
	end)

	helpers.it("text target: the edit distance counts characters", function()
		for _, case in ipairs({ { "", "", 0 }, { "", "abc", 3 }, { "abc", "", 3 }, { "abc", "abc", 0 },
			{ "kitten", "sitting", 3 }, { "é", "e", 1 }, { "中文", "中", 1 }, { "abcd", "bcd", 1 },
			{ "bcd", "abcd", 1 }, { "abc", "axc", 1 }, { "ab", "ba", 2 } }) do
			helpers.assert_eq(TextTarget.distance(case[1], case[2]), case[3], case[1] .. " / " .. case[2])
		end
	end)
end

local function matching(helpers)
	helpers.it("text target: a hit is the union of the boxes of its words", function()
		local words = {
			word("once", 200, 1, { y = 90, width = 40, height = 50 }),
			word("allow", 20, 1, { y = 95, width = 60, height = 12 }),
		}
		helpers.assert_eq(described(find(words, { "once allow" })), "once allow|once allow|0|20,90 220x50", "union")
		local hit = find(line(2, "Allow"), { "allow" })
		helpers.assert_eq(hit.id, "t", "it names its target")
		helpers.assert_nil(hit.gap, "no ranking detail")
		helpers.assert_nil(hit.order, "no ranking detail")
	end)

	helpers.it("text target: a run is made of words of one line, punctuation left out", function()
		helpers.assert_eq(described(find(line(1, "Allow", "—", "once"), { "Allow once" })),
			"Allow once|allow once|0|0,100 140x20", "a dash between two words")
		local split = together(line(1, "Allow"), line(2, "once"))
		helpers.assert_eq(described(find(split, { "allow once" })), "none", "two lines are not one caption")
		local interleaved = { word("allow", 0, 1), word("other", 0, 2), word("once", 70, 1) }
		helpers.assert_eq(described(find(interleaved, { "allow once" })), "allow once|allow once|0|0,100 110x20",
			"a line recognized in pieces")
	end)

	helpers.it("text target: a word split or glued by the recognition is still found", function()
		helpers.assert_eq(described(find(line(1, "Aut", "oriser"), { "autoriser" }, 1)),
			"autoriser|aut oriser|1|0,100 100x20", "one word read as two")
		helpers.assert_eq(described(find(line(1, "Allowonce"), { "allow once" }, 1)),
			"allow once|allowonce|1|0,100 90x20", "two words read as one")
		helpers.assert_eq(described(find(line(1, "au", "to", "riser"), { "autoriser" }, 2)), "none",
			"never three words for one")
		helpers.assert_eq(described(find(line(1, "abc"), { "a b c" }, 2)), "none", "never one word for three")
		helpers.assert_eq(described(find(line(1, "no", "yes"), { "yes" })), "yes|yes|0|30,100 30x20",
			"the last word of a line")
	end)

	helpers.it("text target: the smallest distance wins, then the closest word count, then reading order", function()
		local two = together(line(1, "Allou"), line(2, "Allow"))
		helpers.assert_eq(described(find(two, { "allow" }, 1)), "allow|allow|0|0,200 50x20", "distance first")
		helpers.assert_eq(described(find(together(line(1, "Allow"), line(2, "Allou")), { "allow" }, 1)),
			"allow|allow|0|0,100 50x20", "the earlier exact one stays")
		-- « ab cd » is one edit from « abcd » as two words, « abce » as one.
		helpers.assert_eq(find(together(line(1, "ab", "cd"), line(2, "abce")), { "abcd" }, 1).text, "abce",
			"the word count of the variant")
		helpers.assert_eq(find(together(line(1, "abce"), line(2, "ab", "cd")), { "abcd" }, 1).text, "abce",
			"even when it comes first")
		-- The two words « a bcd » start before « bcd » and are as close.
		helpers.assert_eq(find(line(1, "a", "bcd"), { "abcd" }, 1).text, "bcd", "the word count over reading order")
		helpers.assert_eq(find(together(line(1, "ab", "cd"), line(2, "abxx")), { "abcd" }, 2).text, "ab cd",
			"a closer word count never beats a smaller distance")
		local same = together(line(1, "abz"), line(2, "abz"))
		helpers.assert_eq(described(find(same, { "abc" }, 1)), "abc|abz|1|0,100 30x20", "reading order")
	end)
end

local function answers(helpers)
	helpers.it("text target: between a longer and a shorter run, the one read first wins", function()
		-- Two words wanted: one glued word and three split ones are one edit away each.
		local glued, split = line(1, "abcdefghijkl"), line(2, "abcdef", "ghi", "jkl")
		helpers.assert_eq(find(together(glued, split), { "abcdef ghijkl" }, 1).text, "abcdefghijkl", "one word first")
		glued, split = line(2, "abcdefghijkl"), line(1, "abcdef", "ghi", "jkl")
		helpers.assert_eq(find(together(split, glued), { "abcdef ghijkl" }, 1).text, "abcdef ghi jkl", "three first")
		helpers.assert_eq(find(together(line(1, "abce"), line(2, "abcd")), { "abcd" }, 2).text, "abcd",
			"a smaller distance still comes first")
	end)

	helpers.it("text target: of two variants as close, the one listed first is named", function()
		local hit = find(line(1, "abz"), { "abc", "abd" }, 1)
		helpers.assert_eq(hit.variant, "abc", "the variant listed first")
		helpers.assert_eq(find(line(1, "abz"), { "abd", "abc" }, 1).variant, "abd", "the other order")
	end)

	helpers.it("text target: a variant with no letter matches nothing", function()
		helpers.assert_eq(described(find(line(1, "Allow"), { "!?…" }, 10)), "none", "punctuation only")
		helpers.assert_eq(described(find(line(1, "Allow"), { "…", "allow" })), "allow|allow|0|0,100 50x20",
			"the other variants still count")
	end)

	helpers.it("text target: a malformed list or target is refused", function()
		local target = { id = "t", variants = { "a" }, max_distance = 0 }
		assert_refuses(helpers, function() TextTarget.find("x", target) end, "words are a list", "words")
		for _, broken in ipairs({ 1, { variants = "a", max_distance = 0 }, { variants = {}, max_distance = 0 } }) do
			assert_refuses(helpers, function() TextTarget.find({}, broken) end,
				"a text target needs at least one variant", "a target without variant")
		end
		for _, distance in ipairs({ -1, 0.5, "1" }) do
			assert_refuses(helpers, function() TextTarget.find({}, { variants = { "a" }, max_distance = distance }) end,
				"a text target's max_distance is a non-negative integer", "max_distance " .. tostring(distance))
		end
		assert_refuses(helpers, function() TextTarget.find_all({}, "x") end, "the text targets are a list", "targets")
	end)

	helpers.it("text target: each target gets its hit, in target order, the missing ones left out", function()
		local hits = TextTarget.find_all(line(1, "one", "two"), {
			{ id = "b", variants = { "two" }, max_distance = 0 },
			{ id = "none", variants = { "three" }, max_distance = 0 },
			{ id = "a", variants = { "one" }, max_distance = 0 },
		})
		helpers.assert_eq(#hits, 2, "two hits")
		helpers.assert_eq(hits[1].id .. hits[2].id, "ba", "in the order of the targets")
	end)
end

--- Registers the contract.
--- @param helpers table The suite's test helpers.
--- @param shared function Resolves a path under _shared/.
function M.register(helpers, shared)
	local handle = assert(io.open(shared("core/text/data/text_fold.json"), "rb"))
	TextTarget.set_fold(assert(Json.decode(handle:read("*a"))).fold)
	handle:close()
	helpers.describe("text target: characters", function() characters(helpers) end)
	helpers.describe("text target: comparison", function() normalisation(helpers) end)
	helpers.describe("text target: the hit", function() matching(helpers) end)
	helpers.describe("text target: what is answered", function() answers(helpers) end)
end

return M
