--- tests/unit/platform/input/adapters/test_text_sender_ownership.lua

--- ==============================================================================
--- MODULE: Text Sender Clipboard Ownership
--- DESCRIPTION:
--- The change count of the clipboard says whose copy it holds. Whatever moment it
--- moves or stops answering at, the sender neither pastes nor overwrites a copy it
--- did not write, and no second paste slips in while it works on the clipboard.
--- ==============================================================================

local helpers = require("tests.helpers")
local Sender = require("tests.support.platform.input_adapters_sender")

local with_sender, DELAY = Sender.with_sender, Sender.RESTORE_DELAY
local CLIPBOARD = { mode = "clipboard" }

-- Reads of the change count by one paste: one by the sender, two by the snapshot,
-- one by the sender again, two around the payload, then the check of its owner.
local LAST_SNAPSHOT_READ, FIRST_WRITE_READ, OWNER_CHECK = 4, 5, 7

local function answers_nothing() return nil end

--- Pastes a text and lets the application receive it.
local function paste(sender, world, text)
	helpers.assert_eq(sender.send(text or "payload", CLIPBOARD), true)
	world.settle_paste("complete", {}, "dispatched")
end

helpers.describe("text sender ownership: a paste being prepared", function()
	helpers.it("is refused when another copy lands between two of its steps", function()
		for _, read in ipairs({ LAST_SNAPSHOT_READ, FIRST_WRITE_READ }) do
			with_sender(function(sender, world)
				world.at_count_read(read, function() world.copy("new") end)
				helpers.assert_eq(sender.send("payload", CLIPBOARD), false)
				helpers.assert_eq({ world.text(), #world.payloads, #world.pastes }, { "new", 0, 0 }, "read " .. read)
				helpers.assert_eq({ world.borrowed(), world.restores }, { false, 0 }, "read " .. read)
			end)
		end
	end)

	helpers.it("posts no Cmd+V when another copy replaced its payload", function()
		with_sender(function(sender, world)
			world.at_count_read(OWNER_CHECK, function() world.copy("new") end)
			helpers.assert_eq(sender.send("payload", CLIPBOARD), false)
			helpers.assert_eq({ world.text(), #world.pastes, world.borrowed() }, { "new", 0, false })
			helpers.assert_eq(world.logger.count("error", "changed after"), 1)
		end)
	end)

	helpers.it("posts no Cmd+V when the owner of its payload cannot be checked", function()
		with_sender(function(sender, world)
			world.at_count_read(OWNER_CHECK, answers_nothing)
			helpers.assert_eq(sender.send("payload", CLIPBOARD), false)
			helpers.assert_eq(world.logger.count("error", "unavailable"), 1)
			helpers.assert_eq({ #world.pastes, world.content }, { 0, Sender.ORIGINAL }, "the readable count allows the rollback")
		end)
	end)

	helpers.it("takes no snapshot whose first or last count is missing", function()
		with_sender(function(sender, world)
			local reads = 0
			world.hooks.count = function()
				reads = reads + 1
				if reads ~= 1 and reads ~= LAST_SNAPSHOT_READ then return world.count end
				return nil
			end
			helpers.assert_eq(sender.send("payload", CLIPBOARD), false)
			helpers.assert_eq({ #world.payloads, world.borrowed() }, { 0, false })
		end)
	end)
end)

helpers.describe("text sender ownership: a restore that is due", function()
	helpers.it("waits for the count to answer again", function()
		with_sender(function(sender, world)
			paste(sender, world)
			world.hooks.count = answers_nothing
			world.fire_timers(DELAY)
			helpers.assert_eq({ world.text(), world.borrowed(), world.restores }, { "payload", true, 0 })
			helpers.assert_eq(world.logger.count("error", "unavailable"), 1, "the report gives the cause")
			world.hooks = {}
			world.fire_timers(DELAY)
			helpers.assert_eq({ world.content, world.borrowed() }, { Sender.ORIGINAL, false })
		end)
	end)

	helpers.it("keeps what it knew when the count fails just before the write", function()
		with_sender(function(sender, world)
			paste(sender, world)
			world.at_count_read(2, answers_nothing)
			world.fire_timers(DELAY)
			helpers.assert_eq({ world.text(), world.restores }, { "payload", 0 })
			world.hooks = {}
			world.fire_timers(DELAY)
			helpers.assert_eq(world.content, Sender.ORIGINAL)
		end)
	end)

	helpers.it("is over, without a failure, when a copy follows its refusal", function()
		with_sender(function(sender, world)
			paste(sender, world)
			world.hooks.restore = function() return false end
			world.at_count_read(4, function() world.copy("new") end)
			world.fire_timers(DELAY)
			helpers.assert_eq({ world.text(), world.borrowed(), #world.live_timers() }, { "new", false, 0 })
			helpers.assert_eq(world.logger.count("error", "retained"), 0)
		end)
	end)

	helpers.it("is not taken over by a paste while the count does not answer", function()
		with_sender(function(sender, world)
			paste(sender, world, "first")
			world.now = world.now + DELAY
			world.hooks.count = answers_nothing
			helpers.assert_eq(sender.send("second", CLIPBOARD), false)
			helpers.assert_eq(world.payloads, { "first" })
			helpers.assert_true(world.logger.count("error", "change count is unavailable") > 0,
				"the paste is refused for the unreadable count itself")
			helpers.assert_eq(world.logger.count("error", "payload refused"), 0, "nothing was written")
			world.hooks = {}
			world.fire_timers(DELAY)
			helpers.assert_eq(world.content, Sender.ORIGINAL)
		end)
	end)

	helpers.it("lets the next paste through once a stuck timer ended by itself", function()
		with_sender(function(sender, world)
			paste(sender, world, "first")
			world.now = world.now + DELAY
			world.hooks.cancel_timer = function() return false end
			helpers.assert_eq(sender.send("second", CLIPBOARD), false, "its timer is still owed")
			helpers.assert_eq(sender.send("third", CLIPBOARD), false)
			helpers.assert_eq(world.logger.count("error", "prior clipboard timer cleanup remains pending"), 2, "each refusal says why")
			world.hooks = {}
			for _, handle in ipairs(world.live_timers()) do handle.timer = nil end
			helpers.assert_eq(sender.send("third", CLIPBOARD), true)
		end)
	end)
end)

helpers.describe("text sender ownership: a restore that is due, part 2", function()
	helpers.it("lets the user's copy go once it is given back", function()
		with_sender(function(sender, world)
			local held = setmetatable({}, { __mode = "v" })
			world.content = { [Sender.TEXT_TYPE] = "private" }
			held.copy = world.content
			paste(sender, world)
			collectgarbage()
			helpers.assert_true(held.copy ~= nil, "the copy is kept while it is owed")
			world.fire_timers(DELAY)
			helpers.assert_eq(world.text(), "private")
			world.timers, world.pastes = {}, {}
			world.copy("something else")
			collectgarbage()
			collectgarbage()
			helpers.assert_nil(held.copy, "a restored copy is not kept in memory")
		end)
	end)
end)

helpers.describe("text sender ownership: two unknown payloads in a row", function()
	helpers.it("does not judge the second by the count of the first", function()
		with_sender(function(sender, world)
			--- A paste whose payload lands but whose count is lost.
			local function lose_count()
				world.hooks.write = function() world.hooks.count = answers_nothing; return true end
				helpers.assert_eq(sender.send("payload", CLIPBOARD), false)
				world.hooks = {}
				world.fire_timers(DELAY)
				helpers.assert_eq(world.borrowed(), true)
			end
			lose_count()
			world.copy("new")
			world.fire_timers(DELAY)
			helpers.assert_eq(world.borrowed(), false)
			lose_count()
			helpers.assert_eq(world.restores, 0)
		end)
	end)
end)

helpers.describe("text sender ownership: a paste asked for during another's step", function()
	--- Runs two full pastes, asking for another one at a given step of each.
	--- @param name string Hooked step.
	--- @param at_restore boolean Whether the step belongs to the restore.
	local function check_step(name, at_restore)
		with_sender(function(sender, world)
			for round = 1, 2 do
				local inner = {}
				local function intrude()
					world.hooks[name] = function()
						inner[#inner + 1] = sender.send("inner", CLIPBOARD)
						world.hooks[name] = nil
						if name == "read" then return world.content end
						return name ~= "restore"
					end
				end
				if not at_restore then intrude() end
				paste(sender, world)
				if at_restore then intrude() end
				world.fire_timers(DELAY)
				if at_restore then world.fire_timers(DELAY) end
				helpers.assert_eq(inner, { false }, name .. " in round " .. round)
				helpers.assert_eq(world.content, Sender.ORIGINAL)
			end
			for _, payload in ipairs(world.payloads) do helpers.assert_eq(payload, "payload") end
		end)
	end

	helpers.it("is refused while the user's copy is taken", function() check_step("read", false) end)
	helpers.it("is refused while the payload is written", function() check_step("write", false) end)
	helpers.it("is refused while the user's copy is given back", function() check_step("restore", true) end)

	helpers.it("is refused while the end of a borrow is recorded", function()
		with_sender(function(sender, world)
			local inner = {}
			local record = world.logger.info
			world.logger.info = function(...)
				inner[#inner + 1] = sender.send("inner", CLIPBOARD)
				return record(...)
			end
			for round = 1, 2 do
				paste(sender, world)
				world.copy("new")
				world.fire_timers(DELAY)
				helpers.assert_eq(inner[round], false, "round " .. round)
				helpers.assert_eq(world.text(), "new")
			end
		end)
	end)

	helpers.it("survives a log that raises while a borrow ends", function()
		with_sender(function(sender, world)
			paste(sender, world)
			world.copy("new")
			world.logger.info = function() error("log raised") end
			world.fire_timers(DELAY)
			helpers.assert_eq(world.logger.count("error", "log raised"), 1)
			helpers.assert_eq({ world.text(), world.borrowed(), #world.live_timers() }, { "new", false, 0 })
			helpers.assert_eq(sender.send("next", CLIPBOARD), true)
		end)
	end)
end)
