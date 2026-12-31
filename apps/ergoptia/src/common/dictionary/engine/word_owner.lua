--- common/dictionary/engine/word_owner.lua

--- ==============================================================================
--- MODULE: Words In Context, Owned By A Lua Driver (Shared)
--- DESCRIPTION:
--- What macOS and Linux hold of the word engine the computers share with the
--- phones (common/dictionary/engine/words/service.lua): it keeps the words of the
--- languages written on this computer (word_files.lua), loads them a slice
--- per loop turn so typing never waits, holds the words the user's typing
--- taught, and answers the dictionary layer in the terms of the text before
--- the cursor.
---
--- FEATURES & RATIONALE:
--- 1. A language answers once its words are in place and loaded; until every
---    language written is, nothing is corrected, as on the phone: a word of a
---    language without its words must never be taken for a mistake.
--- 2. Loading is sliced: each slice is about a millisecond of work, resumed
---    on a later loop turn, and a newer choice of languages drops a load that
---    is no longer wanted.
--- 3. The words learned last here until the driver stops: those kept on this
---    computer, sealed, are learned_owner.lua's, which the layer asks first.
--- 4. Typed text is never logged.
--- 5. The menu says which languages still wait for their words (M.waiting), and is
---    told when that changes.
--- 6. The next-word model of a language the user keeps (next_word.lua) is a
---    download of its own, read once the words of its language are loaded, a
---    slice per loop turn too. It reads the sentence after each word, on a
---    later loop turn: a key press weighs the words with it only once the
---    sentence is read, and never waits for it.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.shim")
local Service = require("dictionary.engine.words.service")
local SystemLanguages = require("dictionary.engine.system_languages")
local Keys = require("dictionary.engine.words.data.keys")
local Learned = require("dictionary.engine.learned_owner")
local Packed = require("dictionary.engine.words.packed")

local LOG = "dictionary.words"

--- The W3C code of the space bar, whose letter no layout says.
local SPACE_CODE = "Space"

local _ports = nil
local _service = nil
local _files = nil
-- What reads the words the statistics counted.
local _statistics = nil
-- The languages whose words the service holds, and the load in progress: { code, routine }.
local _loaded = {}
local _loading = nil
-- The languages wanted: offered first, then typed besides.
local _offered, _typed = {}, {}
-- The next-word models: their files, the languages that keep one, those read, the read in progress.
local _models = nil
local _model_codes = {}
local _models_read = {}
local _refused = {}
local _reading = nil
-- The text whose sentence the model reads on the next loop turn.
local _preparing = nil
-- The steps of the models, defined with them below: the words call them once loaded or come again.
local read_next, read_model, model_arrived
-- What the menu was last told the languages wait for: nothing at first, so a layer off at the start redraws nothing.
local NOTHING_WAITS = "||"
local _told = NOTHING_WAITS
-- The board and the keys of each layout Ergopti types (word_keyboards.json), and what names the keys the engine weighs
-- mistakes by: the layout Ergopti types, else what the keys of the system's own layout type.
local _keyboards = nil
local _keyboard = nil
-- The coarse words of each language (coarse_words.json), which nothing writes when the user hides them.
local _coarse = nil
-- The languages a release has words for.
local _with_words = {}

