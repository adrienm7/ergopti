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
--- 3. The words learned stay on this computer, in the private data folder,
---    written after a few new ones, when a correction is taken back and when
---    the layer is turned off.
--- 4. Typed text is never logged.
--- 5. The next-word model of a language the user keeps (next_word.lua) is a
---    download of its own, read once the words of its language are loaded, a
---    slice per loop turn too. It reads the sentence after each word, on a
---    later loop turn: a key press weighs the words with it only once the
---    sentence is read, and never waits for it.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.shim")
local Service = require("dictionary.engine.words.service")
local Keys = require("dictionary.engine.words.data.keys")
local Packed = require("dictionary.engine.words.packed")

local LOG = "dictionary.words"

--- How many words are learned before what they taught is written down.
local LEARNED_SAVE_EVERY = 20

local _ports = nil
local _service = nil
local _files = nil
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
-- The languages whose words the service holds, and the load in progress: { code, routine }.
local _loaded = {}
local _loading = nil
-- The languages wanted: offered first, then typed besides.
local _offered, _typed = {}, {}
local _unsaved = 0
-- The keys of each layout (word_keyboards.json), and the layout whose keys the engine weighs mistakes by.
local _keyboards = nil
local _keyboard = nil

--- The keys of the layout in use: none for a layout whose keys are not known, so no key is taken for a neighbor.
local function keys_now(ports)
	_keyboard = ports.keyboard()
	return Keys.of_rows(_keyboard and _keyboards[_keyboard] or {})
end

--- Follows the layout in use, after a change of the settings.
function M.refresh_keys()
	if _ports == nil or _ports.keyboard() == _keyboard then return end
	_service:set_keys(keys_now(_ports))
	Logger.info(LOG, "Keys of the layout %s weighed.", tostring(_keyboard))
end

--- @param ports table { shared_dir = "<common>/dictionary/data", learned_path, read(path) -> text|nil,
---   write(path, text) -> boolean, decode_json(text) -> table, defer(fn), now_ms() -> a monotonic clock,
---   files(arrived, kind) -> word_files object of a kind of packed.lua,
---   keyboard() -> the id of the layout in use, nil when it is not known }
function M.init(ports)
	if _ports ~= nil then error("the words owner is already initialized", 2) end
	for _, name in ipairs({ "read", "write", "decode_json", "defer", "now_ms", "files", "keyboard" }) do
		if type(ports[name]) ~= "function" then error("the words owner needs the " .. name .. " port", 2) end
	end
	Logger.start(LOG, "Words in context initializing…")
	local function must(name)
		return assert(ports.read(ports.shared_dir .. "/" .. name), "the dictionary data has no " .. name)
	end
	_keyboards = ports.decode_json(must("word_keyboards.json")).layouts
	_service = Service.new({ charset = must("charset.txt"), rules = must("context.toml"), keys = keys_now(ports),
		saved = ports.learned_path and ports.read(ports.learned_path) or nil })
	_ports = ports
	_files = ports.files(function(code) M.arrived(code) end, Packed.WORDS)
	_models = ports.files(function(code) model_arrived(code) end, Packed.MODELS)
	Logger.success(LOG, "Words in context initialized (%d learned word(s)).", #_service:learned())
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

--- Unloads every language, their files kept: the layer is off.
function M.release()
	if _ports == nil then return end
	for code in pairs(_loaded) do _service:remove_language(code) end
	_loaded, _loading, _models_read, _refused, _reading, _preparing = {}, nil, {}, {}, nil, nil
	M.save()
end

--- Follows the languages of the settings: those words are offered in, then those typed anywhere besides, and the
--- next-word models kept among those offered.
--- @param languages table Codes, in the order chosen.
--- @param typed_lists table Lists of codes typed, the global one and those of each application.
--- @param models table Codes whose next-word model the user keeps.
function M.follow(languages, typed_lists, models)
	if type(models) ~= "table" then error("the words owner follows the next-word models kept too", 2) end
	local offered, typed, seen = {}, {}, {}
	for _, code in ipairs(languages) do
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
	local best = _service:suggest(before, strength, 1)[1]
	prepare_later(before)
	if best == nil or best == word then return nil end
	return best
end

--- What replaces the word that ends the text before the cursor, now that an end of word follows it, or nil.
--- @return table|nil { text, erase, kind, word }
function M.correct(before, strength)
	return _service:correct(before, strength)
end

--- Writes down what the user's typing taught.
function M.save()
	if _ports == nil or not _ports.learned_path or _unsaved == 0 then return end
	if _ports.write(_ports.learned_path, _service:save()) then
		_unsaved = 0
	else
		Logger.error(LOG, "The learned words could not be written.")
	end
end

local function taught()
	_unsaved = _unsaved + 1
	if _unsaved >= LEARNED_SAVE_EVERY then M.save() end
end

--- Learns the word that ends the text: at an end of word, never in a private field.
function M.learn(before)
	_service:learn(before)
	-- The next word most often follows a space: its sentence is read before its first letter.
	prepare_later(before .. " ")
	taught()
end

--- The user took back a correction: the word typed is a word from now on.
function M.keep(word)
	_service:keep(word)
	_unsaved = LEARNED_SAVE_EVERY
	M.save()
end

--- Forgets every state (test seam).
function M._reset_for_tests()
	_ports, _service, _files, _loaded, _loading, _offered, _typed, _unsaved = nil, nil, nil, {}, nil, {}, {}, 0
	_models, _model_codes, _models_read, _refused, _reading, _preparing = nil, {}, {}, {}, nil, nil
	_keyboards, _keyboard = nil, nil
end

return M
