--- tests/unit/core/lifecycle/daemon/test_daemon_layers.lua

--- ==============================================================================
--- MODULE: The Layers Under The Hotstrings In The Running Daemon
--- DESCRIPTION:
--- What the magic-key repeat, the reminder, the dictionary, the typography, a
--- template, key tokens and a failed output do to the text a user types.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.daemon_world")
local Optional = require("tests.support.core.daemon_optional")

local STAR = "★"
local DRY = { "--device", "/d", "--config", "/c", "--dry-run" }

local mapping = World.mapping

local function correction(replacement, erase)
	return { trigger = "teh", typed_trigger = "teh", replacement = replacement, backspace_count = erase,
		final_result = false, group = "autocorrection" }
end

helpers.describe("the magic key repeats the last character", function()
	helpers.it("types the character again, twice in a row, and records it", function()
		World.ready({ repeat_enabled = true }, function(world)
			world.type("po" .. STAR)
			helpers.assert_eq(world.screen, "poo")
			world.type(STAR)
			helpers.assert_eq(world.screen, "pooo", "the repeated word stays in the matcher")
			helpers.assert_eq(world.called("keys.record_hotstring")[1][2], STAR)
		end)
	end)

	for name, facts in pairs({ ["the switch is off"] = { repeat_enabled = false },
		["only personal hotstrings run"] = { repeat_enabled = true, personal_only = true },
		["the application is disabled"] = { repeat_enabled = true, hotstrings_on = false } }) do
		helpers.it("stays a plain key when " .. name, function()
			World.ready(facts, function(world)
				world.type("po" .. STAR)
				helpers.assert_eq(world.screen, "po" .. STAR)
			end)
		end)
	end

	helpers.it("leaves the key to a dynamic rule that claims it", function()
		World.ready({ repeat_enabled = true, dynamic_claims = true, prepare = Optional.with({ "dynamic" }) }, function(world)
			world.type("po" .. STAR)
			helpers.assert_eq(world.screen, "po" .. STAR)
		end)
		World.ready({ repeat_enabled = true, dynamic_claims = true, dynamic_on = false,
			prepare = Optional.with({ "dynamic" }) }, function(world)
			world.type("po" .. STAR)
			helpers.assert_eq(world.screen, "poo", "control: dynamic rules switched off claim nothing")
		end)
	end)

	helpers.it("answers only within the magic category's window", function()
		World.ready({ repeat_enabled = true, delays = { magickey = { delay = 1 } } }, function(world)
			world.type("po")
			world.key(STAR, 30, 3000)
			helpers.assert_eq(world.screen, "po" .. STAR)
		end)
		World.ready({ repeat_enabled = true, delays = { magickey = { delay = 1 } } }, function(world)
			world.type("po")
			world.key(STAR, 30, 800)
			helpers.assert_eq(world.screen, "poo")
		end)
	end)

	helpers.it("keeps a character repeated from a private expansion private", function()
		World.ready({ repeat_enabled = true, mappings = { mapping("12345", "9876543", { is_private = true }) } },
			function(world)
				world.type("12345" .. STAR)
				helpers.assert_eq(world.injected[2].text, "3")
				helpers.assert_true(world.injected[2].private)
				helpers.assert_true(world.called("keys.record_hotstring")[2][7])
			end)
	end)
end)

