--- tests/unit/gestures/engine/config/test_manager_catalogue_guards.lua

--- ==============================================================================
--- MODULE: Gesture Catalogue Guards
--- DESCRIPTION:
--- A generated catalogue the manager cannot read in full is refused by name,
--- and the modifier chords it builds are the keys that get pressed.
--- ==============================================================================

local helpers = require("tests.helpers")
local dir = debug.getinfo(1, "S").source:match("^@(.*)[/\\][^/\\]+$")
local Fixture = dofile(dir .. "/binding_fixture.lua")

local CATALOGUE = "_generated.action_catalogue"

local function copy(value)
	if type(value) ~= "table" then return value end
	local out = {}
	for key, item in pairs(value) do out[key] = copy(item) end
	return out
end

--- Loads the manager over a damaged copy of the real catalogue.
--- @return boolean loaded
--- @return string failure
local function load_with(damage)
	local catalogue = copy(require(CATALOGUE))
	damage(catalogue)
	local ok, failure = pcall(Fixture.with_manager, { stubs = { [CATALOGUE] = catalogue } }, function() end)
	return ok, tostring(failure)
end

helpers.describe("gestures: a damaged catalogue is refused by name", function()
	local CASES = {
		["missing or invalid"] = function(c) c.sg_items = nil end,
		["single slots must be a nonempty dense string array"] = function(c) c.slots.single = {} end,
		["axis slots must be a nonempty dense string array"] = function(c) c.slots.axis = { "a__b" } end,
		["slots must be dense"] = function(c) c.slots.single = { [1] = "tap_2", [3] = "tap_3" } end,
		["occurs more than once: tap_2"] = function(c) c.slots.single = { "tap_2", "tap_2" } end,
		["unsupported axis gesture slot in the shared catalogue: pinch"] = function(c) c.slots.axis = { "pinch" } end,
		["unknown action catalogue item kind 'menu'"] = function(c) c.sg_items[#c.sg_items + 1] = { kind = "menu" } end,
		["which is not a system command"] = function(c) c.actions.enter.confirm = true end,
	}
	for fragment, damage in pairs(CASES) do
		helpers.it("refuses: " .. fragment, function()
			local ok, failure = load_with(damage)
			helpers.assert_eq(ok, false)
			helpers.assert_true(failure:find(fragment, 1, true) ~= nil, failure)
		end)
	end

	helpers.it("refuses an item kind or a requirement it does not know when listing", function()
		local catalogue = copy(require(CATALOGUE))
		Fixture.with_manager({ stubs = { [CATALOGUE] = catalogue } }, function(manager)
			catalogue.actions.enter.requires = { "planet:mars" }
			local ok, failure = pcall(manager.get_picker_items)
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(failure):find("unknown action requirement token 'planet:mars'", 1, true) ~= nil)
			catalogue.actions.enter.requires = nil
			catalogue.sg_items[#catalogue.sg_items + 1] = { kind = "menu" }
			ok, failure = pcall(manager.get_picker_items)
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(failure):find("unknown action catalogue item kind 'menu'", 1, true) ~= nil)
		end)
	end)

	helpers.it("raises rather than prompting for a language without its data", function()
		local translation = { data = function() return nil end }
		Fixture.with_manager({ stubs = { ["ai.engine.prediction.translation"] = translation } }, function(manager)
			local ok, failure = pcall(manager.get_action_parameter_prompt, "llm_translate_selection")
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(failure):find("the translation parameter is unavailable", 1, true) ~= nil)
		end)
	end)

	helpers.it("presses every modifier of a chord before its key", function()
		Fixture.with_manager({}, function(manager)
			helpers.assert_eq(manager.emit_combo_for("ctrl_a"), "ctrl+a")
			helpers.assert_eq(manager.emit_combo_for("shift_enter"), "shift+Return")
			helpers.assert_eq(manager.emit_combo_for("ctrl_shift_alt_super_a"), "ctrl+shift+alt+super+a")
			helpers.assert_eq(manager.is_assignable("ctrl_shift_alt_super_a"), true)
		end)
	end)
end)
