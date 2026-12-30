--- tests/unit/platform/input/adapters/test_text_sender_restore_timers.lua

--- ==============================================================================
--- MODULE: Text Sender Restore Timers
--- DESCRIPTION:
--- The timer that gives the user's copy back may refuse to be armed, to be
--- cancelled or to stop. The copy is then given back another way, and a timer that
--- was not released is released before any other paste.
--- ==============================================================================

local helpers = require("tests.helpers")
local Sender = require("tests.support.platform.input_adapters_sender")

local with_sender, DELAY = Sender.with_sender, Sender.RESTORE_DELAY
local CLIPBOARD = { mode = "clipboard" }

local function answers_false() return false end
local function no_timer() return { timer = nil }, false end

--- Pastes a text and lets the application receive it.
local function paste(sender, world, text)
	helpers.assert_eq(sender.send(text or "payload", CLIPBOARD), true)
	world.settle_paste("complete", {}, "dispatched")
end

--- Asserts the borrow is over and the user has their copy back.
local function assert_given_back(world, promise)
	helpers.assert_eq(world.content, Sender.ORIGINAL, promise)
	helpers.assert_eq({ world.borrowed(), #world.live_timers() }, { false, 0 }, promise)
end

helpers.describe("text sender restore: a retry that cannot be armed", function()
	--- Pastes, refuses the due restore and the timer of its retry.
	local function refuse_retry(sender, world, defer)
		paste(sender, world)
		world.hooks = { restore = answers_false, after = no_timer, defer = defer }
		world.fire_timers(DELAY)
		helpers.assert_eq({ world.text(), world.borrowed() }, { "payload", true })
		world.hooks = {}
	end

	helpers.it("is done after the current event instead", function()
		with_sender(function(sender, world)
			refuse_retry(sender, world)
			helpers.assert_eq(#world.deferred, 1)
			helpers.assert_eq(world.logger.count("error"), 2, "the refused restore, by each layer, and no lost retry")
			world.run_deferred()
			assert_given_back(world)
			helpers.assert_eq(world.logger.count("error"), 2, "a restore that is done is no failure")
		end)
	end)

	helpers.it("is tried again when the deferred restore is refused as well", function()
		with_sender(function(sender, world)
			refuse_retry(sender, world)
			local before = world.logger.count("error", "retained")
			world.hooks.restore = answers_false
			world.run_deferred()
			helpers.assert_eq(world.logger.count("error", "retained"), before + 1)
			helpers.assert_eq(#world.live_timers(), 1)
			world.hooks = {}
			world.fire_timers(DELAY)
			assert_given_back(world)
		end)
	end)

	helpers.it("is forgotten when a paste took the clipboard over in between", function()
		with_sender(function(sender, world)
			refuse_retry(sender, world)
			helpers.assert_eq(sender.send("next", CLIPBOARD), true)
			local restores, errors = world.restores, world.logger.count("error")
			world.run_deferred()
			helpers.assert_eq({ world.text(), world.restores }, { "next", restores })
			helpers.assert_eq(world.logger.count("error"), errors, "a restore of the past is no failure")
		end)
	end)

	for name, defer in pairs({
		["is refused"] = answers_false, raises = function() error("defer raised") end,
		["runs at once"] = function(callback) callback(); return true end,
	}) do
		helpers.it("is reported when the deferral too " .. name .. ", and left to the next paste", function()
			with_sender(function(sender, world)
				refuse_retry(sender, world, defer)
				helpers.assert_eq(world.logger.count("error", "could not be armed"), 1)
				helpers.assert_eq(world.restores, 1, "no second restore inside the refusal")
				helpers.assert_eq(#world.live_timers(), 0)
				paste(sender, world, "next")
				world.fire_timers(DELAY)
				assert_given_back(world)
			end)
		end)
	end

	helpers.it("waits for the paste's end, not for the current event, while Cmd+V is queued", function()
		with_sender(function(sender, world)
			helpers.assert_eq(sender.send("payload", CLIPBOARD), true)
			world.hooks.after = no_timer
			world.fire_timers(DELAY)
			helpers.assert_eq(world.logger.count("error"), 1, "the missing timer is reported")
			helpers.assert_eq({ world.text(), #world.deferred }, { "payload", 0 })
			world.hooks = {}
			world.settle_paste("complete", {}, "dispatched")
			world.fire_timers(DELAY)
			assert_given_back(world)
		end)
	end)
end)

helpers.describe("text sender restore: a retry refused while another paste is asked", function()
	helpers.it("refuses the next paste while the copy it would lose is still not given back", function()
		with_sender(function(sender, world)
			paste(sender, world)
			-- The application's time to read the paste ends while the timer is refused.
			world.hooks.after = function() world.now = world.now + DELAY; return no_timer() end
			world.fire_timers(0)
			helpers.assert_eq({ #world.deferred, world.restores }, { 1, 0 })
			world.hooks = { restore = answers_false }
			world.run_deferred()
			helpers.assert_eq(sender.send("next", CLIPBOARD), false)
			helpers.assert_eq({ world.text(), world.payloads }, { "payload", { "payload" } })
			world.hooks = {}
			world.fire_timers(DELAY)
			assert_given_back(world)
		end)
	end)

	helpers.it("is armed at the second attempt when each way refuses one more time", function()
		with_sender(function(sender, world)
			world.hooks = { restore = answers_false, after = no_timer, defer = answers_false }
			helpers.assert_eq(sender.send("one", CLIPBOARD), false)
			helpers.assert_eq({ world.text(), world.borrowed() }, { "one", true })
			world.hooks.after = function() world.hooks.after = nil; return no_timer() end
			world.hooks.defer = function() world.hooks.defer = nil; return false end
			helpers.assert_eq(sender.send("two", CLIPBOARD), false)
			world.hooks = {}
			world.fire_timers(DELAY)
			world.run_deferred()
			assert_given_back(world, "the copy comes back without another paste")
		end)
	end)

	helpers.it("gives the user's copy back first when a paste is asked while this one is armed", function()
		with_sender(function(sender, world)
			world.hooks.after = function()
				world.hooks.after = nil
				helpers.assert_eq(sender.send("inner", CLIPBOARD), true)
				return no_timer()
			end
			sender.send("outer", CLIPBOARD)
			helpers.assert_eq({ world.restores >= 1, world.payloads }, { true, { "outer", "inner" } })
		end)
	end)
end)

helpers.describe("text sender restore: a timer that is not released", function()
	helpers.it("gives the copy back itself and refuses the paste that could not cancel it", function()
		with_sender(function(sender, world)
			paste(sender, world, "first")
			world.now = world.now + DELAY
			world.hooks.cancel_timer = answers_false
			helpers.assert_eq(sender.send("second", CLIPBOARD), false)
			helpers.assert_eq(world.content, Sender.ORIGINAL)
			helpers.assert_eq({ world.borrowed(), world.payloads }, { false, { "first" } })
			helpers.assert_eq(sender.send("second", CLIPBOARD), false, "the timer is still not released")
			helpers.assert_eq(world.payloads, { "first" })
			world.hooks = {}
			paste(sender, world, "second")
			helpers.assert_eq(#world.live_timers(), 1, "the old timer was released first")
			world.fire_timers(DELAY)
			assert_given_back(world)
		end)
	end)

	helpers.it("reports a cancellation that raises like one that is refused", function()
		with_sender(function(sender, world)
			paste(sender, world, "first")
			world.now = world.now + DELAY
			world.hooks.cancel_timer = function() error("stop raised") end
			helpers.assert_eq(sender.send("second", CLIPBOARD), false)
			helpers.assert_true(world.logger.count("error", "stop raised") >= 1)
			helpers.assert_eq(world.content, Sender.ORIGINAL)
		end)
	end)

	helpers.it("arms another retry when neither the timer nor the copy could be settled", function()
		with_sender(function(sender, world)
			paste(sender, world, "first")
			world.now = world.now + DELAY
			world.hooks = { cancel_timer = answers_false, restore = answers_false }
			helpers.assert_eq(sender.send("second", CLIPBOARD), false)
			helpers.assert_eq({ world.text(), world.borrowed() }, { "first", true })
			helpers.assert_eq(#world.deferred >= 1, true, "the copy is still going to be given back")
			world.hooks = {}
			world.run_deferred()
			assert_given_back(world)
		end)
	end)

	helpers.it("releases, with the clipboard, a timer that fired but did not stop", function()
		with_sender(function(sender, world)
			paste(sender, world)
			world.now = world.now + DELAY
			local timer = world.live_timers()[1]
			timer.callback()
			helpers.assert_nil(timer.timer, "the fired timer is cancelled for good")
			assert_given_back(world)
		end)
	end)

	helpers.it("ignores a late delivery of a timer it replaced", function()
		with_sender(function(sender, world)
			paste(sender, world, "first")
			local stale = world.live_timers()[1]
			world.now = world.now + DELAY
			helpers.assert_eq(sender.send("second", CLIPBOARD), true)
			local restores = world.restores
			stale.callback()
			helpers.assert_eq({ world.text(), world.restores }, { "second", restores })
			helpers.assert_eq(#world.live_timers(), 1, "it arms no timer of its own")
		end)
	end)
end)
