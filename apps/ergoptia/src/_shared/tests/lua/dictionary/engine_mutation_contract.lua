--- _shared/tests/lua/dictionary/engine_mutation_contract.lua

--- ==============================================================================
--- MODULE: Dictionary Engine Contract (Shared)
--- DESCRIPTION:
--- The correction and completion decisions of the dictionary layer over small
--- synthetic dictionaries: every threshold on both sides, each edit cost under
--- its own value, the margin, the ties, the language policy and the refusals of
--- a broken install. dictionary_contract.lua covers the shipped dictionaries. The corrections and
--- completions are in engine_decisions_mutation_contract.lua.
--- ==============================================================================

local helpers, Dictionary, Fixture, raises, engine_with





-- ===============================
-- ===============================
-- ======= 1/ Construction =======
-- ===============================
-- ===============================

local function construction_cases()
	helpers.it("loads the charset, the neighbours and only the asked dictionaries", function()
		local constants = Fixture.constants()
		local files = {}
		for name, text in pairs(Fixture.data_files({ en = { alphabet = "aé" }, fr = {}, de = {} })) do files["/m/" .. name] = text end
		local read_file, calls = Fixture.memory_reader(files)
		local engine
		helpers.assert_eq(Fixture.opened_files(function()
			engine = Dictionary.new({ data_dir = "/m", languages = { "fr", "en" }, constants = constants, read_file = read_file })
		end), {}, "every read goes through the given reader")
		helpers.assert_eq(calls, { { n = 1, "/m/charset.txt" }, { n = 1, "/m/keyboard_neighbours.txt" },
			{ n = 1, "/m/dictionaries/fr.txt" }, { n = 1, "/m/dictionaries/en.txt" } })
		helpers.assert_true(rawequal(engine.constants, constants), "the engine keeps the given constants")
		helpers.assert_eq(engine.charset.order, { "a", "b", "c", "d", "e", "é", "f", "o", "œ", "t", "ÿ" })
		helpers.assert_eq(engine.neighbours, { a = { b = true }, b = { a = true }, d = { e = true, ["é"] = true } })
		helpers.assert_eq(engine.dicts.en, { language = "en", alphabet = "aé", alphabet_chars = { "a", "é" }, count = 1,
			frequent = {}, lexicon = {}, accents = {}, completions = {} })
		helpers.assert_eq(engine.dicts.fr.alphabet_chars, { "a", "b", "c", "d", "e", "t" })
		helpers.assert_nil(engine.dicts.de)
	end)

	helpers.it("refuses to start without a data folder or languages", function()
		raises(function() Dictionary.new(nil) end, "dictionary.new needs data_dir")
		raises(function() Dictionary.new({ languages = {} }) end, "dictionary.new needs data_dir")
		raises(function() Dictionary.new({ data_dir = 3, languages = {} }) end, "dictionary.new needs data_dir")
		raises(function() Dictionary.new({ data_dir = {}, languages = {} }) end, "dictionary.new needs data_dir")
		raises(function() Dictionary.new({ data_dir = "/x" }) end, "dictionary.new needs languages")
		raises(function() Dictionary.new({ data_dir = "/x", languages = "en" }) end, "dictionary.new needs languages")
		raises(function() Dictionary.new({ data_dir = "/x", languages = io.stdout }) end, "dictionary.new needs languages")
	end)

	helpers.it("refuses to start without a file reader, before it checks the constants", function()
		for _, reader in ipairs({ false, "read", {}, io.stdout }) do
			raises(function() Dictionary.new({ data_dir = "/x", languages = {}, read_file = reader }) end,
				"dictionary.new needs read_file")
		end
		raises(function() Dictionary.new({ data_dir = "/x", languages = {} }) end, "dictionary.new needs read_file")
	end)

	helpers.it("names the first data file its reader does not find", function()
		local files = { ["/m/charset.txt"] = Fixture.CHARSET, ["/m/keyboard_neighbours.txt"] = Fixture.NEIGHBOURS }
		local function start()
			Dictionary.new({ data_dir = "/m", languages = { "en" }, constants = Fixture.constants(),
				read_file = (Fixture.memory_reader(files)) })
		end
		raises(start, "dictionary file missing: /m/dictionaries/en.txt")
		files["/m/keyboard_neighbours.txt"] = nil
		raises(start, "dictionary file missing: /m/keyboard_neighbours.txt")
		files["/m/charset.txt"] = nil
		raises(start, "dictionary charset missing: /m/charset.txt")
	end)

	helpers.it("refuses a dictionary declaring another language", function()
		local files = Fixture.data_files({})
		files["dictionaries/en.txt"] = Fixture.dictionary("fr", {})
		files["dictionaries/fr.txt"] = Fixture.dictionary("en", {})
		Fixture.with_files(files, function(root)
			for language, declared in pairs({ en = "fr", fr = "en" }) do
				raises(function()
					Dictionary.new({ data_dir = root, languages = { language }, constants = Fixture.constants(),
						read_file = Fixture.read })
				end, "dictionary " .. language .. ".txt declares " .. declared)
			end
		end)
	end)

