--- tests/unit/platform/focus/atspi/watch/test_owner_paste.lua

--- ==============================================================================
--- MODULE: Focus Watch Paste Tests
--- DESCRIPTION:
--- What the daemon tells its focus worker of a paste, and when it believes that
--- the focused field took it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Owner = require("tests.support.platform.atspi_watch.owner")

--- An open watcher over a scripted worker.
local function opened()
	local state = Owner.new()
	state.open()
	return state
end

helpers.describe("focus watch owner: a paste", function()
	helpers.it("is announced with its own number and its length", function()
		local state = opened()
		helpers.assert_eq({ state.watch.announce_paste(4), state.watch.announce_paste(9) }, { true, true })
		helpers.assert_eq(state.pastes, { { number = 1, length = 4 }, { number = 2, length = 9 } })
	end)

	helpers.it("is taken once the worker names the last one, read at the question", function()
		local state = opened()
		helpers.assert_eq(state.watch.paste_taken(), false, "none was announced")
		state.watch.announce_paste(4)
		state.watch.announce_paste(9)
		state.send("pasted", { paste = 1 })
		helpers.assert_eq(state.watch.paste_taken(), false, "that was the one before")
		state.send("pasted", { paste = 2 })
		helpers.assert_eq(state.watch.paste_taken(), true)
		helpers.assert_eq(state.watch.paste_taken(), true, "and stays so")
		helpers.assert_eq(state.watch.snapshot(), Owner.FIELD, "the field is still known")
	end)

	helpers.it("ends the watch when it cannot be announced", function()
		local state = opened()
		state.pipe_full = true
		state.logged(function()
			helpers.assert_eq(state.watch.announce_paste(4), false)
			helpers.assert_eq(state.watch.announce_paste(4), false)
		end)
		helpers.assert_eq({ #state.pastes, state.cancels, #state.said }, { 1, 1, 1 }, "nothing more is asked of it")
		helpers.assert_true(state.said[1]:find("paste announcement refused", 1, true) ~= nil, state.said[1])
	end)

	helpers.it("is announced to a ready worker only", function()
		local state = Owner.new()
		helpers.assert_eq(state.watch.announce_paste(4), false, "not started")
		state.watch.start()
		helpers.assert_eq(state.watch.announce_paste(4), false, "not ready")
		state.send("ready")
		state.watch.pump()
		helpers.assert_eq(state.watch.announce_paste(4), true)
		helpers.assert_eq(state.pastes[1].number, 1, "a refused one takes no number")
		state.watch.stop()
		helpers.assert_eq(state.watch.announce_paste(4), false, "stopped")
		helpers.assert_eq(#state.pastes, 1)
	end)

	helpers.it("belongs to the worker it was announced to", function()
		local state = opened()
		state.watch.announce_paste(4)
		state.send("pasted", { paste = 1 })
		helpers.assert_eq(state.watch.paste_taken(), true)
		state.watch.stop()
		state.settle()
		state.sequence, state.running = 0, true
		state.open()
		helpers.assert_eq(state.watch.paste_taken(), false, "a new worker was told of none")
		state.watch.announce_paste(6)
		helpers.assert_eq(state.pastes[2], { number = 1, length = 6 })
		helpers.assert_eq(state.watch.paste_taken(), false)
	end)
end)
