--- _shared/tests/lua/dictionary/learned_file_contract.lua

--- The file of the learned words is sealed: no word in clear, a damaged or locked file
--- kept as it is, one key made at the first words written.
local helpers = require("tests.helpers")
local Computer = require("tests.lua.dictionary.learned_computer")
local Owner = require("dictionary.engine.learned_owner")

local CASES = {
	{ "is written once the typing pauses, sealed, and read at the next start", function()
		local state = Computer.start()
		helpers.assert_eq(Owner.state(), Owner.KEPT)
		Computer.twice("zorblax")
		helpers.assert_eq(state.writes, nil, "nothing is written while a word is typed")
		Computer.pause(state)
		helpers.assert_eq(state.writes, 1)
		helpers.assert_eq(state.puts, 1)
		helpers.assert_eq(state.disk:find("zorblax", 1, true), nil, "no word in clear")
		Computer.start(state)
		helpers.assert_eq(Owner.list(), { { word = "zorblax", times = 2 } })
		Owner.keep("wibbly")
		Computer.pause(state)
		helpers.assert_eq(state.puts, 1, "one key for this computer")
		Computer.start(state)
		helpers.assert_eq(#Owner.list(), 2)
	end },
	{ "stays as it is when it cannot be read, until every word is forgotten", function()
		local state = Computer.start()
		Computer.twice("zorblax")
		Computer.pause(state)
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
			Computer.start(state)
			helpers.assert_eq(Owner.state(), Owner.UNREADABLE, label)
			Computer.twice("wibbly")
			Owner.save()
			helpers.assert_eq(state.disk, before, label .. ": the file is not written over")
			helpers.assert_eq(#Owner.list(), 1, label .. ": the words of the session last")
			state.disk, state.locked, state.key, state.unreadable = kept, nil, key, nil
		end
		state.locked = true
		Computer.start(state)
		helpers.assert_eq(Owner.forget_all(), true)
		helpers.assert_eq(state.disk, nil)
		helpers.assert_eq(Owner.state(), Owner.KEPT)
	end },
	{ "leaves the words in memory without a key store, and says so", function()
		local state = Computer.start({ locked = true })
		Computer.twice("zorblax")
		Computer.pause(state)
		helpers.assert_eq(state.disk, nil)
		helpers.assert_eq(Owner.state(), Owner.SESSION_ONLY)
		helpers.assert_eq(Owner.owns("zorblax"), true)
		state.locked = nil
		Owner.keep("wibbly")
		Computer.pause(state)
		helpers.assert_eq(Owner.state(), Owner.KEPT, "the store opened meanwhile")
	end },
	{ "writes the latest words when several wait for the key store", function()
		local state = Computer.start({ slow = true })
		Owner.keep("zorblax")
		Owner.save()
		Owner.keep("wibbly")
		Owner.save()
		state.answer()
		helpers.assert_eq(state.writes, 1)
		helpers.assert_eq(state.puts, 1)
		state.slow = nil
		Computer.start(state)
		helpers.assert_eq(#Owner.list(), 2)
	end },
	{ "learns nothing before the words kept are read", function()
		local state = Computer.start()
		Computer.twice("zorblax")
		Computer.pause(state)
		state.slow = true
		Computer.start(state)
		helpers.assert_eq(Owner.state(), Owner.LOADING)
		helpers.assert_eq(Owner.is_ready(), false)
		Computer.twice("wibbly")
		helpers.assert_eq(Owner.keep("wibbly"), false)
		helpers.assert_eq(Owner.forget_all(), false)
		state.answer()
		helpers.assert_eq(Owner.list(), { { word = "zorblax", times = 2 } })
	end },
	{ "forgets nothing when its file cannot be deleted", function()
		local state = Computer.start({ stuck = true })
		Computer.twice("zorblax")
		helpers.assert_eq(Owner.forget_all(), false)
		helpers.assert_eq(#Owner.list(), 1)
	end },
}

helpers.describe("the file of the learned words", function()
	for _, case in ipairs(CASES) do helpers.it(case[1], case[2]) end
end)

Owner._reset_for_tests()