end

local function constant_cases()
	helpers.it("names each missing or mistyped constant", function()
		local function unread() error("a broken install reads no file") end
		local function refused(change, message)
			local constants = Fixture.constants()
			change(constants)
			raises(function()
				Dictionary.new({ data_dir = "/x", languages = {}, constants = constants, read_file = unread })
			end, message)
		end
		local expected = {
			correction = { "min_word_length", "min_edit_word_length", "min_candidate_zipf10", "edit_margin_zipf10",
				"cost_adjacent_substitution", "cost_transposition", "cost_doubled_letter", "cost_other_edit",
				"cost_unfinished" },
			completion = { "min_prefix_length", "min_extra_letters", "min_zipf10" },
			build = { "completion_bucket_length" },
			personal = { "min_times", "prior_words", "candidates", "days", "most_words", "longest", "quiet_ms",
				"rows_a_turn", "turn_s", "refresh_s" },
		}
		for section, keys in pairs(expected) do
			refused(function(constants) constants[section] = nil end, "dictionary constants: [" .. section .. "] missing")
			refused(function(constants) constants[section] = io.stdout end, "dictionary constants: [" .. section .. "] missing")
			for _, key in ipairs(keys) do
				local message = "dictionary constants: [" .. section .. "] " .. key .. " missing"
				refused(function(constants) constants[section][key] = nil end, message)
				refused(function(constants) constants[section][key] = "3" end, message)
			end
		end
		refused(function(constants) constants.ledger = nil end, "dictionary constants: [ledger] missing")
		refused(function(constants) constants.ledger = io.stdout end, "dictionary constants: [ledger] missing")
		for _, key in ipairs({ "category", "correction_section", "completion_section", "accept_label_key" }) do
			local message = "dictionary constants: [ledger] " .. key .. " missing"
			refused(function(constants) constants.ledger[key] = nil end, message)
			refused(function(constants) constants.ledger[key] = "" end, message)
			refused(function(constants) constants.ledger[key] = 3 end, message)
			refused(function(constants) constants.ledger[key] = {} end, message)
		end
	end)
end

local function shipped_data_cases()
	helpers.it("lists the shipped languages in order", function()
		local read_file, calls = Fixture.memory_reader({ ["/m/dictionaries/sources.json"] =
			'{"sources":[{"language": "pt_br","name":"x"},{"language" :"en"},{"languages":"no","language":"de"}]}' })
		helpers.assert_eq(Fixture.opened_files(function()
			helpers.assert_eq(Dictionary.available_languages("/m", read_file), { "de", "en", "pt_br" })
		end), {}, "every read goes through the given reader")
		helpers.assert_eq(calls, { { n = 1, "/m/dictionaries/sources.json" } })
		raises(function() Dictionary.available_languages("/absent", read_file) end,
			"dictionary sources.json missing under /absent")
	end)

	helpers.it("matches the excluded applications of the asked platform", function()
		local read_file, calls = Fixture.memory_reader({ ["/m/excluded_apps.json"] =
			'{"apps":[{"id":"term","windows":["Term.exe"],"macos":["Terminal"],"linux":["xterm"]}]}' })
		local matchers = {}
		helpers.assert_eq(Fixture.opened_files(function()
			for _, platform in ipairs({ "macos", "linux" }) do
				matchers[platform] = Dictionary.excluded_app_matcher("/m", platform, read_file)
			end
		end), {}, "every read goes through the given reader")
		local receipt = { n = 1, "/m/excluded_apps.json" }
		helpers.assert_eq(calls, { receipt, receipt })
		helpers.assert_eq({ matchers.macos("Terminal"), matchers.macos("xterm") }, { true, false })
		helpers.assert_eq({ matchers.linux("org.xterm"), matchers.linux("Terminal") }, { true, false })
	end)

	helpers.it("refuses a missing or unreadable exclusion list", function()
		Fixture.with_files({}, function(root)
			raises(function() Dictionary.excluded_app_matcher(root, "linux", Fixture.read) end, "dictionary excluded_apps.json missing")
		end)
		Fixture.with_files({ ["excluded_apps.json"] = "{broken" }, function(root)
			raises(function() Dictionary.excluded_app_matcher(root, "linux", Fixture.read) end, "dictionary excluded_apps.json is not JSON")
		end)
	end)
