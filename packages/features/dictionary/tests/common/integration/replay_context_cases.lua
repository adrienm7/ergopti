--- packages/features/dictionary/tests/common/integration/replay_context_cases.lua

--- ==============================================================================
--- MODULE: Replay Of The Shared Word Cases (Lua)
--- DESCRIPTION:
--- Answers the lines of ReplayContextCases.java with the Lua word engine of
--- macOS and Linux: test-word-context.cjs gives it the same lines as the Java
--- and Swift engines, and fails on the first answer that differs. Runs on Lua
--- 5.4 and on LuaJIT.
---
--- USAGE: lua replay_context_cases.lua <package> <catalog> fr=french … < lines
--- ==============================================================================

local package_dir = assert(arg[1], "the dictionary package folder")
local catalog = assert(arg[2], "the catalog folder")

-- The engine's modules come from the package as the drivers' mount places them.
local function searcher(name)
	local leaf = name:match("^dictionary%.engine%.words%.([%w_]+)$")
	if not leaf then return nil end
	for _, folder in ipairs({ "/src/common/engine/words/", "/_generated/common/engine/words/" }) do
		local path = package_dir .. folder .. leaf .. ".lua"
		local file = io.open(path, "rb")
		if file then
			file:close()
			return assert(loadfile(path))
		end
	end
	return nil
end
table.insert(package.searchers or package.loaders, 2, searcher)

local Letters = require("dictionary.engine.words.letters")
local Rules = require("dictionary.engine.words.rules")
local Context = require("dictionary.engine.words.context")
local Vocabulary = require("dictionary.engine.words.vocabulary")
local Keys = require("dictionary.engine.words.keys")
local UserWords = require("dictionary.engine.words.user_words")
local Engine = require("dictionary.engine.words.engine")
local Text = require("dictionary.engine.words.text")

local function read(path)
	local file = assert(io.open(path, "rb"))
	local text = file:read("*a")
	file:close()
	return text
end

local function exists(path)
	local file = io.open(path, "rb")
	if file then file:close() end
	return file ~= nil
end

local letters = Letters.new(read(catalog .. "/common/charset.txt"))
local rules = Rules.new(read(catalog .. "/languages/context.toml"))
local user = UserWords.new(letters, rules)
local languages, keyboards, engines = {}, {}, {}

for i = 3, #arg do
	local code, folder = arg[i]:match("^([^=]+)=(.+)$")
	local shipped = catalog .. "/common/dictionaries/" .. code .. ".txt"
	local words = exists(shipped) and shipped or (catalog .. "/languages/" .. folder .. "/words.txt")
	languages[code] = Vocabulary.new(read(words), read(catalog .. "/languages/" .. folder .. "/context.txt"), letters)
end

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

local function named(list)
	local out = {}
	for _, name in ipairs(split(list, ",")) do
		if name ~= "" then out[#out + 1] = assert(languages[name], name) end
	end
	return out
end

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
	local order = {}
	for letter in pairs(shares) do order[#order + 1] = letter end
	table.sort(order, function(a, b)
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

local function context_of(text, language)
	return Context.of(text, rules:elisions(language), rules:shortened(language), letters)
end

local function answer(f)
	local op = f[1]
	if op == "keyboard" then
		keyboards[f[2]] = keyboard(f[3])
		return ""
	elseif op == "forget-all" then
		user = UserWords.new(letters, rules)
		return ""
	elseif op == "learn" then
		user:learn(context_of(f[3], f[2]), f[4])
		return ""
	elseif op == "keep" then
		user:keep(f[2])
		return ""
	elseif op == "forget" then
		user:forget(f[2])
		return ""
	elseif op == "reload" then
		local saved = user:save()
		user = UserWords.new(letters, rules)
		user:load(saved)
		return ""
	elseif op == "words" then
		return table.concat(user:list(), "|")
	elseif op == "each" then
		return visited(languages[f[2]], split(f[3], ","))
	elseif op == "context" then
		local read_context = context_of(f[3], f[2])
		return read_context.first .. "|" .. read_context.second .. "|" .. read_context.typed
	elseif op == "min-times" then
		user:set_min_times(tonumber(f[2]))
		return ""
	end
	local first_language = split(f[2], ",")[1]
	local context = context_of(f[6], first_language)
	-- An engine keeps nothing but what it already found out: one serves every question it would answer alike.
	local key = table.concat({ f[2], f[3], f[4] }, "\t")
	local engine = engines[key]
	if not engine or engine.user ~= user or engine.neighbors ~= keyboards[f[4]] then
		engine = Engine.new(letters, rules, named(f[2]), named(f[3]), keyboards[f[4]], user)
		engines[key] = engine
	end
	local strength = f[5]
	if op == "correct" or op == "mend" or op == "join" then
		local next_word = (#f > 8 and f[9] ~= "") and f[9] or nil
		local made
		if op == "join" then made = engine:join(context, next_word, strength)
		elseif op == "mend" then made = engine:mend(f[6], next_word, strength, touches(f))
		else
			local beyond = (#f > 9 and f[10] ~= "") and f[10] or nil
			made = engine:correct(context, next_word, beyond, strength, touches(f), strays(f))
		end
		return made == nil and "" or (made.kind .. "|" .. made.text)
	elseif op == "next-letters" then
		return likeliest(engine:next_letters(context))
	elseif op == "alternatives" then
		return table.concat(engine:alternatives(context, tonumber(f[8])), "|")
	elseif op == "suggest" then
		local count = (#f > 7 and f[8] ~= "") and tonumber(f[8]) or nil
		local texts = {}
		for _, offer in ipairs(engine:suggest(context, strength, count)) do texts[#texts + 1] = offer.text end
		return table.concat(texts, "|")
	end
	error("unknown operation " .. op)
end

io.stdout:setvbuf("full")
for line in io.stdin:lines() do
	io.stdout:write(answer(fields_of(line)), "\n")
end
io.stdout:flush()
