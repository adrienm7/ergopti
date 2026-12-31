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
--- 2. while a word is typed or after a space, the words to offer, and what the
---    word could be corrected to;
--- 3. what a finished word teaches, and that the user took a correction back.
--- A word glued to a sign of code, a site, a file or the start of an address
--- keeps its letters, and so does a letter the user erased twice at one place.
--- A language loads in slices: the caller gives the function that lets typing
--- go on between two of them (a coroutine's yield), so typing never waits.
--- ==============================================================================

local Text = require("dictionary.engine.words.text")
local Letters = require("dictionary.engine.words.data.letters")
local Rules = require("dictionary.engine.words.data.rules")
local Context = require("dictionary.engine.words.context")
local Vocabulary = require("dictionary.engine.words.data.vocabulary")
local UserWords = require("dictionary.engine.words.user_words")
local CountedWords = require("dictionary.engine.words.data.counted_words")
local Engine = require("dictionary.engine.words.engine")
local Packed = require("dictionary.engine.words.packed")
local NextWord = require("dictionary.engine.words.data.next_word")

local M = {}
local Service = {}
Service.__index = Service

--- How much of the text before the cursor the engine reads: its last words.
local BEFORE_MOST = 120
--- context.toml gives the share of the next-word model in percent.
local PERCENT = 100
--- What ends a word to correct, and what it tells of the sentence, as on the phone (Clavier.java ENDS, told()): nothing
--- for a space, that it ends for a closing sign or Enter, that it is only cut for the others. An apostrophe joins the
--- word to the next one, and any other sign makes a code or an address of it.
local ENDS = { [" "] = false, ["\194\160"] = false, ["\226\128\175"] = false, ["\t"] = Context.START,
	["\n"] = Context.START, ["\r"] = Context.START, [";"] = Context.START, ["!"] = Context.START, ["?"] = Context.START,
	["…"] = Context.START, [","] = Context.BREAK, [")"] = Context.BREAK, ["»"] = Context.BREAK, ['"'] = Context.BREAK }
--- The signs that may go on with a site, a file or an address: the word before one waits for what follows it.
local WAITING_END = "[.:]+$"
--- What may stand before a word to correct since the last space: the word glued to anything else is part of a code.
local LEADS = { ["'"] = true, ["’"] = true, ["-"] = true, ["("] = true, ["«"] = true, ["“"] = true, ['"'] = true,
	["\194\160"] = true, ["\226\128\175"] = true }
--- What no word written since the last space holds: a path, an address, a name of code.
local CODE = "[/\\@_]"
--- What parts two words: a white space, or a space that never breaks a line, as French has beside its signs.
local SPACES = { "%s", "\194\160", "\226\128\175" }
local LAST_CHARACTER = "[%z\1-\127\194-\244][\128-\191]*$"
--- How many times a letter must be erased at one place before what is typed there is meant.
local INSISTS = 2
--- The letters from which a word being typed is worth judging, as on the phone: a shorter one waits for its end.
local SHORTEST_OFFERED = 3

--- @param opts table { charset = text of charset.txt, rules = text of context.toml, keys = Keys, saved = text of
---   UserWords:save() or nil, min_times = integer or nil }
--- @return table
function M.new(opts)
	assert(type(opts.charset) == "string" and type(opts.rules) == "string", "words service: charset and rules")
	assert(type(opts.keys) == "table", "words service: the keys of the layout in use")
	local self = setmetatable({ languages = {}, models = {}, offered = {}, typed = {}, keys = opts.keys, grammar = true,
		coarse = {}, erased_from = nil, erasures = 0 }, Service)
	self.letters = Letters.new(opts.charset)
	self.rules = Rules.new(opts.rules)
	self.user = UserWords.new(self.letters, self.rules)
	self.counted = CountedWords.new(self.letters, self.rules)
	if opts.saved then self:remember(opts.saved) end
	if opts.min_times then self.user:set_min_times(opts.min_times) end
	return self
end

--- Takes what UserWords:save() gave the last time. A damaged text is refused whole, with an error.
--- @param saved string
function Service:remember(saved)
	local understood, failure = pcall(self.user.load, self.user, saved)
	if understood then return end
	self.user:clear()
	error(failure, 2)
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

--- The words a next-word model numbers, as context.txt writes them: the vocabulary keeps them in lower case and
--- their written form beside, and the model hashes « Dieu » and « PR » as they are written.
local function written_words(vocabulary)
	local out = {}
	for place = 0, vocabulary.predicted - 1 do out[place + 1] = vocabulary:shown_of(place) end
	return out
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
	local model, why = NextWord.read(bytes, written_words(vocabulary), vocabulary.predicted,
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

--- The coarse words that no suggestion nor correction writes (Engine:set_coarse): none unless the user hides them.
--- @param lists table Language → its words.
function Service:set_coarse(lists)
	self.coarse = lists
	if self.engine then self.engine:set_coarse(lists) end
end

--- How many times a word is typed before it is offered; the user's choice.
function Service:set_learn_times(times)
	self.user:set_min_times(times)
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
	self.engine:set_coarse(self.coarse)
	self.engine:set_counted(self.counted)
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

--- What stands since the last space.
local function token_of(before)
	local start = 0
	for _, space in ipairs(SPACES) do
		local at = before:match("^.*()" .. space)
		if at then start = math.max(start, at + (space == "%s" and 0 or #space - 1)) end
	end
	return before:sub(start + 1)
end

--- Whether what stands since the last space is, or holds, more than words: a path, an address, a site, a file. A lone
--- sign glued to letters may still be a letter missed (Engine:mend), so it alone tells nothing here.
local function is_code(token)
	return token:find(CODE) ~= nil or token:find("://", 1, true) ~= nil or token:find("^[Ww][Ww][Ww]%.") ~= nil
end

--- Whether the word that ends the text is glued to what makes a part of a code of it: « abc123tres », « site.fr ».
local function is_glued(token, typed)
	local head = token:sub(1, #token - #typed)
	if head == "" then return false end
	return LEADS[head:match(LAST_CHARACTER)] == nil or head:find("[.:]") ~= nil
end

--- A letter was erased from the text before the cursor: one erased twice at the same place, then typed again, is meant.
--- @param before string The text before the cursor, that letter included.
function Service:erased(before)
	self.erasures = before == self.erased_from and self.erasures + 1 or 1
	self.erased_from = before
end

--- Whether the word that ends the text holds a letter the user erased and typed again, the same each time.
local function insisted(self, before, typed)
	local from = self.erased_from
	return self.erasures >= INSISTS and #from > #before - #typed and before:sub(1, #from) == from
end

--- What the word that ends the text alone becomes, or nil.
--- @param told string|nil What the end of the word tells (Context.START, Context.BREAK).
local function corrected(self, engine, before, context, strength, told)
	local token = before:match("[^%s]+$") or ""
	local mended = engine:mend(before, told, strength, nil)
	if mended then return { text = mended.text, erase = Text.length(token), kind = mended.kind, word = token } end
	if is_glued(token_of(before), context.typed) then return nil end
	local made = engine:correct(context, told, nil, strength, nil, {})
	if made then
		return { text = made.text, erase = Text.length(context.typed), kind = made.kind, word = context.typed }
	end
	local joined = engine:join(context, told, strength)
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

--- The last word as it becomes once the one before it changed, which tells more of it: « les voitures son rouge » is
--- « les voitures sont rouges ». The phones ask the same (Clavier.onward).
--- @param text string The text up to that word, the change made.
local function agreed_onward(self, engine, text, typed, strength, told)
	local again = corrected(self, engine, text, self:context_of(text), strength, told)
	return again and again.word == typed and again.text or typed
end

--- The word before the last one made to agree with the words around it, now that the last one is known, and the last
--- one as it becomes: « tu a fait » is « tu as fait ». Nil when that word stays, or when the last one took it in (a join).
local function agreed_before(self, engine, before, context, made, strength, told)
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
	if made == nil then
		local start = left:sub(1, #left - #previous.typed)
		last = agreed_onward(self, engine, start .. agreed.text .. " " .. word, word, strength, told)
	end
	local both = previous.typed .. " " .. word
	return { text = agreed.text .. " " .. last, erase = Text.length(both), kind = agreed.kind, word = both }
end

--- What stands before the cursor as its last word is judged: the text up to it, the waiting signs after it (« . »,
--- « : »), and what its end tells; nil when nothing ends it yet.
local function finished(before, ended_by)
	local told = ENDS[ended_by]
	if told == nil then return nil end
	local signs = before:match(WAITING_END) or ""
	if signs ~= "" then told = Context.START end
	return before:sub(1, #before - #signs), signs, told or nil
end

--- What replaces the word that ends the text, now that an end of word follows it, or nil. A dot or a colon may go on
--- with a site, a file or an address: the word before it is judged at the space or the line that follows.
--- @param before string The text before the cursor, without the end of word just typed.
--- @param strength string quiet, normal or eager.
--- @param ended_by string|nil That end of word; a space when absent. « \n » for Enter and for a shortcut that sends,
---   « \t » for Tab.
--- @return table|nil { text, erase = characters before the cursor it takes the place of, kind, word = what was typed }
function Service:correct(before, strength, ended_by)
	local engine = self:engine_now()
	if not engine then return nil end
	local word_text, signs, told = finished(before, ended_by or " ")
	if not word_text or is_code(token_of(before)) then return nil end
	local text = tail(word_text)
	local context = self:context_of(text)
	if context.typed == "" or insisted(self, word_text, context.typed) then return nil end
	-- « bonjou. »: the sign may stand for a letter missed.
	local missed = signs ~= "" and engine:mend(text .. signs, told, strength, nil)
	if missed then
		local stood = (text .. signs):match("[^%s]+$")
		return { text = missed.text, erase = Text.length(stood), kind = missed.kind, word = stood }
	end
	local made = corrected(self, engine, text, context, strength, told)
	made = agreed_before(self, engine, text, context, made, strength, told) or made
	if made == nil or signs == "" then return made end
	return { text = made.text .. signs, erase = made.erase + #signs, kind = made.kind, word = made.word .. signs }
end

--- What the word being typed could be corrected to, to offer it: never a shorter word than one it may still become.
--- @return table|nil { text, erase, kind, word } as correct() gives it.
function Service:offer(before, strength)
	local engine = self:engine_now()
	if not engine or is_code(token_of(before)) then return nil end
	local typed = self:context_of(before).typed
	if Text.length(typed) < SHORTEST_OFFERED or insisted(self, before, typed) then return nil end
	local text = tail(before)
	local context = self:context_of(text)
	local made = corrected(self, engine, text, context, strength, nil)
	if made == nil or Text.length(made.text) >= Text.length(typed) then return made end
	local plain = self.letters:fold(self.letters:to_lower(typed))
	for _, other in ipairs(engine:suggest(context, strength)) do
		if self.letters:fold(self.letters:to_lower(other.text)):sub(1, #plain) == plain then return nil end
	end
	return made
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

--- The words the user often types after the one that ends the text, the most typed first; none but after one space.
--- @return table The texts.
function Service:next_words(before, count)
	local engine = self:engine_now()
	if not engine or not before:find("[^%s] $") then return {} end
	local previous = self:context_of(before).second
	local texts = {}
	if previous == Context.START or previous == Context.BREAK or previous == "" then return texts end
	for _, word in ipairs(self.user:followers(previous)) do
		if #texts == count then break end
		if engine:is_offered(word, "") then texts[#texts + 1] = engine:shown(word) end
	end
	return texts
end

--- Learns the word that ends the text: to call at an end of word, never in a private field. A word that a dot or a
--- colon follows waits as in correct(), and a part of a code teaches nothing.
--- @param ended_by string|nil That end of word; a space when absent.
--- @return boolean learned
function Service:learn(before, ended_by)
	local text = finished(before, ended_by or " ")
	if not text then return false end
	local token = token_of(text)
	local context = self:context_of(text)
	if context.typed == "" or is_code(token) or is_glued(token, context.typed) then return false end
	self.user:learn(context, context.typed)
	return true
end

--- The user took back a correction: the word typed is a word from now on.
function Service:keep(word)
	self.user:keep((word:gsub(WAITING_END, "")))
end

--- Forgets one learned word, or every one.
function Service:forget(word)
	if word then self.user:forget(word) else self.user:clear() end
end

--- The learned words, for the user to read.
function Service:learned()
	return self.user:list()
end

--- The days of the statistics to read (CountedWords:days_to_read).
function Service:counted_days(days)
	return self.counted:days_to_read(days)
end

--- Counts the words of one of those days (CountedWords:add_day).
--- @return boolean kept False when everything is to read again.
function Service:count_day(day, rows)
	return self.counted:add_day(day, rows)
end

--- Forgets the words of the statistics: they are off, or were erased.
function Service:forget_counted()
	self.counted:clear()
end

--- What the user's typing taught, as text to keep on this device.
function Service:save()
	return self.user:save()
end

return M
