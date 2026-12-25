--- _shared/tests/lua/dictionary/files_mutation_contract.lua

--- ==============================================================================
--- MODULE: Dictionary Files Contract (Shared)
--- DESCRIPTION:
--- The readers of the dictionary layer's data files over small synthetic files:
--- the charset and its folding, the dictionary file, its lexicon shards and
--- completion buckets, and the key neighbour table. Each malformed file is
--- refused with a message naming what is wrong.
--- ==============================================================================

local helpers, Charset, Store, Fixture

--- Runs `callback` with the path of one file holding `text`.
local function with_file(text, callback)
	Fixture.with_files({ ["data.txt"] = text }, function(root) callback(root .. "/data.txt") end)
end

--- Asserts that reading `text` with `reader` raises the error `message(path)`.
local function refuses(reader, text, message)
	with_file(text, function(path)
		Fixture.raises(helpers, function() reader(path, Fixture.read) end, message(path))
	end)
end

--- Loads a neighbour file with the arguments of the other readers.
local function load_neighbours(path, read_file)
	return Store.load_neighbours(path, Charset, read_file)
end

local function load_charset(text)
	local set
	with_file(text or Fixture.CHARSET, function(path) set = Charset.load(path, Fixture.read) end)
	return set
end

local HEADER = "@format 1\n@language en\n@alphabet abé\n@count 12\n"





-- ==========================
-- ==========================
-- ======= 1/ Charset =======
-- ==========================
-- ==========================

local function charset_reading_cases()
	helpers.it("splits a string into whole characters of one to four bytes", function()
		helpers.assert_eq(Charset.chars("aé€😀b"), { "a", "é", "€", "😀", "b" })
		helpers.assert_eq(Charset.chars(""), {})
	end)

	helpers.it("reads each letter's upper case, base and position, skipping comments", function()
		helpers.assert_eq(load_charset("# a A a\n#b B b\n\né É e\na A a\nœ Œ oe\n"), {
			to_lower = { ["é"] = "é", ["É"] = "é", a = "a", A = "a", ["œ"] = "œ", ["Œ"] = "œ" },
			to_upper = { ["é"] = "É", a = "A", ["œ"] = "Œ" },
			base = { ["é"] = "e", a = "a", ["œ"] = "oe" },
			order = { "é", "a", "œ" },
		})
	end)

	helpers.it("accepts a charset of a single letter", function()
		helpers.assert_eq(load_charset("a A a").order, { "a" })
	end)

	helpers.it("refuses a charset line without exactly three fields", function()
		for _, line in ipairs({ "b B", "b B b b", "b  B b", " b B b", "b B b " }) do
			refuses(Charset.load, "a A a\n" .. line .. "\n", function()
				return "dictionary charset: malformed line « " .. line .. " »"
			end)
		end
	end)

	helpers.it("refuses a charset without letters", function()
		refuses(Charset.load, "# only a comment\n", function(path) return "dictionary charset is empty: " .. path end)
	end)

	helpers.it("names a missing charset", function()
		Fixture.with_files({}, function(root)
			local path = root .. "/absent.txt"
			Fixture.raises(helpers, function() Charset.load(path, Fixture.read) end, "dictionary charset missing: " .. path)
		end)
	end)

	helpers.it("reads the charset once, through the given reader only", function()
		local read_file, calls = Fixture.memory_reader({ ["/m/charset.txt"] = "a A a\n" })
		helpers.assert_eq(Fixture.opened_files(function()
			helpers.assert_eq(Charset.load("/m/charset.txt", read_file).order, { "a" })
		end), {})
		helpers.assert_eq(calls, { { n = 1, "/m/charset.txt" } })
	end)
end

