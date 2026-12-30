--- _shared/tests/lua/dictionary/learned_computer.lua

--- The learned words over a computer in memory: its disk, its key store and its timers.
local M = {}

local Charset = require("dictionary.engine.charset")
local Codec = require("metrics.engine.privacy.vault_codec")
local Data = require("tests.lua.dictionary.shared_data")
local File = require("dictionary.engine.learned_file")
local Owner = require("dictionary.engine.learned_owner")
local Sha256 = require("core.crypto.engine.sha256")
local Toml = require("core.text.engine.toml_codec.codec")
local Typing = require("dictionary.engine.learned_typing")

local SAVE_AFTER_SEC = 3

M.VECTORS = Data.vectors("learned_typing_vectors.json")
M.CONSTANTS = Toml.decode(Data.read(Data.ROOT .. "/dictionary/data/constants.toml"))
local letters = Charset.load(Data.ROOT .. "/dictionary/data/charset.txt", Data.read)

--- A computer: its disk, its key store and its timers. The cipher is a stand-in that shows whether the
--- text went through it; each system's own is tested with the ports.
--- @param state table|nil What the disk holds and refuses; `times`, the choice of the user made before the start.
function M.start(state)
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
	if state.times then Owner.set_times(state.times) end
	Owner.init({
		letters = letters, limits = M.CONSTANTS.learned, file = file,
		day = function() return M.VECTORS.day end,
		after = function(seconds, fn)
			assert(seconds == SAVE_AFTER_SEC, "the words are written at once")
			local handle = { fn = fn }
			state.timers[#state.timers + 1] = handle
			return handle
		end,
		cancel = function(handle) handle.cancelled = true end,
		save_after_sec = SAVE_AFTER_SEC,
	})
	return state
end

--- Lets the pause after the typing pass.
function M.pause(state)
	local timers = state.timers
	state.timers = {}
	for _, handle in ipairs(timers) do
		if not handle.cancelled then handle.fn() end
	end
end

--- Types a word twice, so that it is learned.
function M.twice(word)
	Typing.left("my " .. word .. " ", word, " ")
	Typing.left("my " .. word .. " ", word, " ")
end

return M
