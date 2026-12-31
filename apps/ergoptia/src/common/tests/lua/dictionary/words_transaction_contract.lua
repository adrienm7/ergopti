--- common/tests/lua/dictionary/words_transaction_contract.lua

--- ==============================================================================
--- MODULE: Words In Context, From The Download To The Answer (Shared Contract)
--- DESCRIPTION:
--- What a user of macOS or Linux gets of the word engine shared with the phones,
--- its real modules over a language of a few words: a download that fails says
--- why and leaves the next one free to start, the words that come answer, and
--- the memory of what was typed forgets what it is told to.
---
--- FEATURES & RATIONALE:
--- 1. The language is written here in the format of the published files, so the
---    reader, the engine and the suggestions are those that ship.
--- 2. The gzip files are written by hand: repeating one letter needs no
---    compressor, and is long enough to be unpacked in several slices.
--- ==============================================================================

local Recorder = require("tests.lua.dictionary.recorder")
local Packed = require("dictionary.engine.words.packed")

local WORD_FILES = "dictionary.engine.word_files"
local WORD_OWNER = "dictionary.engine.word_owner"
local LOGGER = "core.logger.engine.shim"

local DIR = "/data/dictionary/words"

--- The bytes a hexadecimal text writes.
local function bytes(hex)
	return (hex:gsub("%x%x", function(pair) return string.char(tonumber(pair, 16)) end))
end

--- A gzip file holding « a » written a number of times, in one block of fixed codes.
local function letters_packed(count)
	local size = string.char(count % 256, math.floor(count / 256), 0, 0)
	return bytes("1f8b0800000000000003") .. bytes("4b") .. bytes("4c"):rep(count - 1) .. bytes("0400")
		.. bytes("00000000") .. size
end

--- One published file of a language, as a release lists it.
local function offer(code)
	return { code = code, url = "https://example.org/" .. code .. ".gz", bytes = 10, sha256 = "digest of " .. code,
		name = "words-" .. code .. "-abababababababab.txt" }
end

