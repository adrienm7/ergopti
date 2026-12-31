--- tests/unit/hotstrings/engine/catalogue/test_typed_word.lua

--- ==============================================================================
--- MODULE: Last Word Typed Test (Linux driver)
--- DESCRIPTION:
--- Replays the shared corpus of the last word typed, which starts a new hotstring
--- when nothing is selected and no word is at the caret
--- (common/tests/corpus/hotstrings/typed_word.cases.json), against the shared
--- memory and against the daemon's own engine and its resets.
--- ==============================================================================

local helpers = require("tests.helpers")
local Contract = require("tests.lua.hotstrings.editor.typed_word_contract")

Contract.run(helpers)

--- The daemon's engine, driven as the daemon drives it.
--- @param cut boolean Whether the buffer lost its start.
--- @return table|nil host nil for a lost start: a word that long is no word here.
local function engine_host(cut)
	if cut then return nil end
	local clock = Contract.clock()
	local engine = require("hotstrings.engine.engine").new()
	engine:attach_typed_word(require("hotstrings.engine.catalogue.typed_word").new(
		{ now_ms = clock.now_ms, after = clock.after }))
	local host = { wait_ms = clock.wait, engine = engine }
	function host.type(text)
		for _, character in ipairs(Contract.characters(text)) do engine:on_char(character, { typed_at_ms = clock.ms }) end
	end
	function host.backspace(times) for _ = 1, times do engine:backspace() end end
	function host.expand(expansion)
		-- Text on an empty buffer still has a time: the key that asked for it.
		if engine:buffer_length() == 0 then engine:on_char(" ", { typed_at_ms = clock.ms }) end
		engine:apply_expansion({ backspace_count = expansion.erase, replacement = expansion.text,
			is_private = expansion.private == true })
	end
	function host.leave(caret)
		if caret == "here" then
			engine:reset_after_pause()
			return
		end
		engine:reset(true, nil, nil, caret)
	end
	function host.delete_word()
		require("hotstrings.engine.word_reset").apply_control(engine, "backspace", { mods = { ctrl = true } }, nil)
	end
	function host.restore(text) engine:restore(text, true, clock.ms) end
	function host.gone() engine:reset(false, nil, nil, "gone") end
	host.forget = function() engine:forget_typed_word() end
	function host.word() return engine:typed_word() end
	return host
end

Contract.replay(helpers, "the daemon's engine", engine_host)

helpers.describe("last word typed: what the daemon leaves out", function()
	helpers.it("keeps nothing of a field nobody could classify, until the buffer empties", function()
		local host = engine_host(false)
		host.type("quick")
		host.leave("elsewhere")
		host.type("hunter2")
		host.engine:withhold_typed_word()
		helpers.assert_eq(host.word(), "quick", "a possible password is never proposed")
		host.leave("elsewhere")
		helpers.assert_eq(host.word(), "quick", "nor once the field is left")
		host.type("fox")
		helpers.assert_eq(host.word(), "fox")
	end)

	helpers.it("reads the text a dynamic hotstring or a prediction typed", function()
		local host = engine_host(false)
		host.type("le td★")
		host.engine:reset_after_text(3, "23/12/2026", false)
		helpers.assert_eq(host.engine:current_buffer(), "")
		helpers.assert_eq(host.word(), "2026")
		host.type(" @i★")
		host.engine:reset_after_text(3, "FR7612345", true)
		helpers.assert_eq(host.word(), "2026", "personal information is left out")
	end)

	helpers.it("proposes nothing on an engine without a memory", function()
		local engine = require("hotstrings.engine.engine").new()
		engine:on_char("a", { typed_at_ms = 1 })
		engine:reset(true)
		helpers.assert_nil(engine:typed_word())
	end)
end)
require("tests.lua.hotstrings.editor.phone_exchange_contract").run(require("tests.helpers"))
