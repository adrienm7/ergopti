--- _shared/tests/lua/dictionary/learned_mutation_contract.lua

--- ==============================================================================
--- MODULE: Learned Words Boundaries Contract (Shared)
--- DESCRIPTION:
--- The limits of what is learned, offered, forgotten and kept, each on both of
--- its sides: learned.lua, learned_addresses.lua and what learned_host.lua gives
--- them. The stories every language replays are in learned_vectors.json.
--- ==============================================================================

local Learned = require("dictionary.engine.learned")
local Addresses = require("dictionary.engine.learned_addresses")
local Host = require("dictionary.engine.learned_host")

--- The letters these cases use.
local function letters_of()
	local letters = { to_lower = { ["É"] = "é", ["é"] = "é", ["Œ"] = "œ", ["œ"] = "œ" }, to_upper = { ["é"] = "É", ["œ"] = "Œ" },
		base = { ["é"] = "e", ["œ"] = "oe" } }
	for byte = ("a"):byte(), ("z"):byte() do
		local lower, upper = string.char(byte), string.char(byte):upper()
		letters.to_lower[lower], letters.to_lower[upper] = lower, lower
		letters.to_upper[lower], letters.base[lower] = upper, lower
	end
	return letters
end

local LETTERS = letters_of()

local function limits_of(changes)
	local limits = { times = 2, shortest = 1, longest = 40, most_words = 100, most_pairs = 100, most_addresses = 5 }
	for name, value in pairs(changes or {}) do limits[name] = value end
	return limits
end

--- A memory where each { before, word, times, day } was put back.
local function memory_of(entries)
	local memory = Learned.create()
	for _, entry in ipairs(entries) do Learned.restore(memory, LETTERS, entry[1], entry[2], entry[3] or 2, entry[4] or 1) end
	return memory
end

local function starting(memory, typed, most, changes)
	return Learned.starting(memory, limits_of(changes), LETTERS, typed, most or 5)
end

local function following(memory, before, most)
	return Learned.following(memory, limits_of(), LETTERS, before, most or 5)
end





-- ========================
-- ========================
-- ======= 1/ Words =======
-- ========================
-- ========================

