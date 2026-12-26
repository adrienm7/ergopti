--- tests/unit/hotstrings/engine/reminder/test_reminder_owner.lua

--- ==============================================================================
--- MODULE: Hotstring Reminder Owner (Linux)
--- DESCRIPTION:
--- The reminder over the real engine: the ports it refuses to start without,
--- the mode and catalogue it follows, what its start sends to the desktop and
--- logs, and what a Backspace after an erase can bring back.
--- ==============================================================================

local helpers = require("tests.helpers")
local Recorder = require("tests.support.hotstrings.log_recorder")
local Engine = require("hotstrings.engine.engine")

local REMINDER = "hotstrings.engine.expander.reminder"

local function configure(mode)
	local WordReset = require("hotstrings.engine.word_reset")
	assert(WordReset.adopt_configuration({ hotstrings = { reminder_mode = mode } }))
end

--- Runs `body(reminder, world, said)` over a fresh reminder, engine and logger.
local function run(mode, body)
	Recorder.run(function(said)
		helpers.load_module("hotstrings.engine.word_reset")
		configure(mode)
		local reminder = helpers.load_module(REMINDER)
		local engine = Engine.new()
		engine:load_mappings({ { trigger = "rdv", replacement = "rendez-vous", is_word = true } })
		local world = { engine = engine, turns = {}, notices = {} }
		function world.defer(fn) world.turns[#world.turns + 1] = fn end
		function world.settle()
			local turns = world.turns
			world.turns = {}
			for _, fn in ipairs(turns) do fn() end
		end
		function world.ports()
			return { engine = engine, defer = world.defer, translate = function(key) return key .. " {1} {2}" end,
				notify = function(text) world.notices[#world.notices + 1] = text end,
				caret_steps = require("hotstrings.engine.injector").caret_steps,
				is_blocked = function() return false end }
		end
		--- Feeds the engine then the reminder, as the daemon does.
		function world.type(text)
			local result
			for ch in text:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
				engine:on_char(ch, {})
				result = reminder.on_char(ch, "gedit") or result
			end
			world.settle()
			return result
		end
		body(reminder, world, said)
		reminder._reset_for_tests()
	end)
end

helpers.describe("hotstring reminder owner (Linux)", function()
	helpers.it("refuses to start without a port and blames the caller (reminder-owner-ports)", function()
		run("reminder", function(reminder, world)
			local function refused(ports, message)
				local line
				local ok, problem = pcall(function()
					line = debug.getinfo(1, "l").currentline + 1
					reminder.init(ports)
				end)
				helpers.assert_true(not ok, message)
				helpers.assert_true(tostring(problem):find(":" .. line .. ": " .. message, 1, true) ~= nil, tostring(problem))
			end
			for _, name in ipairs({ "defer", "notify", "translate", "caret_steps", "is_blocked", "engine" }) do
				local ports = world.ports()
				ports[name] = nil
				refused(ports, "the hotstring reminder needs the " .. name .. " port")
			end
			reminder.init(world.ports())
			refused(world.ports(), "the hotstring reminder is already initialized")
			reminder._reset_for_tests()
			helpers.assert_eq(reminder.on_char(" ", "gedit"), nil, "a forgotten reminder is silent")
			reminder.init(world.ports())
		end)
	end)

	helpers.it("indexes at start, logs its start and keeps its notice for the shared time (reminder-owner-start)", function()
		run("reminder", function(reminder, world, said)
			local Timings = require("core.timing.engine.timings")
			helpers.assert_eq(reminder.DISPLAY_MS, Timings.ms("hotstrings", "reminder_display_ms"))
			reminder.init(world.ports())
			helpers.assert_true(said():find("start hotstrings.reminder Hotstring reminder initialising", 1, true) ~= nil, said())
			helpers.assert_true(said():find(
				"success hotstrings.reminder Hotstring reminder initialised (reminder).", 1, true) ~= nil, said())
			world.settle()
			world.type("rendez-vous ")
			helpers.assert_eq(world.notices, { "hotstring_reminder.notice rendez-vous rdv" }, "the first word is judged")
		end)
	end)

	helpers.it("follows a mode chosen later and a catalogue loaded later (reminder-owner-follows)", function()
		run("off", function(reminder, world)
			reminder.init(world.ports())
			world.type("rendez-vous ")
			configure("reminder")
			world.type("ok ")
			world.type("rendez-vous ")
			helpers.assert_eq(#world.notices, 1)
			world.engine:load_mappings({ { trigger = "bjr", replacement = "bonjour", is_word = true } })
			world.type("ok ")
			world.type("bonjour ")
			helpers.assert_eq(world.notices[2], "hotstring_reminder.notice bonjour bjr")
		end)
	end)

	helpers.it("hands the daemon an erase of exactly what was typed (reminder-owner-erase)", function()
		run("strict", function(reminder, world)
			reminder.init(world.ports())
			world.settle()
			local result = world.type("rendez-vous ")
			local erased = result.erased
			result.erased = nil
			helpers.assert_eq(result, { trigger = "rendez-vous", typed_trigger = "rendez-vous", replacement = "",
				backspace_count = 12, terminator = " ", end_char = true, consume_terminator = true,
				final_result = false, is_private = false })
			helpers.assert_eq(erased.typed, "rendez-vous")
		end)
	end)
end)

helpers.describe("hotstring reminder owner: the daemon's start (Linux)", function()
	--- The daemon's collaborators of M.start.
	local function daemon(world, notifier)
		return { engine = world.engine, defer = world.defer, notifier = notifier,
			caret_steps = require("hotstrings.engine.injector").caret_steps }
	end

	helpers.it("sends a private transient notice in the user's language (reminder-owner-notice)", function()
		run("reminder", function(reminder, world, said)
			local sent = {}
			reminder.start(daemon(world, { send = function(text, options) sent[#sent + 1] = { text, options } end }))
			world.settle()
			world.settle()
			world.type("rendez-vous ")
			helpers.assert_eq(#sent, 1)
			helpers.assert_eq(sent[1][2], { level = "info", private = true, transient = true })
			helpers.assert_true(sent[1][1]:find("rdv", 1, true) ~= nil and sent[1][1]:find("rendez-vous", 1, true) ~= nil,
				sent[1][1])
			helpers.assert_true(said():find("was not started", 1, true) == nil, said())
		end)
	end)

	helpers.it("stays quiet without a desktop notifier (reminder-owner-no-notifier)", function()
		run("reminder", function(reminder, world)
			reminder.start(daemon(world, nil))
			world.settle()
			world.settle()
			local ok, problem = pcall(world.type, "rendez-vous ")
			helpers.assert_true(ok, tostring(problem))
		end)
	end)

	helpers.it("logs why it could not start (reminder-owner-failed-start)", function()
		run("reminder", function(reminder, world, said)
			reminder.start({ defer = world.defer })
			world.settle()
			helpers.assert_true(said():find("error hotstrings.reminder The hotstring reminder was not started: ", 1, true)
				~= nil and said():find("needs the", 1, true) ~= nil, said())
		end)
	end)
end)

helpers.describe("hotstring reminder owner: what a Backspace brings back (Linux)", function()
	--- The text to type back and what stands before it, after an erase of "x ".
	local function restored(reminder, before)
		return reminder.restored_text({ buffer_before = before, erased = { typed = "x", tail = " " } })
	end

	helpers.it("retypes the one character the Backspace deleted, however long (reminder-owner-restore)", function()
		run("strict", function(reminder, world)
			reminder.init(world.ports())
			for _, case in ipairs({ { "a", "", "a" }, { "ab", "a", "b" }, { "mutated", "mutate", "d" },
				{ "ae\204\129", "a", "e\204\129" } }) do
				local text, prefix = restored(reminder, case[1])
				helpers.assert_eq(text, case[3] .. "x ", case[1])
				helpers.assert_eq(prefix, case[2], case[1])
			end
		end)
	end)

	helpers.it("gives nothing back when the deleted character is unknown (reminder-owner-unknown)", function()
		run("strict", function(reminder, world)
			reminder.init(world.ports())
			-- Nothing before the erase, or a lone continuation byte no Backspace is counted for.
			for _, before in ipairs({ "", "\128" }) do
				local text, prefix = restored(reminder, before)
				helpers.assert_eq(text, nil)
				helpers.assert_eq(prefix, before)
			end
		end)
	end)
end)
