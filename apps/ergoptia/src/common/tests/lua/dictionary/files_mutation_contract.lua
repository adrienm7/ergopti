--- common/tests/lua/dictionary/files_mutation_contract.lua

--- ==============================================================================
--- MODULE: Dictionary Files Contract (Shared)
--- DESCRIPTION:
--- The readers of the dictionary layer's data over small synthetic files: the
--- letters a word may hold, the languages a release publishes words for and the
--- excluded applications. Each malformed file is refused with a message naming
--- what is wrong.
--- ==============================================================================

local helpers, Charset, Dictionary, Fixture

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

local function load_charset(text)
	local set
	with_file(text, function(path) set = Charset.load(path, Fixture.read) end)
	return set
end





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




-- ==========================
-- ==========================
-- ======= 2/ Data ==========
-- ==========================
-- ==========================

local function data_cases()
	helpers.it("lists the languages a release publishes words for, sorted", function()
		local read_file, calls = Fixture.memory_reader({
			["/m/word_downloads.json"] = '{"languages":[{"code":"fr"},{"code":"de"},{"code":"en"}]}' })
		helpers.assert_eq(Dictionary.available_languages("/m", read_file), { "de", "en", "fr" })
		helpers.assert_eq(calls, { { n = 1, "/m/word_downloads.json" } })
	end)

	helpers.it("reads the size of each next-word model a release publishes", function()
		local read_file = Fixture.memory_reader({ ["/m/word_downloads.json"] = '{"languages":[{"code":"fr",'
			.. '"next_word":{"bytes":1969744}},{"code":"de"}]}' })
		helpers.assert_eq(Dictionary.model_sizes("/m", read_file), { fr = 1969744 })
	end)

	helpers.it("names a missing or malformed data file", function()
		local none, broken = function() return nil end, function() return "{" end
		for _, case in ipairs({
			{ "word_downloads.json", function(read) Dictionary.available_languages("/m", read) end },
			{ "word_downloads.json", function(read) Dictionary.model_sizes("/m", read) end },
			{ "excluded_apps.json", function(read) Dictionary.excluded_app_matcher("/m", "linux", read) end },
		}) do
			helpers.assert_contains(helpers.assert_throws(function() case[2](none) end), case[1] .. " missing under /m")
			helpers.assert_contains(helpers.assert_throws(function() case[2](broken) end), case[1] .. " is not JSON")
		end
	end)

	helpers.it("reads the exclusions of the platform asked for", function()
		local read_file, calls = Fixture.memory_reader({ ["/m/excluded_apps.json"] =
			'{"apps":[{"id":"t","windows":["cmd.exe"],"macos":["Terminal"],"linux":["kitty"]}]}' })
		local matches = Dictionary.excluded_app_matcher("/m", "macos", read_file)
		helpers.assert_eq({ matches("Terminal"), matches("kitty") }, { true, false })
		helpers.assert_eq(calls, { { n = 1, "/m/excluded_apps.json" } })
	end)

	helpers.it("the exclusions shipped hold the terminals and the editors a typed key commands, and no writing application", function()
		local dirname = require("core.fs.engine.native_path").dirname
		local shared = debug.getinfo(1, "S").source:gsub("^@", "")
		for _ = 1, 4 do shared = assert(dirname(shared)) end
		for platform, apps in pairs({
			windows = { yes = { "GVIM.EXE", "emacs.exe", "WindowsTerminal.exe", "notepad++.exe" }, no = { "WINWORD.EXE", "notepad.exe" } },
			macos = { yes = { "MacVim", "Emacs", "Terminal", "BBEdit" }, no = { "Notes", "TextEdit" } },
			linux = { yes = { "Gvim", "Emacs", "org.gnome.Console", "org.kde.kate" }, no = { "org.gnome.TextEditor", "libreoffice-writer" } },
		}) do
			local matches = Dictionary.excluded_app_matcher(shared .. "/dictionary/data", platform, Fixture.read)
			for _, app in ipairs(apps.yes) do helpers.assert_eq(matches(app), true, platform .. " " .. app) end
			for _, app in ipairs(apps.no) do helpers.assert_eq(matches(app), false, platform .. " " .. app) end
		end
	end)
end

return function(shared_helpers)
	helpers = shared_helpers
	Charset = require("dictionary.engine.charset")
	Dictionary = require("dictionary.engine")
	Fixture = require("tests.lua.dictionary.dictionary_fixture")
	charset_reading_cases()
	data_cases()
end
