--- _shared/tests/lua/dictionary/learned_contract.lua

--- Learned words, pairs and addresses answer every step of
--- _shared/tests/corpus/dictionary/learned_vectors.json. The AutoHotkey and the
--- Java generated from the same Lua read the same file.
return function(helpers)
	local Json = require("core.text.engine.json")
	local Charset = require("dictionary.engine.charset")
	local Learned = require("dictionary.engine.learned")
	local Addresses = require("dictionary.engine.learned_addresses")
	local NativePath = require("core.fs.engine.native_path")
	local shared = debug.getinfo(1, "S").source:gsub("^@", "")
	for _ = 1, 4 do shared = assert(NativePath.dirname(shared)) end

	local function read(path)
		local handle = assert(io.open(path, "rb"), "missing " .. path)
		local text = handle:read("*a")
		handle:close()
		return text
	end

	local document = assert(Json.decode(read(shared .. "/tests/corpus/dictionary/learned_vectors.json")))
	local limits, most = document.limits, document.most
	local letters = Charset.load(shared .. "/dictionary/data/charset.txt", read)

	local function words(entries)
		local out = {}
		for i, entry in ipairs(entries) do out[i] = entry.word end
		return out
	end

	local acts = {
		learn = function(memory, step)
			for _ = 1, step.times do
				Learned.learn(memory, limits, letters, step.before, step.word, step.starts_sentence, step.day)
			end
		end,
		gather = function(memory, step)
			Learned.gather(memory, limits, letters, step.word, step.times, step.day)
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

	local answers = {
		starting = function(memory, value) return Learned.starting(memory, limits, letters, value, most) end,
		following = function(memory, value) return Learned.following(memory, limits, letters, value, most) end,
		known = function(memory) return words(Learned.known(memory, limits)) end,
		counted = function(memory, value) return words(Learned.counted(memory, limits, letters, value, most)) end,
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
