--- tests/unit/hotstrings/engine/injector/test_injector_a_typing.lua

--- ==============================================================================
--- MODULE: Injected Keys, Their Phases And Their Pauses
--- DESCRIPTION:
--- Each key of an injection is failed in turn to read which phase the result
--- names, and the pauses, fallbacks and refusals of native typing are observed
--- on the recording channel.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.injector_a_world")
local Errors = require("diagnostics._generated.adapter_errors")

local LOG = "hotstrings.engine.injector"

local PHASES = {
	{ event = "14:1", phase = "backspace down" },
	{ event = "14:0", phase = "backspace up" },
	{ event = "58:1", phase = "capslock release down", caps = true },
	{ event = "58:0", phase = "capslock release up", caps = true },
	{ event = "42:1", phase = "layout modifier down" },
	{ event = "48:0", phase = "replacement key up" },
	{ event = "42:0", phase = "layout modifier up" },
	{ event = "194:1", phase = "modifier mask", shortcut = { 56 } },
	{ event = "194:0", phase = "modifier mask", shortcut = { 56 } },
	{ event = "56:0", phase = "shortcut modifier release", shortcut = { 56 } },
	{ event = "57:0", phase = "held key release", forwarded = { 57 } },
	{ event = "28:1", phase = "terminator down", terminator = "\n" },
	{ event = "28:0", phase = "terminator up", terminator = "\n" },
}

