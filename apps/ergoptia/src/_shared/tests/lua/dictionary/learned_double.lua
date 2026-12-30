--- _shared/tests/lua/dictionary/learned_double.lua

--- The real owner of the learned words over a file in memory, for the suites of the
--- dictionary layers.
local M = {}

local Charset = require("dictionary.engine.charset")
local Owner = require("dictionary.engine.learned_owner")

--- Starts the owner afresh, over nothing kept.
--- @param charset_path string Absolute path of charset.txt.
--- @return table owner dictionary/engine/learned_owner
function M.fresh(charset_path)
	Owner._reset_for_tests()
	Owner.init({
		letters = Charset.load(charset_path, function(path)
			local handle = assert(io.open(path, "rb"))
			local text = handle:read("*a")
			handle:close()
			return text
		end),
		limits = { times = 2, shortest = 3, longest = 40, most_words = 100, most_pairs = 100, most_addresses = 0, usual_times = 5 },
		file = {
			load = function(_, on_done) on_done("absent") end,
			save = function(_, _, on_done) on_done(true) end,
			remove = function() return true end,
		},
		day = function() return 1 end,
		after = function() return {} end,
		cancel = function() end,
		save_after_sec = 1,
	})
	return Owner
end

return M
