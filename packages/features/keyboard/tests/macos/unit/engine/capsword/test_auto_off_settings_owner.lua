--- tests/unit/keyboard/engine/capsword/test_auto_off_settings_owner.lua

--- ==============================================================================
--- MODULE: CapsWord Auto-Off Settings Owner (macOS)
--- DESCRIPTION:
--- The settings that end CapsWord on its own: which kinds macOS declares, what
--- a refused value leaves in force, and who hears about an accepted change.
---
--- COVERAGE:
--- 1. A kind the manifest declares for another system never reaches this one,
---    and a manifest without a macOS kind or with unusable defaults refuses to
---    start.
--- 2. A refused state keeps the previous policy and says why.
--- 3. An observer that raises is logged and the new policy still applies.
---
--- The shared policy is the real one; the manifest reader is a double, because
--- the shipped manifest declares every kind on macOS today.
--- ==============================================================================

local helpers  = require("tests.helpers")
local Recorded = require("tests.support.keyboard.recorded_module")

local POINTER = "shortcuts.caps_word.pointer"
local KEYS = "shortcuts.caps_word.keys"





-- ====================================
-- ====================================
-- ======= 1/ Doubles and setup =======
-- ====================================
-- ====================================

--- A manifest with one pointer kind of another system among the macOS ones.
local function manifest()
	local all, declared = { "ahk", "hs", "linux" }, {}
	declared[POINTER] = {
		{ id = "left_click", platforms = all }, { id = "touch_screen", platforms = { "ahk", "linux" } },
		{ id = "gesture", platforms = { "hs" } }, { id = "undeclared" },
	}
	declared[KEYS] = {}
	for _, kind in ipairs(require("keyboard.engine.caps_word_auto_off").KEY_KINDS) do
		declared[KEYS][#declared[KEYS] + 1] = { id = kind, platforms = all }
	end
	local defaults = {
		["shortcuts.caps_word.idle_timeout_seconds"] = 5, ["shortcuts.caps_word.terminators"] = { "space" },
		[POINTER .. ".left_click"] = true, [POINTER .. ".gesture"] = false,
		[KEYS .. ".navigation"] = true, [KEYS .. ".shortcut"] = true, [KEYS .. ".tap_action"] = false,
		[KEYS .. ".other_key"] = false, [KEYS .. ".deletion"] = false,
	}
	return declared, defaults
end

--- Loads the owner on that manifest, changed by `edit`.
local function with_owner(scenario, edit)
	local declared, defaults = manifest()
	if edit then edit(declared, defaults) end
	Recorded.with("keyboard.engine.capsword_auto_off", {
		["menu.engine.manifest_reader"] = {
			declared_section_entries = function(section) return declared[section] end,
			default_for = function(path) return defaults[path] end,
		},
	}, scenario)
end

--- A menu state with another delay, delimiter, pointer kind and key kinds.
local function other_state()
	return {
		caps_word_idle_timeout_seconds = 9, caps_word_terminators = { "space", "tab" },
		caps_word_pointer = { left_click = true, gesture = true },
		caps_word_keys = { navigation = false, shortcut = true, tap_action = false, other_key = false, deletion = true },
	}
end





-- ======================================
-- ======================================
-- ======= 2/ What macOS declares =======
-- ======================================
-- ======================================

helpers.describe("CapsWord auto-off settings owner on macOS", function()
	helpers.it("keeps the kinds of other systems out of its settings", function()
		with_owner(function(owner)
			helpers.assert_eq(owner.pointer_kinds(), { "left_click", "gesture" })
			helpers.assert_eq(owner.DEFAULT_STATE, {
				caps_word_idle_timeout_seconds = 5, caps_word_terminators = { "space" },
				caps_word_pointer = { left_click = true, gesture = false },
				caps_word_keys = { navigation = true, shortcut = true, tap_action = false, other_key = false,
					deletion = false },
			})
			helpers.assert_eq(owner.policy().pointer, { left_click = true, gesture = false })
		end)
	end)

	helpers.it("starts with a single declared kind", function()
		with_owner(function(owner)
			helpers.assert_eq(owner.pointer_kinds(), { "gesture" })
		end, function(declared) declared[POINTER] = { { id = "gesture", platforms = { "hs" } } } end)
	end)

	helpers.it("refuses to start on a manifest it cannot use", function()
		local cases = {
			{ says = "the manifest declares no macOS kind in " .. POINTER,
				edit = function(declared) declared[POINTER] = { { id = "touch_screen", platforms = { "ahk" } } } end },
			{ says = "the manifest declares no macOS kind in " .. KEYS,
				edit = function(declared) declared[KEYS] = {} end },
			{ says = "the manifest CapsWord defaults do not compile",
				edit = function(_, defaults) defaults["shortcuts.caps_word.idle_timeout_seconds"] = "soon" end },
		}
		for _, case in ipairs(cases) do
			local ok, err = pcall(with_owner, function() end, case.edit)
			helpers.assert_eq(ok, false, case.says)
			helpers.assert_contains(tostring(err), case.says)
		end
	end)
end)





-- ===================================
-- ===================================
-- ======= 3/ Applying a state =======
-- ===================================
-- ===================================

helpers.describe("CapsWord auto-off settings changes on macOS", function()
	helpers.it("keeps the settings in force when a state is refused, and names the reason", function()
		with_owner(function(owner, log)
			local calls = 0
			owner.set_observer(function() calls = calls + 1 end)
			local policy, values = owner.policy(), owner.current_values()
			local unknown = other_state()
			unknown.caps_word_terminators = { "no_such_key" }
			for _, case in ipairs({
				{ state = nil, reason = "(invalid_settings)" }, { state = "caps", reason = "(invalid_settings)" },
				{ state = unknown, reason = "(unknown_terminator)" },
			}) do
				log.clear()
				helpers.assert_eq(owner.apply_state(case.state), false)
				helpers.assert_contains(log.text("error"), case.reason)
				helpers.assert_eq(log.lines[1].channel, "capsword")
			end
			helpers.assert_true(owner.policy() == policy, "the same policy stays in force")
			helpers.assert_eq(owner.current_values(), values)
			helpers.assert_eq(calls, 0)
		end)
	end)

	helpers.it("applies a state, detached from its caller, and says what now ends CapsWord", function()
		with_owner(function(owner, log)
			local state = other_state()
			helpers.assert_eq(owner.apply_state(state), true)
			helpers.assert_eq(owner.policy().idle_ms, 9000)
			helpers.assert_eq(owner.policy().pointer.gesture, true)
			helpers.assert_contains(log.text("debug"),
				"delay=9s, delimiters=[space,tab], keys=[shortcut,deletion], pointer=[left_click,gesture]")
			helpers.assert_eq(log.count("error"), 0)
			state.caps_word_terminators[1], state.caps_word_pointer.gesture = "enter", false
			helpers.assert_eq(owner.current_values(), other_state(), "the caller's table is not borrowed")
			owner.current_values().caps_word_keys.shortcut = false
			owner.current_values().caps_word_terminators[2] = nil
			helpers.assert_eq(owner.current_values(), other_state(), "the answer is a copy")
			state = other_state()
			state.caps_word_pointer.gesture = false
			owner.apply_state(state)
			helpers.assert_contains(log.text("debug"), "pointer=[left_click].", "an unchecked kind is left out")
		end)
	end)

	helpers.it("tells one observer about each accepted change, and survives one that raises", function()
		with_owner(function(owner, log)
			local calls = 0
			helpers.assert_eq(owner.set_observer(function() calls = calls + 1 end), true)
			helpers.assert_eq(owner.set_observer("not callable"), false)
			helpers.assert_contains(log.text("error"), "must be a function or nil")
			log.clear()
			owner.apply_state(other_state())
			helpers.assert_eq(calls, 1, "a refused observer replaces nothing")
			helpers.assert_eq(log.count("error"), 0)
			owner.set_observer(function() error("watcher gone", 0) end)
			local state = other_state()
			state.caps_word_idle_timeout_seconds = 3
			helpers.assert_eq(owner.apply_state(state), true)
			helpers.assert_eq(owner.policy().idle_ms, 3000)
			helpers.assert_contains(log.text("error"), "watcher gone")
			log.clear()
			helpers.assert_eq(owner.set_observer(nil), true)
			owner.apply_state(state)
			helpers.assert_eq(calls + log.count("error"), 1, "a cleared observer hears nothing")
		end)
	end)
end)
