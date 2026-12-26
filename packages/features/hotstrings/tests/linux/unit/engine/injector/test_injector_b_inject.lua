--- tests/unit/hotstrings/engine/injector/test_injector_b_inject.lua

--- ==============================================================================
--- MODULE: Injector Single Replacement and Direct Typing
--- DESCRIPTION:
--- inject() erases a trigger and puts one replacement in its place. These cases
--- read the order of the erase, the borrow and the keys, what a refused or
--- retired step still writes, what is logged of a private text, and what the
--- caller and the observer are told. type_directly() is held to the same.
--- ==============================================================================

local helpers = require("tests.helpers")
local Codes = require("platform.input.evdev_codes")
local World = require("tests.support.hotstrings.injector_b_world")

local function inject(injector, world, ...)
	local args, count = { ... }, select("#", ...)
	return world.run(function() return injector.inject(unpack(args, 1, count)) end)
end

local function observed(injector, before)
	local told = {}
	injector.set_output_observer(function(text) told[#told + 1] = text end, before)
	return told
end

helpers.describe("inject: refused arguments (injector-inject)", function()
	helpers.it("(injector-inject) refuses a wrong count, text or terminator by its types alone", function()
		World.with(nil, function(injector, world)
			local cases = {
				{ "1", "a", nil, "bc is string, text is string" },
				{ 1, 7, nil, "bc is number, text is number" },
				{ 1, "a", 7, "bc is number, text is string" },
			}
			for _, case in ipairs(cases) do
				local result = inject(injector, world, case[1], case[2], false, case[3])
				helpers.assert_eq(result, { ok = false, error = "invalid arguments", cleanup_ok = true })
				helpers.assert_true(world.logged("error", "inject(): invalid arguments — " .. case[4]))
				world.lines = {}
			end
			helpers.assert_eq(world.journal, {})
		end)
	end)
end)

helpers.describe("inject: what it logs and waits (injector-inject)", function()
	helpers.it("(injector-inject) traces a public text and withholds a private one", function()
		World.with(nil, function(injector, world)
			helpers.assert_true(inject(injector, world, 1, "ab").ok)
			helpers.assert_true(world.logged("trace", "inject(): bc=1 text='ab'"))
			helpers.assert_true(world.logged("done", "inject(): done (bc=1)."))
			world.lines = {}
			helpers.assert_true(inject(injector, world, 1, "ab", true).ok)
			helpers.assert_true(world.logged("trace", "inject(): bc=1, private text (content withheld)"))
		end)
	end)

	helpers.it("(injector-inject) settles an owed clipboard before erasing, and waits for the erase", function()
		World.with(nil, function(injector, world)
			helpers.assert_true(inject(injector, world, 1, "a").ok)
			helpers.assert_eq(world.journal, { "settle", "bs", "wait20", "a" })
			world.journal = {}
			helpers.assert_true(inject(injector, world, 0, "a").ok)
			helpers.assert_eq(world.journal, { "settle", "a" })
		end)
	end)

	helpers.it("(injector-inject) waits before pasting only where the application is paced", function()
		World.with({ rule = World.PACED_RULE }, function(injector, world)
			helpers.assert_true(inject(injector, world, 1, "abab.").ok)
			helpers.assert_eq(world.journal, { "settle", "stage(abab.)", "bs", "wait3", "wait77", "ctrl", "v",
				"settle", "close(true)" })
		end)
	end)

	helpers.it("(injector-inject) types an emulated keystroke whatever the rule says", function()
		World.with({ rule = World.PACED_RULE }, function(injector, world)
			helpers.assert_true(inject(injector, world, 0, "abab.", false, nil, nil, nil, true).ok)
			helpers.assert_eq(world.keys(), "a b a b .")
		end)
	end)

	helpers.it("(injector-inject) types a lone line break with the application's chord", function()
		World.with({ rule = World.PACED_RULE }, function(injector, world)
			local told = observed(injector)
			helpers.assert_true(inject(injector, world, 0, "\n").ok)
			helpers.assert_eq(world.keys(), "shift enter")
			helpers.assert_true(world.logged("done", "inject(): done (bc=0)."))
			helpers.assert_eq(told, { "\n" })
		end)
	end)
end)

helpers.describe("inject: a clipboard that cannot be borrowed (injector-inject)", function()
	helpers.it("(injector-inject) types instead, and says so", function()
		World.with({ rule = World.PACED_RULE }, function(injector, world)
			world.prepare_refuses = true
			local attempts = 0
			local result = inject(injector, world, 1, "abab.", false, nil, nil, function() attempts = attempts + 1 end)
			helpers.assert_true(result.ok, tostring(result.error))
			helpers.assert_eq(world.keys(), "stage(abab.) close(nil) bs a b a b .")
			helpers.assert_true(world.logged("debug", "cannot be borrowed; typing the replacement instead"))
			helpers.assert_true(world.logged("done", "inject(): done (bc=1)."))
			helpers.assert_eq(result.payload_attempted, true)
			helpers.assert_eq(attempts, 5, "one per key of the payload")
		end)
	end)

	helpers.it("(injector-inject) refuses, never raises, when the channel is closed", function()
		World.with({ rule = World.PACED_RULE }, function(injector, world)
			world.channel_open = false
			local result = inject(injector, world, 1, "abab.")
			helpers.assert_eq(result.ok, false)
			helpers.assert_eq(result.failed_phase, "replacement preflight")
			helpers.assert_eq(world.keys(), "")
		end)
	end)

	helpers.it("(injector-inject) does not fall back to typing for a destination that is gone", function()
		World.with({ rule = World.PACED_RULE }, function(injector, world)
			world.stale = true
			local result = inject(injector, world, 1, "abab.", false, nil, world.publication())
			helpers.assert_eq(result.ok, false)
			helpers.assert_eq(result.failed_phase, "replacement preflight")
			helpers.assert_eq(world.logged("debug", "cannot be borrowed"), false)
			helpers.assert_eq(world.keys(), "")
		end)
	end)

	helpers.it("(injector-inject) gives back a borrowed clipboard it could not prepare", function()
		World.with(nil, function(injector, world)
			world.prepare_refuses = true
			local result = inject(injector, world, 1, "é")
			helpers.assert_eq(result, { ok = false, error = "clipboard preparation failed",
				failed_phase = "replacement preflight", cleanup_ok = true })
			helpers.assert_eq(world.keys(), "stage(é) close(nil)")
		end)
	end)

	helpers.it("(injector-inject) refuses before erasure, naming only a public text", function()
		World.with(nil, function(injector, world)
			world.clipboard_available = false
			local result = inject(injector, world, 1, "é")
			helpers.assert_eq(result.failed_phase, "replacement preflight")
			helpers.assert_true(world.logged("error", "Cannot deliver 'é' before erasing its trigger"))
			world.lines = {}
			result = inject(injector, world, 1, "é", true)
			helpers.assert_eq(result.error, "private replacement failed")
			helpers.assert_true(world.logged("error", "Cannot prepare a private replacement before erasure"))
			helpers.assert_eq(world.log_text():find("é", 1, true), nil)
			helpers.assert_eq(world.keys(), "")
		end)
	end)
end)

helpers.describe("inject: a failed or retired delivery (injector-inject)", function()
	helpers.it("(injector-inject) stops the grab under its own name and tells nobody", function()
		World.with(nil, function(injector, world)
			local told = observed(injector)
			world.reject = function(code, value) return code == 30 and value == 1 end
			local result = inject(injector, world, 0, "a")
			helpers.assert_eq(result.ok, false)
			helpers.assert_eq(world.stopped, { "inject(): uinput emit returned false" })
			helpers.assert_eq(world.logged("done", "inject(): done"), false)
			helpers.assert_eq(#told, 0)
		end)
	end)

	helpers.it("(injector-inject) reports no payload when the erase alone went out", function()
		World.with(nil, function(injector, world)
			world.before_body = function() world.stale = true end
			local result = inject(injector, world, 1, "a", false, nil, world.publication())
			helpers.assert_eq(result.ok, false)
			helpers.assert_eq(result.payload_attempted, false)
			helpers.assert_eq(world.keys(), "bs")
		end)
	end)

	helpers.it("(injector-inject) replays no Enter into a field that changed under the text", function()
		World.with({ pacing = false }, function(injector, world)
			world.after_key = function(name) if name == "a" then world.stale = true end end
			local result = inject(injector, world, 0, "a", false, "\n", world.publication())
			helpers.assert_eq(result.ok, false)
			helpers.assert_eq(world.keys(), "a")
		end)
	end)

	helpers.it("(injector-inject) treats an empty terminator as none", function()
		World.with(nil, function(injector, world)
			world.caps = true
			helpers.assert_true(inject(injector, world, 0, "a", false, "").ok)
			helpers.assert_eq(world.count("caps"), 2)
		end)
	end)

	helpers.it("(injector-inject) returns a result when the output owner raises", function()
		local owner = { begin = function() error("busy", 0) end, output_current = function() return true end }
		local function bound() return true end
		local broker = { for_channel = function() return owner, bound end }
		World.with({ stubs = { ["platform.input.modifier_broker"] = broker } }, function(injector, world)
			local result = inject(injector, world, 1, "a")
			helpers.assert_eq(result, { ok = false, error = "output transaction raised before its cleanup receipt",
				failed_phase = "output transaction", cleanup_ok = false, native_cleanup_ok = false,
				payload_attempted = false })
			helpers.assert_eq(world.stopped, { "inject(): output transaction raised before its cleanup receipt" })
			helpers.assert_true(world.logged("error", "inject() failed in output transaction"))
		end)
	end)
end)

--- What the clipboard paste chord counts as a payload.
local function pasted_with(chord)
	local result
	World.with(nil, function(injector, world)
		world.chord = chord
		result = inject(injector, world, 0, "é")
	end)
	return result
end

helpers.describe("inject: a pasted payload (injector-inject)", function()
	helpers.it("(injector-inject) counts the paste key, not the Ctrl that only holds it", function()
		local ctrl = pasted_with({ { Codes.KEY_LEFTCTRL, 1 }, { Codes.KEY_LEFTCTRL, 0 } })
		helpers.assert_eq(ctrl.payload_attempted, false)
		local key = pasted_with({ { World.PASTE_KEY, 1 }, { World.PASTE_KEY, 0 } })
		helpers.assert_eq(key.payload_attempted, true)
	end)

	helpers.it("(injector-inject) keeps the clipboard for the application only after a delivery", function()
		World.with(nil, function(injector, world)
			helpers.assert_true(inject(injector, world, 0, "é").ok)
			helpers.assert_eq(world.count("close(true)"), 1)
			world.journal, world.clipboard_refuses = {}, true
			helpers.assert_eq(inject(injector, world, 0, "é").ok, false)
			helpers.assert_eq(world.count("close(true)"), 0)
			helpers.assert_eq(world.count("close(false)"), 1)
		end)
	end)

	helpers.it("(injector-inject) retires fragments unless a consumed key alone was typed", function()
		World.with(nil, function(injector, world)
			local mutations = 0
			observed(injector, function() mutations = mutations + 1 end)
			local cases = {
				{ 0, false, nil, true, 0 }, { 1, false, nil, true, 1 }, { 0, true, nil, true, 1 },
				{ 0, false, ".", true, 1 }, { 0, false, nil, false, 1 },
			}
			for index, case in ipairs(cases) do
				mutations = 0
				helpers.assert_true(inject(injector, world, case[1], "a", case[2], case[3], nil, nil, case[4]).ok)
				helpers.assert_eq(mutations, case[5], "case " .. index)
			end
		end)
	end)
end)

helpers.describe("typing in place of a consumed key (injector-direct)", function()
	local function direct(injector, world, text)
		return world.run(function() return injector.type_directly(text) end)
	end

	helpers.it("(injector-direct) offers no key sequence for an empty text", function()
		World.with(nil, function(injector, world)
			helpers.assert_eq(injector.can_type_directly(""), false)
			helpers.assert_eq(direct(injector, world, ""), { ok = false, error = "untypable", cleanup_ok = true })
		end)
	end)

	helpers.it("(injector-direct) refuses without an open channel, stopping nothing", function()
		local refusal = { ok = false, error = "no uinput channel", cleanup_ok = true }
		World.with({ bare = true }, function(injector, world)
			helpers.assert_eq(direct(injector, world, "a"), refusal)
		end)
		World.with(nil, function(injector, world)
			world.channel_open = false
			helpers.assert_eq(direct(injector, world, "a"), refusal)
			helpers.assert_eq(#world.stopped, 0)
		end)
	end)

	helpers.it("(injector-direct) stops the grab when the keys are no longer accepted", function()
		World.with(nil, function(injector, world)
			local told = observed(injector)
			local plan = world.layout.plan
			world.layout.plan = function(text) return plan(text) end
			local result = direct(injector, world, "a")
			helpers.assert_eq(result.ok, false)
			helpers.assert_eq(result.error, "the key presses were refused")
			helpers.assert_eq(world.stopped, { "type_directly(): the key presses were refused" })
			helpers.assert_eq(#told, 0)
		end)
	end)

	helpers.it("(injector-direct) tells the observer, without retiring the typed fragments", function()
		World.with(nil, function(injector, world)
			local mutations = 0
			local told = observed(injector, function() mutations = mutations + 1 end)
			helpers.assert_true(direct(injector, world, "a").ok)
			helpers.assert_eq(told, { "a" })
			helpers.assert_eq(mutations, 0)
		end)
	end)

	helpers.it("(injector-direct) names a failing observer's reason: the text is public", function()
		World.with(nil, function(injector, world)
			injector.set_output_observer(function() error("observer broke", 0) end)
			helpers.assert_true(direct(injector, world, "a").ok)
			helpers.assert_true(world.logged("error", "The output observer failed: observer broke"))
		end)
	end)
end)
