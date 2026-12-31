--- common/dictionary/engine/words/data/next_word.lua

--- ==============================================================================
--- MODULE: Next Word Model Reader (Shared)
--- DESCRIPTION:
--- Reads the next-word model of a language (next_word.bin, written by
--- train-next-word.py and described in next-word-model.md) and weighs again
--- the words the counts propose: each one takes half of what the model says of
--- it after the words of the sentence, half of what the counts say.
---
--- FEATURES & RATIONALE:
--- 1. A model is refused whole, with a line that says why: one of another
---    format, cut short, damaged, or numbering other words than the list of its
---    language. The words then rank by the counts alone, as without a model.
--- 2. Only the words the counts rank first are weighed again: those keep the
---    whole gain of the model (next-word-model.md) at a small part of its cost.
--- 3. One step of the model for each word of the sentence, kept: a sentence one
---    word longer costs one step, and the same sentence asked again none. The
---    step can run after the word, so that a key press never waits for it.
--- 4. Plain Lua 5.4 and LuaJIT alike: no string.unpack, no bit operations; the
---    hash of the words is exact in a double. Outside dictionary.engine.words,
---    which Linux runs interpreted, so that LuaJIT compiles this one.
--- ==============================================================================

local M = {}
local Model = {}
Model.__index = Model

local byte, exp, floor, huge = string.byte, math.exp, math.floor, math.huge

local MAGIC = "ENW1"
local WORDS_PIN_BYTES = 32
local HEADER_NUMBERS = 5
--- The format read; train-next-word.py's FORMAT_VERSION.
M.FORMAT = 3
--- The first numbers of the model, before the words of the list: a word no list has, the start of a sentence, what
--- cuts it (Context.START and Context.BREAK).
local MARKS = { [""] = 0, ["^"] = 1, ["#"] = 2 }
local MARKS_COUNT = 3
--- words_hash, as train-next-word.py computes it.
local HASH_BASE = 257
local HASH_PRIME = 4294967291
--- Layers wider than this are no model of ours: refused before anything is decoded.
local WIDEST = 1024
--- How many numbers are decoded between two calls of the step given to read.
local SLICE = 16384




-- ===================================
-- ===================================
-- ======= 1/ Reading ================
-- ===================================
-- ===================================

local function u32(data, at)
	local a, b, c, d = byte(data, at, at + 3)
	return ((d * 256 + c) * 256 + b) * 256 + a
end

--- A little-endian float of four bytes; nil for an infinity or a number that is none.
local function f32(data, at)
	local a, b, c, d = byte(data, at, at + 3)
	local exponent = (d % 128) * 2 + floor(c / 128)
	if exponent == 255 then return nil end
	local mantissa = ((c % 128) * 256 + b) * 256 + a
	local value
	if exponent == 0 then value = mantissa * 2.0 ^ -149 else value = (mantissa + 8388608) * 2.0 ^ (exponent - 150) end
	return d >= 128 and -value or value
end

--- The hash of the words of a list, one a line, that a model names in its header.
--- @param words table The words, from 1.
--- @param count integer How many of them the model numbers.
--- @param step function|nil Called now and then, to give the hand back.
--- @return integer
function M.hash(words, count, step)
	local value = 0
	for i = 1, count do
		local word = words[i]
		if i > 1 then value = (value * HASH_BASE + 10) % HASH_PRIME end
		for j = 1, #word do value = (value * HASH_BASE + byte(word, j)) % HASH_PRIME end
		if step and i % 2048 == 0 then step() end
	end
	return value
end

--- The bytes a model of these sizes holds.
local function size_of(count, embedding, hidden)
	local header = #MAGIC + WORDS_PIN_BYTES + 4 * HEADER_NUMBERS
	local matrices = 0
	for _, rows_cols in ipairs({ { count, embedding }, { 3 * hidden, embedding }, { 3 * hidden, hidden },
		{ embedding, hidden } }) do
		matrices = matrices + rows_cols[1] * (4 + rows_cols[2])
	end
	return header + matrices + 4 * (6 * hidden + embedding + count)
end

--- Reads the numbers of a model in order, a slice at a time.
local function reader(data, at, step)
	local self = { at = at, done = 0 }
	function self.tick(numbers)
		self.done = self.done + numbers
		if step and self.done >= SLICE then
			self.done = 0
			step()
		end
	end
	function self.floats(n)
		local out = {}
		for i = 1, n do
			local value = f32(data, self.at)
			if value == nil then error("damaged", 0) end
			out[i] = value
			self.at = self.at + 4
		end
		self.tick(n)
		return out
	end
	--- A matrix as its rows, each row decoded.
	function self.rows(rows, cols)
		local scales, out = self.floats(rows), {}
		for r = 1, rows do
			local line, from, scale = {}, self.at - 1, scales[r]
			for c = 1, cols do
				local v = byte(data, from + c)
				if v > 127 then v = v - 256 end
				line[c] = v * scale
			end
			out[r] = line
			self.at = self.at + cols
			self.tick(cols)
		end
		return out
	end
	--- The embeddings stay in the file, a row decoded when it is read.
	function self.kept(rows, cols)
		local scales = self.floats(rows)
		local from = self.at
		self.at = self.at + rows * cols
		return scales, from
	end
	return self
