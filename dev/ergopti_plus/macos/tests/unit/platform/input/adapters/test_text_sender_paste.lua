--- tests/unit/platform/input/adapters/test_text_sender_paste.lua

--- ==============================================================================
--- MODULE: Text Sender Paste
--- DESCRIPTION:
--- A pasted text borrows the clipboard: it takes the user's copy, publishes its
--- payload, posts one Cmd+V, and gives the copy back once the receiving application
--- had its time. A copy made by the user meanwhile is never overwritten.
--- ==============================================================================

local helpers = require("tests.helpers")
local Sender = require("tests.support.platform.input_adapters_sender")

local with_sender, DELAY = Sender.with_sender, Sender.RESTORE_DELAY

--- Pastes a text, which must be accepted.
local function paste(sender, text)
	helpers.assert_eq(sender.send(text or "payload", { mode = "clipboard" }), true)
end

--- Asserts the borrow is over and the user has their copy back.
local function assert_given_back(world, promise)
	helpers.assert_eq(world.content, Sender.ORIGINAL, promise)
	helpers.assert_eq(world.borrowed(), false, promise)
	helpers.assert_eq(#world.live_timers(), 0, promise)
end

helpers.describe("text sender paste: from the user's copy and back", function()
	helpers.it("publishes the text, posts Cmd+V once and restores after the application's time", function()
		with_sender(function(sender, world)
			helpers.assert_eq(world.borrowed(), false)
			paste(sender)
			helpers.assert_eq(world.text(), "payload")
			helpers.assert_eq(world.borrowed(), true)
			local tx = world.pastes[1]
			helpers.assert_eq({ tx.owner, tx.effect, tx.keys }, { "text_sender.clipboard", "action", "cmd+v" })
			helpers.assert_eq(world.live_timers()[1].delay, DELAY)
			world.settle_paste("complete", {}, "dispatched")
			world.fire_timers(DELAY)
			assert_given_back(world)
			helpers.assert_eq(world.restores, 1)
			helpers.assert_eq(#world.pastes, 1)
			helpers.assert_eq(world.logger.count("error"), 0)
		end)
	end)

	helpers.it("clears a clipboard that was empty", function()
		with_sender(function(sender, world)
			world.content = {}
			world.hs.pasteboard.allContentTypes = function() return {} end
			paste(sender)
			world.settle_paste("complete", {}, "dispatched")
			world.fire_timers(DELAY)
			helpers.assert_eq(world.content, {})
			helpers.assert_eq(world.restores, 1)
		end)
	end)

	helpers.it("waits while the paste is still queued, then a full delay after it", function()
		with_sender(function(sender, world)
			paste(sender)
			for _ = 1, 3 do world.fire_timers(DELAY) end
			helpers.assert_eq(world.text(), "payload", "Cmd+V has not been posted yet")
			world.now = world.now + DELAY / 2
			world.settle_paste("complete", {}, "dispatched")
			world.fire_timers(DELAY / 2)
			helpers.assert_eq(world.text(), "payload", "the application had half its time")
			helpers.assert_eq(#world.live_timers(), 1)
			world.fire_timers(DELAY / 2)
			assert_given_back(world, "exactly one delay after the paste")
			helpers.assert_eq(world.logger.count("error"), 0, "waiting is no failure")
		end)
	end)
end)

helpers.describe("text sender paste: how the paste ended", function()
	for _, case in ipairs({
		{ "failed", { native_down_attempted = true }, "failed", "whose Cmd+V may have landed" },
		{ "cancelled", {}, "dispatched", "cancelled after its Cmd+V" },
		{ "complete", nil, nil, "completed without a dispatch report" },
	}) do
		helpers.it("leaves its time to a paste " .. case[4], function()
			with_sender(function(sender, world)
				paste(sender)
				world.settle_paste(case[1], case[2], case[3])
				helpers.assert_eq(world.text(), "payload")
				world.fire_timers(DELAY)
				assert_given_back(world)
			end)
		end)
	end

	helpers.it("restores at once when the paste never left", function()
		for _, batch in ipairs({ false, { native_down_attempted = false } }) do
			with_sender(function(sender, world)
				paste(sender)
				world.settle_paste("cancelled", batch or nil, "cancelled")
				assert_given_back(world)
				helpers.assert_eq(world.logger.count("error"), 0)
			end)
		end
	end)

	helpers.it("hears the end of a paste once, and never of a former one", function()
		with_sender(function(sender, world)
			paste(sender, "first")
			local first = world.pastes[1]
			world.settle_paste("complete", {}, "dispatched")
			world.fire_timers(DELAY)
			paste(sender, "second")
			first.complete(first, "cancelled")
			helpers.assert_eq(world.text(), "second", "the first paste has no say on the second")
			helpers.assert_eq(world.pastes[2].publication.cached(), true, "the second may still post its Cmd+V")
			world.settle_paste("complete", {}, "dispatched")
			world.now = world.now + DELAY / 2
			world.pastes[2].complete(world.pastes[2], "cancelled")
			helpers.assert_eq(world.text(), "second", "the paste already ended")
			world.fire_timers(DELAY / 2)
			assert_given_back(world, "a second report does not extend the application's time")
		end)
	end)
end)

helpers.describe("text sender paste: when Cmd+V may still be posted", function()
	helpers.it("only while its own payload is on the clipboard", function()
		with_sender(function(sender, world)
			paste(sender)
			local publication = world.pastes[1].publication
			helpers.assert_eq({ publication.cached(), publication.current() }, { true, true })
			world.hooks.count = function() return nil end
			helpers.assert_eq({ publication.cached(), publication.current() }, { true, false }, "an unreadable clipboard")
			world.hooks.count = nil
			world.copy("the user's new copy")
			helpers.assert_eq({ publication.cached(), publication.current() }, { true, false }, "another copy")
		end)
	end)

	helpers.it("no more once the paste ended", function()
		with_sender(function(sender, world)
			paste(sender)
			local publication = world.pastes[1].publication
			world.settle_paste("complete", {}, "dispatched")
			helpers.assert_eq({ publication.cached(), publication.current() }, { false, false })
			world.fire_timers(DELAY)
			world.count = world.count - 1
			helpers.assert_eq(publication.cached(), false)
		end)
	end)

	helpers.it("no more when the paste ends while the clipboard is read", function()
		with_sender(function(sender, world)
			paste(sender)
			local publication = world.pastes[1].publication
			world.hooks.count = function()
				world.hooks.count = nil
				world.settle_paste("complete", {}, "dispatched")
				return world.count
			end
			helpers.assert_eq(publication.current(), false)
		end)
	end)
end)

helpers.describe("text sender paste: a second text", function()
	helpers.it("is refused while the first is queued or being read, and leaves it alone", function()
		with_sender(function(sender, world)
			paste(sender, "first")
			local function refused(promise)
				helpers.assert_eq(sender.send("second", { mode = "clipboard" }), false, promise)
				helpers.assert_eq(world.text(), "first", promise)
				helpers.assert_eq(#world.pastes, 1, promise)
			end
			refused("Cmd+V is queued")
			helpers.assert_eq(world.logger.count("error"), 1, "one report, and no rollback of the first")
			world.settle_paste("complete", {}, "dispatched")
			world.now = world.now + DELAY / 2
			refused("the application still reads")
			world.fire_timers(DELAY / 2)
			assert_given_back(world)
		end)
	end)

	helpers.it("keeps the user's first copy when it takes over a restore that is due", function()
		with_sender(function(sender, world)
			paste(sender, "first")
			world.settle_paste("complete", {}, "dispatched")
			world.now = world.now + DELAY
			world.borrowers.register("search", function() return true end)
			paste(sender, "second")
			helpers.assert_eq(world.text(), "second", "its own borrow is no other family's")
			helpers.assert_eq(#world.live_timers(), 1, "the first restore is cancelled")
			world.borrowers.register("search", function() return false end)
			world.settle_paste("complete", {}, "dispatched")
			world.fire_timers(DELAY)
			assert_given_back(world)
			helpers.assert_eq(world.restores, 1)
		end)
	end)

	helpers.it("takes the user's new copy as the one to give back", function()
		with_sender(function(sender, world)
			paste(sender, "first")
			world.settle_paste("complete", {}, "dispatched")
			world.now = world.now + DELAY
			world.copy("the user's new copy")
			paste(sender, "second")
			world.settle_paste("complete", {}, "dispatched")
			world.fire_timers(DELAY)
			helpers.assert_eq(world.text(), "the user's new copy")
		end)
	end)
end)

helpers.describe("text sender paste: a copy made by the user", function()
	for _, case in ipairs({
		{ "after Cmd+V", function(world) world.settle_paste("complete", {}, "dispatched"); world.copy("new") end },
		{ "before Cmd+V", function(world) world.copy("new"); world.settle_paste("complete", {}, "dispatched") end },
	}) do
		helpers.it("is kept when made " .. case[1], function()
			with_sender(function(sender, world)
				paste(sender)
				case[2](world)
				world.fire_timers(DELAY)
				helpers.assert_eq(world.text(), "new")
				helpers.assert_eq({ world.restores, world.borrowed(), #world.live_timers() }, { 0, false, 0 })
				helpers.assert_eq(world.logger.count("info"), 1, "the kept copy is recorded")
				helpers.assert_eq(world.logger.count("error"), 0)
			end)
		end)
	end

	helpers.it("is kept when the paste is cancelled", function()
		with_sender(function(sender, world)
			paste(sender)
			world.copy("new")
			world.settle_paste("cancelled")
			helpers.assert_eq({ world.text(), world.restores, world.borrowed() }, { "new", 0, false })
			helpers.assert_eq(world.logger.count("error"), 0)
		end)
	end)
end)
