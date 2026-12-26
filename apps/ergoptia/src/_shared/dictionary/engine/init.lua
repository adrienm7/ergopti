--- _shared/dictionary/engine/init.lua

--- ==============================================================================
--- MODULE: Dictionary Layer (Shared)
--- DESCRIPTION:
--- The offline, deterministic autocorrection and word completion of
--- {ergoptia.docs}/design/dictionary-autocorrect.md, used by the macOS and Linux drivers.
--- The Windows port is windows/dictionary/engine/dictionary.ahk; both are held
--- to _shared/tests/corpus/dictionary/dictionary_vectors.json.
---
--- FEATURES & RATIONALE:
--- 1. Lowest priority: the drivers ask this layer only when no hotstring fired
---    and no hotstring preview is showing, so a catalogue entry always wins.
--- 2. A word that exists is never touched: the typed word is looked up in the
---    dictionary of every language the user types in the window in front
---    (the layer's languages plus « Je tape aussi en »). When one of those
---    languages has no dictionary, a real word of it cannot be recognised, so
---    autocorrection stays off in that window (completion does not change
---    text, it stays on).
--- 3. Accent restoration first (`tres` → `très`), decided by the build:
---    only keys whose best accented form is clearly the most frequent.
--- 4. Then one edit (Damerau: deletion, insertion, substitution,
---    transposition), ranked by frequency minus an edit cost that is lower for
---    keys touching each other on Ergopti and for doubled letters; the best
---    candidate must beat the second by a margin or nothing happens.
--- 5. Completion: the most frequent word starting with the typed prefix,
---    accents folded, unless the prefix is itself a more frequent word.
--- 6. The user's own words, when the driver gives them: what the user types
---    often outweighs what everyone does, a little at first, then more.
--- ==============================================================================

local Charset = require("dictionary.engine.charset")
local Store = require("dictionary.engine.store")
local Learned = require("dictionary.engine.learned")
local Ledger = require("dictionary.engine.learned_ledger")

local M = {}
local Engine = {}
Engine.__index = Engine




-- ============================================
-- ============================================
-- ======= 1/ Construction ====================
-- ============================================
-- ============================================

local function join(...)
	return table.concat({ ... }, "/")
end

--- Reads the shared constants. The tables must come from constants.toml;
--- a missing key is a broken install, so it fails here rather than later.
--- @param constants table Parsed constants.toml.
--- @return table
local function checked_constants(constants)
	local required = {
		correction = { "min_word_length", "min_edit_word_length", "min_candidate_zipf10", "edit_margin_zipf10",
			"cost_adjacent_substitution", "cost_transposition", "cost_doubled_letter", "cost_other_edit",
			"cost_unfinished" },
		completion = { "min_prefix_length", "min_extra_letters", "min_zipf10" },
		build = { "completion_bucket_length" },
		personal = { "min_times", "prior_words", "candidates", "days", "most_words", "longest",
			"quiet_ms", "rows_a_turn", "turn_s", "refresh_s" },
	}
	assert(type(constants.ledger) == "table", "dictionary constants: [ledger] missing")
	for _, key in ipairs({ "category", "correction_section", "completion_section", "accept_label_key" }) do
		assert(type(constants.ledger[key]) == "string" and constants.ledger[key] ~= "",
			"dictionary constants: [ledger] " .. key .. " missing")
	end
	for section, keys in pairs(required) do
		assert(type(constants[section]) == "table", "dictionary constants: [" .. section .. "] missing")
		for _, key in ipairs(keys) do
			assert(type(constants[section][key]) == "number",
				"dictionary constants: [" .. section .. "] " .. key .. " missing")
		end
	end
	return constants
end

--- Creates an engine over the dictionaries of `languages`.
--- @param opts table { data_dir = "<_shared>/dictionary/data", languages = {...}, constants = table,
---   read_file = function(path): string|nil, the driver's file reader }
--- @return table
function M.new(opts)
	assert(type(opts) == "table" and type(opts.data_dir) == "string", "dictionary.new needs data_dir")
	assert(type(opts.languages) == "table", "dictionary.new needs languages")
	assert(type(opts.read_file) == "function", "dictionary.new needs read_file")
	local self = setmetatable({}, Engine)
	self.constants = checked_constants(opts.constants)
	self.charset = Charset.load(join(opts.data_dir, "charset.txt"), opts.read_file)
	self.neighbours = Store.load_neighbours(join(opts.data_dir, "keyboard_neighbours.txt"), Charset, opts.read_file)
	self.dicts = {}
	for _, language in ipairs(opts.languages) do
		local dict = Store.load(join(opts.data_dir, "dictionaries", language .. ".txt"), opts.read_file)
		assert(dict.language == language, "dictionary " .. language .. ".txt declares " .. tostring(dict.language))
		dict.alphabet_chars = Charset.chars(dict.alphabet)
		self.dicts[language] = dict
	end
	return self
end

--- The languages whose dictionary file ships.
--- @param data_dir string
--- @param read_file function read_file(path): string|nil, the driver's file reader.
--- @return table Sorted language codes.
function M.available_languages(data_dir, read_file)
	local out = {}
	local text = assert(read_file(join(data_dir, "dictionaries", "sources.json")),
		"dictionary sources.json missing under " .. data_dir)
	for language in text:gmatch('"language"%s*:%s*"([%a_]+)"') do out[#out + 1] = language end
	table.sort(out)
	return out
end




--- The matcher of the shipped exclusions (terminals, code editors) on one
--- platform: excluded_apps.json has the schema of _shared/data/secure_apps.json
--- and the same identities, so it reuses that matcher and its validation.
--- @param data_dir string
--- @param platform string "windows", "macos" or "linux".
--- @param read_file function read_file(path): string|nil, the driver's file reader.
--- @return function matches(identity): boolean
function M.excluded_app_matcher(data_dir, platform, read_file)
	local Json = require("core.text.engine.json")
	local SecureApps = require("apps.engine.secure_apps")
	local text = assert(read_file(join(data_dir, "excluded_apps.json")), "dictionary excluded_apps.json missing")
	local document = assert(Json.decode(text), "dictionary excluded_apps.json is not JSON")
	return SecureApps.matcher(document, platform)
end




-- ============================================
-- ============================================
-- ======= 2/ Language policy =================
-- ============================================
-- ============================================

--- The languages the layer works with in the window in front.
--- @param selected table The layer's languages (`hotstrings.dictionary.languages`).
--- @param typed table The languages typed in that window (`typed_languages`).
--- @param available table Languages with a dictionary.
--- @return table { candidates, guards, autocorrect, reason }
function M.active_languages(selected, typed, available)
	local has = {}
	for _, language in ipairs(available) do has[language] = true end
	local seen, candidates, guards = {}, {}, {}
	local autocorrect, reason = true, nil
	for _, language in ipairs(selected) do
		if has[language] and not seen[language] then
			seen[language] = true
			candidates[#candidates + 1] = language
		end
	end
	table.sort(candidates)
	local guard_seen = {}
	local function guard(language)
		if guard_seen[language] then return end
		guard_seen[language] = true
		if has[language] then
			guards[#guards + 1] = language
		else
			autocorrect, reason = false, "typed_language_without_dictionary"
		end
	end
	for _, language in ipairs(selected) do guard(language) end
	for _, language in ipairs(typed) do guard(language) end
	table.sort(guards)
	if #candidates == 0 then autocorrect, reason = false, "no_language" end
	return { candidates = candidates, guards = guards, autocorrect = autocorrect, reason = reason }
end




-- ============================================
-- ============================================
-- ======= 3/ Typed word ======================
-- ============================================
-- ============================================

--- Splits and classifies a typed word.
--- @return table|nil, string|nil { chars, lower, word, shape } or nil and a reason.
function Engine:_read(typed)
	if type(typed) ~= "string" or typed == "" then return nil, "empty" end
	local chars = Charset.chars(typed)
	local shape = Charset.case_shape(self.charset, chars)
	if not shape then return nil, "not_a_word" end
	local lower = Charset.lower_chars(self.charset, chars)
	return { chars = chars, lower = lower, word = table.concat(lower), shape = shape }
end

--- Whether a word exists in any of `languages`.
--- @param word table Read word (its `lower` characters and `word`).
--- @return boolean
function Engine:_exists(word, languages)
	local shard_key = (word.lower[1] or "") .. (word.lower[2] or "")
	for _, language in ipairs(languages) do
		if Store.contains(self.dicts[language], word.word, shard_key) then return true end
	end
	return false
end

--- The highest zipf10 of a frequent word among `languages`, and its language.
--- @return number|nil, string|nil
function Engine:_frequency(word, languages)
	local best, best_language = nil, nil
	for _, language in ipairs(languages) do
		local z = self.dicts[language].frequent[word]
		if z and (not best or z > best) then best, best_language = z, language end
	end
	return best, best_language
end




-- ============================================
-- ============================================
-- ======= 4/ Correction ======================
-- ============================================
-- ============================================

--- Every candidate one edit away, with the cheapest cost of reaching it.
--- @return table word → cost
function Engine:_edits(lower, alphabet)
	local c = self.constants.correction
	local near = self.neighbours
	local base = self.charset.base
	local n = #lower
	local prefix, suffix = { [0] = "" }, { [n + 1] = "" }
	for i = 1, n do prefix[i] = prefix[i - 1] .. lower[i] end
	for i = n, 1, -1 do suffix[i] = lower[i] .. suffix[i + 1] end
	local out = {}
	local function add(word, cost)
		local known = out[word]
		if not known or cost < known then out[word] = cost end
	end
	local function touching(a, b)
		return a and b and near[a] and near[a][b] or false
	end
	for i = 1, n do
		-- Deletion: the typed letter i is extra.
		local ch = lower[i]
		local cost
		if ch == lower[i - 1] or ch == lower[i + 1] then cost = c.cost_doubled_letter
		elseif touching(ch, lower[i - 1]) or touching(ch, lower[i + 1]) then cost = c.cost_adjacent_substitution
		else cost = c.cost_other_edit end
		add(prefix[i - 1] .. suffix[i + 1], cost)
		-- Transposition of letters i and i + 1.
		if i < n and lower[i] ~= lower[i + 1] then
			add(prefix[i - 1] .. lower[i + 1] .. lower[i] .. suffix[i + 2], c.cost_transposition)
		end
		-- Substitution of letter i.
		for _, letter in ipairs(alphabet) do
			if letter ~= ch then
				local sub_cost = (touching(ch, letter) or base[ch] == base[letter])
					and c.cost_adjacent_substitution or c.cost_other_edit
				add(prefix[i - 1] .. letter .. suffix[i + 1], sub_cost)
			end
		end
	end
	-- Insertion before letter i (i = n + 1: at the end).
	for i = 1, n + 1 do
		for _, letter in ipairs(alphabet) do
			local cost = (letter == lower[i - 1] or letter == lower[i]) and c.cost_doubled_letter or c.cost_other_edit
			add(prefix[i - 1] .. letter .. suffix[i], cost)
		end
	end
	return out
end

--- The most frequent longer word that letters start, or nil: the user may have
--- stopped before its end.
--- @param key string Folded typed word.
--- @param languages table
--- @return string|nil, number|nil The word and its zipf10.
function Engine:_unfinished_word(key, languages)
	local bucket_key = key:sub(1, self.constants.build.completion_bucket_length)
	local best, best_z = nil, nil
	for _, language in ipairs(languages) do
		local dict = self.dicts[language]
		local bucket = Store.bucket(dict, bucket_key)
		for i, longer in ipairs(bucket and bucket.keys or {}) do
			if #longer > #key and longer:sub(1, #key) == key then
				local z = dict.frequent[bucket.words[i]]
				if not best_z or z > best_z then best, best_z = bucket.words[i], z end
				break
			end
		end
	end
	return best, best_z
end

--- The correction of a finished word, or nil and the reason there is none.
--- @param typed string The word as typed, without its end character.
--- @param active table Result of M.active_languages.
--- @return table|nil, string|nil { output, erase, kind, language, category, section }
function Engine:correct(typed, active)
	if not active.autocorrect then return nil, active.reason end
	local c = self.constants.correction
	local word, reason = self:_read(typed)
	if not word then return nil, reason end
	local n = #word.lower
	if n < c.min_word_length then return nil, "too_short" end
	if self:_exists(word, active.guards) then return nil, "known_word" end

	-- 1. Accent restoration, decided by the build.
	local key = Charset.fold(self.charset, word.lower)
	local best, best_z, best_language = nil, nil, nil
	for _, language in ipairs(active.candidates) do
		local dict = self.dicts[language]
		local restored = dict.accents[key]
		if restored then
			local z = dict.frequent[restored] or 0
			if not best_z or z > best_z then best, best_z, best_language = restored, z, language end
		end
	end
	if best then
		return { output = Charset.apply_case(self.charset, best, word.shape), erase = #word.chars,
			kind = "accent", language = best_language,
			category = self.constants.ledger.category, section = self.constants.ledger.correction_section }
	end

	-- 2. One edit away.
	if n < c.min_edit_word_length then return nil, "no_candidate" end
	local alphabet, seen = {}, {}
	for _, language in ipairs(active.candidates) do
		for _, letter in ipairs(self.dicts[language].alphabet_chars) do
			if not seen[letter] then seen[letter] = true; alphabet[#alphabet + 1] = letter end
		end
	end
	local scores = {}
	for candidate, cost in pairs(self:_edits(word.lower, alphabet)) do
		local z, language = self:_frequency(candidate, active.candidates)
		if z and z >= c.min_candidate_zipf10 then
			scores[#scores + 1] = { word = candidate, score = z - cost, language = language }
		end
	end
	if #scores == 0 then return nil, "no_candidate" end
	table.sort(scores, function(a, b)
		if a.score ~= b.score then return a.score > b.score end
		return a.word < b.word
	end)
	local first, second = scores[1], scores[2]
	if second and first.score - second.score < c.edit_margin_zipf10 then return nil, "ambiguous" end
	-- « bonj » is « bonjour » cut short rather than « bon » or « bons ».
	local longer, longer_z = self:_unfinished_word(key, active.candidates)
	if longer and longer ~= first.word and first.score - (longer_z - c.cost_unfinished) < c.edit_margin_zipf10 then
		return nil, "unfinished"
	end
	return { output = Charset.apply_case(self.charset, first.word, word.shape), erase = #word.chars,
		kind = "edit", language = first.language,
		category = self.constants.ledger.category, section = self.constants.ledger.correction_section }
end




-- ============================================
-- ============================================
-- ======= 5/ Completion ======================
-- ============================================
-- ============================================

--- What Learned decides with here, from [personal].
--- @return table
function Engine:personal_limits()
	local c = self.constants.personal
	return { times = c.min_times, shortest = self.constants.completion.min_prefix_length, longest = c.longest,
		most_words = c.most_words, most_pairs = 0, most_addresses = 0 }
end

--- How often a word is expected: the times the user typed it, plus those it
--- would come up in [personal] prior_words words of everyone.
local function expected(self, z, times)
	return times + (z and self.constants.personal.prior_words * 10 ^ (z / 10 - 9) or 0)
end

-- Why a correction gives up on a word that looks like a known one.
local DOUBTFUL = { ambiguous = true, unfinished = true }

--- Whether a word the user types is one to offer: written in letters, and no
--- likely mistake, since the statistics count what the keys wrote.
function Engine:_is_offered(word, active)
	local read = self:_read(word)
	if not read then return false end
	if self:_exists(read, active.guards) then return true end
	local correction, reason = self:correct(word, active)
	return correction == nil and not DOUBTFUL[reason]
end

--- The word of the user's own that is expected most, when it is expected more
--- than what the dictionary offers.
--- @param typed string
--- @param key string Its folded letters.
--- @param memory table Learned memory.
--- @param best string|nil The word of the dictionary.
--- @param best_z number|nil
--- @return string|nil word, number expected
function Engine:_personal(typed, key, memory, active, best, best_z)
	local limits = self:personal_limits()
	local function times(word)
		local entry = memory.words[word]
		return entry and entry.times >= limits.times and entry.times or 0
	end
	local chosen, most = nil, best and expected(self, best_z, times(best)) or 0
	for _, entry in ipairs(Ledger.counted(memory, limits, self.charset, typed, self.constants.personal.candidates)) do
		local lower = table.concat(Charset.lower_chars(self.charset, Charset.chars(entry.word)))
		local score = expected(self, self:_frequency(lower, active.candidates), entry.times)
		if score > most and #entry.fold >= #key + self.constants.completion.min_extra_letters
			and self:_is_offered(entry.word, active) then
			chosen, most = entry.word, score
		end
	end
	return chosen, most
end

--- The completion of a word being typed, or nil and the reason there is none.
--- @param typed string The letters typed so far.
--- @param active table Result of M.active_languages.
--- @param memory table|nil The user's own words (Ledger.gather), when the statistics are on.
--- @return table|nil, string|nil { output, erase, suffix, language, category, section, accept_label_key }
function Engine:complete(typed, active, memory)
	local c = self.constants.completion
	local word, reason = self:_read(typed)
	if not word then return nil, reason end
	if #word.lower < c.min_prefix_length then return nil, "too_short" end
	if #active.candidates == 0 then return nil, "no_language" end
	local key = Charset.fold(self.charset, word.lower)
	local bucket_key = key:sub(1, self.constants.build.completion_bucket_length)
	local min_length = #key + c.min_extra_letters
	local best, best_z, best_language = nil, nil, nil
	for _, language in ipairs(active.candidates) do
		local dict = self.dicts[language]
		local bucket = Store.bucket(dict, bucket_key)
		if bucket then
			local keys = bucket.keys
			for i = 1, #keys do
				local k = keys[i]
				if #k >= min_length and k:sub(1, #key) == key and bucket.words[i] ~= word.word then
					local z = dict.frequent[bucket.words[i]]
					if not best_z or z > best_z then best, best_z, best_language = bucket.words[i], z, language end
					break
				end
			end
		end
	end
	if best and best_z < c.min_zipf10 then best, best_z = nil, nil end
	local personal, personal_score = nil, 0
	if memory then personal, personal_score = self:_personal(typed, key, memory, active, best, best_z) end
	if not (best or personal) then return nil, "no_candidate" end
	local own = self:_frequency(word.word, active.guards)
	if personal then
		local entry = memory.words[word.word]
		if expected(self, own, entry and entry.times or 0) >= personal_score then return nil, "prefix_is_more_frequent" end
	elseif own and own >= best_z then
		return nil, "prefix_is_more_frequent"
	end
	local output = personal and Learned.dress(self.charset, typed, personal)
		or Charset.apply_case(self.charset, best, word.shape)
	if personal then best_language = nil end
	local suffix = nil
	if output:sub(1, #typed) == typed then suffix = output:sub(#typed + 1) end
	return { output = output, erase = #word.chars, suffix = suffix, language = best_language,
		category = self.constants.ledger.category, section = self.constants.ledger.completion_section,
		accept_label_key = self.constants.ledger.accept_label_key }
end

return M
