--- tests/unit/core/lifecycle/daemon/test_daemon_undo.lua

--- ==============================================================================
--- MODULE: Undo And Control Keys In The Running Daemon
--- DESCRIPTION:
--- What a Backspace right after an expansion gives back, what every other
--- editing key does to the word being typed, and what the metrics hear of it.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.daemon_world")
local Optional = require("tests.support.core.daemon_optional")

local STAR = "★"

local mapping = World.mapping

local BTW = { mapping("btw", "by the way") }
local ADN = { { trigger = "adn", replacement = "ADN" } }

--- Boots with mappings and hands the world an expansion already typed.
local function expanded(mappings, typed, facts, body)
	facts.mappings = mappings
	World.ready(facts, function(world)
		world.type(typed)
		body(world)
	end)
end

local ENDS = {
	["another character was typed"] = function(world) world.type("x"); return "by the wayx" end,
	["an arrow moved the caret"] = function(world) world.control("left"); return "by the way" end,
	["the pointer clicked"] = function(world) world.cb.onClick(272); return "by the way" end,
	["the focus was lost"] = function(world) world.guard_options.reset_text(); return "by the way" end,
	["a capture blocked the text"] = function(world)
		world.gate.acquire("test", 1); world.gate.release("test", 1); return "by the way"
	end,
	["input was lost"] = function(world) world.cb.onDesync(); return "by the way" end,
	["the script paused and resumed"] = function(world)
		world.script.toggle_pause(); world.script.toggle_pause(); return "by the way"
	end,
	["a chord was pressed"] = function(world) world.control("shortcut", { key = "c", mods = { ctrl = true } }); return "by the way" end,
}

