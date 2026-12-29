--- _shared/tests/lua/dictionary/learned_owner_contract.lua

--- The learned words while typing answer _shared/tests/corpus/dictionary/learned_typing_vectors.json,
--- which Windows replays too, and their file is sealed: no word in clear, a damaged or
--- locked file kept as it is, one key made at the first words written.
return function(helpers)
	local Json = require("core.text.engine.json")
	local Charset = require("dictionary.engine.charset")
	local Codec = require("metrics.engine.privacy.vault_codec")
	local File = require("dictionary.engine.learned_file")
	local NativePath = require("core.fs.engine.native_path")
	local Owner = require("dictionary.engine.learned_owner")
	local Sha256 = require("core.crypto.engine.sha256")
	local Toml = require("core.text.engine.toml_codec.codec")
	local Typing = require("dictionary.engine.learned_typing")
	local shared = debug.getinfo(1, "S").source:gsub("^@", "")
	for _ = 1, 4 do shared = assert(NativePath.dirname(shared)) end

	local function read(path)
		local handle = assert(io.open(path, "rb"), "missing " .. path)
		local text = handle:read("*a")
		handle:close()
		return text
	end

	local vectors = assert(Json.decode(read(shared .. "/tests/corpus/dictionary/learned_typing_vectors.json")))
	local constants = Toml.decode(read(shared .. "/dictionary/data/constants.toml"))
	local letters = Charset.load(shared .. "/dictionary/data/charset.txt", read)

	--- A computer: its disk, its key store and its timers. The cipher is a stand-in that shows whether the
	--- text went through it; each system's own is tested with the ports.
	local function computer(state)
		state = state or {}
		state.timers, state.random = {}, state.random or 0
		local file = File.new({
			read = function()
				if state.unreadable then return false, "refused" end
				return state.disk
			end,
			write = function(text)
				if state.full then return false end
				state.disk, state.writes = text, (state.writes or 0) + 1
				return true
			end,
			remove = function()
				if state.stuck then return false end
				state.disk = nil
				return true
			end,
			key = {
				get = function(callback)
					local function answer()
						if state.locked then return callback(false, "locked") end
						callback(state.key)
					end
					if state.slow then state.answer = answer else answer() end
				end,
				put = function(key, callback)
					state.key, state.puts = key, (state.puts or 0) + 1
					callback(true)
				end,
			},
			random = function(count)
				state.random = state.random + 1
				return string.char(state.random):rep(count)
			end,
			digest = Sha256.digest,
			encrypt = function(_, _, text) return Codec.to_hex(text):upper() .. "==" end,
			decrypt = function(_, _, payload) return Codec.from_hex(payload:sub(1, -3):lower()) end,
		})
		Owner._reset_for_tests()
		Owner.init({
			letters = letters, limits = constants.learned, file = file,
			day = function() return vectors.day end,
			after = function(seconds, fn)
				helpers.assert_eq(seconds, 3)
				local handle = { fn = fn }
				state.timers[#state.timers + 1] = handle
				return handle
			end,
			cancel = function(handle) handle.cancelled = true end,
			save_after_sec = 3,
		})
		return state
	end

	--- Lets the pause after the typing pass.
	local function pause(state)
		local timers = state.timers
		state.timers = {}
		for _, handle in ipairs(timers) do
			if not handle.cancelled then handle.fn() end
		end
	end

	local function twice(word)
		Typing.left("my " .. word .. " ", word, " ")
		Typing.left("my " .. word .. " ", word, " ")
	end

	helpers.describe("learned words while typing", function()
		helpers.it("reads what comes before a word", function()
			computer()
			for _, case in ipairs(vectors.contexts) do
				local before, starts = Owner.context_of(case.text)
				helpers.assert_eq(before, case.before, "before « " .. case.text .. " »")
				helpers.assert_eq(starts, case.starts_sentence, "sentence « " .. case.text .. " »")
			end
		end)

		helpers.it("answers the steps every system replays", function()
			computer()
			for at, step in ipairs(vectors.steps) do
				local label = "step " .. at
				if step["do"] == "left" then Typing.left(step.text, step.word, step["end"])
				elseif step["do"] == "keep" then helpers.assert_eq(Owner.keep(step.value), step.want, label)
				elseif step["do"] == "forget" then Owner.forget(step.value)
				elseif step["do"] == "forget_all" then helpers.assert_eq(Owner.forget_all(), true, label)
				elseif step.ask == "owns" then helpers.assert_eq(Owner.owns(step.value), step.want, label)
				elseif step.ask == "list" then helpers.assert_eq(Owner.list(), step.want, label)
				elseif step.ask == "ending" then
					local got = Typing.ending(step.value, constants)
					helpers.assert_eq(got and { output = got.output, suffix = got.suffix, erase = got.erase } or nil,
						type(step.want) == "table" and step.want or nil, label)
					if got then
						helpers.assert_eq(got.section, constants.ledger.completion_section, label)
						helpers.assert_eq(got.category, constants.ledger.category, label)
						helpers.assert_eq(got.accept_label_key, constants.ledger.accept_label_key, label)
					end
				else error("unknown step " .. at) end
			end
		end)

		helpers.it("tells its listener the user's own choices alone", function()
			computer()
			local heard = {}
			Owner.follow(function(word, kept) heard[#heard + 1] = { word or "every word", kept } end)
			twice("zorblax")
			Owner.keep("wibbly")
			Owner.keep("a1")
			Owner.forget("zorblax")
			Owner.forget_all()
			helpers.assert_eq(heard, { { "wibbly", true }, { "zorblax", false }, { "every word", false } })
		end)
	end)

	helpers.describe("the file of the learned words", function()
		helpers.it("is written once the typing pauses, sealed, and read at the next start", function()
			local state = computer()
			helpers.assert_eq(Owner.state(), Owner.KEPT)
			twice("zorblax")
			helpers.assert_eq(state.writes, nil, "nothing is written while a word is typed")
			pause(state)
			helpers.assert_eq(state.writes, 1)
			helpers.assert_eq(state.puts, 1)
			helpers.assert_eq(state.disk:find("zorblax", 1, true), nil, "no word in clear")
			computer(state)
			helpers.assert_eq(Owner.list(), { { word = "zorblax", times = 2 } })
			Owner.keep("wibbly")
			pause(state)
			helpers.assert_eq(state.puts, 1, "one key for this computer")
			computer(state)
			helpers.assert_eq(#Owner.list(), 2)
		end)

		helpers.it("stays as it is when it cannot be read, until every word is forgotten", function()
			local state = computer()
			twice("zorblax")
			pause(state)
			local kept = state.disk
			for label, change in pairs({
				damaged = function() state.disk = kept:sub(1, -2) .. (kept:sub(-1) == "0" and "1" or "0") end,
				locked = function() state.locked = true end,
				["without its key"] = function() state.key = nil end,
				refused = function() state.unreadable = true end,
			}) do
				local key = state.key
				change()
				local before = state.disk
				computer(state)
				helpers.assert_eq(Owner.state(), Owner.UNREADABLE, label)
				twice("wibbly")
				Owner.save()
				helpers.assert_eq(state.disk, before, label .. ": the file is not written over")
				helpers.assert_eq(#Owner.list(), 1, label .. ": the words of the session last")
				state.disk, state.locked, state.key, state.unreadable = kept, nil, key, nil
			end
			state.locked = true
			computer(state)
			helpers.assert_eq(Owner.forget_all(), true)
			helpers.assert_eq(state.disk, nil)
			helpers.assert_eq(Owner.state(), Owner.KEPT)
		end)

		helpers.it("leaves the words in memory without a key store, and says so", function()
			local state = computer({ locked = true })
			twice("zorblax")
			pause(state)
			helpers.assert_eq(state.disk, nil)
			helpers.assert_eq(Owner.state(), Owner.SESSION_ONLY)
			helpers.assert_eq(Owner.owns("zorblax"), true)
			state.locked = nil
			Owner.keep("wibbly")
			pause(state)
			helpers.assert_eq(Owner.state(), Owner.KEPT, "the store opened meanwhile")
		end)

		helpers.it("writes the latest words when several wait for the key store", function()
			local state = computer({ slow = true })
			Owner.keep("zorblax")
			Owner.save()
			Owner.keep("wibbly")
			Owner.save()
			state.answer()
			helpers.assert_eq(state.writes, 1)
			helpers.assert_eq(state.puts, 1)
			state.slow = nil
			computer(state)
			helpers.assert_eq(#Owner.list(), 2)
		end)

		helpers.it("learns nothing before the words kept are read", function()
			local state = computer()
			twice("zorblax")
			pause(state)
			state.slow = true
			computer(state)
			helpers.assert_eq(Owner.state(), Owner.LOADING)
			helpers.assert_eq(Owner.is_ready(), false)
			twice("wibbly")
			helpers.assert_eq(Owner.keep("wibbly"), false)
			helpers.assert_eq(Owner.forget_all(), false)
			state.answer()
			helpers.assert_eq(Owner.list(), { { word = "zorblax", times = 2 } })
		end)

		helpers.it("forgets nothing when its file cannot be deleted", function()
			local state = computer({ stuck = true })
			twice("zorblax")
			helpers.assert_eq(Owner.forget_all(), false)
			helpers.assert_eq(#Owner.list(), 1)
		end)
	end)

	Owner._reset_for_tests()
end
