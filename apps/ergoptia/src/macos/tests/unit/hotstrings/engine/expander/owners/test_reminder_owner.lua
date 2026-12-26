--- tests/unit/hotstrings/engine/expander/owners/test_reminder_owner.lua

--- ==============================================================================
--- MODULE: Hotstring Reminder Owner
--- DESCRIPTION:
--- What the user sees when a text a hotstring produces is typed by hand: the
--- banner, the erase of strict mode, and the cases that stay silent because the
--- text was not typed by hand or cannot be given back.
--- ==============================================================================

local helpers = require("tests.helpers")

local NAME = "hotstrings.engine.expander.reminder"
local KEY_OF = { ["hotstring_reminder.notice"] = "remind {1} with {2}",
	["hotstring_reminder.notice_erased"] = "erased {1}, type {2}" }

local function mapping(extra)
	local out = { trigger = "hl*", plain_repl = "hello", repl = "hello", match_mode = "fold", priority = 1, seq = 1 }
	for key, value in pairs(extra or {}) do out[key] = value end
	return out
end

--- A reminder over recorded ports. `setup` overrides the world.
local function with(setup, body)
	local world = { mappings = { mapping() }, buffer = "", boundary = true, terminal = false, off = false,
		erase_ok = true, erased = {}, shown = {}, errors = {}, deferred = {}, clock = 1000 }
	for key, value in pairs(setup or {}) do world[key] = value end
	helpers.with_fresh_modules({ NAME, "core.logger.engine.shim", "hotstrings.engine.matcher.reminder" }, function()
		package.loaded["core.logger.engine.shim"] = setmetatable({}, { __index = function(_, level)
			return function(_, message, ...)
				if level == "error" then world.errors[#world.errors + 1] = string.format(message, ...) end
			end
		end })
		local core = { mappings = world.mappings, start_is_word_boundary = world.boundary, buffer = world.buffer }
		world.core = core
		world.owner = require(NAME).new(core, {
			erase = function(typed, tail, chars, char_len, display_ms, undone)
				world.erased[#world.erased + 1] = { typed = typed, tail = tail, chars = chars, len = char_len,
					ms = display_ms }
				world.undone = undone
				return world.erase_ok
			end,
			generation = function() return 1 end,
			is_terminal = function() return world.terminal end,
			is_off = function() return world.off end,
			is_blocked = function() return false end,
			defer = function(fn) world.deferred[#world.deferred + 1] = fn end,
			now_ms = function() return world.clock end,
			timings = {
				ms = function(_, key) return key == "reminder_display_ms" and 2000 or 500 end,
				count = function(_, key) return key == "reminder_notice_max_chars" and 40 or 1 end,
			},
			translate = function(key) return KEY_OF[key] end,
			show = function(text, seconds) world.shown[#world.shown + 1] = { text = text, seconds = seconds } end,
		})
		body(world.owner, world)
	end)
end

--- Runs what the module put on a later turn.
local function turn(world)
	while #world.deferred > 0 do table.remove(world.deferred, 1)() end
end

--- One hand-typed character, as the keymap notes it.
local function key(world, char)
	local before = world.core.buffer
	world.core.buffer = before .. char
	world.owner.typed(before, char)
end

local function typing(world, text)
	for char in text:gmatch(".[\128-\191]*") do key(world, char) end
end

--- Types a word and its space, and answers what the space did.
local function word(world, text)
	typing(world, text)
	key(world, " ")
	local consumed = world.owner.on_char(" ", 1)
	turn(world)
	return consumed
end

local function started(world, mode)
	helpers.assert_eq(world.owner.set_mode(mode), true)
	turn(world)
end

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
			typing(world, "hello")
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
