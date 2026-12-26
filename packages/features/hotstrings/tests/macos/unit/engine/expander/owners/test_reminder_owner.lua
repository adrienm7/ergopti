--- tests/unit/hotstrings/engine/expander/owners/test_reminder_owner.lua

--- ==============================================================================
--- MODULE: Hotstring Reminder Owner
--- DESCRIPTION:
--- What the user sees when a text a hotstring produces is typed by hand: the
--- banner, the erase of strict mode, and the cases that stay silent because the
--- text was not typed by hand or cannot be given back.
--- ==============================================================================

local helpers = require("tests.helpers")

local World = require("tests.support.hotstrings.worlds.reminder_world")
local with, turn, key, typing, word, started, mapping = World.with, World.turn, World.key, World.typing,
	World.word, World.started, World.mapping

helpers.describe("reminder of a hotstring typed by hand", function()
	helpers.it("shows the trigger for two seconds and keeps the text", function()
		with({}, function(owner, world)
			helpers.assert_eq(owner.mode(), "off")
			started(world, "reminder")
			helpers.assert_eq(owner.mode(), "reminder")
			helpers.assert_eq(word(world, "hello"), false)
			helpers.assert_eq(world.shown[1].text, "remind hello with hl*")
			helpers.assert_eq(world.shown[1].seconds, 2)
			helpers.assert_eq(#world.erased, 0)
		end)
	end)

	helpers.it("erases the text in strict mode and says so", function()
		with({}, function(_, world)
			started(world, "strict")
			helpers.assert_eq(word(world, "hello"), true)
			local erased = world.erased[1]
			helpers.assert_eq(erased.typed .. "|" .. erased.tail .. "|" .. erased.chars, "hello| | ")
			helpers.assert_eq(erased.len, 1)
			helpers.assert_eq(erased.ms, 2000)
			helpers.assert_eq(world.shown[1].text, "erased hello, type hl*")
		end)
	end)

	helpers.it("only reminds when the erase is refused or a terminal receives the keys", function()
		with({ erase_ok = false }, function(_, world)
			started(world, "strict")
			helpers.assert_eq(word(world, "hello"), false)
			helpers.assert_eq(world.shown[1].text, "remind hello with hl*")
		end)
		with({ terminal = true }, function(_, world)
			started(world, "strict")
			helpers.assert_eq(word(world, "hello"), false)
			helpers.assert_eq(#world.erased, 0)
			helpers.assert_eq(world.shown[1].text, "remind hello with hl*")
		end)
	end)

	helpers.it("stays silent for that trigger after the user undid an erase", function()
		with({}, function(owner, world)
			started(world, "strict")
			word(world, "hello")
			world.undone()
			owner.caret_moved()
			helpers.assert_eq(word(world, "hello"), false)
			helpers.assert_eq(#world.erased, 1)
		end)
	end)

	helpers.it("says nothing where hotstrings are off or the word is no output", function()
		with({ off = true }, function(_, world)
			started(world, "strict")
			helpers.assert_eq(word(world, "hello"), false)
			helpers.assert_eq(#world.shown, 0)
		end)
		with({}, function(_, world)
			started(world, "strict")
			helpers.assert_eq(word(world, "howdy"), false)
			helpers.assert_eq(#world.shown, 0)
		end)
	end)

end)

helpers.describe("reminder: what it never offers", function()
	helpers.it("does not offer a rule that types something else than its plain text", function()
		for label, extra in pairs({ keys = { repl = "hello{Left}" }, action = { action = "run" },
			template = { template = "x" } }) do
			with({ mappings = { mapping(extra) } }, function(_, world)
				started(world, "reminder")
				word(world, "hello")
				helpers.assert_eq(#world.shown, 0, label)
			end)
		end
	end)

	helpers.it("does not offer a word that only ends a longer one", function()
		with({ boundary = false }, function(_, world)
			started(world, "reminder")
			word(world, "hello")
			helpers.assert_eq(#world.shown, 0)
		end)
	end)
end)

helpers.describe("reminder counts only what was typed by hand", function()
	helpers.it("starts over when something else rewrote the buffer", function()
		with({}, function(_, world)
			started(world, "reminder")
			typing(world, "hell")
			world.core.buffer = "hell"  .. "o"
			key(world, " ")
			helpers.assert_eq(world.owner.on_char(" ", 1), false)
			turn(world)
			helpers.assert_eq(#world.shown, 0, "the pasted letter was never typed")
		end)
	end)

	helpers.it("answers nothing for a character the owner did not note", function()
		with({}, function(owner, world)
			started(world, "reminder")
			typing(world, "say hello")
			world.core.buffer = world.core.buffer .. " "
			helpers.assert_eq(owner.on_char(" ", 1), false)
			turn(world)
			helpers.assert_eq(#world.shown, 0)
		end)
	end)

	helpers.it("takes a Backspace out of the count", function()
		with({ buffer = "hel" }, function(owner, world)
			started(world, "reminder")
			typing(world, "loxx")
			for _ = 1, 2 do
				local before = world.core.buffer
				world.core.buffer = before:sub(1, -2)
				owner.backspaced(before)
			end
			helpers.assert_eq(world.core.buffer, "hello")
			key(world, " ")
			owner.on_char(" ", 1)
			turn(world)
			helpers.assert_eq(#world.shown, 0, "two of the letters were there before the typing")
		end)
		with({}, function(owner, world)
			started(world, "reminder")
			typing(world, "hellox")
			local before = world.core.buffer
			world.core.buffer = "hello"
			owner.backspaced(before)
			word(world, "")
			helpers.assert_eq(world.shown[1].text, "remind hello with hl*")
		end)
	end)
end)

helpers.describe("reminder counts what was erased and rewritten", function()
	helpers.it("counts from zero after something else wrote the buffer, however much was typed", function()
		with({}, function(_, world)
			started(world, "reminder")
			typing(world, "hello")
			world.core.buffer = "say hello"
			key(world, " ")
			helpers.assert_eq(world.owner.on_char(" ", 1), false)
			turn(world)
			helpers.assert_eq(#world.shown, 0)
		end)
	end)

	helpers.it("counts none of the letters that stood there after a rewrite", function()
		with({}, function(_, world)
			started(world, "reminder")
			typing(world, "q")
			world.core.buffer = "say h"
			word(world, "ello")
			helpers.assert_eq(#world.shown, 0, "the h was not typed")
		end)
	end)

	helpers.it("takes erased letters out of a long run", function()
		with({ buffer = "say hel" }, function(owner, world)
			started(world, "reminder")
			typing(world, "loxxxx")
			for _ = 1, 4 do
				local before = world.core.buffer
				world.core.buffer = before:sub(1, -2)
				owner.backspaced(before)
			end
			word(world, "")
			helpers.assert_eq(#world.shown, 0, "only the last two letters were typed")
		end)
	end)

	helpers.it("never counts below zero when more is erased than was typed", function()
		with({ buffer = "say he" }, function(owner, world)
			started(world, "reminder")
			typing(world, "q")
			for _ = 1, 2 do
				local before = world.core.buffer
				world.core.buffer = before:sub(1, -2)
				owner.backspaced(before)
			end
			word(world, "ello")
			helpers.assert_eq(#world.shown, 0, "the h was there before the typing")
		end)
	end)
end)

helpers.describe("reminder forgets a run it cannot vouch for", function()
	helpers.it("ignores a Backspace over a buffer it did not see and forgets the run on a caret move", function()
		with({}, function(owner, world)
			started(world, "reminder")
			typing(world, "hello")
			owner.backspaced("elsewhere")
			key(world, " ")
			owner.on_char(" ", 1)
			turn(world)
			helpers.assert_eq(#world.shown, 1)
			owner.caret_moved()
			world.clock = world.clock + 100000
			helpers.assert_eq(owner.on_char(" ", 1), false)
			turn(world)
			helpers.assert_eq(#world.shown, 1)
		end)
	end)

	helpers.it("counts nothing while it is off and refuses a mode that does not exist", function()
		with({}, function(owner, world)
			typing(world, "hello")
			started(world, "reminder")
			key(world, " ")
			helpers.assert_eq(owner.on_char(" ", 1), false)
			turn(world)
			helpers.assert_eq(#world.shown, 0)
			helpers.assert_eq(owner.set_mode("loud"), false)
			helpers.assert_eq(owner.mode(), "reminder")
			helpers.assert_true(world.errors[1]:find("loud", 1, true) ~= nil)
		end)
	end)
end)
