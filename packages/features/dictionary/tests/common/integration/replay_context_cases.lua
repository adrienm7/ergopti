--- dictionary/tests/integration/replay_context_cases.lua

--- ==============================================================================
--- MODULE: Replay Of The Shared Word Cases (Lua)
--- DESCRIPTION:
--- Answers the lines of ReplayContextCases.java with the Lua word engine of
--- macOS and Linux: test-word-context.cjs gives it the same lines as the Java
--- and Swift engines, and fails on the first answer that differs. Runs on Lua
--- 5.4 and on LuaJIT.
---
--- USAGE: lua replay_context_cases.lua <engine> <generated> <shared> <catalog> fr=french … < lines
--- ==============================================================================

local folders = { assert(arg[1], "the folder of the engine"), assert(arg[2], "the folder of its generated modules") }
local shared = assert(arg[3], "the shared folder of the drivers, for the modules the engine borrows")
local catalog = assert(arg[4], "the catalog folder")

local function loader(path)
	local file = io.open(path, "rb")
	if not file then return nil end
	file:close()
	return assert(loadfile(path))
end

-- The engine's modules come from the package, the others from the drivers' shared tree, as the mounts place them.
local function searcher(name)
	local leaf = name:match("^dictionary%.engine%.words%.([%w_]+)$")
	if not leaf then return loader(shared .. "/" .. name:gsub("%.", "/") .. ".lua") end
	for _, folder in ipairs(folders) do
		local found = loader(folder .. "/" .. leaf .. ".lua")
		if found then return found end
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

for i = 5, #arg do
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

--- The engine that answers the questions of a line; one serves every question it would answer alike, since an
--- engine keeps nothing but what it already found out.
local function engine_for(f)
	local key = table.concat({ f[2], f[3], f[4] }, "\t")
	local engine = engines[key]
	if not engine or engine.user ~= user or engine.neighbors ~= keyboards[f[4]] then
		engine = Engine.new(letters, rules, named(f[2]), named(f[3]), keyboards[f[4]], user)
		engines[key] = engine
	end
	return engine
end

local function next_of(f)
	if #f > 8 and f[9] ~= "" then return f[9] end
	return nil
end

local function made(correction)
	if correction == nil then return "" end
	return correction.kind .. "|" .. correction.text
end

--- What each operation of a line answers, by its name.
local OPERATIONS = {
	keyboard = function(f)
		keyboards[f[2]] = keyboard(f[3])
		return ""
	end,
	["forget-all"] = function()
		user = UserWords.new(letters, rules)
		return ""
	end,
	learn = function(f)
		user:learn(context_of(f[3], f[2]), f[4])
		return ""
	end,
	keep = function(f)
		user:keep(f[2])
		return ""
	end,
	forget = function(f)
		user:forget(f[2])
		return ""
	end,
	reload = function()
		local saved = user:save()
		user = UserWords.new(letters, rules)
		user:load(saved)
		return ""
	end,
	words = function() return table.concat(user:list(), "|") end,
	each = function(f) return visited(languages[f[2]], split(f[3], ",")) end,
	context = function(f)
		local read_context = context_of(f[3], f[2])
		return read_context.first .. "|" .. read_context.second .. "|" .. read_context.typed
	end,
	["min-times"] = function(f)
		user:set_min_times(tonumber(f[2]))
		return ""
	end,
	correct = function(f, engine, context)
		local beyond = nil
		if #f > 9 and f[10] ~= "" then beyond = f[10] end
		return made(engine:correct(context, next_of(f), beyond, f[5], touches(f), strays(f)))
	end,
	mend = function(f, engine) return made(engine:mend(f[6], next_of(f), f[5], touches(f))) end,
	join = function(f, engine, context) return made(engine:join(context, next_of(f), f[5])) end,
	["next-letters"] = function(_, engine, context) return likeliest(engine:next_letters(context)) end,
	alternatives = function(f, engine, context)
		return table.concat(engine:alternatives(context, tonumber(f[8])), "|")
	end,
	suggest = function(f, engine, context)
		local count = nil
		if #f > 7 and f[8] ~= "" then count = tonumber(f[8]) end
		local texts = {}
		for _, offer in ipairs(engine:suggest(context, f[5], count)) do texts[#texts + 1] = offer.text end
		return table.concat(texts, "|")
	end,
}

--- The operations that ask an engine, from the place of a text.
local ASKED = { correct = true, mend = true, join = true, ["next-letters"] = true, alternatives = true, suggest = true }

local function answer(f)
	local operation = OPERATIONS[f[1]]
	if not operation then error("unknown operation " .. f[1]) end
	if not ASKED[f[1]] then return operation(f) end
	return operation(f, engine_for(f), context_of(f[6], split(f[2], ",")[1]))
end

io.stdout:setvbuf("full")
for line in io.stdin:lines() do
	io.stdout:write(answer(fields_of(line)), "\n")
end
io.stdout:flush()