end

--- Why the header of a model refuses it for these words, or nil and its sizes.
local function refusal(data, words, count, step)
	local numbers = #MAGIC + WORDS_PIN_BYTES + 1
	if #data < numbers + 4 * HEADER_NUMBERS - 1 or data:sub(1, #MAGIC) ~= MAGIC then
		return "not a next-word model"
	end
	local size, embedding, hidden, version, hashed = u32(data, numbers), u32(data, numbers + 4), u32(data, numbers + 8),
		u32(data, numbers + 12), u32(data, numbers + 16)
	if version ~= M.FORMAT then
		return ("a next-word model of format %d, this version reads format %d"):format(version, M.FORMAT)
	end
	local narrow = embedding >= 1 and embedding <= WIDEST and hidden >= 1 and hidden <= WIDEST
	if not narrow or size ~= MARKS_COUNT + count or #data ~= size_of(size, embedding, hidden) then
		return "a next-word model cut short or of other sizes"
	end
	if hashed ~= M.hash(words, count, step) then return "a next-word model of other words than this language's" end
	return nil, { size = size, embedding = embedding, hidden = hidden, from = numbers + 4 * HEADER_NUMBERS }
end

--- Reads a model for the words of its language, or says why it is refused.
--- @param data string The bytes of next_word.bin.
--- @param words table The words of the language's context.txt, in order, from 1; more may follow.
--- @param count integer How many of them context.txt numbers.
--- @param place_of function word -> its place in words, from 0, or -1.
--- @param options table { mixed = the model's share when mixed with the counts, step = function|nil called now and
---   then while it reads }
--- @return table|nil model, string|nil why it is refused
function M.read(data, words, count, place_of, options)
	if type(data) ~= "string" or type(words) ~= "table" or type(place_of) ~= "function" then
		error("next word: the bytes, the words and their places", 2)
	end
	local mixed = options.mixed
	if type(mixed) ~= "number" or mixed < 0 or mixed > 1 then error("next word: a share mixed between 0 and 1", 2) end
	local why, sizes = refusal(data, words, count, options.step)
	if why then return nil, why end
	local size, embedding, hidden = sizes.size, sizes.embedding, sizes.hidden
	local read = reader(data, sizes.from, options.step)
	local done, model = pcall(function()
		local scales, from = read.kept(size, embedding)
		local self = setmetatable({ data = data, size = size, embedding = embedding, hidden = hidden,
			scales = scales, from = from, words = count, place_of = place_of, mixed = mixed }, Model)
		self.input = read.rows(3 * hidden, embedding)
		self.recurrent = read.rows(3 * hidden, hidden)
		self.project = read.rows(embedding, hidden)
		self.input_bias, self.recurrent_bias = read.floats(3 * hidden), read.floats(3 * hidden)
		self.project_bias, self.bias = read.floats(embedding), read.floats(size)
		local zero = {}
		for j = 1, hidden do zero[j] = 0 end
		-- The states of the sentence read last: states[i] after its i-th number.
		self.numbers, self.states = {}, { [0] = zero }
		return self
	end)
	if not done then
		if model == "damaged" then return nil, "a damaged next-word model" end
		error(model, 0)
	end
	return model
end




-- ===================================
-- ===================================
-- ======= 2/ Steps of a sentence ====
-- ===================================
-- ===================================

local function sigmoid(x)
	if x >= 0 then return 1 / (1 + exp(-x)) end
	local e = exp(x)
	return e / (1 + e)
end

local function tanh(x)
	local t = exp(-2 * (x < 0 and -x or x))
	local value = (1 - t) / (1 + t)
	return x < 0 and -value or value
end

--- The embedding of a number, decoded from the file.
function Model:row(number)
	local data, embedding, out = self.data, self.embedding, {}
	local scale, from = self.scales[number + 1], self.from + number * embedding - 1
	for c = 1, embedding do
		local v = byte(data, from + c)
		if v > 127 then v = v - 256 end
		out[c] = v * scale
	end
	return out
end

