--- common/dictionary/engine/words/replay.lua

--- ==============================================================================
--- MODULE: Words In Context, Replay Of The Shared Questions (Shared)
--- DESCRIPTION:
--- Answers the lines of ReplayContextCases.java (« operation TAB arguments »,
--- one answer line each) with the Lua word engine, so that every engine of the
--- computers is held to the Java one by the same questions: Lua 5.4 and LuaJIT
--- through tests/common/integration/replay_context_cases.lua, and the Windows
--- word engine host through its replay request. It reads the catalog through
--- the function it is given.
--- ==============================================================================

local Letters = require("dictionary.engine.words.data.letters")
local Rules = require("dictionary.engine.words.data.rules")
local Context = require("dictionary.engine.words.context")
local Vocabulary = require("dictionary.engine.words.data.vocabulary")
local Keys = require("dictionary.engine.words.data.keys")
local UserWords = require("dictionary.engine.words.user_words")
local Engine = require("dictionary.engine.words.engine")
local Text = require("dictionary.engine.words.text")
local TableUtil = require("core.text.engine.table_util")

local M = {}

local function fields_of(line)
	local out = {}
	for field in (line .. "\t"):gmatch("([^\t]*)\t") do out[#out + 1] = field end
	return out
end

local function split(text, sign)
	local out = {}
	for part in (text .. sign):gmatch("([^" .. sign .. "]*)" .. sign) do out[#out + 1] = part end
	return out
end

--- A character, or « U+002C » for one that parts the fields.
local function character(field)
	if field:sub(1, 2) == "U+" then return Text.utf8(tonumber(field:sub(3), 16)) end
	return field
end

--- Reads « letter,left,top,width,height[,shifted];… ».
local function keyboard(text)
	local keys = {}
	for _, key in ipairs(split(text, ";")) do
		local f = split(key, ",")
		local drawn = Keys.key(character(f[1]), tonumber(f[2]), tonumber(f[3]), tonumber(f[4]), tonumber(f[5]))
		if #f > 5 then
			-- Java's Key.typing keeps where the finger falls, measured from the middle.
			local fr = Text.fround
			local right = fr(fr(drawn.aim_x - drawn.left) - fr(drawn.width / 2))
			local below = fr(fr(drawn.aim_y - drawn.top) - fr(drawn.height / 2))
			drawn = Keys.key(drawn.letter, drawn.left, drawn.top, drawn.width, drawn.height, character(f[6]), right, below)
		end
		keys[#keys + 1] = drawn
	end
	return Keys.new(keys)
end

local function named(state, list)
	local out = {}
	for _, name in ipairs(split(list, ",")) do
		if name ~= "" then out[#out + 1] = assert(state.few[name] or state.languages[name], name) end
	end
	return out
end

--- A whole text that a line holds in one field: its line breaks and its tabs have signs of their own.
local function whole(field) return (field:gsub("\30", "\n"):gsub("\31", "\t")) end

local function floats(text)
	local out = {}
	for _, number in ipairs(split(text, ",")) do out[#out + 1] = Text.fround(tonumber(number)) end
	return out
end

--- The touches that wrote nothing, « at,x,y,erased;… ».
local function strays(f)
	local out = {}
	if #f < 11 or f[11] == "" then return out end
	for _, stray in ipairs(split(f[11], ";")) do
		local part = split(stray, ",")
		out[#out + 1] = { at = tonumber(part[1]), x = Text.fround(tonumber(part[2])), y = Text.fround(tonumber(part[3])),
			erased = part[4] }
	end
	return out
end

local function touches(f)
	if #f < 7 or f[7] == "" then return nil end
	return floats(f[7])
end

--- The letters expected at least one time in twenty, most likely first.
local function likeliest(shares)
	local order = TableUtil.sorted_keys(shares, function(a, b)
		if shares[a] == shares[b] then return Text.code(a) < Text.code(b) end
		return shares[a] > shares[b]
	end)
	local out = {}
	local least = Text.fround(0.05)
	for _, letter in ipairs(order) do
		if shares[letter] >= least then out[#out + 1] = letter end
	end
	return table.concat(out)
end

--- The scores a walk through all the words gives to some of them; each word must be known and come once.
local function visited(vocabulary, asked)
	local found, count = {}, 0
	vocabulary:each(function(text, score)
		if not vocabulary:knows(text) then error("not a known word: " .. text) end
		if found[text] ~= nil then error("twice: " .. text) end
		found[text] = score
		count = count + 1
	end)
	local out = { count > 100000 and "many" or tostring(count) }
	for _, word in ipairs(asked) do
		local score = found[word]
		out[#out + 1] = word .. " " .. (score == nil and "null" or tostring(score))
	end
	return table.concat(out, "|")
end

local function context_of(state, text, language)
	return Context.of(text, state.rules:elisions(language), state.rules:shortened(language), state.letters)
end

--- The engine that answers the questions of a line; one serves every question it would answer alike, since an
--- engine keeps nothing but what it already found out.
local function engine_for(state, f)
	local key = table.concat({ f[2], f[3], f[4] }, "\t")
	local engine = state.engines[key]
	if not engine or engine.user ~= state.user or engine.neighbors ~= state.keyboards[f[4]] then
		engine = Engine.new(state.letters, state.rules, named(state, f[2]), named(state, f[3]), state.keyboards[f[4]], state.user)
		state.engines[key] = engine
	end
	return engine
end

local function next_of(f)
	if #f > 8 and f[9] ~= "" then return f[9] end
	return nil
end

--- The coarse words of each language, « fr=un,deux;en=one ».
local function coarse_of(text)
	local out = {}
	for _, list in ipairs(text == "" and {} or split(text, ";")) do
		local code, words = list:match("^([^=]+)=(.+)$")
		out[code] = split(words, ",")
	end
	return out
end

local function made(correction)
	if correction == nil then return "" end
	return correction.kind .. "|" .. correction.text
end

--- What each operation of a line answers, by its name.
local OPERATIONS = {
	keyboard = function(state, f)
		state.keyboards[f[2]] = keyboard(f[3])
		return ""
	end,
	rules = function(state, f)
		state.rules = Rules.new(whole(f[2]))
		state.user = UserWords.new(state.letters, state.rules)
		return ""
	end,
	-- A language of a few words stands in place of the whole one until « forget-all »; damaged files are refused.
	vocabulary = function(state, f)
		local taken, words = pcall(Vocabulary.new, whole(f[3]), whole(f[4]), state.letters)
		if not taken then return "refused" end
		state.few[f[2]] = words
		state.engines = {}
		return ""
	end,
	accepts = function(state, f)
		local languages = named(state, f[2])
		local taken = pcall(Engine.new, state.letters, state.rules, languages, languages, Keys.new({}), state.user)
		return taken and "accepted" or "refused"
	end,
	saved = function(state) return (state.user:save():gsub("\n$", ""):gsub("\n", "|"):gsub("\t", "\31")) end,
	["forget-all"] = function(state)
		state.rules = state.shipped
		state.few = {}
		state.engines = {}
		state.user = UserWords.new(state.letters, state.rules)
		state.grammar = true
		state.coarse = {}
		return ""
	end,
	coarse = function(state, f)
		state.coarse = coarse_of(f[2])
		return ""
	end,
	grammar = function(state, f)
		if f[2] ~= "on" and f[2] ~= "off" then error("on or off: " .. tostring(f[2])) end
		state.grammar = f[2] == "on"
		return ""
	end,
	learn = function(state, f)
		state.user:learn(context_of(state, f[3], f[2]), f[4])
		return ""
	end,
	keep = function(state, f)
		state.user:keep(f[2])
		return ""
	end,
	forget = function(state, f)
		state.user:forget(f[2])
		return ""
	end,
	reload = function(state)
		local saved = state.user:save()
		state.user = UserWords.new(state.letters, state.rules)
		state.user:load(saved)
		return ""
	end,
	words = function(state) return table.concat(state.user:list(), "|") end,
	each = function(state, f) return visited(state.few[f[2]] or state.languages[f[2]], split(f[3], ",")) end,
	context = function(state, f)
		local read_context = context_of(state, f[3], f[2])
		return read_context.first .. "|" .. read_context.second .. "|" .. read_context.typed
	end,
	["min-times"] = function(state, f)
		state.user:set_min_times(tonumber(f[2]))
		return ""
	end,
	correct = function(state, f, engine, context)
		local beyond = nil
		if #f > 9 and f[10] ~= "" then beyond = f[10] end
		return made(engine:correct(context, next_of(f), beyond, f[5], touches(f), strays(f)))
	end,
	mend = function(state, f, engine) return made(engine:mend(f[6], next_of(f), f[5], touches(f))) end,
	join = function(state, f, engine, context) return made(engine:join(context, next_of(f), f[5])) end,
	["language-of"] = function(_, _, engine, context) return engine:language_of(context) or "" end,
	["next-letters"] = function(_, _, engine, context) return likeliest(engine:next_letters(context)) end,
	alternatives = function(state, f, engine, context)
		return table.concat(engine:alternatives(context, tonumber(f[8])), "|")
	end,
	suggest = function(state, f, engine, context)
		local count = nil
		if #f > 7 and f[8] ~= "" then count = tonumber(f[8]) end
		local texts = {}
		for _, offer in ipairs(engine:suggest(context, f[5], count)) do texts[#texts + 1] = offer.text end
		return table.concat(texts, "|")
	end,
}

--- The operations that ask an engine, from the place of a text.
local ASKED = { correct = true, mend = true, join = true, ["next-letters"] = true, alternatives = true, suggest = true,
	["language-of"] = true }

local function answer(state, f)
	local operation = OPERATIONS[f[1]]
	if not operation then error("unknown operation " .. f[1]) end
	if not ASKED[f[1]] then return operation(state, f) end
	local engine = engine_for(state, f)
	engine:set_grammar(state.grammar)
	engine:set_coarse(state.coarse)
	return operation(state, f, engine, context_of(state, f[6], split(f[2], ",")[1]))
end

--- @param read function read(name): the text of a file of the catalog (« common/charset.txt »), or nil.
--- @param names table « fr=french », … : the languages, and their folders in the catalog.
--- @return function answer(line): the answer of one line
function M.new(read, names)
	local function must(name) return assert(read(name), "the catalog has no " .. name) end
	local letters = Letters.new(must("common/charset.txt"))
	local rules = Rules.new(must("languages/context.toml"))
	local state = { letters = letters, shipped = rules, rules = rules, few = {}, user = UserWords.new(letters, rules), languages = {}, keyboards = {},
		engines = {}, grammar = true, coarse = {} }
	for _, named_language in ipairs(names) do
		local code, folder = named_language:match("^([^=]+)=(.+)$")
		local words = read("common/dictionaries/" .. code .. ".txt") or must("languages/" .. folder .. "/words.txt")
		state.languages[code] = Vocabulary.new(words, must("languages/" .. folder .. "/context.txt"), letters)
	end
	return function(line) return answer(state, fields_of(line)) end
end

return M