--- The downloads of two languages over recorded effects; `change` replaces some of them.
local function downloads(change)
	local logger, lines = Recorder.logger()
	local state = { lines = lines, fetched = {}, written = {}, placed = {}, arrived = {}, later = {} }
	local deps = {
		dir = DIR, offers = { offer("fr"), offer("en") }, kind = Packed.WORDS,
		list = function() return state.placed end,
		ensure_dir = function() return true end,
		fetch = function(url, _, _, done) state.fetched[#state.fetched + 1] = url; state.answer = done end,
		size = function() return 10 end,
		sha256 = function(path, done) done("digest of " .. path:match("words%-(%l%l)")) end,
		read = function() return letters_packed(4) end,
		write = function(_, text) state.written[#state.written + 1] = text; return true end,
		defer = function(fn) state.later[#state.later + 1] = fn end,
		later = function() end,
		rename = function(_, to) state.placed[#state.placed + 1] = to:match("[^/]+$"); return true end,
		delete = function() return true end,
		arrived = function(code) state.arrived[#state.arrived + 1] = code end,
	}
	for name, value in pairs(change or {}) do deps[name] = value end
	local Files = Recorder.with_modules({ [WORD_FILES] = false, [LOGGER] = logger }, function()
		return require(WORD_FILES)
	end)
	state.files = Files.new(deps)
	return state
end

--- A language of two words, « je » and « suis », the second one following the first.
local function small_language()
	local dictionary = "#\n@format 1\n@language fr\n@frequent\n80\tje suis\n@lexicon\n@accents\n@completions\n"
	local context = "#\n@format 3\n@language fr\n@words\n90:je\n80:suis\n@pairs\n@triples\n@classes\n0303\n@grammar\n"
		.. ("00"):rep(64) .. "\n@nouns\n@end\n"
	return #dictionary .. "\n" .. dictionary .. context
end

local function shared_text(name)
	local file = assert(io.open(require("core.fs.engine.paths").shared("dictionary/data") .. "/" .. name, "rb"))
	local text = file:read("*a")
	file:close()
	return text
end

--- The words owner over a controlled folder: `world.stored` says whether the words of French are there.
local function owner_world()
	local world = { stored = false, later = {} }
	local Owner = Recorder.with_modules({ [WORD_OWNER] = false }, function() return require(WORD_OWNER) end)
	local data = { ["charset.txt"] = shared_text("charset.txt"), ["context.toml"] = shared_text("context.toml"),
		["word_keyboards.json"] = "keyboards", ["coarse_words.json"] = "coarse", ["word_downloads.json"] = "downloads",
		["words-fr.txt"] = small_language() }
	Owner.init({
		shared_dir = "/shared",
		read = function(path) return data[path:match("[^/]+$")] end,
		decode_json = function() return { layouts = {}, board = {}, languages = {} } end,
		defer = function(fn) world.later[#world.later + 1] = fn end,
		now_ms = function() return 0 end,
		keyboard = function() return nil end,
		key_text = function() return nil end,
		changed = function() end,
		statistics = function() return { follow = function() end, check = function() end, touched = function() end } end,
		locales = function() return {} end,
		-- The words of fr once stored; no next-word model.
		files = function(arrived, kind)
			if kind ~= Packed.WORDS then
				return { stored = function() return nil end, sync = function() end, stop = function() end }
			end
			world.arrived = arrived
			return { stored = function(_, code) return world.stored and code == "fr" and "/words/words-fr.txt" or nil end,
				expects = function(_, code) return code == "fr" end, sync = function() end, stop = function() end,
				failed = function() return false end, follow_failures = function() end }
		end,
	})
	--- Runs the loop turns waiting, those they ask for included.
	function world.settle()
		while #world.later > 0 do table.remove(world.later, 1)() end
	end
	world.owner = Owner
	return world
end

--- @param helpers table The driver's test helpers.
return function(helpers)
	helpers.describe("the words of a language that cannot be brought", function()
		for why, change in pairs({
			["the file downloaded cannot be read"] = { read = function() return nil end },
			["inflate: not a gzip file"] = { read = function() return "a page of a proxy" end },
			["the words cannot be written"] = { write = function() return false end },
			["no network"] = { refused = "no network" },
		}) do
			helpers.it("says why, then brings the next language: " .. why, function()
				local state = downloads(change)
				state.files:sync({ "fr", "en" })
				helpers.assert_eq(state.fetched, { "https://example.org/fr.gz" })
				state.answer(change.refused == nil, change.refused)
				helpers.assert_eq(state.arrived, {})
				helpers.assert_eq(state.lines[2],
					"error dictionary.word_files The words of fr were not downloaded: " .. why .. ".")
				helpers.assert_eq(state.fetched, { "https://example.org/fr.gz", "https://example.org/en.gz" })
			end)
		end

		helpers.it("unpacks a long file over several loop turns, then puts it in place", function()
			local state = downloads({ read = function() return letters_packed(5000) end })
			state.files:sync({ "fr" })
			state.answer(true)
			helpers.assert_eq(state.arrived, {}, "typing goes on between two slices")
			helpers.assert_eq(#state.later, 1)
			state.later[1]()
			helpers.assert_eq(state.written, { ("a"):rep(5000) })
			helpers.assert_eq(state.arrived, { "fr" })
		end)

		helpers.it("refuses a file that is no gzip file by its first bytes", function()
			local ok, why = pcall(require("dictionary.engine.words.data.inflate").gunzip, "a page of a proxy", 100)
			helpers.assert_eq({ ok, why }, { false, "inflate: not a gzip file" })
		end)
	end)

	helpers.describe("the words of a language once they are on this computer", function()
		helpers.it("answer from the download on, the next word after a space first", function()
			local world = owner_world()
			world.owner.set_languages({ "fr" }, {})
			world.settle()
			helpers.assert_eq(world.owner.is_ready(), false, "nothing is there yet")
			world.stored = true
			world.arrived("fr")
			world.settle()
			helpers.assert_eq(world.owner.is_ready(), true)
			helpers.assert_eq(world.owner.best_ending("", "suis ", "eager"), "je", "the most frequent word comes next")
			helpers.assert_eq(world.owner.best_ending("su", "je su", "eager"), "suis")
		end)
	end)

	helpers.describe("what the user's typing taught", function()
		helpers.it("forgets one word when asked for one, and every word when asked for none", function()
			local service = require("dictionary.engine.words.service").new({ charset = shared_text("charset.txt"),
				rules = shared_text("context.toml"), keys = {}, saved = "3\t1\tzorblax\n3\t2\tquibble\n" })
			service:forget("zorblax")
			helpers.assert_eq(service.user:list(), { "quibble" })
			service:forget()
			helpers.assert_eq(service.user:list(), {})
		end)

		helpers.it("forgets the word least used once its memory is full", function()
			local letters = require("dictionary.engine.words.data.letters").new(shared_text("charset.txt"))
			local limits = { ["learning.min_times"] = 1, ["learning.max_entries"] = 2, ["learning.max_word_length"] = 20 }
			local memory = require("dictionary.engine.words.user_words").new(letters,
				{ number = function(_, key) return limits[key] end })
			memory:load("5\t1\toften\n1\t2\trarely\n4\t3\tusual\n")
			helpers.assert_eq(memory:list(), { "often", "usual" })
		end)
	end)
end
