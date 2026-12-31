--- common/tests/lua/dictionary/word_files_mutation_contract.lua

--- ==============================================================================
--- MODULE: Word Files Contract (Shared)
--- DESCRIPTION:
--- The downloads of the words of each language (dictionary/engine/word_files.lua),
--- over recorded effects: one at a time and never twice, what stops one and what
--- the log says of it; then the names, the offers and the content of the files
--- (dictionary/engine/words/packed.lua).
--- ==============================================================================

local Recorder = require("tests.lua.dictionary.recorder")

local FILES = "dictionary.engine.word_files"
local INFLATE = "dictionary.engine.words.data.inflate"
local DIR = "/words"
local EFFECTS = { "list", "ensure_dir", "fetch", "size", "sha256", "read", "write", "defer", "later", "rename", "delete",
	"arrived" }

local function offer_of(code, kind)
	return { code = code, url = "https://example.org/" .. code, bytes = 10, sha256 = code .. " digest",
		name = kind == "MODELS" and "next-word-" .. code .. "-bb.bin" or "words-" .. code .. "-bb.txt" }
end

--- The files of `codes` over recorded effects; `settle` ends the download that runs.
--- @param kind string|nil WORDS by default, or MODELS: a kind of packed.lua.
local function files_over(codes, names, kind)
	local logger, lines = Recorder.logger()
	local world = { lines = lines, names = names or {}, fetched = {}, deleted = {}, written = {}, renamed = {}, arrived = {},
		deferred = {}, unpacked = "words", made = true, size = 10, packed = "packed", write_answer = true, delete_answer = true,
		rename_answer = { true } }
	local module = Recorder.with_modules({
		[FILES] = false, ["core.logger.engine.shim"] = logger,
		[INFLATE] = { gunzip = function(packed, most, step)
			world.gunzip = { packed, most }
			if world.sliced then step() end
			if world.damaged then error("not a gzip file", 0) end
			return world.unpacked
		end },
	}, function() return require(FILES) end)
	local offers = {}
	for i, code in ipairs(codes) do offers[i] = offer_of(code, kind) end
	world.deps = {
		dir = DIR, offers = offers, kind = require("dictionary.engine.words.packed")[kind or "WORDS"],
		list = function() return world.names end,
		ensure_dir = function() return world.made end,
		fetch = function(url, path, bytes, done) world.fetched[#world.fetched + 1] = { url, path, bytes }; world.settle = done end,
		size = function() return world.size end,
		sha256 = function(path, done)
			if world.digest then done(world.digest[1], world.digest[2]) else done(path:match("%-(%l%l)%-bb") .. " digest") end
		end,
		read = function() return world.packed end,
		write = function(path, text) world.written[#world.written + 1] = { path, text }; return world.write_answer end,
		defer = function(fn) world.deferred[#world.deferred + 1] = fn end,
		later = function() end,
		rename = function(from, to)
			world.renamed[#world.renamed + 1] = { from, to }
			if world.rename_answer[1] then world.names[#world.names + 1] = to:match("[^/]+$") end
			return world.rename_answer[1], world.rename_answer[2]
		end,
		delete = function(path) world.deleted[#world.deleted + 1] = path; return world.delete_answer end,
		arrived = function(code) world.arrived[#world.arrived + 1] = code end,
	}
	world.module = module
	world.files = module.new(world.deps)
	return world.files, world
end





-- ============================
-- ============================
-- ======= 1/ Downloads =======
-- ============================
-- ============================

local function register_construction(helpers)
	local eq = helpers.assert_eq
	helpers.it("needs every effect, an absolute folder and the offers", function()
		local _, world = files_over({})
		local function refused(change)
			local deps = {}
			for name, value in pairs(world.deps) do deps[name] = value end
			change(deps)
			return Recorder.refusal_at_caller(function() world.module.new(deps) end)
		end
		for _, name in ipairs(EFFECTS) do
			eq(refused(function(deps) deps[name] = nil end), "word files: the " .. name .. " dependency")
		end
		for _, dir in ipairs({ "words", 3 }) do
			eq(refused(function(deps) deps.dir = dir end), "word files: an absolute folder")
		end
		eq(refused(function(deps) deps.offers = nil end), "word files: the offers of this version")
		for _, kind in ipairs({ false, { packed = true } }) do
			eq(refused(function(deps) deps.kind = kind or nil end), "word files: a kind of packed.lua")
		end
	end)

	helpers.it("finds the words of a language: those offered, else the first by name", function()
		local names = { "note.txt", "words-fr-cc.txt", "words-fr-bb.txt", "words-fr-aa.txt", "words-de-ee.txt", "words-de-dd.txt",
			"words-it-ff.txt" }
		local files = files_over({ "fr" }, names)
		eq({ files:stored("fr"), files:stored("de"), files:stored("it"), files:stored("es") },
			{ "/words/words-fr-bb.txt", "/words/words-de-dd.txt", "/words/words-it-ff.txt" })
		eq(files:names_of("fr"), { "words-fr-aa.txt", "words-fr-bb.txt", "words-fr-cc.txt" })
	end)
end

local function register_queue(helpers)
	local eq = helpers.assert_eq
	helpers.it("downloads one language after the other, each once", function()
		local files, world = files_over({ "fr", "en" })
		files:sync({ "fr", "en", "xx" })
		files:sync({ "fr", "en" })
		eq(world.fetched, { { "https://example.org/fr", "/words/words-fr-bb.txt.part.gz", 10 } })
		eq(world.lines, { "start dictionary.word_files Downloading the words of fr (10 bytes)…" })
		Recorder.take(world.lines)
		world.settle(true)
		eq(world.gunzip, { "packed", 16 * 1024 * 1024 })
		eq({ world.written, world.renamed }, { { { "/words/words-fr-bb.txt.part", "words" } },
			{ { "/words/words-fr-bb.txt.part", "/words/words-fr-bb.txt" } } })
		eq(world.lines, { "success dictionary.word_files Words of fr in place (10 bytes downloaded).",
			"start dictionary.word_files Downloading the words of en (10 bytes)…" })
		eq(#world.fetched, 2)
		world.settle(true)
		eq({ world.arrived, #world.fetched }, { { "fr", "en" }, 2 })
		files:sync({ "fr", "en" })
		eq(#world.fetched, 2, "words in place are not downloaded again")
	end)

	helpers.it("keeps a next-word model as it comes, under its own names, once checked", function()
		local files, world = files_over({ "fr" }, { "words-fr-aa.txt", "next-word-fr-aa.bin" }, "MODELS")
		eq(files:names_of("fr"), { "next-word-fr-aa.bin" }, "the words are another kind")
		files:sync({ "fr" })
		eq(world.fetched, { { "https://example.org/fr", "/words/next-word-fr-bb.bin.part", 10 } })
		eq(world.lines, { "start dictionary.word_files Downloading the next-word model of fr (10 bytes)…" })
		Recorder.take(world.lines)
		world.settle(true)
		eq({ world.gunzip, world.written }, { nil, {} }, "nothing to unpack")
		eq(world.renamed, { { "/words/next-word-fr-bb.bin.part", "/words/next-word-fr-bb.bin" } })
		eq(world.deleted, { "/words/next-word-fr-bb.bin.part.gz", "/words/next-word-fr-bb.bin.part",
			"/words/next-word-fr-aa.bin" }, "the earlier model leaves, the words stay")
		eq({ world.arrived, world.lines }, { { "fr" },
			{ "success dictionary.word_files The next-word model of fr in place (10 bytes downloaded)." } })
	end)

	helpers.it("says a next-word model was not downloaded", function()
		local files, world = files_over({ "fr" }, {}, "MODELS")
		world.size = 9
		files:sync({ "fr" })
		Recorder.take(world.lines)
		world.settle(true)
		eq(world.lines, { "error dictionary.word_files The next-word model of fr was not downloaded: "
			.. "the file is not 10 bytes." })
	end)

	helpers.it("keeps the earlier words of a language written until the new ones are in place", function()
		local files, world = files_over({ "fr" }, { "words-fr-aa.txt" })
		files:sync({ "fr" })
		eq({ world.deleted, #world.fetched }, { {}, 1 })
		world.settle(true)
		eq(world.deleted, { "/words/words-fr-bb.txt.part.gz", "/words/words-fr-bb.txt.part", "/words/words-fr-aa.txt" })
	end)

	helpers.it("unpacks over several turns when the file is large", function()
		local files, world = files_over({ "fr" })
		world.sliced = true
		files:sync({ "fr" })
		world.settle(true)
		eq({ world.written, #world.deferred }, { {}, 1 })
		world.deferred[1]()
		eq({ world.written[1][2], world.arrived }, { "words", { "fr" } })
	end)

	helpers.it("says which earlier words it could not delete", function()
		local files, world = files_over({ "fr" }, { "words-fr-bb.txt", "words-fr-aa.txt" })
		files:sync({})
		eq({ world.deleted, world.lines }, { { "/words/words-fr-aa.txt", "/words/words-fr-bb.txt" }, {} })
		world.delete_answer = false
		files:clear("fr", "words-fr-bb.txt")
		eq(world.lines, { "error dictionary.word_files The earlier words words-fr-aa.txt could not be deleted." })
	end)
end

local function register_failures(helpers)
	local eq = helpers.assert_eq
	helpers.it("says why words did not come, leaves nothing of them and tries the next language", function()
		for _, case in ipairs({
			{ function(world) world.settle(false, "HTTP 404") end, "HTTP 404" },
			{ function(world) world.size = 9; world.settle(true) end, "the file is not 10 bytes" },
			{ function(world) world.digest = { "other" }; world.settle(true) end, "its SHA-256 differs: other" },
			{ function(world) world.digest = { nil, "no digest" }; world.settle(true) end, "its SHA-256 differs: no digest" },
			{ function(world) world.packed = nil; world.settle(true) end, "the file downloaded cannot be read" },
			{ function(world) world.damaged = true; world.settle(true) end, "not a gzip file" },
			{ function(world) world.write_answer = false; world.settle(true) end, "the words cannot be written" },
			{ function(world) world.rename_answer = { false, "a file is there" }; world.settle(true) end, "a file is there" },
		}) do
			local files, world = files_over({ "fr", "en" })
			files:sync({ "fr", "en" })
			Recorder.take(world.lines)
			case[1](world)
			eq(world.lines, { "error dictionary.word_files The words of fr were not downloaded: " .. case[2] .. ".",
				"start dictionary.word_files Downloading the words of en (10 bytes)…" })
			eq({ world.arrived, world.names }, { {}, {} }, case[2])
			eq(world.deleted, { "/words/words-fr-bb.txt.part.gz", "/words/words-fr-bb.txt.part" }, case[2])
			eq(world.fetched[2][1], "https://example.org/en")
		end
	end)

	helpers.it("downloads nothing into a folder it cannot make", function()
		local files, world = files_over({ "fr" })
		world.made = false
		files:sync({ "fr" })
		eq({ world.fetched, world.lines }, { {},
			{ "error dictionary.word_files The words of fr were not downloaded: the folder /words cannot be made." } })
	end)
end





-- ========================
-- ========================
-- ======= 2/ Files =======
-- ========================
-- ========================

local DIGEST = "ABCDEF0123456789" .. string.rep("0", 48)

local function register_packed(helpers)
	local eq = helpers.assert_eq
	local Packed = require("dictionary.engine.words.packed")
	local Written = require("dictionary.engine.written")

	--- Asserts the end of the error a call raises: a position may come before it.
	local function refuses(message, call, label)
		local failure = tostring(helpers.assert_throws(call, label))
		eq(failure:sub(-#message), message, label)
	end

	helpers.it("names a file after its language and digest, and reads the name back", function()
		eq(Packed.file_name("fr", DIGEST), "words-fr-abcdef0123456789.txt")
		eq(Packed.file_name("fr", DIGEST:sub(1, 16)), "words-fr-abcdef0123456789.txt")
		eq(Written.is_words_file("words-fr-abcdef0123456789.txt", "fr", Packed.UNPACKED), true)
		for _, name in ipairs({ "words-fra-ab.txt", "words-fr-ab.txt.part", "my words-fr-ab.txt", "words-fr-xyz.txt" }) do
			eq(Written.is_words_file(name, "fr", Packed.UNPACKED), false, name)
		end
		for _, code in ipairs({ "f", "fra", "FR", "f1" }) do
			refuses("packed words: a language code is two letters", function() Packed.file_name(code, DIGEST) end, code)
		end
		for _, digest in ipairs({ DIGEST:sub(1, 15), DIGEST .. "g", "g" .. DIGEST, "" }) do
			refuses("packed words: a digest in hexadecimal", function() Packed.file_name("fr", digest) end, digest)
		end
	end)

	helpers.it("offers the files of a release version, in the order listed", function()
		local listed = { release_download = "https://example.org/{tag}/{asset}#{tag}", languages = {
			{ code = "fr", asset = "fr.gz", bytes = 1, sha256 = DIGEST }, { code = "en", asset = "en.gz", bytes = 2, sha256 = DIGEST } } }
		for _, version in ipairs({ "1.2.3", "v1.2.3" }) do
			local offers = Packed.offers(listed, version)
			eq(#offers, 2)
			eq(offers[1], { code = "fr", url = "https://example.org/v1.2.3/fr.gz#v1.2.3", bytes = 1, sha256 = DIGEST:lower(),
				name = "words-fr-abcdef0123456789.txt" })
			eq({ offers[2].code, offers[2].url, offers[2].bytes }, { "en", "https://example.org/v1.2.3/en.gz#v1.2.3", 2 })
		end
		eq(Packed.offers(listed, "1.2.3-beta.4")[1].url, "https://example.org/v1.2.3-beta.4/fr.gz#v1.2.3-beta.4")
		eq(Packed.offers(listed, nil), {})
		for _, version in ipairs({ "latest", "1.2", "x1.2.3", "1.2.3 4", 3 }) do
			refuses("packed words: a release version", function() Packed.offers(listed, version) end, tostring(version))
		end
	end)

	helpers.it("refuses a list it cannot trust", function()
		for _, listed in ipairs({ "list", {}, { languages = "fr" } }) do
			refuses("packed words: the list of the downloads", function() Packed.offers(listed, nil) end)
		end
		local function offers(entry)
			return function() Packed.offers({ release_download = "", languages = { entry } }, "1.2.3") end
		end
		for _, bytes in ipairs({ 0, "10" }) do
			refuses("packed words: the size of fr", offers({ code = "fr", asset = "a", bytes = bytes, sha256 = DIGEST }))
		end
		for _, digest in ipairs({ DIGEST:sub(2), 3 }) do
			refuses("packed words: the digest of fr", offers({ code = "fr", asset = "a", bytes = 1, sha256 = digest }))
		end
	end)

	helpers.it("parts the dictionary from the words in context", function()
		eq(Packed.UNPACKED_MOST, 16777216)
		eq({ Packed.parts("3\nfr\nmots") }, { "fr\n", "mots" })
		eq({ Packed.parts("3\nfr\n") }, { "fr\n", "" })
		eq({ Packed.parts("0\n") }, { "", "" })
		for text, why in pairs({ ["4\nfr\n"] = "cut short", ["3"] = "no length", ["\nfr"] = "no length", ["3a\nfr\n"] = "no length",
			["a3\nfr\n"] = "no length" }) do
			eq({ n = select("#", Packed.parts(text)), Packed.parts(text) }, { n = 2, nil, why }, text)
		end
		local most = Packed.UNPACKED_MOST
		Packed.UNPACKED_MOST = 5
		local whole, large = { Packed.parts("3\nfr\n") }, { Packed.parts("3\nfr\nm") }
		Packed.UNPACKED_MOST = most
		eq({ whole, large }, { { "fr\n", "" }, { nil, "too large" } })
	end)
end

local function register_models(helpers)
	local eq = helpers.assert_eq
	local Packed = require("dictionary.engine.words.packed")

	helpers.it("offers the next-word models of the languages that have one, and none for the others", function()
		local listed = { release_download = "https://example.org/{tag}/{asset}", languages = {
			{ code = "en", asset = "en.gz", bytes = 2, sha256 = DIGEST },
			{ code = "fr", asset = "fr.gz", bytes = 1, sha256 = DIGEST,
				next_word = { asset = "fr.bin", bytes = 3, sha256 = DIGEST } } } }
		local offers = Packed.MODELS.offers(listed, "1.2.3")
		eq(#offers, 1, "English has no model: its words are no model")
		eq(offers[1], { code = "fr", url = "https://example.org/v1.2.3/fr.bin", bytes = 3, sha256 = DIGEST:lower(),
			name = "next-word-fr-abcdef0123456789.bin" })
	end)
end

--- Registers the cases in a driver suite.
--- @param helpers table Driver test API.
return function(helpers)
	helpers.describe("word files: downloads", function()
		register_construction(helpers)
		register_queue(helpers)
		register_failures(helpers)
	end)
	helpers.describe("word files: names, offers and content", function()
		register_packed(helpers)
		register_models(helpers)
	end)
end
