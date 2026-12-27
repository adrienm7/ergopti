--- tests/unit/keyboard/engine/capsword/test_output_and_reports.lua

--- ==============================================================================
--- MODULE: CapsWord Relays (macOS)
--- DESCRIPTION:
--- The two small relays that speak to the running CapsWord: the text the driver
--- types itself (capsword_output.lua) and what the key sequences did with a key
--- (capsword_reports.lua). Neither may break the shortcut or the expansion that
--- calls it, and neither may start the keyboard module.
---
--- COVERAGE:
--- 1. Only typed text reaches the observer; one that raises is logged, and one
---    that cannot be called is refused without replacing the current one.
--- 2. An action, a key or a chord ends CapsWord only while it runs, and the
---    cause names what ended it. The shared policy is the real one.
--- ==============================================================================

local helpers  = require("tests.helpers")
local Recorded = require("tests.support.keyboard.recorded_module")

local VARIABLES = "keyboard.adapters.karabiner.ke_variables"
local WATCHERS = "keyboard.engine.runtime.watchers"
local SEQUENCES = "shortcuts.engine.sequences"
local KEYS = "keyboard.adapters.capsword_keys"





-- ====================================
-- ====================================
-- ======= 1/ The driver's text =======
-- ====================================
-- ====================================

helpers.describe("CapsWord driver output relay", function()
	helpers.it("relays typed text only, to the observer in place", function()
		Recorded.with("keyboard.engine.capsword_output", {}, function(output, log)
			local seen = {}
			output.report("before any watcher")
			helpers.assert_eq(output.set_observer(function(text) seen[#seen + 1] = text end), true)
			for _, text in ipairs({ "word", "", 7, false, { "text" }, " " }) do output.report(text) end
			output.report(nil)
			helpers.assert_eq(seen, { "word", " " })
			helpers.assert_eq(log.count("error"), 0, "nothing to relay is no failure")
			helpers.assert_eq(output.set_observer("not callable"), false)
			helpers.assert_contains(log.text("error"), "must be a function or nil")
			helpers.assert_eq(log.lines[1].channel, "capsword")
			output.report("kept")
			helpers.assert_eq(seen[3], "kept", "a refused observer replaces nothing")
			helpers.assert_eq(output.set_observer(nil), true)
			output.report("after the watcher")
			helpers.assert_eq(#seen, 3)
		end)
	end)

	helpers.it("logs an observer that raises instead of breaking the typed text", function()
		Recorded.with("keyboard.engine.capsword_output", {}, function(output, log)
			output.set_observer(function() error("tap gone", 0) end)
			output.report("word")
			helpers.assert_eq(log.text("error"), "CapsWord output observer raised: tap gone.")
		end)
	end)
end)





-- ================================
-- ================================
-- ======= 2/ The sequences =======
-- ================================
-- ================================

--- Loads the reports beside a running CapsWord; a false double is not loaded.
--- @param doubles table Replaced doubles by module name.
--- @param scenario function(reports, ended) ended lists the causes received.
local function with_reports(doubles, scenario)
	local ended = {}
	local kinds = { navigation = true, shortcut = true, tap_action = true, other_key = true, deletion = false }
	local loaded = {
		["keyboard.engine.capsword_auto_off"] = { policy = function()
			return { keys = {}, chars = {}, pointer = {}, key_kinds = kinds }
		end },
		[VARIABLES] = { capsword_known_active = function() return true end },
		[WATCHERS] = { deactivate_capsword_by_action = function(cause) ended[#ended + 1] = cause end },
		[KEYS] = { ending_cause = function(policy, event) return policy.key_kinds.other_key and event.cause or nil end },
		[SEQUENCES] = false,
	}
	for name, double in pairs(doubles) do loaded[name] = double end
	helpers.with_fresh_modules({ VARIABLES, WATCHERS, SEQUENCES }, function()
		-- An absent module is a nil in package.loaded, which `false` is not.
		for name, double in pairs(loaded) do
			if double == false then loaded[name] = nil end
		end
		Recorded.with("keyboard.engine.capsword_reports", loaded, function(reports) scenario(reports, ended) end)
	end)
end

helpers.describe("CapsWord reports of the key sequences", function()
	helpers.it("ends CapsWord on what its settings name, and says what it was", function()
		with_reports({}, function(reports, ended)
			reports.action("escape")
			reports.action("backspace")
			reports.key({ cause = "key left" })
			reports.key({})
			reports.chord({ "shift" })
			reports.chord({})
			helpers.assert_eq(ended, { "action escape", "key left" })
			for _, name in ipairs({ "cmd", "ctrl", "alt" }) do reports.chord({ "shift", name }) end
			helpers.assert_eq({ ended[3], ended[4], ended[5] }, { "shortcut", "shortcut", "shortcut" })
			helpers.assert_eq(#ended, 5)
		end)
	end)

	helpers.it("ends nothing without a running CapsWord, and starts no module for it", function()
		local cases = {
			{ why = "no keyboard module", doubles = { [VARIABLES] = false, [WATCHERS] = false }, running = false },
			{ why = "no lease variables", doubles = { [VARIABLES] = false }, running = false },
			{ why = "CapsWord is off", running = false,
				doubles = { [VARIABLES] = { capsword_known_active = function() return false end } } },
			{ why = "an unknown state is not on", running = false,
				doubles = { [VARIABLES] = { capsword_known_active = function() return nil end } } },
			{ why = "no watcher", doubles = { [WATCHERS] = false }, running = true },
		}
		for _, case in ipairs(cases) do
			with_reports(case.doubles, function(reports, ended)
				helpers.assert_eq(reports.running(), case.running, case.why)
				reports.action("escape")
				reports.chord({ "cmd" })
				reports.key({ cause = "key left" })
				helpers.assert_eq(ended, {}, case.why)
				if case.doubles[WATCHERS] == false then
					helpers.assert_nil(package.loaded[WATCHERS], "a report loads no watcher")
				end
			end)
		end
	end)

	helpers.it("leaves a key to the sequences only when they say they decide it", function()
		local event = { getKeyCode = function() return 40 end, getFlags = function() return { cmd = true } end }
		with_reports({}, function(reports)
			helpers.assert_eq(reports.left_to_sequences(event), false, "no sequence is loaded")
		end)
		for _, answer in ipairs({ true, false, "maybe" }) do
			with_reports({ [SEQUENCES] = { decides = function(code, flags)
				helpers.assert_eq({ code, flags }, { 40, { cmd = true } })
				return answer
			end } }, function(reports)
				helpers.assert_eq(reports.left_to_sequences(event), answer == true)
			end)
		end
	end)
end)
