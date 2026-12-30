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
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.shim")
local Service = require("dictionary.engine.words.service")
local Keys = require("dictionary.engine.words.data.keys")

local LOG = "dictionary.words"

--- How many words are learned before what they taught is written down.
local LEARNED_SAVE_EVERY = 20

local _ports = nil
local _service = nil
local _files = nil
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

--- Takes what was learned the last time. A damaged file never stops the words: it is put aside, never written over, and
--- the learning starts again without it.
local function remember(ports)
	local saved = ports.learned_path and ports.read(ports.learned_path)
	if not saved or pcall(_service.remember, _service, saved) then return end
	local aside, failure = ports.put_aside(ports.learned_path)
	if aside then
		Logger.error(LOG, "The learned words are damaged — kept as %s, starting without them.", aside)
	else
		-- A folder where nothing moves takes no new file either: the damaged one is not written over.
		Logger.error(LOG, "The learned words are damaged and could not be put aside (%s), starting without them.", tostring(failure))
	end
end

--- @param ports table { shared_dir = "<common>/dictionary/data", learned_path, read(path) -> text|nil,
---   write(path, text) -> boolean, put_aside(path) -> the new path or nil and why, decode_json(text) -> table, defer(fn), now_ms() -> a monotonic clock,
---   files(arrived) -> word_files object,
---   keyboard() -> the id of the layout in use, nil when it is not known }
function M.init(ports)
	if _ports ~= nil then error("the words owner is already initialized", 2) end
	for _, name in ipairs({ "read", "write", "put_aside", "decode_json", "defer", "now_ms", "files", "keyboard" }) do
		if type(ports[name]) ~= "function" then error("the words owner needs the " .. name .. " port", 2) end
	end
	Logger.start(LOG, "Words in context initializing…")
	local function must(name)
		return assert(ports.read(ports.shared_dir .. "/" .. name), "the dictionary data has no " .. name)
	end
	_keyboards = ports.decode_json(must("word_keyboards.json")).layouts
	_service = Service.new({ charset = must("charset.txt"), rules = must("context.toml"), keys = keys_now(ports) })
	remember(ports)
	_ports = ports
	_files = ports.files(function(code) M.arrived(code) end)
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
		_service:remove_language(code)
	end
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
			_loaded[code] = nil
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
	_loaded, _loading = {}, nil
	M.save()
end

--- Follows the languages of the settings: those words are offered in, then those typed anywhere besides.
--- @param languages table Codes, in the order chosen.
--- @param typed_lists table Lists of codes typed, the global one and those of each application.
function M.follow(languages, typed_lists)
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
end

--- The best word to finish the one being typed, or nil when it is that word already.
--- @param word string The letters typed of the word.
--- @param before string The text before the cursor, ending with them.
function M.best_ending(word, before, strength)
	local best = _service:suggest(before, strength, 1)[1]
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
	_keyboards, _keyboard = nil, nil
end

return M