end





-- ==================================
-- ==================================
-- ======= 2/ Language policy =======
-- ==================================
-- ==================================

local function language_policy_cases()
	local WITHOUT = "typed_language_without_dictionary"
	for _, case in ipairs({
		{ "sorts and deduplicates", { "fr", "en", "fr" }, { "fr", "de", "de" }, { "en", "fr" }, { "de", "en", "fr" }, true, nil },
		{ "corrects without a typed language", { "en" }, {}, { "en" }, { "en" }, true, nil },
		{ "stops corrections for a typed language without a dictionary", { "en" }, { "xx", "fr" }, { "en" }, { "en", "fr" },
			false, WITHOUT },
		{ "stops corrections for a selected language without a dictionary", { "xx", "en" }, {}, { "en" }, { "en" }, false, WITHOUT },
		{ "has no language when none is selected", {}, { "fr" }, {}, { "fr" }, false, "no_language" },
		{ "has no language when no selected one has a dictionary", { "xx" }, { "yy" }, {}, {}, false, "no_language" },
	}) do
		helpers.it("language policy: " .. case[1], function()
			helpers.assert_eq(Dictionary.active_languages(case[2], case[3], { "de", "en", "fr" }),
				{ candidates = case[4], guards = case[5], autocorrect = case[6], reason = case[7] })
		end)
	end
end





-- ================================
-- ================================
-- ======= 3/ One edit away =======
-- ================================
-- ================================

local function edit_cost_cases()
	-- Costs: 2 doubled letter, 3 neighbouring key or accent, 5 transposition, 11 other.
	for _, case in ipairs({
		{ "neighbouring keys", { "a", "b" }, { "a", "b", "c" }, {
			a = 3, b = 3, ba = 5,
			aa = 3, bb = 3, cb = 11, ac = 11,
			aab = 2, abb = 2, bab = 11, cab = 11, acb = 11, aba = 11, abc = 11,
		} },
		{ "a neighbour line in one direction and an accent", { "e", "d" }, { "é", "e" }, {
			d = 11, e = 3, de = 5,
			["éd"] = 3, ["eé"] = 3, ee = 3,
			eed = 2, ["éed"] = 11, ["eéd"] = 11, ["edé"] = 11, ede = 11,
		} },
		{ "a doubled letter, never the typed word itself", { "c", "c" }, { "c" }, { c = 2, ccc = 2 } },
		{ "a deletion beside a neighbour on either side", { "c", "a", "b" }, {}, {
			ab = 11, cb = 3, ca = 3, acb = 5, cba = 5,
		} },
		{ "a doubled letter at the start and at the end", { "a", "a", "c", "c" }, {}, {
			acc = 2, aac = 2, acac = 5,
		} },
		{ "equal letters that do not touch are not doubled", { "c", "b", "c" }, {}, {
			bc = 11, cc = 11, cb = 11, bcc = 5, ccb = 5,
		} },
		{ "a single letter", { "c" }, { "t" }, { [""] = 11, t = 11, tc = 11, ct = 11 } },
	}) do
		helpers.it("edit costs: " .. case[1], function()
			local engine, globals = engine_with({}), {}
			for name in pairs(_G) do globals[name] = true end
			helpers.assert_eq(engine:_edits(case[2], case[3]), case[4])
			for name in pairs(_G) do helpers.assert_true(globals[name], "the search leaks a global: " .. tostring(name)) end
		end)
	end
end

return function(shared_helpers)
	helpers = shared_helpers
	local F = require("tests.lua.dictionary.engine_mutation_fixture")(helpers)
	Dictionary = F.Dictionary
	Fixture = F.Fixture
	raises = F.raises
	engine_with = F.engine_with
	construction_cases()
	constant_cases()
	shipped_data_cases()
	language_policy_cases()
	edit_cost_cases()
end