helpers.describe("injector: a refused write names its phase", function()
	for index, case in ipairs(PHASES) do
		helpers.it("names « " .. case.phase .. " » (" .. index .. ")", function()
			World.with(nil, function(w, injector)
				w.caps = case.caps
				w.held.shortcut = case.shortcut or {}
				w.held.forwarded = case.forwarded or {}
				w.fail[case.event] = true
				local result = injector.inject(1, "B", false, case.terminator)
				helpers.assert_eq(result.ok, false)
				helpers.assert_eq(result.failed_phase, case.phase)
				helpers.assert_eq(result.error, "uinput emit returned false")
				helpers.assert_eq(w.stops, { "inject(): uinput emit returned false" })
			end)
		end)
	end

	helpers.it("names the release of a restored CapsLock", function()
		World.with(nil, function(w, injector)
			w.caps = true
			local presses = 0
			w.on["58:0"] = function()
				presses = presses + 1
				if presses == 2 then w.fail["58:0"] = true end
			end
			helpers.assert_eq(injector.inject(0, "a").failed_phase, "capslock restore up")
		end)
	end)

	helpers.it("types the chords of each character and releases them in reverse", function()
		World.with(nil, function(w, injector)
			w.caps = true
			local result = injector.inject(1, "aB")
			helpers.assert_eq(result.ok, true)
			helpers.assert_eq(result.error, nil)
			helpers.assert_eq(w.events, { "14:1", "14:0", "58:1", "58:0", "30:1", "30:0",
				"42:1", "48:1", "48:0", "42:0", "58:1", "58:0" })
		end)
	end)

	helpers.it("releases both modifiers of a third-level character, last first", function()
		World.with(nil, function(w, injector)
			helpers.assert_eq(injector.inject(0, "D").ok, true)
			helpers.assert_eq(w.events, { "42:1", "100:1", "46:1", "46:0", "100:0", "42:0" })
		end)
	end)

	helpers.it("presses Enter for a carriage return", function()
		World.with(nil, function(w, injector)
			helpers.assert_eq(injector.inject(0, "a", false, "\r").ok, true)
			helpers.assert_eq(w.events, { "30:1", "30:0", "28:1", "28:0" })
		end)
	end)

	helpers.it("keeps the reason of a refused write and sends nothing after it", function()
		World.with(nil, function(w, injector)
			injector.set_erase_pacing(function() return true end)
			w.fail["14:1"] = true
			helpers.assert_eq(injector.inject(2, "a").error, "uinput emit returned false")
			helpers.assert_eq(#w.pauses, 0, "no pause follows a stroke that was not written")
		end)
	end)
end)

--- A transaction port whose writes are refused, with or without a reason.
local function refusing_transaction(reason)
	return { new = function()
		local failure
		local tx = {}
		function tx.emit() return false end
		function tx.error() return reason end
		function tx.neutralize() return true end
		function tx.is_failed() return false end
		function tx.fail(why) failure = why end
		function tx.finish() return { ok = false, error = failure, cleanup_ok = true } end
		return tx
	end }
end

helpers.describe("injector: a refusing wire", function()
	for _, case in ipairs({ { nil, "backspace down failed" }, { "node removed", "node removed" } }) do
		helpers.it("reports " .. case[2], function()
			local port = refusing_transaction(case[1])
			World.with({ ports = { ["hotstrings.engine.output_transaction"] = port } }, function(_, injector)
				helpers.assert_eq(injector.inject(1, "a").error, case[2])
			end)
		end)
	end
end)

--- A rule pacing every key by `ms`.
local function paced(ms)
	return function()
		return { id = "slow", paste_above = 100, line_breaks = "enter", typed_break = "enter",
			paced = true, key_delay_ms = ms, pre_paste_ms = ms }
	end
end

helpers.describe("injector: pauses", function()
	helpers.it("waits twenty milliseconds after an erase nobody paces", function()
		World.with(nil, function(w, injector)
			injector.inject(1, "a")
			helpers.assert_eq(w.pauses, { 0.02 })
		end)
	end)

	for _, case in ipairs({ { 0, {} }, { -5, {} }, { 1, { 0.001, 0.001 } } }) do
		helpers.it("paces an application asking for " .. case[1] .. " ms", function()
			World.with(nil, function(w, injector)
				injector.set_insertion_rule(paced(case[1]))
				helpers.assert_eq(injector.inject(1, "a").ok, true)
				helpers.assert_eq(w.pauses, case[2])
			end)
		end)
	end

	helpers.it("refuses a pause that would never end", function()
		World.with(nil, function(w, injector)
			injector.set_insertion_rule(paced(math.huge))
			local result = injector.inject(1, "a")
			helpers.assert_eq(result.error,
				"injector sleep refused: inf ms is not finite or exceeds the timer ceiling")
			helpers.assert_eq(result.failed_phase, "unexpected exception")
			helpers.assert_eq(#w.pauses, 0)
		end)
	end)

	helpers.it("pauses through luv when the FFI binding is refused", function()
		local slept = {}
		local ports = {
			luv = { sleep = function(ms) slept[#slept + 1] = ms end },
			["core.timing.engine.native_sleep"] = { bind = function() return nil end },
		}
		World.with({ ports = ports }, function(_, injector)
			injector._set_nanosleep_for_test(nil)
			helpers.assert_eq(injector.inject(1, "a").ok, true)
			helpers.assert_eq(injector.inject(1, "a").ok, true)
			helpers.assert_eq(slept, { 20, 20 })
		end)
	end)

	helpers.it("asks the sleep command for the same duration without FFI or luv", function()
		World.with({ ports = { luv = false } }, function(_, injector)
			injector._set_nanosleep_for_test(false)
			injector.set_insertion_rule(paced(2000))
			local real, commands = os.execute, {}
			os.execute = function(command) commands[#commands + 1] = command; return true end
			local ok, result = pcall(injector.inject, 1, "a")
			os.execute = real
			helpers.assert_true(ok and result.ok)
			helpers.assert_contains(commands[1], " 2.000")
		end)
	end)

	helpers.it("says that a failing pacing port made it pace", function()
		World.with(nil, function(w, injector)
			injector.set_erase_pacing(function() error("focus unreadable", 0) end)
			injector.inject(1, "a")
			helpers.assert_true(World.logged(w,
				"error " .. LOG .. " The erase pacing port failed: focus unreadable; pacing.") ~= nil)
		end)
	end)
end)

helpers.describe("injector: a text the keys cannot carry", function()
	helpers.it("pastes an untypable terminator and says why", function()
		World.with(nil, function(w, injector)
			helpers.assert_eq(injector.inject(0, "a", false, "§").ok, true)
			helpers.assert_eq(w.pasted, { "§" })
			helpers.assert_true(World.logged(w, "debug " .. LOG .. " Layout cannot type § — falling back.") ~= nil)
			helpers.assert_true(World.logged(w, "Replacement delivered by clipboard") ~= nil)
		end)
	end)

	helpers.it("pastes a terminator once the layout stops being readable", function()
		World.with(nil, function(w, injector)
			w.on["30:0"] = function() w.ready = false end
			helpers.assert_eq(injector.inject(0, "a", false, ".").ok, true)
			helpers.assert_eq(w.pasted, { "." })
		end)
	end)

	for _, name in ipairs({ "plan", "plan_current", "plan_view" }) do
		helpers.it("types nothing once the layout's " .. name .. " was replaced", function()
			World.with(nil, function(w, injector)
				local original = w.layout[name]
				w.layout[name] = function(...) return original(...) end
				local result = injector.type_directly("ab")
				helpers.assert_eq(result.error, "the key presses were refused")
				helpers.assert_eq(w.events, {})
			end)
		end)

		helpers.it("stops typing when " .. name .. " is replaced under it", function()
			World.with(nil, function(w, injector)
				w.on["30:0"] = function()
					local original = w.layout[name]
					w.layout[name] = function(...) return original(...) end
				end
				local result = injector.type_directly("ab")
				helpers.assert_eq(result.error, "layout plan is no longer current")
				helpers.assert_eq(w.events, { "30:1", "30:0" })
			end)
		end)
	end

	for _, case in ipairs({ { "is retired", function() return false end },
		{ "cannot be checked", function() error("gone", 0) end } }) do
		helpers.it("stops typing when the plan " .. case[1], function()
			World.with(nil, function(w, injector)
				w.on["30:0"] = function() w.on.plan_current = case[2] end
				helpers.assert_eq(injector.type_directly("ab").error, "layout plan is no longer current")
				helpers.assert_eq(w.events, { "30:1", "30:0" })
			end)
		end)
	end
end)

helpers.describe("injector: a route chosen for a text", function()
	helpers.it("types the retained plan, not the one the planner handed out", function()
		World.with(nil, function(w, injector)
			w.on.view = function() return { { keycode = 46, mods = {} } } end
			helpers.assert_eq(injector.type_directly("a").ok, true)
			helpers.assert_eq(w.events, { "46:1", "46:0" })
			w.events = {}
			helpers.assert_eq(injector.inject(0, "a").ok, true)
			helpers.assert_eq(w.events, { "46:1", "46:0" })
		end)
	end)

	helpers.it("refuses a prepared text whose channel closed after the erase", function()
		World.with(nil, function(w, injector)
			w.on["14:0"] = function() w.open = false end
			local result = injector.inject(1, "a")
			helpers.assert_eq(result.error, "prepared native replacement is no longer available")
			helpers.assert_eq(w.pasted, {})
		end)
	end)

	helpers.it("takes the clipboard route for a terminator of a closed channel", function()
		World.with(nil, function(w, injector)
			w.on["30:0"] = function() w.open = false end
			w.on.paste_text = function() return false end
			injector.inject(0, "a", false, ".")
			helpers.assert_eq(w.pasted, { "." })
		end)
	end)
end)

helpers.describe("injector: a text that cannot be delivered", function()
	helpers.it("names the text and the phase of an undeliverable terminator", function()
		World.with(nil, function(w, injector)
			w.paste_refused = true
			local result = injector.inject(0, "a", false, "§")
			helpers.assert_eq(result.error, "replacement could not be delivered")
			helpers.assert_eq(result.failed_phase, "replacement")
			helpers.assert_true(World.logged(w,
				"error " .. LOG .. " Cannot deliver '§' — not typable on this layout and no clipboard route.") ~= nil)
		end)
	end)

	helpers.it("calls a chord the wire refused nothing but a refused chord", function()
		World.with(nil, function(w, injector)
			w.fail["47:1"] = true
			local result = injector.inject(0, "a", false, "§")
			helpers.assert_eq(result.failed_phase, Errors.CLIPBOARD_PASTE_CHORD)
			helpers.assert_eq(World.logged(w, "Cannot deliver"), nil)
		end)
	end)

	helpers.it("withholds an undeliverable private paste and attempts nothing after it", function()
		World.with(nil, function(w, injector)
			w.paste_refused = true
			local result = injector.inject_template(0, { { paste = "secret" }, { paste = "later" } })
			helpers.assert_eq(result.ok, false)
			helpers.assert_eq(w.pasted, { "secret" })
			helpers.assert_true(World.logged(w,
				"Cannot deliver a private replacement — not typable on this layout and no clipboard route.") ~= nil)
			helpers.assert_eq(World.logged(w, "secret"), nil)
		end)
	end)

	helpers.it("attempts nothing after an undeliverable terminator atom", function()
		World.with(nil, function(w, injector)
			w.paste_refused = true
			injector.inject_template(0, { { terminator = "§" }, { paste = "later" } })
			helpers.assert_eq(w.pasted, { "§" })
		end)
	end)

	helpers.it("attempts no paste once a modifier could not be released", function()
		World.with(nil, function(w, injector)
			w.held.text = { 42 }
			w.fail["42:0"] = true
			helpers.assert_eq(injector.inject_template(0, { { paste = "x" } }).ok, false)
			helpers.assert_eq(w.pasted, {})
		end)
	end)
end)

helpers.describe("injector: what the keyboard hook answers", function()
	local answers = {
		{ "raises a list", function() error({ 57 }) end },
		{ "answers no list", function() return 57 end },
	}
	for _, name in ipairs({ "held_text_modifier_codes", "held_shortcut_modifier_codes", "held_forwarded_keys" }) do
		for _, answer in ipairs(answers) do
			helpers.it("releases nothing when " .. name .. " " .. answer[1], function()
				World.with(nil, function(w, injector)
					w.hook[name] = answer[2]
					helpers.assert_eq(injector.inject(0, "a").ok, true)
					helpers.assert_eq(w.events, { "30:1", "30:0" })
				end)
			end)
		end

		helpers.it("calls " .. name .. " only when it is a function", function()
			World.with(nil, function(w, injector)
				w.hook[name] = setmetatable({}, { __call = function() return { 57 } end })
				helpers.assert_eq(injector.inject(0, "a").ok, true)
				helpers.assert_eq(w.events, { "30:1", "30:0" })
			end)
		end)
	end

	helpers.it("calls the emergency stop only when it is a function", function()
		World.with(nil, function(w, injector)
			local calls = 0
			w.hook.emergency_stop = setmetatable({}, { __call = function() calls = calls + 1 end })
			w.fail["30:1"] = true
			helpers.assert_eq(injector.inject(0, "a").ok, false)
			helpers.assert_eq(calls, 0)
		end)
	end)

	helpers.it("types without any keyboard hook", function()
		World.with({ ports = { ["platform.input.keyboard_hook"] = false } }, function(w, injector)
			helpers.assert_eq(injector.inject(0, "a").ok, true)
			helpers.assert_eq(w.events, { "30:1", "30:0" })
		end)
	end)
end)
