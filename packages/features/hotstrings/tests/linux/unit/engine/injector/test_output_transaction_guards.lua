--- tests/unit/hotstrings/engine/injector/test_output_transaction_guards.lua

--- ==============================================================================
--- MODULE: Output Transaction Refusals
--- DESCRIPTION:
--- Each guard of one output transaction, played on a channel: a closed or
--- malformed channel, an invalid transition, a call after a failure or after
--- finish, and the keys left down, with the diagnosis the caller receives.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.engine.output_channel")

local UP, DOWN = 0, 1
local KEY_A, KEY_B, KEY_LEFTSHIFT, KEY_RIGHTSHIFT = 30, 48, 42, 54
local NOT_OPEN = "uinput channel is not open"

local new_tx = World.new_tx

helpers.describe("output transaction: a channel that is not open (linux-output-transaction)", function()
	helpers.it("writes nothing to a closed channel, or one whose state cannot be read", function()
		for _, is_open in ipairs({ function() return false end, function() error("gone") end }) do
			local channel, calls = World.channel({ is_open = is_open })
			local tx = new_tx(channel)
			helpers.assert_eq(tx.channel().is_open(), false)
			helpers.assert_eq(tx.emit(KEY_A, DOWN), false)
			helpers.assert_eq(tx.error(), NOT_OPEN)
			local result = tx.finish()
			helpers.assert_eq(#calls, 0)
			helpers.assert_eq(result.ok, false)
			helpers.assert_eq(result.cleanup_ok, false, "the pressed key could not be released")
		end
	end)

	helpers.it("keeps cleanup intact when nothing needed releasing", function()
		local tx = new_tx((World.channel({ is_open = function() return false end })))
		helpers.assert_eq(tx.neutralize({ KEY_RIGHTSHIFT }), false)
		helpers.assert_eq(tx.error(), NOT_OPEN)
		local release = new_tx((World.channel({ is_open = function() return false end })))
		helpers.assert_eq(release.emit(KEY_A, UP), false)
		helpers.assert_eq(release.finish().cleanup_ok, true)
		local empty = new_tx((World.channel({ is_open = function() return false end })))
		helpers.assert_eq(empty.finish(), { ok = true, cleanup_ok = true })
	end)

	helpers.it("refuses what is no channel", function()
		for _, channel in ipairs({ {}, false, { emit = true } }) do
			local tx = new_tx(channel or nil)
			helpers.assert_eq(tx.emit(KEY_A, DOWN), false)
			helpers.assert_eq(tx.error(), NOT_OPEN)
		end
	end)

	helpers.it("trusts a channel that cannot say whether it is open", function()
		local channel, calls = World.channel()
		local tx = new_tx(channel)
		helpers.assert_true(tx.emit(KEY_A, DOWN))
		helpers.assert_true(tx.emit(KEY_A, UP))
		helpers.assert_eq(tx.finish(), { ok = true, cleanup_ok = true })
		helpers.assert_eq(#calls, 2)
	end)
end)

helpers.describe("output transaction: diagnosis (linux-output-transaction)", function()
	helpers.it("names a refused write and its phase", function()
		local tx = new_tx((World.channel({ answer = function() return false end })))
		helpers.assert_eq(tx.is_failed(), false)
		helpers.assert_nil(tx.error())
		helpers.assert_eq(tx.emit(KEY_A, DOWN), false)
		helpers.assert_eq(tx.is_failed(), true)
		helpers.assert_eq(tx.error(), "uinput emit returned false")
		helpers.assert_eq(tx.finish().failed_phase, "synthetic key")
	end)

	helpers.it("keeps the phase and the exception of the caller's write", function()
		local tx = new_tx((World.channel({ answer = function() error("wire broke", 0) end })))
		tx.emit(KEY_A, DOWN, "letter down")
		helpers.assert_eq(tx.error(), "wire broke")
		helpers.assert_eq(tx.finish().failed_phase, "letter down")
	end)

	helpers.it("records a body failure, with or without a reason", function()
		local tx = new_tx((World.channel()))
		tx.fail()
		helpers.assert_eq(tx.error(), "output emission failed")
		helpers.assert_eq(tx.finish().failed_phase, "transaction body")
	end)

	helpers.it("refuses a transition that is no press or release of a keycode", function()
		for _, case in ipairs({ { "a", DOWN }, { KEY_A, 2 } }) do
			local channel, calls = World.channel()
			local tx = new_tx(channel)
			helpers.assert_eq(tx.emit(case[1], case[2]), false)
			helpers.assert_eq(tx.error(), "invalid synthetic key transition")
			helpers.assert_eq(#calls, 0)
		end
	end)
end)

helpers.describe("output transaction: after a failure or finish (linux-output-transaction)", function()
	helpers.it("writes nothing more once failed", function()
		local channel, calls = World.channel()
		local tx = new_tx(channel)
		helpers.assert_eq(tx.channel().is_open(), true)
		tx.fail("body")
		helpers.assert_eq(tx.channel().is_open(), false)
		helpers.assert_eq(tx.emit(KEY_A, DOWN), false)
		helpers.assert_eq(tx.neutralize({ KEY_RIGHTSHIFT }), false)
		helpers.assert_eq(#calls, 0)
	end)

	helpers.it("writes nothing more once finished, and finishes once", function()
		local channel, calls = World.channel()
		local tx = new_tx(channel)
		helpers.assert_true(tx.finish().ok)
		helpers.assert_eq(tx.channel().is_open(), false)
		helpers.assert_eq(tx.emit(KEY_A, DOWN), false)
		helpers.assert_eq(tx.neutralize({ KEY_RIGHTSHIFT }), false)
		helpers.assert_eq(#calls, 0)
		helpers.assert_eq(tx.finish(), {
			ok = false, error = "transaction already finished", failed_phase = "finish", cleanup_ok = true,
		})
	end)
end)

helpers.describe("output transaction: keys left down (linux-output-transaction)", function()
	helpers.it("releases exactly the key still held and refuses the commit", function()
		local channel, calls = World.channel()
		local tx = new_tx(channel)
		tx.emit(KEY_A, DOWN)
		tx.emit(KEY_B, DOWN)
		tx.emit(KEY_A, UP)
		local result = tx.finish()
		helpers.assert_eq(result.ok, false)
		helpers.assert_eq(result.error, "transaction body left synthetic keys pressed")
		helpers.assert_eq(result.failed_phase, "synthetic cleanup")
		helpers.assert_eq(calls[4], { KEY_B, UP })
		helpers.assert_eq(#calls, 4)
	end)

	helpers.it("neutralizes each modifier once and restores all of them", function()
		local channel, calls = World.channel()
		local tx = new_tx(channel)
		helpers.assert_true(tx.neutralize({ KEY_RIGHTSHIFT, KEY_LEFTSHIFT, KEY_RIGHTSHIFT }))
		helpers.assert_true(tx.finish().ok)
		helpers.assert_eq(calls, {
			{ KEY_RIGHTSHIFT, UP }, { KEY_LEFTSHIFT, UP }, { KEY_LEFTSHIFT, DOWN }, { KEY_RIGHTSHIFT, DOWN },
		})
	end)

	helpers.it("reports a modifier it could not press again, even on the retry", function()
		local channel = World.channel({ answer = function(_, value) return value == UP end })
		local tx = new_tx(channel)
		helpers.assert_true(tx.neutralize({ KEY_RIGHTSHIFT }))
		local result = tx.finish()
		helpers.assert_eq(result.ok, false)
		helpers.assert_eq(result.cleanup_ok, false)
	end)

	helpers.it("reports a neutralization the channel refused", function()
		local tx = new_tx((World.channel({ answer = function() return false end })))
		helpers.assert_eq(tx.neutralize({ KEY_RIGHTSHIFT }), false)
	end)
end)