helpers.describe("the reminder, the dictionary and the typography", function()
	helpers.it("lets the reminder act on a key nothing matched, in a judged field", function()
		World.ready({ reminder = { [" "] = correction("", 3) } }, function(world)
			world.type("teh ")
			helpers.assert_eq(world.screen, "t")
			helpers.assert_eq(world.called("reminder.on_char")[1], { "t" })
		end)
		World.ready({ mode = "window", reminder = { [" "] = correction("", 3) } }, function(world)
			world.type("teh ")
			helpers.assert_eq(world.count("reminder.on_char"), 0, "a field nobody could read shows nothing")
		end)
		World.ready({ hotstrings_on = false, reminder = { [" "] = correction("", 3) } }, function(world)
			world.type("teh ")
			helpers.assert_eq(world.screen, "teh ")
		end)
		World.ready({ mappings = { mapping("x", "y") }, reminder = { x = correction("z", 1) } }, function(world)
			world.type("x")
			helpers.assert_eq(world.screen, "y", "a real match wins over the reminder")
		end)
	end)

	helpers.it("records no hotstring use for an erase the reminder asked for", function()
		local erase = correction("", 3)
		erase.erased = { typed = "teh" }
		World.ready({ reminder = { [" "] = erase } }, function(world)
			world.type("teh ")
			helpers.assert_eq(world.screen, "t")
			helpers.assert_eq(world.count("keys.record_hotstring"), 0)
		end)
	end)

	helpers.it("asks the dictionary about a finished word, with what is around it", function()
		World.ready({ dictionary_ready = true, correction = correction("the ", 4) }, function(world)
			world.type("teh ")
			local request = world.called("dictionary.correction")[1][1]
			helpers.assert_eq({ request.buffer, request.terminator, request.at_boundary, request.blocked,
				request.preview_showing }, { "teh ", " ", true, false, false })
			helpers.assert_eq(world.screen, "the ")
			local key = world.called("dictionary.key")
			helpers.assert_eq({ key[1][1].expanded, key[1][1].is_terminator }, { false, false })
			helpers.assert_eq({ key[#key][1].expanded, key[#key][1].is_terminator, key[#key][1].blocked },
				{ true, true, false })
		end)
	end)

	helpers.it("leaves the dictionary out of letters, of a dry claim and of a switched off layer", function()
		World.ready({ dictionary_ready = true }, function(world)
			world.type("teh")
			helpers.assert_eq(world.count("dictionary.correction"), 0, "a letter finishes no word")
			helpers.assert_eq(world.count("dictionary.key"), 3)
		end)
		World.ready({ dictionary_ready = false }, function(world)
			world.type("teh ")
			helpers.assert_eq(world.count("dictionary.correction"), 0)
			helpers.assert_eq(world.count("dictionary.key"), 0)
		end)
		World.ready({ dictionary_ready = true, dynamic_claims = true, prepare = Optional.with({ "dynamic" }) }, function(world)
			world.type("teh ")
			helpers.assert_eq(world.count("dictionary.correction"), 0, "the dynamic rule outranks it")
		end)
		World.ready({ dictionary_ready = true, mappings = { mapping(" ", "_") } }, function(world)
			world.type(" ")
			helpers.assert_eq(world.count("dictionary.correction"), 0, "a matched key is not corrected too")
		end)
	end)
end)

helpers.describe("the reminder, the dictionary and the typography (2)", function()
	helpers.it("applies typography last, telling it whether the field was read", function()
		World.ready({ typography = { ["'"] = correction("’", 1) } }, function(world)
			world.type("'")
			helpers.assert_eq(world.screen, "’")
			helpers.assert_eq(world.called("typography")[1], { "'", nil, true })
		end)
		World.ready({ mode = "window" }, function(world)
			world.type("'")
			helpers.assert_eq(world.called("typography")[1][3], false)
		end)
		World.ready({ blocked = true }, function(world)
			world.type("'")
			helpers.assert_eq(world.called("typography")[1][3], false)
		end)
		World.ready({ hotstrings_on = false, typography = { ["'"] = correction("’", 1) } }, function(world)
			world.type("'")
			helpers.assert_eq(world.screen, "'")
		end)
		World.ready({ mappings = { mapping("'", "q") } }, function(world)
			world.type("'")
			helpers.assert_eq(world.count("typography"), 0)
		end)
	end)
end)

local TEMPLATE = mapping("sig", "{name}", { template = true })

local function template(outcome, body, args)
	World.ready({ mappings = { TEMPLATE, mapping("ok", "okay") }, template_outcome = outcome, args = args }, body)
end

helpers.describe("a template and key tokens", function()
	helpers.it("runs through its own runner and keeps the matcher clean", function()
		template(function() return { ok = true } end, function(world)
			world.type("sig")
			helpers.assert_eq(world.count("template.fire"), 1)
			helpers.assert_eq(#world.injected, 0, "the runner types it, not the injector")
			helpers.assert_eq(world.engine:current_buffer(), "")
		end)
	end)

	helpers.it("leaves the trigger alone when refused, and replays the keys typed meanwhile", function()
		template(function()
			return { ok = false, refused = true }
		end, function(world)
			world.during_injection = nil
			world.type("sig")
			helpers.assert_eq(world.engine:current_buffer(), "sig", "nothing was typed")
			helpers.assert_eq(world.count("keys.record_hotstring"), 0)
		end)
	end)

	helpers.it("forgets the line when it fails half way, and reports a raise", function()
		template(function() return { ok = false } end, function(world)
			world.type("sig")
			helpers.assert_eq(world.engine:current_buffer(), "")
		end)
		template(function() error("runner broke") end, function(world)
			world.type("sig")
			helpers.assert_true(world.logged("error", "A template expansion raised"))
			helpers.assert_eq(world.engine:current_buffer(), "")
		end)
	end)

	helpers.it("replays the keys typed while it read its sources, refused or not", function()
		for _, outcome in ipairs({ { ok = true }, { ok = false, refused = true } }) do
			template(function() return outcome end, function(world)
				local output = package.loaded["hotstrings.engine.injector"]
				local finish = output._end_injection
				output._end_injection = function() finish(); return { { char = "o", scancode = 24 }, "k" } end
				world.type("sig")
				output._end_injection = finish
				helpers.assert_eq(world.injected[1] and world.injected[1].text, "okay", "ok = " .. tostring(outcome.ok))
			end)
		end
	end)

	helpers.it("types nothing in a dry run", function()
		template(function() error("never run") end, function(world)
			world.type("sig")
			helpers.assert_eq(world.count("template.fire"), 0)
		end, DRY)
	end)

	helpers.it("presses the keys of a token output and records only its text", function()
		local arrows = mapping("br", "(){Left}", { has_key_tokens = true })
		World.ready({ mappings = { arrows } }, function(world)
			world.type("br")
			helpers.assert_eq(world.count("output.tokens"), 1)
			helpers.assert_eq(world.called("keys.record_hotstring")[1][3], "()")
			helpers.assert_eq(world.engine:current_buffer(), "", "the caret is somewhere else")
		end)
	end)
end)

local RAN = { mapping("btw", "by the way") }

helpers.describe("an output that does not commit", function()
	for name, facts in pairs({ refused = { injection_result = { ok = false, error = "device gone" } },
		raising = { injection_error = "device gone" }, silent = { injection_result = "nothing" } }) do
		helpers.it("forgets the line and records nothing when " .. name, function()
			facts.mappings = RAN
			World.ready(facts, function(world)
				world.type("btw")
				helpers.assert_eq(world.engine:current_buffer(), "")
				helpers.assert_eq(world.count("keys.record_hotstring"), 0)
				helpers.assert_eq(world.count("language.fired"), 0)
				helpers.assert_true(world.logged("error", "Expansion output did not commit"))
			end)
		end)
	end

	helpers.it("only warns for a stale programmable publication that cleaned up", function()
		local stale = require("diagnostics._generated.adapter_errors").PROGRAMMABLE_PUBLICATION_STALE
		World.ready({ mappings = RAN, injection_result = { ok = false, cleanup_ok = true, error = stale } }, function(world)
			world.type("btw")
			helpers.assert_true(world.logged("warn", "did not commit"))
			helpers.assert_eq(world.logged("error", "did not commit"), false)
		end)
		for _, outcome in ipairs({ { ok = false, cleanup_ok = false, error = stale },
			{ ok = false, cleanup_ok = true, error = "other" } }) do
			World.ready({ mappings = RAN, injection_result = outcome }, function(world)
				world.type("btw")
				helpers.assert_true(world.logged("error", "did not commit"))
			end)
		end
	end)

	helpers.it("drops the keys typed during a failed output", function()
		World.ready({ mappings = { mapping("btw", "x"), mapping("ok", "okay") },
			injection_result = { ok = false }, during_injection = { "o", "k" } }, function(world)
			world.type("btw")
			helpers.assert_eq(#world.injected, 1)
		end)
	end)
end)