--- The state after one more number, as a recurrent layer of torch reads it (gates r, z, n in this order).
function Model:step(state, number)
	local x, hidden, embedding = self:row(number), self.hidden, self.embedding
	local input, recurrent, input_bias, recurrent_bias = self.input, self.recurrent, self.input_bias, self.recurrent_bias
	local from_input, from_state = {}, {}
	for r = 1, 3 * hidden do
		local sum, line = input_bias[r], input[r]
		for c = 1, embedding do sum = sum + line[c] * x[c] end
		from_input[r] = sum
		sum, line = recurrent_bias[r], recurrent[r]
		for c = 1, hidden do sum = sum + line[c] * state[c] end
		from_state[r] = sum
	end
	local out = {}
	for j = 1, hidden do
		local reset = sigmoid(from_input[j] + from_state[j])
		local keep = sigmoid(from_input[hidden + j] + from_state[hidden + j])
		local new = tanh(from_input[2 * hidden + j] + reset * from_state[2 * hidden + j])
		out[j] = (1 - keep) * new + keep * state[j]
	end
	return out
end

--- The number of a token: a mark, a word of the list, else the one of no list.
function Model:number_of(token)
	local mark = MARKS[token]
	if mark ~= nil then return mark end
	local place = self.place_of(token)
	if place < 0 or place >= self.words then return 0 end
	return MARKS_COUNT + place
end

--- How many tokens of a sentence the kept states already read.
local function kept_length(self, tokens)
	local numbers, length = self.numbers, 0
	while length < #tokens and numbers[length + 1] == self:number_of(tokens[length + 1]) do length = length + 1 end
	return length
end

--- Whether the state after these tokens is there without a step.
--- @param tokens table The start of the stretch (« ^ » or « # »), then its words, in lower case.
function Model:is_ready(tokens)
	return kept_length(self, tokens) == #tokens
end

--- Reads the sentence to its end, a step for each token not read yet.
--- @return table The state after it.
function Model:prepare(tokens)
	local length = kept_length(self, tokens)
	local numbers, states = self.numbers, self.states
	for i = #numbers, length + 1, -1 do
		numbers[i], states[i] = nil, nil
	end
	for i = length + 1, #tokens do
		numbers[i] = self:number_of(tokens[i])
		states[i] = self:step(states[i - 1], numbers[i])
	end
	return states[#tokens]
end




-- ===================================
-- ===================================
-- ======= 3/ Weighing ===============
-- ===================================
-- ===================================

--- What the model says of each candidate it numbers, over those alone, and how much of the counts they take.
local function model_shares(self, state, candidates, total)
	local hidden, project, project_bias = self.hidden, self.project, self.project_bias
	local query = {}
	for r = 1, self.embedding do
		local sum, line = project_bias[r], project[r]
		for c = 1, hidden do sum = sum + line[c] * state[c] end
		query[r] = sum
	end
	local logits, highest, known = {}, -huge, 0
	for i, candidate in ipairs(candidates) do
		local number = self:number_of(candidate[1])
		if number >= MARKS_COUNT then
			local row, sum = self:row(number), self.bias[number + 1]
			for c = 1, #row do sum = sum + row[c] * query[c] end
			logits[i] = sum
			if sum > highest then highest = sum end
			known = known + candidate[2] / total
		end
	end
	local whole = 0
	for i in pairs(logits) do
		logits[i] = exp(logits[i] - highest)
		whole = whole + logits[i]
	end
	for i, value in pairs(logits) do logits[i] = value / whole * known end
	return logits
end

--- The candidates again, the likeliest first: each takes the share of the model and that of the counts, both over
--- the candidates; a word the model does not number keeps the share of the counts. Two equal ones keep their order.
--- @param model table|nil A model read, or nil: the counts alone.
--- @param tokens table The start of the stretch (« ^ » or « # »), then its words, in lower case.
--- @param candidates table { { word, share of the counts }, ... }, the share above 0.
--- @return table { { word, share }, ... }
function M.weigh(model, tokens, candidates)
	local total = 0
	for _, candidate in ipairs(candidates) do
		if not (candidate[2] > 0) then error("next word: a share above 0 for " .. tostring(candidate[1]), 2) end
		total = total + candidate[2]
	end
	local from_model = model and model_shares(model, model:prepare(tokens), candidates, total) or {}
	local mixed = model and model.mixed or 0
	local out = {}
	for i, candidate in ipairs(candidates) do
		local counts = candidate[2] / total
		local said = from_model[i]
		out[i] = { candidate[1], said and mixed * said + (1 - mixed) * counts or counts, i }
	end
	table.sort(out, function(a, b)
		if a[2] ~= b[2] then return a[2] > b[2] end
		return a[3] < b[3]
	end)
	for _, entry in ipairs(out) do entry[3] = nil end
	return out
end

return M
