--- tests/unit/platform/input/adapters/test_text_sender_refused_paste.lua

--- ==============================================================================
--- MODULE: Text Sender Refused Paste
--- DESCRIPTION:
--- A paste that cannot be carried out: whichever step refuses, the caller learns
--- it, no Cmd+V reaches the application on a foreign clipboard, and the user's copy
--- comes back as soon as the native side allows it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Sender = require("tests.support.platform.input_adapters_sender")

local with_sender, DELAY = Sender.with_sender, Sender.RESTORE_DELAY
local CLIPBOARD = { mode = "clipboard" }

local function answers_false() return false end
local function answers_nothing() return nil end

--- Asserts that nothing is left of a paste and the user has their copy.
local function assert_untouched(world, promise)
	helpers.assert_eq(world.content, Sender.ORIGINAL, promise)
	helpers.assert_eq(world.borrowed(), false, promise)
	helpers.assert_eq(#world.live_timers(), 0, promise)
	helpers.assert_eq(world.reported, {}, "CapsWord hears nothing of a refused text")
end

--- Asserts that a later paste works from end to end.
local function assert_recovered(sender, world)
	world.hooks = {}
	helpers.assert_eq(sender.send("later", CLIPBOARD), true, "a later paste is free to run")
	world.settle_paste("complete", {}, "dispatched")
	world.fire_timers(DELAY)
	helpers.assert_eq(world.content, Sender.ORIGINAL)
end

helpers.describe("text sender refused paste: the user's copy cannot be taken", function()
	for name, hooks in pairs({
		["its content raises"] = { read = function() error("pasteboard gone") end },
		["its content is no table"] = { read = answers_nothing },
		["its count is unreadable"] = { count = answers_nothing },
	}) do
		helpers.it("leaves the clipboard alone when " .. name, function()
			with_sender(function(sender, world)
				world.hooks = hooks
				helpers.assert_eq(sender.send("payload", CLIPBOARD), false)
				helpers.assert_eq({ #world.payloads, #world.pastes, world.restores }, { 0, 0, 0 })
				assert_untouched(world)
				helpers.assert_true(world.logger.count("error", "clipboard") >= 1, "the report names the path")
				assert_recovered(sender, world)
			end)
		end)
	end

	helpers.it("leaves alone a copy made while the snapshot was taken", function()
		with_sender(function(sender, world)
			local reads = 0
			-- One read by the sender, two by the snapshot, then the user copies.
			world.hooks.count = function()
				reads = reads + 1
				if reads == 4 then world.copy("new") end
				return world.count
			end
			helpers.assert_eq(sender.send("payload", CLIPBOARD), false)
			helpers.assert_eq({ world.text(), #world.payloads, world.borrowed() }, { "new", 0, false })
		end)
	end)
end)

helpers.describe("text sender refused paste: a step before Cmd+V", function()
	for name, hooks in pairs({
		["the payload is refused"] = { write = answers_false },
		["the payload raises"] = { write = function() error("write raised") end },
		["no timer can be armed"] = { after = function() return { timer = nil }, false end },
		["the timer raises"] = { after = function() error("timer raised") end },
		["the timer has no handle"] = { after = function() return nil, true end },
		["the timer has no native timer"] = { after = function() return {}, true end },
		["the transaction raises"] = { begin = function() error("admission closed") end },
	}) do
		helpers.it("gives the copy back at once when " .. name, function()
			with_sender(function(sender, world)
				world.hooks = hooks
				local calls = 0
				helpers.assert_eq(sender.send("payload", CLIPBOARD, function() calls = calls + 1 end), false)
				helpers.assert_eq(calls, 1, "the caller is told all the same")
				helpers.assert_eq({ world.payloads, #world.pastes, world.restores }, { { "payload" }, 0, 1 })
				helpers.assert_eq(world.logger.count("error", "rollback"), 0, "an undone paste is no second failure")
				assert_untouched(world)
				assert_recovered(sender, world)
			end)
		end)
	end

	helpers.it("cancels a timer that was made but not committed", function()
		with_sender(function(sender, world)
			local made
			world.hooks.after = function(delay, callback)
				made = { timer = {}, delay = delay, callback = callback }
				return made, false
			end
			helpers.assert_eq(sender.send("payload", CLIPBOARD), false)
			helpers.assert_nil(made.timer)
			assert_untouched(world)
			made.callback()
			helpers.assert_eq(world.restores, 1, "its late delivery does nothing")
		end)
	end)

	helpers.it("does not trust a timer that fires while it is armed", function()
		with_sender(function(sender, world)
			world.hooks.after = function(_, callback)
				callback()
				return { timer = {} }, true
			end
			helpers.assert_eq(sender.send("payload", CLIPBOARD), false)
			helpers.assert_eq(#world.pastes, 0)
			assert_untouched(world)
		end)
	end)

	helpers.it("gives the copy back when the paste cannot be followed", function()
		with_sender(function(sender, world)
			world.hooks = { on_complete = function() error("no observer") end, cancel = function() return true end }
			helpers.assert_eq(sender.send("payload", CLIPBOARD), false)
			helpers.assert_eq(world.pastes[1].cancelled, true)
			helpers.assert_nil(world.pastes[1].keys)
			assert_untouched(world)
			assert_recovered(sender, world)
		end)
	end)
end)

helpers.describe("text sender refused paste: Cmd+V itself", function()
	for name, hooks in pairs({
		["is refused"] = { emit = answers_false }, ["raises"] = { emit = function() error("emit raised") end },
		["is not sealed"] = { seal = answers_false }, ["raises on its seal"] = { seal = function() error("seal raised") end },
	}) do
		helpers.it("is cancelled and undone once when it " .. name, function()
			with_sender(function(sender, world)
				world.hooks = hooks
				helpers.assert_eq(sender.send("payload", CLIPBOARD), false)
				helpers.assert_eq(world.pastes[1].cancelled, true)
				helpers.assert_eq(world.restores, 1)
				assert_untouched(world)
				helpers.assert_eq(world.logger.count("error"), 1, "one report for one refusal")
				assert_recovered(sender, world)
			end)
		end)
	end

	helpers.it("keeps the payload while a paste it could not cancel may still land", function()
		with_sender(function(sender, world)
			world.hooks = { seal = answers_false, cancel = function() error("cancel raised") end }
			helpers.assert_eq(sender.send("payload", CLIPBOARD), false)
			helpers.assert_eq(world.logger.count("error", "cancel raised"), 1)
			helpers.assert_eq(world.logger.count("error"), 2, "waiting for the native side is no third failure")
			helpers.assert_eq({ world.text(), world.borrowed(), #world.live_timers() }, { "payload", true, 1 })
			world.fire_timers(DELAY)
			helpers.assert_eq(world.text(), "payload")
			world.settle_paste("cancelled")
			assert_untouched(world)
		end)
	end)
end)

helpers.describe("text sender refused paste: a payload whose owner is unknown", function()
	--- Sends while the count cannot be read once the payload is written.
	local function send_unproven(sender, world)
		world.hooks.write = function()
			world.hooks.count = answers_nothing
			return true
		end
		helpers.assert_eq(sender.send("payload", CLIPBOARD), false)
		helpers.assert_eq(#world.pastes, 0, "no Cmd+V without a proven payload")
		helpers.assert_eq(world.restores, 0, "nothing is written over an unknown copy")
		helpers.assert_eq(world.borrowed(), true)
	end

	helpers.it("is kept, and retried, until another copy proves it is gone", function()
		with_sender(function(sender, world)
			send_unproven(sender, world)
			world.fire_timers(DELAY)
			helpers.assert_eq(world.borrowed(), true, "the count is still unreadable")
			world.hooks = {}
			for _ = 1, 3 do
				world.fire_timers(DELAY)
				helpers.assert_eq({ world.borrowed(), world.restores, #world.live_timers() }, { true, 0, 1 },
					"a count read later proves nothing")
			end
			helpers.assert_eq(sender.send("other", CLIPBOARD), false, "no paste over it either")
			world.copy("new")
			world.fire_timers(DELAY)
			helpers.assert_eq({ world.text(), world.borrowed(), world.restores }, { "new", false, 0 })
			helpers.assert_eq(#world.live_timers(), 0)
			helpers.assert_eq(sender.send("other", CLIPBOARD), true)
		end)
	end)
end)

helpers.describe("text sender refused paste: a restore that is refused", function()
	--- Pastes and lets its restore come due.
	local function paste_until_restore(sender, world, hooks)
		helpers.assert_eq(sender.send("payload", CLIPBOARD), true)
		world.settle_paste("complete", {}, "dispatched")
		world.hooks = hooks
		world.fire_timers(DELAY)
	end

	for name, refusal in pairs({
		["answers false"] = answers_false, raises = function() error("restore raised") end,
		["writes, then answers false"] = function(put, content) put(content); return false end,
	}) do
		helpers.it("is reported and tried again when it " .. name, function()
			with_sender(function(sender, world)
				paste_until_restore(sender, world, { restore = refusal })
				helpers.assert_eq(world.borrowed(), true, "the user's copy is still owed")
				helpers.assert_true(world.logger.count("error", "retained") == 1)
				helpers.assert_eq(#world.live_timers(), 1)
				world.hooks = {}
				world.fire_timers(DELAY)
				helpers.assert_eq(world.content, Sender.ORIGINAL)
				helpers.assert_eq({ world.borrowed(), world.restores }, { false, 2 })
			end)
		end)
	end

	helpers.it("is done first by the next paste, which then takes the user's copy again", function()
		with_sender(function(sender, world)
			paste_until_restore(sender, world, { restore = answers_false })
			helpers.assert_eq(sender.send("next", CLIPBOARD), false, "the copy is still owed")
			helpers.assert_eq(world.text(), "payload")
			helpers.assert_eq(#world.live_timers(), 1)
			world.hooks = {}
			helpers.assert_eq(sender.send("next", CLIPBOARD), true)
			helpers.assert_eq({ world.payloads, world.restores }, { { "payload", "next" }, 4 })
			helpers.assert_eq(world.borrowed(), true)
			helpers.assert_eq(#world.live_timers(), 1, "the retry of the first is gone")
			world.settle_paste("complete", {}, "dispatched")
			world.fire_timers(DELAY)
			helpers.assert_eq(world.content, Sender.ORIGINAL)
		end)
	end)
end)

helpers.describe("text sender refused paste: an undoing that is refused", function()
	helpers.it("is retried when a cancelled paste could not be undone", function()
		with_sender(function(sender, world)
			helpers.assert_eq(sender.send("payload", CLIPBOARD), true)
			world.hooks.restore = answers_false
			world.settle_paste("cancelled")
			helpers.assert_eq(world.logger.count("error", "Cancelled"), 1)
			helpers.assert_eq({ world.borrowed(), #world.live_timers() }, { true, 1 })
			world.hooks = {}
			helpers.assert_eq(sender.send("next", CLIPBOARD), true, "the debt is paid by the next paste")
			helpers.assert_eq(world.restores, 2)
		end)
	end)

	helpers.it("is reported and retried when a refused paste could not be undone", function()
		with_sender(function(sender, world)
			world.hooks = { begin = function() error("admission closed") end, restore = answers_false }
			helpers.assert_eq(sender.send("payload", CLIPBOARD), false)
			helpers.assert_eq(world.logger.count("error", "rollback"), 1)
			helpers.assert_eq(#world.live_timers(), 1)
			world.hooks = {}
			world.fire_timers(DELAY)
			assert_untouched(world)
		end)
	end)

	helpers.it("is undone first by the next paste when that refused one could not be", function()
		with_sender(function(sender, world)
			world.hooks = { begin = function() error("admission closed") end, restore = answers_false }
			helpers.assert_eq(sender.send("payload", CLIPBOARD), false)
			world.hooks = {}
			helpers.assert_eq(sender.send("next", CLIPBOARD), true)
			helpers.assert_eq(world.restores, 2, "the user's copy came back before it was taken again")
		end)
	end)

	helpers.it("is undone once when its own cancellation could not undo it", function()
		with_sender(function(sender, world)
			world.hooks = { emit = answers_false, restore = answers_false }
			helpers.assert_eq(sender.send("payload", CLIPBOARD), false)
			helpers.assert_eq(world.restores, 1)
			helpers.assert_eq(world.logger.count("error", "rollback"), 0, "the cancellation already reported it")
			helpers.assert_eq(#world.live_timers(), 1)
		end)
	end)

	helpers.it("gets a new retry when a cancelled paste left none", function()
		with_sender(function(sender, world)
			helpers.assert_eq(sender.send("payload", CLIPBOARD), true)
			world.hooks.after = function() return { timer = nil }, false end
			world.fire_timers(DELAY)
			helpers.assert_eq(#world.live_timers(), 0)
			world.hooks = { restore = answers_false }
			world.settle_paste("cancelled")
			helpers.assert_eq(#world.live_timers(), 1)
		end)
	end)

	helpers.it("withdraws the leave to post of a paste that could not be followed", function()
		with_sender(function(sender, world)
			world.hooks = { on_complete = function() error("no observer") end, cancel = function() return true end,
				restore = answers_false }
			helpers.assert_eq(sender.send("payload", CLIPBOARD), false)
			helpers.assert_eq(world.pastes[1].publication.cached(), false)
		end)
	end)
end)
