--- common/dictionary/engine/words/host.lua

--- ==============================================================================
--- MODULE: Words In Context, The Windows Host's Requests (Shared)
--- DESCRIPTION:
--- What the Windows Lua host (lua_host.c, which also runs the export of the
--- layout editor) answers, one line for one line: the host only
--- carries them, the decisions are those of the words service (service.lua)
--- that macOS and Linux call in their own Lua. A request is « name TAB
--- fields »; a text in a field writes its tab, line break and backslash as
--- \t, \n and \\. An answer is « ok TAB fields », « none », or
--- « refused TAB why » for a request it cannot answer. The files it reads are
--- named by the request, in two folders the host is given: the data shipped
--- with the driver, and the words and next-word models this computer
--- downloaded (packed.lua).
--- Lua frees no memory during a question whose answer someone waits for: the
--- driver asks « rest » once it has the answer, and a piece is freed then.
--- ==============================================================================

local Service = require("dictionary.engine.words.service")
local Keys = require("dictionary.engine.words.data.keys")
local Replay = require("dictionary.engine.words.replay")
local Packed = require("dictionary.engine.words.packed")
local Inflate = require("dictionary.engine.words.data.inflate")
local Json = require("core.text.engine.json")

local M = {}

local UNESCAPED = { t = "\t", n = "\n", ["\\"] = "\\" }
local ESCAPED = { ["\t"] = "\\t", ["\n"] = "\\n", ["\\"] = "\\\\" }

--- The questions someone waits for the answer of.
local AWAITED = { correct = true, offer = true, suggest = true, next = true }

--- A text of a field, its signs written back.
function M.unescape(text)
	return (text:gsub("\\(.)", function(sign)
		local plain = UNESCAPED[sign]
		if not plain then error("an unknown escape in a request: \\" .. sign, 0) end
		return plain
	end))
end

--- A text for a field.
function M.escape(text)
	return (text:gsub("[\t\n\\]", ESCAPED))
end