local function charset_case_cases()
	for _, case in ipairs({
		{ "a", "lower" }, { "abé", "lower" }, { "A", "title" }, { "É", "title" }, { "Éab", "title" }, { "Ab", "title" },
		{ "ÿa", "lower" }, { "Ÿa", "title" }, { "AŸ", "upper" }, { "aŸ", nil },
		{ "AB", "upper" }, { "ÉAB", "upper" }, { "aB", nil }, { "abC", nil }, { "ABc", nil }, { "aBC", nil }, { "AbC", nil },
		{ "", nil }, { "1", nil }, { "ab1", nil }, { "1ab", nil }, { "a'b", nil },
	}) do
		helpers.it("case shape of « " .. case[1] .. " » is " .. tostring(case[2]), function()
			helpers.assert_eq(Charset.case_shape(load_charset(), Charset.chars(case[1])), case[2])
		end)
	end

	helpers.it("lowers and folds every character of a word", function()
		local set = load_charset()
		helpers.assert_eq(Charset.lower_chars(set, { "C", "Œ", "É", "t" }), { "c", "œ", "é", "t" })
		helpers.assert_eq(Charset.lower_chars(set, {}), {})
		helpers.assert_eq(Charset.fold(set, { "c", "œ", "é", "t" }), "coeet")
		helpers.assert_eq(Charset.fold(set, {}), "")
	end)

	helpers.it("writes a word in the case of the typed word", function()
		local set = load_charset()
		helpers.assert_eq(Charset.apply_case(set, "éab", "lower"), "éab")
		helpers.assert_eq(Charset.apply_case(set, "éab", "title"), "Éab")
		helpers.assert_eq(Charset.apply_case(set, "éab", "upper"), "ÉAB")
	end)

	helpers.it("keeps a character without an upper case as it is", function()
		local set = load_charset()
		helpers.assert_eq(Charset.apply_case(set, "a-b", "upper"), "A-B")
		helpers.assert_eq(Charset.apply_case(set, "-ab", "title"), "-ab")
	end)
end





-- ==================================
-- ==================================
-- ======= 2/ Dictionary file =======
-- ==================================
-- ==================================

local function dictionary_reading_cases()
	helpers.it("reads every section of a dictionary file", function()
		with_file("# title\n" .. HEADER .. "@frequent\n52\tab abb\n#61\tba\n40\ta\n"
			.. "@lexicon\nab\tab abb\nba\tba\n@accents\nea\téa\n@aaa\nab\tignored\n@later\nab\tignored\n@zzz\nab\tignored\n"
			.. "@completions\nabb\tabbab abba\tabbab abbà\n@end\n", function(path)
			helpers.assert_eq(Store.load(path, Fixture.read), {
				language = "en", alphabet = "abé", count = 12,
				frequent = { ab = 52, abb = 52, a = 40 },
				lexicon = { ab = " ab abb ", ba = " ba " },
				accents = { ea = "éa" },
				completions = { abb = "abbab abba\tabbab abbà" },
			})
		end)
	end)

	helpers.it("reads a last line without an end of line", function()
		with_file(HEADER .. "@end", function(path)
			helpers.assert_eq(Store.load(path, Fixture.read), { language = "en", alphabet = "abé", count = 12,
				frequent = {}, lexicon = {}, accents = {}, completions = {} })
		end)
	end)

	helpers.it("refuses another format version", function()
		for _, version in ipairs({ "0", "2" }) do
			refuses(Store.load, "@format " .. version .. "\n@language en\n@alphabet a\n@count 1\n@end\n", function(path)
				return "dictionary " .. path .. ": format " .. version .. " is not 1"
			end)
		end
	end)

	helpers.it("refuses a file without its end marker", function()
		for _, text in ipairs({ HEADER, HEADER .. "@frequent\n52\tab\n", "" }) do
			refuses(Store.load, text, function(path) return "dictionary " .. path .. " is truncated (no @end)" end)
		end
	end)

	helpers.it("refuses a file missing one header field", function()
		for _, text in ipairs({
			"@format 1\n@alphabet a\n@count 1\n@end\n",
			"@format 1\n@language en\n@count 1\n@end\n",
			"@format 1\n@language en\n@alphabet a\n@end\n",
			"@format 1\n@language en\n@alphabet a\n@count many\n@end\n",
		}) do
			refuses(Store.load, text, function(path)
				return "dictionary " .. path .. " has no @language, @alphabet or @count"
			end)
		end
	end)
end