--- What names the keys in use, and how to draw them.
local function keyboard_now(ports)
	local id = ports.keyboard()
	if id ~= nil and _keyboards.layouts[id] then
		return id, function() return Keys.of_rows(_keyboards.layouts[id]) end
	end
	local typed, named = {}, {}
	for _, key in ipairs(_keyboards.board) do
		local code = key[1]
		-- A layout of Ergopti whose keys are not listed types over the system's: its letters are not the ones read.
		local letter = code == SPACE_CODE and " " or (id == nil and ports.key_text(code) or nil)
		typed[code] = letter
		named[#named + 1] = letter or ""
	end
	return table.concat(named, "\0"), function() return Keys.of_board(_keyboards.board, typed) end
end

--- Follows the layout in use: after a change of the settings, and at each end of word, since the system's own layout
--- changes without a word of it on every desktop.
function M.refresh_keys()
	if _ports == nil then return end
	local named, draw = keyboard_now(_ports)
	if named == _keyboard then return end
	_keyboard = named
	_service:set_keys(draw())
	Logger.info(LOG, "The keys of the layout in use changed: weighed again.")
end

--- Tells the menu when the languages that wait are no longer those it shows.
local function tell()
	local waiting = M.waiting()
	local now = table.concat({ table.concat(waiting.coming, ","), table.concat(waiting.failed, ","),
		table.concat(waiting.missing, ",") }, "|")
	if now == _told then return end
	_told = now
	_ports.changed()
end

--- @param ports table { shared_dir = "<common>/dictionary/data", read(path) -> text|nil,
---   decode_json(text) -> table, defer(fn), now_ms() -> a monotonic clock,
---   statistics(owner) -> what reads the words the statistics counted (statistics_words.lua),
---   files(arrived, kind) -> word_files object of a kind of packed.lua,
---   changed() told when the languages that wait for their words change,
---   locales() -> the locale names this computer is set to, the preferred one first,
---   keyboard() -> the id of the layout Ergopti types, nil when it types none,
---   key_text(code) -> the character a key of the system's layout types without a modifier, by its W3C code, or nil }
function M.init(ports)
	if _ports ~= nil then error("the words owner is already initialized", 2) end
	for _, name in ipairs({ "read", "decode_json", "defer", "now_ms", "files", "keyboard", "key_text", "changed",
		"statistics", "locales" }) do
		if type(ports[name]) ~= "function" then error("the words owner needs the " .. name .. " port", 2) end
	end
	Logger.start(LOG, "Words in context initializing…")
	local function must(name)
		return assert(ports.read(ports.shared_dir .. "/" .. name), "the dictionary data has no " .. name)
	end
	_keyboards = ports.decode_json(must("word_keyboards.json"))
	_coarse = ports.decode_json(must("coarse_words.json")).languages
	_with_words = {}
	for index, language in ipairs(ports.decode_json(must("word_downloads.json")).languages) do _with_words[index] = language.code end
	local draw
	_keyboard, draw = keyboard_now(ports)
	_service = Service.new({ charset = must("charset.txt"), rules = must("context.toml"), keys = draw() })
	_ports = ports
	_files = ports.files(function(code) M.arrived(code) end, Packed.WORDS)
	_models = ports.files(function(code) model_arrived(code) end, Packed.MODELS)
	_statistics = ports.statistics(M)
	_files:follow_failures(tell)
	Logger.success(LOG, "Words in context initialized.")
	return true
end

--- Whether every language wanted is loaded, so that the engine answers.
function M.is_ready()
	return _service ~= nil and _service:engine_now() ~= nil
end

local function wanted(code)
	for _, list in ipairs({ _offered, _typed }) do
		for _, other in ipairs(list) do
			if other == code then return true end
		end
	end
	return false
end

--- The languages wanted that do not answer yet, in the order chosen.
--- @return table { coming = codes whose words come or load, failed = codes whose download failed and is tried again
---   later, missing = codes this version has no words for }
function M.waiting()
	local out = { coming = {}, failed = {}, missing = {} }
	if _files == nil then return out end
	for _, list in ipairs({ _offered, _typed }) do
		for _, code in ipairs(list) do
			if not _loaded[code] then
				local where = _files:failed(code) and out.failed or _files:expects(code) and out.coming or out.missing
				where[#where + 1] = code
			end
		end
	end
	return out
end

--- Loads the next language stored and not loaded, a slice per loop turn.
local function load_next()
	if _loading then return end
	for _, code in ipairs(_offered) do
		if not _loaded[code] and _files:stored(code) then return M.load(code) end
	end
	for _, code in ipairs(_typed) do
		if not _loaded[code] and _files:stored(code) then return M.load(code) end
	end
end

--- Starts loading one language; each slice runs on its own loop turn.
function M.load(code)
	local path = _files:stored(code)
	local text = path and _ports.read(path)
	if not text then
		Logger.error(LOG, "The words of %s cannot be read.", code)
		return
	end
	local started = _ports.now_ms()
	local load = { code = code }
	load.routine = coroutine.create(function() _service:add_packed(code, text, coroutine.yield) end)
	_loading = load
	Logger.start(LOG, "Loading the words of %s…", code)
	local function slice()
		if _loading ~= load then return end
		local resumed, failure = coroutine.resume(load.routine)
		if not resumed then
			_loading = nil
			Logger.error(LOG, "The words of %s were not loaded: %s.", code, tostring(failure))
		elseif coroutine.status(load.routine) == "dead" then
			_loading, _loaded[code] = nil, true
			_service:set_languages(_offered, _typed)
			Logger.success(LOG, "Words of %s loaded in %.0f ms.", code, _ports.now_ms() - started)
			tell()
			load_next()
			read_next()
		else
			_ports.defer(slice)
		end
	end
	_ports.defer(slice)
end

--- The words of a language came: they are loaded, in place of those of an earlier version.
function M.arrived(code)
	if not wanted(code) then return end
	if _loading and _loading.code == code then _loading = nil end
	if _loaded[code] then
		_loaded[code] = nil
		_models_read[code] = nil
		_service:remove_language(code)
	end
	_refused[code] = nil
	load_next()
	tell()
end

local function keeps_model(code)
	for _, kept in ipairs(_model_codes) do
		if kept == code then return true end
	end
	return false
end

--- Reads the models kept whose words and file are here, one after the other.
read_next = function()
	for _, code in ipairs(_model_codes) do read_model(code) end
end

--- Reads the next-word model of a language once its words and its model are both here, a slice per loop turn, after
--- the one being read. A model refused leaves the words ranked by the counts alone, says why, and is not read again
--- until another file or other words come.
read_model = function(code)
	if _reading or not (_loaded[code] and keeps_model(code)) or _models_read[code] or _refused[code] then return end
	local path = _models:stored(code)
	if not path then return end
	local bytes = _ports.read(path)
	if not bytes then
		_refused[code] = true
		Logger.error(LOG, "The next-word model of %s cannot be read.", code)
		return
	end
	local started = _ports.now_ms()
	local reading = { code = code }
	reading.routine = coroutine.create(function() return _service:add_model(code, bytes, coroutine.yield) end)
	_reading = reading
	Logger.start(LOG, "Reading the next-word model of %s…", code)
	local function slice()
		if _reading ~= reading then return end
		local resumed, done, why = coroutine.resume(reading.routine)
		if coroutine.status(reading.routine) ~= "dead" then
			_ports.defer(slice)
			return
		end
		_reading = nil
		if not resumed or not done then
			_refused[code] = true
			Logger.error(LOG, "The next-word model of %s was not read: %s.", code, tostring(resumed and why or done))
		else
			_models_read[code] = true
			Logger.success(LOG, "Next-word model of %s read in %.0f ms.", code, _ports.now_ms() - started)
		end
		read_next()
	end
	_ports.defer(slice)
end

--- The next-word model of a language came: it is read, in place of the one of an earlier version.
model_arrived = function(code)
	if _reading and _reading.code == code then _reading = nil end
	_refused[code] = nil
	if _models_read[code] then
		_models_read[code] = nil
		_service:remove_model(code)
	end
	read_next()
end

--- Follows the languages whose next-word model the user keeps: the missing ones come, the others leave.
--- @param codes table Codes among those written.
local function follow_models(codes)
	_model_codes = codes
	for code in pairs(_models_read) do
		if not keeps_model(code) then
			_models_read[code] = nil
			_service:remove_model(code)
		end
	end
	if _reading and not keeps_model(_reading.code) then _reading = nil end
	_models:sync(codes)
	read_next()
end

--- Reads the sentence of a text with the next-word model on a later loop turn, once for the same text.
local function prepare_later(before)
	if next(_models_read) == nil or _preparing == before then return end
	_preparing = before
	_ports.defer(function()
		if _preparing ~= before then return end
		_preparing = nil
		_service:prepare_next(before)
	end)
end

--- Follows the languages the user writes: those words are offered in, and those typed besides.
--- @param offered table Codes, in the order chosen.
--- @param typed table Codes typed besides; a word of any of them is never corrected.
function M.set_languages(offered, typed)
	if _ports == nil then error("the words owner is not initialized", 2) end
	_offered, _typed = offered, typed
	for code in pairs(_loaded) do
		if not wanted(code) then
			_loaded[code], _models_read[code] = nil, nil
			_service:remove_language(code)
		end
	end
	if _loading and not wanted(_loading.code) then _loading = nil end
	_service:set_languages(offered, typed)
	local all = {}
	for _, list in ipairs({ offered, typed }) do
		for _, code in ipairs(list) do all[#all + 1] = code end
	end
	_files:sync(all)
	load_next()
end

--- Follows the languages the user writes: those words are offered in, and those typed besides.
--- @param offered table Codes, in the order chosen.
--- @param typed table Codes typed besides; a word of any of them is never corrected.
function M.set_languages(offered, typed)
	if _ports == nil then error("the words owner is not initialized", 2) end
	_offered, _typed = offered, typed
	for code in pairs(_loaded) do
		if not wanted(code) then
			_loaded[code], _models_read[code] = nil, nil
			_service:remove_language(code)
		end
	end
	if _loading and not wanted(_loading.code) then _loading = nil end
	_service:set_languages(offered, typed)
	local all = {}
	for _, list in ipairs({ offered, typed }) do
		for _, code in ipairs(list) do all[#all + 1] = code end
	end
	_files:sync(all)
	load_next()
	tell()
end

--- Unloads every language, their files kept: the layer is off.
function M.release()
	if _ports == nil then return end
	for code in pairs(_loaded) do _service:remove_language(code) end
	_loaded, _loading, _offered, _typed = {}, nil, {}, {}
	_models_read, _refused, _reading, _preparing = {}, {}, nil, nil
	_files:stop()
	_models:stop()
	_statistics:follow(false)
	tell()
end

--- Follows the languages of the settings: those words are offered in, then those typed anywhere besides, and the
--- next-word models kept among those offered.
--- @param languages table The choice, in its order: codes, and the languages of the computer (system_languages.lua).
--- @param typed_lists table Lists of codes typed, the global one and those of each application.
--- @param models table Codes whose next-word model the user keeps.
function M.follow(languages, typed_lists, models)
	if type(models) ~= "table" then error("the words owner follows the next-word models kept too", 2) end
	local offered, typed, seen = {}, {}, {}
	for _, code in ipairs(SystemLanguages.resolved(languages, _ports.locales(), _with_words)) do
		if not seen[code] then seen[code] = true; offered[#offered + 1] = code end
	end
	for _, list in ipairs(typed_lists) do
		for _, code in ipairs(list or {}) do
			if not seen[code] then seen[code] = true; typed[#typed + 1] = code end
		end
	end
	M.set_languages(offered, typed)
	local kept = {}
	for _, code in ipairs(offered) do
		for _, model in ipairs(models) do
			if model == code then kept[#kept + 1] = code end
		end
	end
	follow_models(kept)
end

--- The best word to finish the one being typed, or nil when it is that word already.
--- @param word string The letters typed of the word.
--- @param before string The text before the cursor, ending with them.
function M.best_ending(word, before, strength)
	_statistics:check()
	local best = _service:suggest(before, strength, 1)[1]
	prepare_later(before)
	if best == nil or best == word then return nil end
	return best
end

--- What replaces the word that ends the text before the cursor, now that an end of word follows it, or nil.
--- @param ended_by string That end of word (service.lua correct()).
--- @return table|nil { text, erase, kind, word }
function M.correct(before, strength, ended_by)
	M.refresh_keys()
	return _service:correct(before, strength, ended_by)
end

--- What the word being typed could be corrected to, when the user only wants it offered.
--- @return table|nil { text, erase, kind, word }
function M.offer(before, strength)
	return _service:offer(before, strength)
end

--- A key was typed: nothing of the statistics is read before a pause.
function M.typed()
	_statistics:touched()
end

--- The word the user most often types after the one the text ends with, after a space, or nil.
function M.next_word(before)
	return _service:next_words(before, 1)[1]
end

--- A letter is erased from the text before the cursor, which still holds it.
function M.erased(before)
	_service:erased(before)
end

--- Applies the choices of the user that the engine itself holds.
--- @param choices table { grammar = boolean, words_mild = whether the coarse words are never written,
---   learn_times = how many times a word is typed before it is offered,
---   completion = whether endings are offered: the words of the statistics are read for them alone }
function M.configure(choices)
	_service:set_grammar(choices.grammar)
	local coarse = choices.words_mild and _coarse or {}
	_service:set_coarse(coarse)
	local hidden = {}
	for _, words in pairs(coarse) do
		for _, word in ipairs(words) do hidden[word] = true end
	end
	Learned.hide(hidden)
	_service:set_learn_times(choices.learn_times)
	_statistics:follow(choices.completion)
end

--- Learns the word that ends the text: at an end of word, never in a private field. What the
--- typing taught this engine lasts until the driver stops; the words kept are learned_owner.lua's.
--- @param ended_by string That end of word.
--- @return boolean learned False when the text teaches nothing (service.lua learn()).
function M.learn(before, ended_by)
	local learned = _service:learn(before, ended_by)
	-- The next word most often follows a space: its sentence is read before its first letter.
	prepare_later(before .. " ")
	return learned
end

--- The user took back a correction: the word typed is a word from now on.
function M.keep(word)
	_service:keep(word)
end

--- Forgets one learned word, or every one.
--- @param word string|nil
function M.forget(word)
	_service:forget(word)
end

--- The days of the statistics to read, among those that hold words (words/data/counted_words.lua).
function M.counted_days(days)
	return _service:counted_days(days)
end

--- Counts the words of one of those days.
--- @return boolean kept False when everything is to read again.
function M.count_day(day, rows)
	return _service:count_day(day, rows)
end

--- Forgets the words of the statistics: they are off, or were erased.
function M.forget_counted()
	_service:forget_counted()
end

--- Forgets every state (test seam).
function M._reset_for_tests()
	_ports, _service, _files, _loaded, _loading, _offered, _typed = nil, nil, nil, {}, nil, {}, {}
	_statistics = nil
	_keyboards, _keyboard, _coarse, _told = nil, nil, nil, NOTHING_WAITS
	_models, _model_codes, _models_read, _refused, _reading, _preparing = nil, {}, {}, {}, nil, nil
end

return M