local function fields_of(line)
	local out = {}
	for field in (line .. "\t"):gmatch("([^\t]*)\t") do out[#out + 1] = M.unescape(field) end
	return out
end

local function list(text)
	local out = {}
	for item in text:gmatch("[^,]+") do out[#out + 1] = item end
	return out
end

--- « letter,left,top,width,height;… » as the keys of a layout.
local function keys_of(text)
	local drawn = {}
	for key in text:gmatch("[^;]+") do
		local letter, left, top, width, height = key:match("^(.-),([%d.-]+),([%d.-]+),([%d.-]+),([%d.-]+)$")
		if not letter then error("a key that is no key: " .. key, 0) end
		drawn[#drawn + 1] = Keys.key(letter, tonumber(left), tonumber(top), tonumber(width), tonumber(height))
	end
	return Keys.new(drawn)
end

--- « ok », then each value as a field.
local function answer_list(values)
	local fields = { "ok" }
	for _, value in ipairs(values) do fields[#fields + 1] = M.escape(value) end
	return table.concat(fields, "\t")
end

local function answer(...)
	return answer_list({ ... })
end

--- A correction as « ok, text, characters erased, kind, what was typed », or « none ».
local function made_answer(made)
	if not made then return "none" end
	return answer(made.text, tostring(made.erase), made.kind, made.word)
end

--- The files a release offers of one kind (Packed.WORDS or Packed.MODELS), a field for each: its language, address,
--- size, SHA-256 and name once here, parted by tabs. None without a version, for a build that no release publishes.
local function offers_of(kind, listed, version)
	local out = {}
	for _, offer in ipairs(kind.offers(listed, version ~= "" and version or nil)) do
		local name = kind.packed and Packed.packed_name(offer.code, offer.sha256) or offer.name
		out[#out + 1] = table.concat({ offer.code, offer.url, tostring(offer.bytes), offer.sha256, name }, "\t")
	end
	return out
end

--- Frees a piece of the memory, between two questions: one step of the collector, a third of a millisecond in the
--- middle. A whole collection inside a question would hold its answer for 10 to 30 ms, and one started late would
--- double the memory of the process.
--- @return string answer
local function rest()
	collectgarbage("step", 0)
	return answer()
end

--- The fields from one on, the empty one of a request that has none left out.
local function rest_of(f, from)
	local out = {}
	for i = from, #f do if f[i] ~= "" then out[#out + 1] = f[i] end end
	return out
end

--- « on » or « off » as a boolean.
local function switch(name, value)
	if value ~= "on" and value ~= "off" then error(name .. " is on or off: " .. tostring(value), 0) end
	return value == "on"
end

--- What a request finds: the service once it is open, and the files it names.
local function host_of(read_data, read_words)
	local host = { service = nil, replay = nil, read_data = read_data }
	--- The text of a file, of the data unless `read` says otherwise; raises why there is none.
	function host.must(name, read)
		local text, why = (read or read_data)(name)
		if not text then error(why, 0) end
		return text
	end
	function host.packed(name) return host.must(name, read_words) end
	function host.opened()
		if not host.service then error("no open request yet", 0) end
		return host.service
	end
	return host
end

--- The requests that open the service and give it its words.
local function word_requests(host)
	local service, must = host.opened, host.must
	return {
		-- open, the keys of the layout, the words the user's typing taught, the files of the letters and of the rules:
		-- the service, without a language yet.
		open = function(f)
			host.service = Service.new({ charset = must(f[4]), rules = must(f[5]), keys = keys_of(f[2]), saved = f[3] })
			return answer()
		end,
		load = function(f)
			service():add_language(f[2], must(f[3]), must(f[4]))
			return answer()
		end,
		-- The file a driver downloaded and checked, by its name in the folder of the words (Packed.packed_name).
		["load-packed"] = function(f)
			service():add_packed(f[2], Inflate.gunzip(host.packed(f[3]), Packed.UNPACKED_MOST))
			return answer()
		end,
		offers = function(f) return answer_list(offers_of(Packed.WORDS, Json.decode(must(f[3])), f[2])) end,
		unload = function(f)
			service():remove_language(f[2])
			return answer()
		end,
		languages = function(f)
			service():set_languages(list(f[2]), list(f[3] or ""))
			return answer()
		end,
	}
end

--- The requests of the next-word models (next_word.lua): a driver downloads a model as it comes, and the host reads
--- it from the folder of the words, once the words of its language are loaded.
local function model_requests(host)
	local service, must = host.opened, host.must
	return {
		["model-offers"] = function(f) return answer_list(offers_of(Packed.MODELS, Json.decode(must(f[3])), f[2])) end,
		-- A model the reader refuses is « refused » with its line, and the words rank by the counts alone.
		["load-model"] = function(f)
			local done, why = service():add_model(f[2], host.packed(f[3]))
			if not done then return "refused\t" .. M.escape(why) end
			return answer()
		end,
		["unload-model"] = function(f)
			service():remove_model(f[2])
			return answer()
		end,
		-- Reads the sentence before the cursor with the model, after a word and off the key press: « none » when it
		-- was read already or no model weighs its words.
		prepare = function(f)
			return service():prepare_next(f[2]) and answer() or "none"
		end,
	}
end

--- The requests that set the keys and what the user chose.
local function choice_requests(host)
	local service, must = host.opened, host.must
	return {
		keys = function(f)
			service():set_keys(keys_of(f[2]))
			return answer()
		end,
		-- « on » or « off »: whether the words are made to agree with each other, a setting of the user.
		grammar = function(f)
			service():set_grammar(switch("grammar", f[2]))
			return answer()
		end,
		-- The keys of a computer layout by its id: none for a layout whose keys are not known.
		keyboard = function(f)
			service():set_keys(Keys.of_rows(Json.decode(must(f[3])).layouts[f[2]] or {}))
			return answer()
		end,
		-- « code=character » for each key of the board: what the keys of the system's own layout type.
		["typed-keys"] = function(f)
			local typed = {}
			for i = 3, #f do
				local code, letter = f[i]:match("^(%w+)=(.+)$")
				if not code then error("a key that is no key: " .. f[i], 0) end
				typed[code] = letter
			end
			service():set_keys(Keys.of_board(Json.decode(must(f[2])).board, typed))
			return answer()
		end,
		-- « on » and the file of the coarse words that nothing writes, or « off ».
		coarse = function(f)
			service():set_coarse(switch("coarse", f[2]) and Json.decode(must(f[3])).languages or {})
			return answer()
		end,
		-- How many times a word is typed before it is offered.
		times = function(f)
			service():set_learn_times(tonumber(f[2]) or error("times is a number: " .. tostring(f[2]), 0))
			return answer()
		end,
	}
end

--- The requests about what is typed, and about what the user's typing taught.
local function typing_requests(host)
	local service = host.opened
	return {
		correct = function(f)
			return made_answer(service():correct(f[3], f[2], f[4]))
		end,
		-- What the word being typed could be corrected to, for a driver that only offers.
		offer = function(f)
			return made_answer(service():offer(f[3], f[2]))
		end,
		-- The words that often follow the one the text ends with, after a space.
		next = function(f)
			return answer_list(service():next_words(f[3], tonumber(f[2])))
		end,
		-- A letter is erased from the text before the cursor.
		erased = function(f)
			service():erased(f[2])
			return answer()
		end,
		suggest = function(f)
			return answer_list(service():suggest(f[4], f[2], tonumber(f[3])))
		end,
		-- « none » when the text teaches nothing: a part of an address, a word whose end still waits.
		learn = function(f)
			return service():learn(f[2], f[3]) and answer() or "none"
		end,
		keep = function(f)
			service():keep(f[2])
			return answer()
		end,
		forget = function(f)
			service():forget(f[2])
			return answer()
		end,
		rest = rest,
		-- The days of the statistics that hold words, the newest first: those to read are answered.
		["counted-days"] = function(f)
			return answer_list(service():counted_days(rest_of(f, 2)))
		end,
		-- A day, then each word it holds and how many times: « none » when everything is to read again.
		["counted-day"] = function(f)
			local rows = {}
			for i = 3, #f, 2 do
				rows[#rows + 1] = { f[i], tonumber(f[i + 1]) or error("a word counted without a number", 0) }
			end
			return service():count_day(f[2], rows) and answer() or "none"
		end,
		["counted-forget"] = function()
			service():forget_counted()
			return answer()
		end,
		learned = function() return answer_list(service():learned()) end,
		save = function() return answer(service():save()) end,
	}
end

--- The shared questions of test-word-context.cjs, read from the catalog the host is given as its data.
local function replay_requests(host)
	return {
		["replay-open"] = function(f)
			host.replay = Replay.new(function(name) return host.read_data(name) end, list(f[2]))
			return answer()
		end,
		replay = function(f, line)
			if not host.replay then error("no replay-open yet", 0) end
			return host.replay(line:sub(#"replay\t" + 1))
		end,
	}
end

--- The requests, by name; each answers the fields after its name.
local function requests(read_data, read_words)
	local host, named = host_of(read_data, read_words), {}
	for _, group in ipairs({ word_requests, model_requests, choice_requests, typing_requests, replay_requests }) do
		for name, request in pairs(group(host)) do named[name] = request end
	end
	return named
end

--- The handler of one host: request line in, answer line out.
--- @param read_data function read_data(name): the text of a file of the data folder, or nil and why.
--- @param read_words function read_words(name): the bytes of a file of the downloaded words, or nil and why.
--- @return function
function M.new(read_data, read_words)
	local named = requests(read_data, read_words)
	return function(line)
		local name = line:match("^[^\t]*")
		local request = named[name]
		if not request then return "refused\tunknown request " .. name end
		if AWAITED[name] then collectgarbage("stop") end
		local ok, result = pcall(function() return request(name == "replay" and {} or fields_of(line), line) end)
		if AWAITED[name] then collectgarbage("restart") end
		if not ok then return "refused\t" .. M.escape(tostring(result)) end
		return result
	end
end

return M
