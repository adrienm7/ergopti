--- tests/unit/hotstrings/engine/catalogue/test_typed_word.lua

--- ==============================================================================
--- MODULE: Last Word Typed Test (macOS driver)
--- DESCRIPTION:
--- Replays the shared corpus of the last word typed, which starts a new hotstring
--- when nothing is selected and no word is at the caret
--- (common/tests/corpus/hotstrings/typed_word.cases.json), against the shared
--- memory and against the keymap's owner of it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Contract = require("tests.lua.hotstrings.editor.typed_word_contract")

helpers.provide_timings()
Contract.run(helpers)

--- The keymap's owner over a state the keymap would hold.
--- @param cut boolean Whether the buffer lost its start.
--- @return table|nil host nil for a lost start: a word that long is no word here.
local function owner_host(cut)
	if cut then return nil end
	local clock = Contract.clock()
	local Owner = require("hotstrings.engine.catalogue.typed_word_owner")
	local TypedWord = require("hotstrings.engine.catalogue.typed_word")
	local state = { buffer = "", llm_private_mark = "",
		typed_word = TypedWord.new({ now_ms = clock.now_ms, after = clock.after }) }
	local function empty() state.buffer, state.llm_private_mark = "", "" end
	local function drop(count)
		local characters = Contract.characters(state.buffer)
		state.buffer = table.concat(characters, "", 1, #characters - count)
	end
	local host = { wait_ms = clock.wait, state = state }
	function host.type(text) state.buffer, state.last_typed_sec = state.buffer .. text, clock.ms / 1000 end
	function host.backspace(times)
		for _ = 1, times do
			if state.buffer == "" then Owner.backspace(state) else drop(1) end
		end
	end
	function host.expand(expansion)
		drop(expansion.erase)
		host.type(expansion.text)
		if expansion.private then state.llm_private_mark = state.buffer end
	end
	function host.leave(caret) Owner.leave(state, caret); empty() end
	function host.delete_word() Owner.leave(state, "word_deleted"); empty() end
	function host.restore(text)
		Owner.restored(state)
		empty()
		host.type(text)
	end
	function host.gone() Owner.leave(state, "gone"); empty() end
	function host.forget() state.typed_word:forget() end
	function host.word() return Owner.find(state) end
	return host
end

Contract.replay(helpers, "the keymap's owner", owner_host)

helpers.describe("last word typed: lock and sleep (macOS)", function()
	helpers.it("forgets it at a lock, a sleep or another user's turn, and stops watching", function()
		local callback, stopped = nil, 0
		local saved = package.loaded["hotstrings.engine.catalogue.typed_word_owner"]
		package.loaded["core.events.wake_watcher"] = nil
		package.loaded["hotstrings.engine.catalogue.typed_word_owner"] = nil
		local events = { systemDidWake = 1, systemWillSleep = 2, screensDidLock = 3, sessionDidResignActive = 4 }
		local watcher = setmetatable({ new = function(fn)
			callback = fn
			return { start = function(self) return self end, stop = function(self) stopped = stopped + 1; return self end }
		end }, { __index = events })
		helpers.load_with_stubs("core.events.wake_watcher", { caffeinate = { watcher = watcher } })
		local Owner = require("hotstrings.engine.catalogue.typed_word_owner")
		local forgotten = 0
		local state = { buffer = "", typed_word = { forget = function() forgotten = forgotten + 1 end } }
		helpers.assert_true(Owner.start(state))
		callback(events.systemDidWake)
		helpers.assert_eq(forgotten, 0)
		callback(events.screensDidLock)
		callback(events.systemWillSleep)
		callback(events.sessionDidResignActive)
		helpers.assert_eq(forgotten, 3)
		helpers.assert_true(Owner.stop(state))
		helpers.assert_eq(forgotten, 4, "a stopped keymap keeps nothing")
		helpers.assert_eq(stopped, 1)
		package.loaded["core.events.wake_watcher"] = nil
		package.loaded["hotstrings.engine.catalogue.typed_word_owner"] = saved
	end)
end)
require("tests.lua.hotstrings.editor.phone_exchange_contract").run(require("tests.helpers"))