helpers.describe("a Backspace right after an expansion", function()
	helpers.it("gives the typed trigger back, and the word with it", function()
		expanded(BTW, "btw", {}, function(world)
			world.backspace()
			helpers.assert_eq(world.screen, "btw")
			helpers.assert_eq(#world.injected, 2)
			helpers.assert_eq(world.engine:current_buffer(), "btw")
			helpers.assert_eq(world.called("layer.undone")[1][1], "btw")
			helpers.assert_true(world.logged("info", "Undo: restoring the trigger (3 char(s))."))
			world.backspace()
			helpers.assert_eq(world.screen, "bt", "a second Backspace is an ordinary one")
			helpers.assert_eq(#world.injected, 2)
			helpers.assert_eq(world.engine:current_buffer(), "bt")
		end)
	end)

	helpers.it("types the trigger into the field that held the expansion, keeping it private", function()
		expanded({ mapping("btw", "by the way", { is_private = true }) }, "btw", {}, function(world)
			world.backspace()
			helpers.assert_eq(world.injected[2].destination, world.injected[1].destination)
			helpers.assert_true(world.injected[2].private)
			helpers.assert_true(world.logged("info", "Undo: restoring a private trigger (content withheld)."))
			helpers.assert_eq(world.logged("info", "restoring the trigger ("), false)
		end)
	end)

	helpers.it("keeps the terminator the expansion typed back", function()
		expanded(ADN, "adn ", {}, function(world)
			helpers.assert_eq(world.screen, "ADN ")
			world.backspace()
			helpers.assert_eq(world.screen, "adn ")
		end)
	end)

	helpers.it("gives a magic trigger back without its magic key, ready to fire again", function()
		expanded({ mapping("adn" .. STAR, "ADN") }, "adn" .. STAR, {}, function(world)
			world.backspace()
			helpers.assert_eq(world.screen, "adn")
			world.type(STAR)
			helpers.assert_eq(world.screen, "ADN")
		end)
	end)

	helpers.it("only removes a repeated character, so the key can repeat it again", function()
		World.ready({ repeat_enabled = true }, function(world)
			world.type("po" .. STAR)
			world.backspace()
			helpers.assert_eq(world.screen, "po")
			helpers.assert_eq(#world.injected, 1, "nothing is typed back")
			helpers.assert_true(world.logged("info", "the magic key alone"))
			helpers.assert_eq(world.engine:current_buffer(), "po")
			world.type(STAR)
			helpers.assert_eq(world.screen, "poo")
		end)
	end)

	helpers.it("expires after the undo window, counted from the commit", function()
		World.ready({ mappings = BTW }, function(world)
			local window = require("hotstrings.engine.word_reset").backspace_restore_window_ms()
			world.type("btw")
			world.now = world.now + window - 50
			world.backspace()
			helpers.assert_eq(world.screen, "btw", "the last millisecond still undoes")
			world.backspace(); world.backspace(); world.backspace()
			world.type("btw")
			world.now = world.now + window - 49
			world.backspace()
			helpers.assert_eq(world.screen, "by the wa")
		end)
	end)
end)

helpers.describe("a Backspace right after an expansion (2)", function()
	for name, interrupt in pairs(ENDS) do
		helpers.it("is an ordinary Backspace once " .. name, function()
			local facts = { mappings = BTW, optional = {} }
			facts.prepare = function(world)
				local Gate = require("platform.input.capture_gate")
				local new = Gate.new
				package.loaded["platform.input.capture_gate"] = { new = function(options)
					world.gate = new(options); return world.gate
				end }
			end
			World.ready(facts, function(world)
				world.type("btw")
				local screen = interrupt(world)
				local injected = #world.injected
				world.backspace()
				helpers.assert_eq(#world.injected, injected, "nothing is typed back")
				helpers.assert_eq(world.screen, (screen:sub(1, -2)))
			end)
		end)
	end

	for _, modifier in ipairs({ "ctrl", "alt", "meta" }) do
		helpers.it("does not undo with " .. modifier .. " held: how much text went is unknown", function()
			expanded(BTW, "btw", {}, function(world)
				world.control("backspace", { mods = { [modifier] = true } })
				helpers.assert_eq(#world.injected, 1)
				helpers.assert_eq(world.engine:current_buffer(), "")
				world.backspace()
				helpers.assert_eq(#world.injected, 1, "and the record is gone")
			end)
		end)
	end

	for name, facts in pairs({ ["a dry run"] = { args = { "--device", "/d", "--config", "/c", "--dry-run" } },
		["the option being off"] = { prepare = function()
			local WordReset = require("hotstrings.engine.word_reset")
			local settings = WordReset.snapshot()
			settings.backspace_restore_enabled = false
			WordReset.restore_configuration(settings)
		end },
		["a result that forbids it"] = { mappings = {}, reminder = { w = { trigger = "btw", typed_trigger = "btw",
			replacement = "by the way", backspace_count = 3, no_undo = true } } } }) do
		helpers.it("keeps no record in " .. name, function()
			facts.mappings = facts.mappings or BTW
			World.ready(facts, function(world)
				world.type("btw")
				local injected = #world.injected
				world.backspace()
				helpers.assert_eq(#world.injected, injected)
			end)
		end)
	end

	helpers.it("keeps no record of an output that pressed keys", function()
		expanded({ mapping("br", "(){Left}", { has_key_tokens = true }) }, "br", {}, function(world)
			world.backspace()
			helpers.assert_eq(#world.injected, 1)
		end)
	end)
end)

helpers.describe("a Backspace right after an expansion (3)", function()
	for name, facts in pairs({ refused = { ok = false, error = "device gone" }, raising = false }) do
		helpers.it("forgets the line when the restore is " .. name, function()
			expanded(BTW, "btw", {}, function(world)
				if facts then world.injection_result = facts else world.injection_error = "device gone" end
				world.backspace()
				helpers.assert_eq(world.engine:current_buffer(), "")
				helpers.assert_true(world.logged("error", "Undo: the trigger was not restored: "))
				helpers.assert_eq(world.count("layer.undone"), 0)
			end)
		end)
	end

	helpers.it("gives back a reminder's erase, within the reminder's own time", function()
		local erase = { trigger = "teh", typed_trigger = "teh", replacement = "", backspace_count = 3,
			erased = { typed = "teh" } }
		World.ready({ reminder = { [" "] = erase }, reminder_undo = { "eh ", 2 } }, function(world)
			world.type("teh ")
			world.now = world.now + 4000
			world.backspace()
			helpers.assert_eq(world.count("reminder.undo"), 1, "past the ordinary undo window")
			helpers.assert_eq({ world.injected[2].erase, world.injected[2].text }, { 1, "eh " })
		end)
		World.ready({ reminder = { [" "] = erase }, reminder_undo = { "eh ", 0 } }, function(world)
			world.type("teh ")
			world.backspace()
			helpers.assert_eq(#world.injected, 1, "nothing is left to cover")
		end)
		World.ready({ reminder = { [" "] = erase } }, function(world)
			world.type("teh ")
			world.control("shortcut", { key = "Z", mods = { ctrl = true } })
			helpers.assert_eq(world.called("reminder.declined")[1][1].erased.typed, "teh")
		end)
		for _, chord in ipairs({ { key = "z", mods = {} }, { key = "y", mods = { ctrl = true } } }) do
			World.ready({ reminder = { [" "] = erase } }, function(world)
				world.type("teh ")
				world.control("shortcut", chord)
				helpers.assert_eq(world.count("reminder.declined"), 0)
			end)
		end
	end)
end)
