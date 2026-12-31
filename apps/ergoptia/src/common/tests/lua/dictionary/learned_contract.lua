--- common/tests/lua/dictionary/learned_contract.lua

--- Learned words, pairs, addresses and the file of words answer every step of
--- common/tests/corpus/dictionary/learned_vectors.json. The AutoHotkey and the
--- Java generated from the same Lua read the same file.
local Json = require("core.text.engine.json")
local Charset = require("dictionary.engine.charset")
local Learned = require("dictionary.engine.learned")
local Addresses = require("dictionary.engine.learned_addresses")
local Share = require("dictionary.engine.learned_share")
local NativePath = require("core.fs.engine.native_path")
local shared = debug.getinfo(1, "S").source:gsub("^@", "")
for _ = 1, 4 do shared = assert(NativePath.dirname(shared)) end

local function read(path)
	local handle = assert(io.open(path, "rb"), "missing " .. path)
	local text = handle:read("*a")
	handle:close()
	return text
end

local function words(entries)
	local out = {}
	for i, entry in ipairs(entries) do out[i] = entry.word end
	return out
end

-- How the stories write what ends a line and a field of a file.
local SIGNS = { { "/", "\n" }, { "→", "\t" }, { "␍", "\r" } }

local function file(text)
	for _, sign in ipairs(SIGNS) do text = text:gsub(sign[1], sign[2]) end
	return text
end

local function shown(text)
	for _, sign in ipairs(SIGNS) do text = text:gsub(sign[2], sign[1]) end
	return text
end

--- What the steps of a story do to the memory, by name.
--- @param document table The file of cases.
--- @param letters table The letters of the engine.
--- @return table
local function acts_of(document, letters)
	local limits = document.limits
	return {
		never = function(memory, step) Learned.never_propose(memory, step.value) end,
		allow = function(memory, step) Share.allow(memory, letters, step.value) end,
		learn = function(memory, step)
			for _ = 1, step.times do
				Learned.learn(memory, limits, letters, step.before, step.word, step.starts_sentence, step.day)
			end
		end,
		restore = function(memory, step)
			Learned.restore(memory, letters, step.before, step.word, step.times, step.day)
		end,
		keep = function(memory, step) Learned.keep(memory, limits, letters, step.value, document.keep_day) end,
		forget = function(memory, step) Learned.forget(memory, letters, step.value) end,
		trim = function(memory) Learned.trim(memory, limits) end,
		address = function(memory, step) Addresses.learn(memory.addresses, limits.most_addresses, step.value) end,
		forget_address = function(memory, step) Addresses.forget(memory.addresses, step.value) end,
		reload = function(memory) return assert(Learned.load(letters, Learned.save(memory))) end,
	}
end

--- What a story asks of the memory, by name.
--- @param document table The file of cases.
--- @param letters table The letters of the engine.
--- @return table
local function answers_of(document, letters)
	local limits, most = document.limits, document.most
	local function read(value) return Share.read(limits, letters, file(value), document.usual) end

	return {
		bring = function(memory, value)
			local brought = read(value)
			local result = Share.merge(memory, limits, letters, brought, document.keep_day)
			return { brought.refusal, result.added, result.raised, result.never, result.known, brought.refused, result.full }
		end,
		read = function(_, value)
			local brought = read(value)
			return { brought.refusal, brought.held.word_count, #Share.never(brought.held), brought.refused }
		end,
		ban = function(memory, value) return { tostring(Share.ban(memory, limits, letters, value)) } end,
		text = function(memory) return { shown(Share.text(memory, letters)) } end,
		proposes = function(memory, value) return { tostring(Share.proposes(memory, letters, value)) } end,
		never = function(memory) return words(Share.never(memory)) end,
		shown = function(memory) return words(Share.known(memory, limits, letters)) end,
		starting = function(memory, value) return Learned.starting(memory, limits, letters, value, most) end,
		following = function(memory, value) return Learned.following(memory, limits, letters, value, most) end,
		known = function(memory) return words(Learned.known(memory, limits)) end,
		pairs = function(memory) return words(Learned.best_pairs(memory)) end,
		owns = function(memory, value) return { tostring(Learned.owns(memory, limits, letters, value)) } end,
		size = function(memory) return { memory.word_count .. " " .. memory.pair_count } end,
		save = function(memory) return { (Learned.save(memory):gsub("\n", "/")) } end,
		load = function(_, value)
			return { Learned.load(letters, (value:gsub("/", "\n"))) and "read" or "damaged" }
		end,
		addresses = function(memory, value)
			return Addresses.starting(memory.addresses, letters, value, document.domains, most)
		end,
		list_addresses = function(memory) return memory.addresses end,
		is_address = function(_, value) return { tostring(Addresses.is_address(value)) } end,
	}
end

return function(helpers)
	local document = assert(Json.decode(read(shared .. "/tests/corpus/dictionary/learned_vectors.json")))
	local letters = Charset.load(shared .. "/dictionary/data/charset.txt", read)
	local acts, answers = acts_of(document, letters), answers_of(document, letters)

	assert(#document.stories > 0, "the learned words corpus must not be empty")
	for _, story in ipairs(document.stories) do
		helpers.it("learned words: " .. story.name, function()
			local memory = Learned.create()
			for index, step in ipairs(story.steps) do
				if step.ask then
					helpers.assert_eq(table.concat(answers[step.ask](memory, step.value), "|"),
						table.concat(step.answer, "|"), index .. " " .. step.ask .. " " .. step.value)
				else
					memory = acts[step["do"]](memory, step) or memory
				end
			end
		end)
	end
end
