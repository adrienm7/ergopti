--- common/tests/lua/dictionary/word_owner_contract.lua

local Recorder = require("tests.lua.dictionary.recorder")
local NativePath = require("core.fs.engine.native_path")
local OWNER = "dictionary.engine.word_owner"
local LEARNED = "/learned_words.txt"
local shared = debug.getinfo(1, "S").source:gsub("^@", "")
for _ = 1, 4 do shared = assert(NativePath.dirname(shared)) end
local data = shared .. "/dictionary/data"

local function read(path)
	local handle = assert(io.open(path, "rb"), "missing " .. path)
	local text = handle:read("*a")
	handle:close()
	return text
end

--- Starts an owner over one learned text.
--- @param saved string|nil
--- @param failure string|nil Why the file cannot be put aside.
--- @return table state { files, aside, written, lines, owner }
local function started(saved, failure)
	local state = { files = { [LEARNED] = saved }, aside = {}, written = {} }
	local logger
	logger, state.lines = Recorder.logger()
	state.owner = Recorder.with_modules({ [OWNER] = false, ["core.logger.engine.shim"] = logger }, function()
		return require(OWNER)
	end)
	state.owner.init({
		shared_dir = data, learned_path = LEARNED,
		read = function(path) if path == LEARNED then return state.files[path] end return read(path) end,
		write = function(path, text) state.written[path] = text; return true end,
		put_aside = function(path)
			state.aside[#state.aside + 1] = path
			if failure then return nil, failure end
			state.files[path] = nil
			return path .. ".corrupt", nil
		end,
		decode_json = require("core.text.engine.json").decode,
		defer = function() end, now_ms = function() return 0 end,
		files = function() return {} end, keyboard = function() return nil end,
	})
	return state
end

-- Two words, as the engine keeps them.
local GOOD = "4\t1\tbonjour\n4\t2\tzorblax\n"

--- What the word engine's owner does with the words learned the last time: a
--- good file is taken, a damaged one never stops the words, it is put aside
--- without being written over, and the log says where it is without its content.
return function(helpers)
	helpers.describe("words learned the last time", function()
		helpers.it("takes a good file and leaves it where it is", function()
			local state = started(GOOD)
			helpers.assert_eq(state.aside, {})
			helpers.assert_eq(state.lines[#state.lines],
				"success dictionary.words Words in context initialized (2 learned word(s)).")
		end)

		helpers.it("starts without a file", function()
			local state = started(nil)
			helpers.assert_eq(state.aside, {})
			helpers.assert_eq(state.lines[#state.lines],
				"success dictionary.words Words in context initialized (0 learned word(s)).")
		end)

		helpers.it("puts a damaged file aside whole and starts empty", function()
			for _, damage in ipairs({ "4\tbonjour\n", "x\t1\tbonjour\n", "\0\0\0" }) do
				local state = started(GOOD .. damage)
				helpers.assert_eq(state.aside, { LEARNED })
				helpers.assert_eq(state.written, {}, "nothing is written over it")
				helpers.assert_eq(state.lines[2],
					"error dictionary.words The learned words are damaged — kept as " .. LEARNED .. ".corrupt, starting without them.")
				helpers.assert_eq(state.lines[3],
					"success dictionary.words Words in context initialized (0 learned word(s)).")
			end
		end)

		helpers.it("starts empty even when the file cannot be moved, and says why", function()
			local state = started(GOOD .. "x\n", "EACCES")
			helpers.assert_eq(state.lines[2], "error dictionary.words The learned words are damaged and could not be put aside "
				.. "(EACCES), starting without them.")
			helpers.assert_eq(state.lines[3],
				"success dictionary.words Words in context initialized (0 learned word(s)).")
		end)
	end)
end