local function dictionary_refusal_cases()
	helpers.it("names the section of a malformed line", function()
		for _, line in ipairs({ "ab", "ab\t", "\tab" }) do
			refuses(Store.load, HEADER .. "@lexicon\n" .. line .. "\n@end\n", function(path)
				return "dictionary " .. path .. ": malformed lexicon line"
			end)
		end
		refuses(Store.load, HEADER .. "ab\n@end\n", function(path)
			return "dictionary " .. path .. ": malformed nil line"
		end)
	end)

	helpers.it("reads up to the very last byte", function()
		refuses(Store.load, HEADER .. "@accents\n@end\nx", function(path)
			return "dictionary " .. path .. ": malformed accents line"
		end)
	end)

	helpers.it("names a missing dictionary file", function()
		Fixture.with_files({}, function(root)
			local path = root .. "/absent.txt"
			for _, reader in ipairs({ Store.load, load_neighbours }) do
				Fixture.raises(helpers, function() reader(path, Fixture.read) end, "dictionary file missing: " .. path)
			end
		end)
	end)

	helpers.it("reads the dictionary and neighbour files once each, through the given reader only", function()
		local read_file, calls = Fixture.memory_reader({ ["/m/en.txt"] = HEADER .. "@end\n", ["/m/keys.txt"] = "a b\n" })
		helpers.assert_eq(Fixture.opened_files(function()
			helpers.assert_eq(Store.load("/m/en.txt", read_file).language, "en")
			helpers.assert_eq(load_neighbours("/m/keys.txt", read_file), { a = { b = true } })
		end), {})
		helpers.assert_eq(calls, { { n = 1, "/m/en.txt" }, { n = 1, "/m/keys.txt" } })
	end)
end





-- =====================================
-- =====================================
-- ======= 3/ Words and prefixes =======
-- =====================================
-- =====================================

local function word_and_prefix_cases()
	helpers.it("finds only whole words, wherever they are in the shard", function()
		local dict = { lexicon = { ab = " aba abc.d abed " } }
		for _, word in ipairs({ "aba", "abc.d", "abed" }) do
			helpers.assert_eq(Store.contains(dict, word, "ab"), true, word)
		end
		for _, word in ipairs({ "ab", "abe", "bed", "abc", "abcd", "ab.d", "abcxd" }) do
			helpers.assert_eq(Store.contains(dict, word, "ab"), false, word)
		end
		helpers.assert_eq(Store.contains(dict, "aba", "ba"), false, "another shard")
	end)

	helpers.it("reads a word as text, not as a pattern", function()
		helpers.assert_eq(Store.contains({ lexicon = { ab = " abc " } }, "a.c", "ab"), false)
	end)

	helpers.it("splits a completion bucket once and keeps the result", function()
		local dict = { completions = { abb = "abba abbab\tàbba abbàb", ba = "ba\tba" } }
		local bucket = Store.bucket(dict, "abb")
		helpers.assert_eq(bucket, { keys = { "abba", "abbab" }, words = { "àbba", "abbàb" } })
		helpers.assert_true(rawequal(Store.bucket(dict, "abb"), bucket), "the split bucket is kept")
		helpers.assert_eq(dict.completions.ba, "ba\tba", "another bucket stays unsplit")
		helpers.assert_nil(Store.bucket(dict, "zzz"), "an unknown prefix has no bucket")
	end)

	helpers.it("reads each key's neighbours, skipping comments", function()
		with_file("#x y\n# note\n\na bé\nd e\n", function(path)
			helpers.assert_eq(load_neighbours(path, Fixture.read), { a = { b = true, ["é"] = true }, d = { e = true } })
		end)
	end)

	helpers.it("refuses a neighbour line without exactly two fields", function()
		for _, line in ipairs({ "a", "a b c", "a  b", " a b", "a b " }) do
			refuses(load_neighbours, "b a\n" .. line .. "\n", function()
				return "keyboard_neighbours.txt: malformed line « " .. line .. " »"
			end)
		end
	end)
end

return function(shared_helpers)
	helpers = shared_helpers
	Charset = require("dictionary.engine.charset")
	Store = require("dictionary.engine.store")
	Fixture = require("tests.lua.dictionary.dictionary_fixture")
	charset_reading_cases()
	charset_case_cases()
	dictionary_reading_cases()
	dictionary_refusal_cases()
	word_and_prefix_cases()
end
