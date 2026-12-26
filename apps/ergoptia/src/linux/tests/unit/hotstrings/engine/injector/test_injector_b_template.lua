--- tests/unit/hotstrings/engine/injector/test_injector_b_template.lua

--- ==============================================================================
--- MODULE: Injector Multi-Step Outputs
--- DESCRIPTION:
--- A template or a parsed output plays text, pastes, keys and line breaks as one
--- transaction. These cases read what reaches the application: the order and the
--- waits, what is borrowed from the clipboard, what a retired destination or a
--- refused paste still writes, and what is told afterwards.
--- ==============================================================================

local helpers = require("tests.helpers")
local Codes = require("platform.input.evdev_codes")
local World = require("tests.support.hotstrings.injector_b_world")

local ENTER = { chord = { mods = {}, key = Codes.KEY_ENTER } }
local CHAT = "com.slack.Slack"

--- A rule that types a single line and presses Enter between lines.
local TYPED = World.shipped("org.mozilla.firefox")

--- Fires a template and returns its result.
local function fire(injector, world, count, atoms, publication)
	return world.run(function() return injector.inject_template(count, atoms, publication) end)
end

--- Observes the text the daemon is told about.
local function observed(injector)
	local told = {}
	injector.set_output_observer(function(text) told[#told + 1] = text end)
	return told
end

helpers.describe("multi-step output: keys and line breaks (injector-template)", function()
	helpers.it("(injector-template) waits after a key and after a line break", function()
		World.with({ pacing = false }, function(injector, world)
			helpers.assert_true(fire(injector, world, 0, { ENTER, { text = "a" } }).ok)
			helpers.assert_eq(table.concat(world.journal, " "), "settle enter wait20 a")
			world.journal = {}
			helpers.assert_true(fire(injector, world, 0, { { line_break = true }, ENTER }).ok)
			helpers.assert_eq(table.concat(world.journal, " "), "settle enter wait20 enter wait20")
		end)
	end)

	helpers.it("(injector-template) tells the observer the typed text, its breaks and terminator", function()
		World.with({ rule = TYPED }, function(injector, world)
			local told = observed(injector)
			local atoms = { { text = "a" }, { line_break = true }, { text = "b" }, ENTER, { terminator = "." } }
			helpers.assert_true(fire(injector, world, 0, atoms).ok)
			helpers.assert_eq(told, { "a\nb." })
		end)
	end)

	helpers.it("(injector-template) presses a terminator atom before the text that follows it", function()
		World.with(nil, function(injector, world)
			local atoms = { { terminator = "\n" }, { text = "a" } }
			helpers.assert_true(fire(injector, world, 0, atoms).ok)
			helpers.assert_eq(world.keys(), "enter a")
		end)
	end)

	helpers.it("(injector-template) traces its size before and says done after", function()
		World.with(nil, function(injector, world)
			helpers.assert_true(fire(injector, world, 2, { { text = "a" }, ENTER }).ok)
			helpers.assert_true(world.logged("trace", "inject_template(): bc=2, 2 step(s)"))
			helpers.assert_true(world.logged("done", "inject_template(): done (bc=2)."))
		end)
	end)

	helpers.it("(injector-template) says nothing of success for a refused key", function()
		World.with(nil, function(injector, world)
			local told = observed(injector)
			world.reject = function(code, value) return code == Codes.KEY_ENTER and value == 1 end
			helpers.assert_true(not fire(injector, world, 0, { ENTER, { text = "a" } }).ok)
			helpers.assert_eq(world.logged("done", "inject_template(): done"), false)
			helpers.assert_eq(#told, 0)
		end)
	end)

	helpers.it("(injector-template) waits nothing and asks no pacing without an erase", function()
		World.with(nil, function(injector, world)
			helpers.assert_true(fire(injector, world, 0, { { text = "a" }, ENTER }).ok)
			helpers.assert_eq(world.journal, { "settle", "a", "enter", "wait20" })
		end)
	end)

	helpers.it("(injector-template) lets an unpaced erase land before the text", function()
		World.with(nil, function(injector, world)
			helpers.assert_true(fire(injector, world, 1, { { text = "a" }, ENTER }).ok)
			helpers.assert_eq(world.journal, { "settle", "bs", "wait20", "a", "enter", "wait20" })
		end)
	end)
end)

helpers.describe("multi-step output: pasted steps (injector-template)", function()
	helpers.it("(injector-template) waits before a paced paste and tells the pasted text", function()
		World.with({ rule = World.PACED_RULE }, function(injector, world)
			local told = observed(injector)
			helpers.assert_true(fire(injector, world, 0, { { text = "abab." }, ENTER }).ok)
			helpers.assert_eq(world.journal[2], "wait77")
			helpers.assert_eq(world.keys(), "paste_text(abab.) ctrl v enter")
			helpers.assert_eq(told, { "abab." })
		end)
	end)

	helpers.it("(injector-template) types a refused paste in its place", function()
		World.with({ rule = World.PACED_RULE }, function(injector, world)
			local told = observed(injector)
			world.clipboard_refuses = true
			local result = fire(injector, world, 0, { { text = "abab." }, ENTER })
			helpers.assert_true(result.ok, tostring(result.error))
			helpers.assert_eq(world.keys(), "paste_text(abab.) a b a b . enter")
			helpers.assert_eq(told, { "abab." })
		end)
	end)

	helpers.it("(injector-template) pastes a paste atom and waits for no key after it", function()
		World.with(nil, function(injector, world)
			helpers.assert_true(fire(injector, world, 0, { { paste = "x" }, ENTER }).ok)
			helpers.assert_eq(world.keys(), "paste_text(x) ctrl v enter")
		end)
	end)

	helpers.it("(injector-template) stops at a refused paste atom and withholds it", function()
		World.with(nil, function(injector, world)
			world.clipboard_refuses = true
			local result = fire(injector, world, 0, { { paste = "secret" }, { paste = "next" } })
			helpers.assert_eq(result.ok, false)
			helpers.assert_eq(result.error, "private replacement failed")
			helpers.assert_eq(world.keys(), "paste_text(secret)", "nothing more borrows the clipboard")
			helpers.assert_true(world.logged("error", "Cannot deliver a private replacement"))
			helpers.assert_eq(world.log_text():find("secret", 1, true), nil)
		end)
	end)

	helpers.it("(injector-template) stops at an undeliverable text before a later paste", function()
		World.with(nil, function(injector, world)
			world.clipboard_refuses = true
			local result = fire(injector, world, 0, { { text = "é" }, { paste = "x" } })
			helpers.assert_eq(result.ok, false)
			helpers.assert_eq(world.keys(), "paste_text(é)")
		end)
	end)
end)

helpers.describe("multi-step output: what is checked before the erase (injector-template)", function()
	helpers.it("(injector-template) refuses an output it cannot prepare, erasing nothing", function()
		World.with(nil, function(injector, world)
			world.clipboard_available = false
			local result = fire(injector, world, 2, { { text = "é" }, ENTER })
			helpers.assert_eq(result, { ok = false, error = "private replacement failed",
				failed_phase = "replacement preflight", cleanup_ok = true })
			helpers.assert_eq(world.keys(), "")
			helpers.assert_true(world.logged("error",
				"Cannot prepare the output of inject_template() before erasure (content withheld)."))
		end)
	end)

	helpers.it("(injector-template) prepares the typed form of a paste before the erase", function()
		World.with({ rule = World.PACED_RULE }, function(injector, world)
			world.clipboard_available = false
			local result = fire(injector, world, 1, { { text = "é.abab" }, ENTER })
			helpers.assert_eq(result.failed_phase, "replacement preflight")
			helpers.assert_eq(world.keys(), "")
		end)
	end)

	helpers.it("(injector-template) plans each line of a pasted text for its fallback", function()
		World.with({ rule = World.shipped(CHAT) }, function(injector, world)
			world.clipboard_refuses = true
			local result = fire(injector, world, 0, { { text = "a" }, { line_break = true }, { text = "b" }, ENTER })
			helpers.assert_true(result.ok, tostring(result.error))
			helpers.assert_eq(world.keys(), "paste_text(a\nb) a shift enter b enter")
		end)
	end)

	helpers.it("(injector-template) still presses the keys after a layout change that follows the text", function()
		World.with(nil, function(injector, world)
			world.after_key = function(name) if name == "a" then world.layout._set_table_for_test({}) end end
			local result = fire(injector, world, 0, { { text = "a" }, ENTER })
			helpers.assert_true(result.ok, tostring(result.error))
			helpers.assert_eq(world.keys(), "a enter")
		end)
	end)

	helpers.it("(injector-template) settles an owed clipboard before anything is erased", function()
		World.with(nil, function(injector, world)
			helpers.assert_true(fire(injector, world, 1, { { text = "a" }, ENTER }).ok)
			helpers.assert_eq(world.journal[1], "settle")
		end)
	end)
end)

--- Fires a template whose destination retires at a chosen moment.
--- @param moment string "before" the body, or after the typed letter.
local function retired(moment, atoms, count)
	local keys, result
	World.with({ pacing = false, rule = TYPED }, function(injector, world)
		if moment == "before" then
			world.before_body = function() world.stale = true end
		else
			world.after_key = function(name) if name == moment then world.stale = true end end
		end
		result = fire(injector, world, count or 0, atoms, world.publication())
		keys = world.keys()
	end)
	return result, keys
end

helpers.describe("multi-step output: a retired destination (injector-template)", function()
	helpers.it("(injector-template) presses no key into a field that changed under the erase", function()
		local result, keys = retired("before", { ENTER }, 1)
		helpers.assert_eq(result.ok, false)
		helpers.assert_eq(keys, "bs")
	end)

	helpers.it("(injector-template) replays no Enter into a field that changed under the text", function()
		local result, keys = retired("enter", { ENTER, { terminator = "\n" } })
		helpers.assert_eq(result.ok, false)
		helpers.assert_eq(keys, "enter")
	end)

	helpers.it("(injector-template) presses no Enter atom into a field that changed under it", function()
		local result, keys = retired("left", { { left = 1 }, { terminator = "\n" }, ENTER })
		helpers.assert_eq(result.ok, false)
		helpers.assert_eq(keys, "left")
	end)

	helpers.it("(injector-template) does not even wait to paste into a field that changed", function()
		World.with({ rule = World.PACED_RULE }, function(injector, world)
			world.after_key = function(name) if name == "left" then world.stale = true end end
			local result = fire(injector, world, 0, { { left = 1 }, { text = "abab." } }, world.publication())
			helpers.assert_eq(result.ok, false)
			helpers.assert_eq(world.count("wait77"), 0)
			helpers.assert_eq(world.keys(), "left")
		end)
	end)
end)

helpers.describe("multi-step output: what the caller learns (injector-template)", function()
	helpers.it("(injector-template) reports no payload for keys alone", function()
		World.with(nil, function(injector, world)
			local result = fire(injector, world, 0, { { left = 2 }, ENTER })
			helpers.assert_eq(result.payload_attempted, false)
		end)
	end)

	helpers.it("(injector-template) reports the payload of typed and of pasted text", function()
		World.with(nil, function(injector, world)
			helpers.assert_eq(fire(injector, world, 0, { { text = "a" }, ENTER }).payload_attempted, true)
			helpers.assert_eq(fire(injector, world, 0, { { paste = "x" }, ENTER }).payload_attempted, true)
		end)
	end)

	helpers.it("(injector-template) checks an empty terminator as none at all", function()
		World.with(nil, function(injector, world)
			world.caps = true
			local atoms = { { left = 1 }, { text = "a" }, { terminator = "" } }
			helpers.assert_true(fire(injector, world, 0, atoms).ok)
			helpers.assert_eq(world.count("caps"), 2, "one release and one restore, around the text alone")
		end)
	end)

	helpers.it("(injector-template) refuses anything but a count and a list of atoms", function()
		World.with(nil, function(injector, world)
			for _, case in ipairs({ { "1", {}, "bc is string, atoms is table" }, { 1, "a", "bc is number, atoms is string" } }) do
				local result = world.run(function() return injector.inject_template(case[1], case[2]) end)
				helpers.assert_eq(result, { ok = false, error = "invalid arguments", cleanup_ok = true })
				helpers.assert_true(world.logged("error", "inject_template(): invalid arguments — " .. case[3]))
			end
			helpers.assert_eq(world.keys(), "")
		end)
	end)

	helpers.it("(injector-template) never logs the text of a template", function()
		World.with({ rule = TYPED }, function(injector, world)
			helpers.assert_true(fire(injector, world, 0, { { text = "abba" } }).ok)
			helpers.assert_eq(world.log_text():find("abba", 1, true), nil)
			helpers.assert_true(world.logged("trace", "private text (content withheld)"))
		end)
	end)
end)

helpers.describe("parsed output (injector-template)", function()
	helpers.it("(injector-template) refuses anything but a count and a list of tokens", function()
		World.with(nil, function(injector, world)
			for _, case in ipairs({ { "1", {}, "bc is string, tokens is table" }, { 1, "a", "bc is number, tokens is string" } }) do
				local result = world.run(function() return injector.inject_tokens(case[1], case[2]) end)
				helpers.assert_eq(result, { ok = false, error = "invalid arguments", cleanup_ok = true })
				helpers.assert_true(world.logged("error", "inject_tokens(): invalid arguments — " .. case[3]))
			end
			helpers.assert_eq(world.keys(), "")
		end)
	end)

	helpers.it("(injector-template) names itself in the report of a multi-step output", function()
		World.with(nil, function(injector, world)
			local tokens = require("hotstrings.engine.output_tokens").parse("a{Left}").tokens
			helpers.assert_true(world.run(function() return injector.inject_tokens(0, tokens) end).ok)
			helpers.assert_true(world.logged("done", "inject_tokens(): done (bc=0)."))
		end)
	end)

	helpers.it("(injector-template) borrows the clipboard for one long text before erasing", function()
		World.with({ rule = World.PACED_RULE }, function(injector, world)
			local tokens = { { kind = "text", value = "abab." } }
			helpers.assert_true(world.run(function() return injector.inject_tokens(1, tokens) end).ok)
			helpers.assert_eq(world.keys(), "stage(abab.) bs ctrl v close(true)")
		end)
	end)
end)