local function register_offering(helpers)
	local eq = helpers.assert_eq
	helpers.it("learns a word up to the longest allowed", function()
		local memory, limits = Learned.create(), limits_of({ longest = 5 })
		Learned.learn(memory, limits, LETTERS, "", "abcde", false, 3)
		Learned.learn(memory, limits, LETTERS, "", "abcdef", false, 3)
		eq(memory.words, { abcde = { word = "abcde", fold = "abcde", before = "", times = 1, day = 3 } })
	end)

	helpers.it("offers nothing for one letter typed, even one that folds into two, nor for an unknown start", function()
		local memory = memory_of({ { "", "œuvre" }, { "", "oeillet" } })
		eq(starting(memory, "œ"), {})
		eq(starting(memory, "œu"), { "œuvre" })
		eq(starting(memory, "zz"), {})
	end)

	helpers.it("orders what follows a word, and gives no more than asked", function()
		local memory = memory_of({ { "le", "chat", 2 }, { "le", "chien", 5 }, { "le", "loup", 3 }, { "le", "rare", 1 } })
		eq(following(memory, "le"), { "chien", "loup", "chat" })
		eq(following(memory, "LE", 2), { "chien", "loup" })
		eq(following(memory, "la"), {})
		-- Both ways round, so the order they were kept in cannot be the answer.
		eq(following(memory_of({ { "a", "x", 2 }, { "a", "y", 3 }, { "a", "z", 4 } }), "a"), { "z", "y", "x" })
		eq(following(memory_of({ { "a", "x", 4 }, { "a", "y", 3 }, { "a", "z", 2 } }), "a"), { "x", "y", "z" })
	end)

	helpers.it("shows the words typed often enough only", function()
		local known = Learned.known(memory_of({ { "", "deux", 2 }, { "", "une", 1 }, { "", "trois", 3 } }), limits_of())
		eq({ #known, known[1].word, known[2].word }, { 2, "trois", "deux" })
	end)

	helpers.it("never lowers the count of a word the user keeps", function()
		local memory = memory_of({ { "", "chat", 7 } })
		Learned.keep(memory, limits_of(), LETTERS, "chat", 9)
		Learned.keep(memory, limits_of(), LETTERS, "chien", 9)
		eq({ memory.words.chat.times, memory.words.chat.day, memory.words.chien.times }, { 7, 9, 2 })
	end)
end

local function register_forgetting(helpers)
	local eq = helpers.assert_eq
	helpers.it("forgets the word asked and no other that starts like it", function()
		local memory = memory_of({ { "", "chat", 5 }, { "", "chien", 4 }, { "", "chose", 3 } })
		Learned.forget(memory, LETTERS, "chien")
		eq(starting(memory, "ch"), { "chat", "chose" })
	end)

	helpers.it("forgets the pairs of a word on both sides, and leaves the others", function()
		local memory = memory_of({ { "le", "chat" }, { "le", "chien" }, { "chat", "noir" }, { "un", "loup" } })
		Learned.forget(memory, LETTERS, "Chat")
		eq({ following(memory, "le"), following(memory, "chat"), following(memory, "un") }, { { "chien" }, {}, { "loup" } })
		eq(memory.pair_count, 2)
		Learned.forget(memory, LETTERS, "loup")
		local befores = {}
		for before in pairs(memory.pairs) do befores[#befores + 1] = before end
		eq(befores, { "le" }, "nothing is left of the words before a forgotten one")
	end)

	helpers.it("trims pairs only past the most that is kept", function()
		local entries = {}
		for index = 1, 11 do entries[index] = { "le", "mot" .. string.char(96 + index), index + 1 } end
		local limits = limits_of({ most_pairs = 10 })
		local over = memory_of(entries)
		Learned.trim(over, limits)
		eq({ over.pair_count, over.pairs.le.motb, over.pairs.le.motc.times }, { 9, nil, 4 })
		table.remove(entries)
		local full = memory_of(entries)
		Learned.trim(full, limits)
		eq(full.pair_count, 10, "a full list is not too long")
	end)
end

local function register_keeping(helpers)
	local eq = helpers.assert_eq
	helpers.it("puts back the day of each entry", function()
		local text = "learned words 1\nword 3 12 chat\npair 2 9 noir chat\naddress a@b.fr"
		eq(Learned.save(assert(Learned.load(LETTERS, text))), text)
	end)

	helpers.it("reads an entry of the first day, and refuses a damaged line", function()
		local function load(line) return Learned.load(LETTERS, "learned words 1\n" .. line) end
		eq(load("word 1 0 chat").words.chat.day, 0)
		for _, line in ipairs({ "word 0 1 chat", "word 1 x chat", "address a@b.fr c@d.fr", "address", "word chat",
			"word 1 1 chat noir", "pair 1 1 noir", "other 1 1 chat" }) do
			eq(load(line), nil, line)
		end
	end)
end





-- ============================
-- ============================
-- ======= 2/ Addresses =======
-- ============================
-- ============================

local function register_addresses(helpers)
	local eq = helpers.assert_eq
	local function offered(addresses, typed, most) return Addresses.starting(addresses, LETTERS, typed, { "gmail.com" }, most or 5) end

	helpers.it("knows a whole address", function()
		for text, whole in pairs({ ["a@b.fr"] = true, ["a@@b.fr"] = false, ["a@b@c.fr"] = false, ["@b.fr"] = false }) do
			eq(Addresses.is_address(text), whole, text)
		end
	end)

	helpers.it("learns whole addresses only and forgets the first one too", function()
		local addresses = {}
		for _, address in ipairs({ "a@b.fr", "c@d.fr", "nobody" }) do Addresses.learn(addresses, 5, address) end
		eq(addresses, { "c@d.fr", "a@b.fr" })
		Addresses.forget(addresses, "c@d.fr")
		eq(addresses, { "a@b.fr" })
	end)

	helpers.it("offers no more known addresses than asked", function()
		local addresses = { "ana@b.fr", "anb@b.fr", "anc@b.fr" }
		eq({ offered(addresses, "an", 2), offered(addresses, "an", 3) }, { { "ana@b.fr", "anb@b.fr" }, addresses })
	end)

	helpers.it("ends an address from its first letter before the at sign on", function()
		eq({ offered({}, "a@"), offered({}, "a@g"), offered({}, "@g"), offered({}, "a") }, { { "a@gmail.com" }, { "a@gmail.com" }, {}, {} })
	end)
end





-- ===========================
-- ===========================
-- ======= 3/ The host =======
-- ===========================
-- ===========================

local function register_host(helpers)
	local eq = helpers.assert_eq
	helpers.it("folds a straight apostrophe as a curly one", function()
		eq({ Host.fold(LETTERS, "J'ÉTAIS"), Host.fold(LETTERS, "j’étais") }, { "j’etais", "j’etais" })
	end)

	helpers.it("finds a text as it is written, from the first character on", function()
		eq({ Host.find("été", "é"), Host.find("éb.c", "."), Host.find("abc", "."), Host.find("ab", "x") }, { 1, 3, 0, 0 })
		eq({ Host.has_any("1a", "1"), Host.has_any("ab", "."), Host.has_any("a.", ",.") }, { true, false, true })
	end)

	helpers.it("reads a number of one to nine digits and nothing else", function()
		for text, number in pairs({ ["0"] = 0, ["123456789"] = 123456789, ["1234567890"] = -1, ["0x1F"] = -1, ["1e3"] = -1,
			[""] = -1, [" 5"] = -1, x = -1 }) do
			eq(Host.to_number(text), number, text)
		end
	end)

	helpers.it("refuses a place a list does not have", function()
		eq(tostring(helpers.assert_throws(function() Host.item({ "a" }, 2) end)):match("learned words.*$"),
			"learned words: no such place in a list")
	end)

	helpers.it("sorts by count, then day, then word, then the word before", function()
		local function entry(before, word, times, day) return { before = before, word = word, times = times, day = day } end
		local sorted = { entry("un", "b", 1, 1), entry("un", "a", 1, 1), entry("le", "a", 1, 1), entry("z", "z", 1, 2), entry("z", "y", 2, 1) }
		local shuffled = { sorted[3], sorted[1], sorted[5], sorted[2], sorted[4] }
		for _, entries in ipairs({ sorted, shuffled }) do
			Host.sort(entries)
			local out = {}
			for i, item in ipairs(entries) do out[i] = item.before .. " " .. item.word end
			eq(out, { "z y", "z z", "le a", "un a", "un b" })
		end
	end)
end

--- Registers the cases in a driver suite.
--- @param helpers table Driver test API.
return function(helpers)
	helpers.describe("learned words (boundaries)", function()
		register_offering(helpers)
		register_forgetting(helpers)
		register_keeping(helpers)
	end)
	helpers.describe("learned addresses (boundaries)", function() register_addresses(helpers) end)
	helpers.describe("learned words host (boundaries)", function() register_host(helpers) end)
end
