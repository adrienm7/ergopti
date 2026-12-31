--- common/dictionary/engine/words/service.lua

--- ==============================================================================
--- MODULE: Words In Context, What A Computer Asks (Shared)
--- DESCRIPTION:
--- The one entry the computers' drivers call: macOS and Linux in their own
--- Lua, Windows through its word engine host. It holds the languages loaded,
--- the words the user's typing taught and the keys of the layout in use, and
--- answers in the terms of a text before the cursor:
--- 1. at an end of word, what replaces the word just typed (a sign typed for a
---    letter, a word a mistake away, two words that a space cut in two), and
---    how many characters it erases; with the word before it when that word
---    is a verb the new one shows to disagree with its subject (« tu a fait »
---    is « tu as fait »), as the phone judges it again;
--- 2. while a word is typed or after a space, the words to offer;
--- 3. what a finished word teaches, and that the user took a correction back.
--- A language loads in slices: the caller gives the function that lets typing
--- go on between two of them (a coroutine's yield), so typing never waits.
--- ==============================================================================

local Text = require("dictionary.engine.words.text")
local Letters = require("dictionary.engine.words.data.letters")
local Rules = require("dictionary.engine.words.data.rules")
local Context = require("dictionary.engine.words.context")
local Vocabulary = require("dictionary.engine.words.data.vocabulary")
local UserWords = require("dictionary.engine.words.user_words")
local Engine = require("dictionary.engine.words.engine")
local Packed = require("dictionary.engine.words.packed")
local NextWord = require("dictionary.engine.next_word")

local M = {}
local Service = {}
Service.__index = Service

--- How much of the text before the cursor the engine reads: its last words.
local BEFORE_MOST = 120
--- context.toml gives the share of the next-word model in percent.
local PERCENT = 100

--- @param opts table { charset = text of charset.txt, rules = text of context.toml, keys = Keys, saved = text of
---   UserWords:save() or nil, min_times = integer or nil }
--- @return table
function M.new(opts)
	assert(type(opts.charset) == "string" and type(opts.rules) == "string", "words service: charset and rules")
	assert(type(opts.keys) == "table", "words service: the keys of the layout in use")
	local self = setmetatable({ languages = {}, models = {}, offered = {}, typed = {}, keys = opts.keys, grammar = true },
		Service)
	self.letters = Letters.new(opts.charset)
	self.rules = Rules.new(opts.rules)
	self.user = UserWords.new(self.letters, self.rules)
	if opts.saved and opts.saved ~= "" then self.user:load(opts.saved) end
	if opts.min_times then self.user:set_min_times(opts.min_times) end
	return self
end

--- Loads one language from the text of its dictionary and of its words in context.
--- @param code string fr, en…
--- @param step function|nil Called now and then while it loads, to let typing go on.
function Service:add_language(code, dictionary, context, step)
	local vocabulary = Vocabulary.new(dictionary, context, self.letters, step)
	if vocabulary.language ~= code then error("words of " .. vocabulary.language .. " given for " .. code, 2) end
	self.languages[code] = vocabulary
	self.engine = nil
end

--- Loads one language from the unpacked file a release publishes (packed.lua).
function Service:add_packed(code, text, step)
	local dictionary, context = Packed.parts(text)
	if not dictionary then error("the words of " .. code .. " are no words file: " .. context, 0) end
	self:add_language(code, dictionary, context, step)
end

--- Forgets a language no longer written, and its next-word model.
function Service:remove_language(code)
	self.languages[code] = nil
	self.models[code] = nil
	self.engine = nil
end

--- The next-word model of the first language offered that has one: the others' words keep the counts alone.
local function model_now(self)
	for _, code in ipairs(self.offered) do
		if self.models[code] then return self.models[code] end
	end
	return nil
end

--- Reads the next-word model of a language loaded (next_word.lua), the words then weighed again with it.
--- @param code string A language loaded.
--- @param bytes string The bytes of its next_word.bin.
--- @param step function|nil Called now and then while it reads, to let typing go on.
--- @return boolean|nil true, or nil and why the model is refused
--- @return string|nil
function Service:add_model(code, bytes, step)
	local vocabulary = self.languages[code]
	if not vocabulary then error("a next-word model for " .. code .. ", whose words are not loaded", 2) end
	local model, why = NextWord.read(bytes, vocabulary.words, vocabulary.predicted,
		function(word) return vocabulary:place_of(word) end,
		{ mixed = self.rules:number("next_word.mixed") / PERCENT, step = step })
	if not model then return nil, why end
	self.models[code] = model
	if self.engine then self.engine:set_next_word(model_now(self)) end
	return true
end

--- Forgets the next-word model of a language: its words rank by the counts alone again.
function Service:remove_model(code)
	self.models[code] = nil
	if self.engine then self.engine:set_next_word(model_now(self)) end
end

--- Reads with the next-word model the sentence before the cursor, so that the words offered next need no step of
--- it: to call after a word, off the key press.
--- @return boolean Whether a step was needed.
function Service:prepare_next(before)
	local engine = self:engine_now()
	return engine ~= nil and engine:prepare_next(self:context_of(before))
end

--- The languages words are offered in, and those typed besides: a word of any of them is never corrected.
function Service:set_languages(offered, typed)
	self.offered, self.typed = offered, typed
	self.engine = nil
end

--- The keys of the layout in use changed.
function Service:set_keys(keys)
	self.keys = keys
	if self.engine then self.engine:set_neighbors(keys) end
end

--- Turns on or off what makes the words agree with each other (Engine:set_grammar): on unless the user turns it off.
--- @param on boolean
function Service:set_grammar(on)
	if type(on) ~= "boolean" then error("grammar is on or off: " .. tostring(on), 2) end
	self.grammar = on
	if self.engine then self.engine:set_grammar(on) end
end

--- The engine of the languages in use, or nil while one of them is not loaded.
function Service:engine_now()
	if self.engine then return self.engine end
	local offered, guards = {}, {}
	for _, code in ipairs(self.offered) do
		local vocabulary = self.languages[code]
		if not vocabulary then return nil end
		offered[#offered + 1] = vocabulary
		guards[#guards + 1] = vocabulary
	end
	for _, code in ipairs(self.typed) do
		local vocabulary = self.languages[code]
		-- A typed language without its words could hide a real word: nothing is corrected then.
		if not vocabulary then return nil end
		guards[#guards + 1] = vocabulary
	end
	if #offered == 0 then return nil end
	self.engine = Engine.new(self.letters, self.rules, offered, guards, self.keys, self.user)
	self.engine:set_grammar(self.grammar)
	self.engine:set_next_word(model_now(self))
	return self.engine
end

local function tail(before)
	if #before <= BEFORE_MOST then return before end
	local at = #before - BEFORE_MOST + 1
	-- Never in the middle of a character.
	while at <= #before and before:byte(at) >= 0x80 and before:byte(at) < 0xC0 do at = at + 1 end
	return before:sub(at)
end

function Service:context_of(before)
	local first = self.offered[1]
	return Context.of(tail(before), self.rules:elisions(first), self.rules:shortened(first), self.letters)
end

--- What the word that ends the text alone becomes, or nil.
local function corrected(self, engine, before, context, strength)
	local token = before:match("[^%s]+$") or ""
	local mended = engine:mend(before, nil, strength, nil)
	if mended then return { text = mended.text, erase = Text.length(token), kind = mended.kind, word = token } end
	local made = engine:correct(context, nil, nil, strength, nil, {})
	if made then
		return { text = made.text, erase = Text.length(context.typed), kind = made.kind, word = context.typed }
	end
	local joined = engine:join(context, nil, strength)
	if joined then
		local both = before:match("([^%s]+%s[^%s]+)$")
		if both then return { text = joined.text, erase = Text.length(both), kind = joined.kind, word = both } end
	end
	return nil
end

--- What the word that ends a text becomes beside the next one, when the words around alone tell it, or nil.
local function agreed_beside(engine, previous, next_word, strength)
	if previous.typed == "" or not engine:could_agree(previous, next_word) then return nil end
	local agreed = engine:correct(previous, next_word, nil, strength, nil, {})
	return agreed and (agreed.kind == Engine.GRAMMAR or agreed.is_alike) and agreed or nil
end

--- The word before the last one made to agree with the words around it, now that the last one is known, and the last
--- one as it becomes: « tu a fait » is « tu as fait ». Nil when that word stays, or when the last one took it in (a join).
local function agreed_before(self, engine, before, context, made, strength)
	if made and made.kind == Engine.JOIN then return nil end
	local word = made and made.word or context.typed
	local last = made and made.text or context.typed
	-- One space parts the two words, as the phone asks it (Clavier.parted).
	local left = before:sub(1, #before - #word)
	if left:sub(-1) ~= " " or left:sub(-2, -2):match("%s") then return nil end
	left = left:sub(1, -2)
	local next_word = self.letters:to_lower(last)
	if next_word == nil or not engine:knows(next_word) then return nil end
	local previous = self:context_of(left)
	local agreed = agreed_beside(engine, previous, next_word, strength)
	if agreed == nil then return nil end
	local both = previous.typed .. " " .. word
	return { text = agreed.text .. " " .. last, erase = Text.length(both), kind = agreed.kind, word = both }
end

--- What replaces the word that ends the text, now that an end of word follows it, or nil.
--- @param before string The text before the cursor, without the end of word just typed.
--- @param strength string quiet, normal or eager.
--- @return table|nil { text, erase = characters before the cursor it takes the place of, kind, word = what was typed }
function Service:correct(before, strength)
	local engine = self:engine_now()
	if not engine then return nil end
	before = tail(before)
	local context = self:context_of(before)
	if context.typed == "" then return nil end
	local made = corrected(self, engine, before, context, strength)
	return agreed_before(self, engine, before, context, made, strength) or made
end

--- The words to offer at the cursor: the endings of the word typed, or the next word after a space.
--- @return table The texts, best first.
function Service:suggest(before, strength, count)
	local engine = self:engine_now()
	if not engine then return {} end
	local texts = {}
	for _, offer in ipairs(engine:suggest(self:context_of(before), strength, count)) do texts[#texts + 1] = offer.text end
	return texts
end

--- Learns the word that ends the text: to call at an end of word, never in a private field.
function Service:learn(before)
	local context = self:context_of(before)
	if context.typed ~= "" then self.user:learn(context, context.typed) end
end

--- The user took back a correction: the word typed is a word from now on.
function Service:keep(word)
	self.user:keep(word)
end

--- Forgets one learned word, or every one.
function Service:forget(word)
	if word then self.user:forget(word) else self.user:clear() end
end

--- The learned words, for the user to read.
function Service:learned()
	return self.user:list()
end

--- What the user's typing taught, as text to keep on this device.
function Service:save()
	return self.user:save()
end

return M
