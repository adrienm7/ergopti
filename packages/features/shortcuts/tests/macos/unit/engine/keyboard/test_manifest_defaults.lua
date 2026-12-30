--- tests/unit/shortcuts/engine/keyboard/test_manifest_defaults.lua

--- ==============================================================================
--- MODULE: Keyboard Shortcuts Seed the Manifest's Bindings
--- DESCRIPTION:
--- The shipped keyboard-slot bindings use the manifest's neutral defaults.
--- Ctrl+Space remains native until an explicit action is stored. A stored value
--- overrides the default, "none" included, so clearing an existing assignment
--- remains effective after restart.
---
--- ROOT CAUSE ENCODED:
--- The only way to ask for a prediction was the AI menu's own trigger shortcut,
--- a second binding system. It is replaced by an ordinary keyboard slot, and
--- this owner had no defaults at all (an empty table in the code), so the slot
--- could not ship bound.
--- ==============================================================================

local helpers = require("tests.helpers")
local UserSlots = require("tests.support.shortcuts.user_slots")

local MODULES = {
	"core.fs.adapters.storage",
	"settings.engine.preferences.preferences",
	"settings.engine.paths",
	"platform.input.hotkey_registrar",
	"core.fs.adapters.file_system",
	"core.fs.engine.paths",
	"core.logger.engine.logger",
	"gestures.engine.actions",
	"shortcuts.engine.keyboard_shortcuts",
}

-- The only ids the stubbed catalogue offers; the manifest is the real one.
local OFFERED = { lookup = true, none = true, llm_generate_prediction = true, emoji_picker = true }

--- Runs `scenario` against the real keyboard-shortcut owner over stubbed
--- settings, registrar and catalogue, then restores every displaced module.
--- @param store table Initial canonical assignment map, mutated by conditional writes.
--- @param scenario function(subject, observed)
--- @return table observed { bound = {chord...}, emoji = boolean }: the emoji
---   combination, which ships bound, is told apart from the user's chords.
local function with_subject(store, scenario)
	local prior = {}
	for _, name in ipairs(MODULES) do prior[name] = package.loaded[name] end

	local observed = { bound = {} }
	package.loaded["platform.input.hotkey_registrar"] = {
		bind = function(chord)
			if chord == UserSlots.EMOJI_CHORD then observed.emoji = true; return { id = chord } end
			observed.bound[#observed.bound + 1] = chord
			return { id = #observed.bound }
		end,
		unbind = function() return true end,
		setEnabled = function() return true end,
	}
	package.loaded["core.fs.adapters.file_system"] = {
		read = function() return '{"keys":[{"id":"a","label":"A"},{"id":"space","label":"Space"}]}' end,
	}
	package.loaded["core.fs.engine.paths"] = { shared = function() return "catalogue.json" end }
	package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
	package.loaded["gestures.engine.actions"] = {
		is_assignable = function(action_id) return OFFERED[action_id] == true end,
		execute_single = function() return true end,
	}
	package.loaded["core.fs.adapters.storage"] = nil
	package.loaded["shortcuts.engine.keyboard_shortcuts"] = nil

	require("tests.support.layouts.keyboard_config_fixture").install(store)

	local subject
	local ok, err = xpcall(function()
		subject = require("shortcuts.engine.keyboard_shortcuts")
		scenario(subject, observed)
	end, debug.traceback)

	if subject and type(subject.stop) == "function" then pcall(subject.stop) end
	for _, name in ipairs(MODULES) do package.loaded[name] = prior[name] end
	if not ok then error(err, 0) end
	return observed
end

helpers.describe("keyboard shortcuts: the manifest's shipped bindings", function()
	helpers.it("keeps Ctrl+Space native on a fresh install", function()
		local observed = with_subject({}, function(subject)
			helpers.assert_eq(subject.start(), true, "the shipped bindings must start")
			helpers.assert_eq(subject.get_action("secondary_space"), "none",
				"the neutral manifest default must be the live choice")
		end)
		helpers.assert_eq(#observed.bound, 0, "no absent shortcut may acquire a native owner")
		helpers.assert_eq(observed.emoji, true, "the emoji combination of macOS is the one that ships bound")
	end)

	helpers.it("binds an explicitly saved Ctrl+Space action", function()
		local observed = with_subject({ ["secondary_space"] = "llm_generate_prediction" },
			function(subject)
				helpers.assert_eq(subject.start(), true)
				helpers.assert_eq(subject.get_action("secondary_space"), "llm_generate_prediction")
			end)
		helpers.assert_eq(#observed.bound, 1, "the explicitly assigned chord owns a native hotkey")
		helpers.assert_true(tostring(observed.bound[1]):lower():find("space", 1, true) ~= nil,
			"the native hotkey must be the Space chord, got " .. tostring(observed.bound[1]))
	end)

	helpers.it("keeps a binding the user cleared cleared after a restart", function()
		local store = { ["secondary_space"] = "none" }
		local observed = with_subject(store, function(subject)
			helpers.assert_eq(subject.start(), true)
			helpers.assert_eq(subject.get_action("secondary_space"), "none",
				"a stored 'none' must override the manifest default")
		end)
		helpers.assert_eq(#observed.bound, 0, "a cleared slot must not own a native hotkey")
	end)

	helpers.it("clears an explicit assignment and keeps it native after reload", function()
		local store = { ["secondary_space"] = "llm_generate_prediction" }
		with_subject(store, function(subject)
			helpers.assert_eq(subject.start(), true)
			helpers.assert_eq(subject.get_action("secondary_space"), "llm_generate_prediction")
			helpers.assert_eq(subject.set_action("secondary_space", "none"), true)
		end)
		helpers.assert_eq(store["secondary_space"], "none",
			"choosing None persists explicit personal intent across reload")
		local restarted = with_subject(store, function(subject)
			helpers.assert_eq(subject.start(), true)
			helpers.assert_eq(subject.get_action("secondary_space"), "none")
		end)
		helpers.assert_eq(#restarted.bound, 0, "the cleared shortcut remains native after reload")
	end)
end)

return true
