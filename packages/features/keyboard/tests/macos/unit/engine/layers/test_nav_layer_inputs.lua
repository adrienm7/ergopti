--- tests/unit/keyboard/engine/layers/test_nav_layer_inputs.lua

--- ==============================================================================
--- MODULE: Navigation Layer Configured Inputs (macOS)
--- DESCRIPTION:
--- The keys a layer takes are reserved from its own bindings, so another
--- shortcut cannot claim them. The reservation is given only for a layer that
--- is whole: one malformed binding, sparse list or key code gives none, never a
--- half inventory.
---
--- COVERAGE:
--- 1. The key codes of a sound layer, sorted and listed once.
--- 2. Every malformed binding, chord, modifier list and registry entry.
--- 3. A layer changed after its load, whatever part of it changed.
--- ==============================================================================

local helpers = require("tests.helpers")
local World   = require("tests.support.keyboard.nav_layer_world")

--- A keystroke of plain KeyB chords, one per modifier list given.
local function keystroke(...)
	local chords = {}
	for index, mods in ipairs({ ... }) do chords[index] = { key = "KeyB", mods = mods } end
	return { kind = "keystroke", chords = chords }
end

--- A table that answers a field only through its metatable.
local function indirect(fields)
	return setmetatable({}, { __index = fields })
end





-- ================================
-- ================================
-- ======= 1/ A sound layer =======
-- ================================
-- ================================

helpers.describe("Navigation layer configured inputs", function()
	helpers.it("lists the key codes of a sound layer in order, once each", function()
		local cases = {
			{ {}, {} },
			{ { Back = { kind = "none" } }, {}, "a mouse button takes no key code" },
			{ { Back = keystroke({ "ctrl", "alt", "shift", "meta", "fn" }, {}) }, {} },
			{ { KeyB = { kind = "none" }, KeyA = { kind = "call", handler = "brightness_up" }, F1 = keystroke({}) },
				{ 0, 11, 122 } },
			{ { KeyA = { kind = "keystroke", chords = { { key = "F1", mods = {} } } } }, { 0 }, "one key, two rule variants" },
			{ { KeyA = keystroke({}), Twin = keystroke({}) }, { 0 }, "two keys of one code" },
			{ { Iso = { kind = "none" }, KeyA = { kind = "none" } }, { 0, 50 }, "the ISO code of the key" },
			{ { KeyA = { kind = "call", handler = "tap_escape_hold_option_shift" } }, { 0 } },
		}
		for index, case in ipairs(cases) do
			World.with(function(layer, world)
				local keys = world.registry.keys
				keys.Twin = { kind = "key", hs = 0, karabiner = { key_code = "keypad_0" } }
				keys.Iso = { kind = "key", hs = 10, karabiner = { key_code = "non_us_backslash" },
					macos_iso = { hs = 50, karabiner = { key_code = "grave_accent_and_tilde" } } }
				keys.ShiftLeft = { kind = "key", karabiner = { key_code = "left_shift" } }
				keys.AltLeft = { kind = "key", karabiner = { key_code = "left_option" } }
				keys.Escape = { kind = "key", karabiner = { key_code = "escape" } }
				world.bindings = case[1]
				local inventory = assert(World.inventory(layer, world), "case " .. index .. " is sound")
				helpers.assert_eq(inventory.codes, case[2], case[3])
				helpers.assert_eq({ inventory.current(), inventory.sealed() }, { true, true })
				local loaded, observation = world.load()
				inventory.codes[1] = "changed"
				helpers.assert_eq(layer.capture_configured_inputs(loaded, observation).codes, case[2], "a detached list")
			end)
		end
	end)
end)





-- ====================================
-- ====================================
-- ======= 2/ A malformed layer =======
-- ====================================
-- ====================================

--- Asserts that each named change gives a layer without an inventory.
local function refuses_each(cases)
	for why, change in pairs(cases) do
		World.with(function(layer, world)
			world.bindings = { KeyB = { kind = "none" } }
			change(world.bindings, world.registry, world)
			local inventory = World.inventory(layer, world)
			helpers.assert_nil(inventory, why)
		end)
	end
end

--- A change that binds the mouse button to a resolution. The rule compiler
--- never sees a mouse button, so only the inventory's own checks can refuse it.
local function on_button(resolution)
	return function(bindings) bindings.Back = resolution end
end

helpers.describe("Navigation layer configured inputs of a malformed layer", function()
	helpers.it("refuses a malformed resolution", function()
		refuses_each({
			["a resolution that is no table"] = on_button("none"),
			["an indirect resolution"] = on_button(indirect({ kind = "none" })),
			["a resolution of no kind"] = on_button({}),
			["a repeat count"] = on_button({ kind = "repeat_count", count = 2 }),
			["a call without a handler"] = on_button({ kind = "call" }),
			["a call whose handler is no name"] = on_button({ kind = "call", handler = 5 }),
			["a key that is no name"] = function(bindings, registry)
				bindings[5], registry.keys[5] = { kind = "none" }, registry.keys.Back
			end,
			["a key the registry lacks"] = function(bindings) bindings.Ghost = { kind = "none" } end,
			["a registry entry that is no table"] = function(bindings, registry)
				bindings.Ghost, registry.keys.Ghost = { kind = "none" }, "key"
			end,
			["an indirect registry entry"] = function(bindings, registry)
				bindings.Ghost, registry.keys.Ghost = { kind = "none" }, indirect({ kind = "mouse_button" })
			end,
		})
	end)

	helpers.it("refuses a malformed chord list instead of half using it", function()
		local chord = { key = "KeyB", mods = {} }
		local function chords(list) return on_button({ kind = "keystroke", chords = list }) end
		refuses_each({
			["no chords"] = chords(nil), ["chords that are no list"] = chords("KeyB"), ["an empty list"] = chords({}),
			["an indirect list"] = chords(setmetatable({ chord }, {})), ["a named chord"] = chords({ first = chord }),
			["a half index"] = chords({ chord, [1.5] = chord }), ["a zero index"] = chords({ chord, [0] = chord }),
			["a zero index alone"] = chords({ [0] = chord }), ["a half index alone"] = chords({ [1.5] = chord }),
			["a negative index"] = chords({ [-1] = chord }), ["a sparse list"] = chords({ chord, [3] = chord }),
			["a list without its first"] = chords({ [2] = chord }), ["a chord that is no table"] = chords({ "KeyB" }),
			["an indirect chord"] = chords({ indirect(chord) }),
			["a chord with a metatable"] = chords({ setmetatable({ key = "KeyB", mods = {} }, {}) }),
			["a chord without a key"] = chords({ { mods = {} } }), ["a numeric key"] = chords({ { key = 5, mods = {} } }),
			["a chord without modifiers"] = chords({ { key = "KeyB" } }),
			["modifiers that are no list"] = chords({ { key = "KeyB", mods = "ctrl" } }),
		})
	end)

	helpers.it("refuses a malformed modifier list", function()
		local function mods(list) return on_button(keystroke(list)) end
		refuses_each({
			["an indirect list"] = mods(setmetatable({ "ctrl" }, {})), ["a named modifier"] = mods({ first = "ctrl" }),
			["a half index"] = mods({ "ctrl", [1.5] = "alt" }), ["a zero index"] = mods({ "ctrl", [0] = "alt" }),
			["a half index alone"] = mods({ [1.5] = "alt" }), ["a zero index alone"] = mods({ [0] = "alt" }),
			["a sparse list"] = mods({ "ctrl", [3] = "alt" }), ["a list without its first"] = mods({ [2] = "alt" }),
			["a numeric modifier"] = mods({ 5 }), ["an unknown modifier"] = mods({ "hyper" }),
			["an unknown modifier in second place"] = mods({ "ctrl", "hyper" }),
		})
	end)

	helpers.it("refuses a key without one whole key code, and a binding no rule can hold", function()
		local function code(value) return function(_, registry) registry.keys.KeyB.hs = value end end
		local function override(value) return function(_, registry) registry.keys.KeyB.macos_iso = value end end
		refuses_each({
			["no key code"] = code(nil), ["a text"] = code("11"), ["not a number"] = code(0 / 0),
			["a fraction"] = code(11.5), ["an infinite code"] = code(math.huge), ["a negative code"] = code(-1),
			["an override that is no table"] = override("iso"), ["an indirect override"] = override(indirect({ hs = 11 })),
			["an override with a fraction"] = override({ hs = 0.5 }),
			["a key Karabiner cannot take"] = function(_, registry) registry.keys.KeyB.karabiner = nil end,
			["a chord Karabiner cannot send"] = function(bindings)
				bindings.KeyA = { kind = "keystroke", chords = { { key = "Ghost", mods = {} } } }
			end,
		})
	end)

	helpers.it("refuses a layer or registry it can only read indirectly", function()
		refuses_each({
			["indirect bindings"] = function(bindings) setmetatable(bindings, {}) end,
			["an indirect registry"] = function(_, registry) setmetatable(registry, {}) end,
			["indirect registry keys"] = function(_, registry) setmetatable(registry.keys, {}) end,
			["no registry"] = function(_, _, world) world.bindings, world.registry = {}, nil end,
			["a registry that is no table"] = function(_, _, world) world.bindings, world.registry = {}, 5 end,
			["registry keys that are no table"] = function(_, _, world) world.bindings, world.registry = {}, { keys = 5 } end,
		})
	end)
end)





-- ==================================
-- ==================================
-- ======= 3/ A layer changed =======
-- ==================================
-- ==================================

helpers.describe("Navigation layer configured inputs after a change", function()
	helpers.it("withdraws the inventory of a layer whose content changed", function()
		local cases = {
			["a key code"] = function(loaded) loaded.registry.keys.KeyA.hs = 12 end,
			["the Karabiner name of a key"] = function(loaded) loaded.registry.keys.KeyA.karabiner.key_code = "z" end,
			["the kind of event of a key"] = function(loaded) loaded.registry.keys.KeyA.karabiner = { consumer_key_code = "a" } end,
			["what a key does"] = function(loaded) loaded.bindings.KeyA = { kind = "call", handler = "brightness_up" } end,
			["a binding added"] = function(loaded) loaded.bindings.KeyB = { kind = "none" } end,
			["a binding removed"] = function(loaded) loaded.bindings.KeyA = nil end,
			["an indirect layer"] = function(loaded) setmetatable(loaded, {}) end,
			["bindings that are no table"] = function(loaded) loaded.bindings = 5 end,
			["a binding that is malformed"] = function(loaded) loaded.bindings.KeyA = "none" end,
			["a mark on the observation"] = function(_, observation) observation.mark = true end,
			["an indirect observation"] = function(_, observation) setmetatable(observation, {}) end,
		}
		for why, change in pairs(cases) do
			World.with(function(layer, world)
				world.bindings = { KeyA = { kind = "none" } }
				local inventory, loaded, observation = World.inventory(layer, world)
				helpers.assert_eq(inventory.sealed(), true)
				change(loaded, observation)
				helpers.assert_eq(inventory.sealed(), false, why)
				helpers.assert_eq(inventory.current(), false, why)
				helpers.assert_nil(layer.capture_configured_inputs(loaded, observation), why)
			end)
		end
	end)

	helpers.it("withdraws the inventory once a source file changed", function()
		for _, path in ipairs({ World.REGISTRY_PATH, World.VOCABULARY_PATH, World.USER_PATH }) do
			World.with(function(layer, world)
				local inventory, loaded, observation = World.inventory(layer, world)
				world.files[path] = { "edited", "ok" }
				helpers.assert_eq(inventory.current(), false, path)
				helpers.assert_nil(layer.capture_configured_inputs(loaded, observation), path)
			end)
		end
	end)

	helpers.it("gives an inventory only for the layer and the observation of one load", function()
		World.with(function(layer, world)
			local inventory, loaded, observation = World.inventory(layer, world)
			local other, other_observation = world.load()
			helpers.assert_not_nil(inventory)
			helpers.assert_nil(layer.capture_configured_inputs(other, observation))
			helpers.assert_nil(layer.capture_configured_inputs(loaded, other_observation))
			helpers.assert_nil(layer.capture_configured_inputs(loaded, {}))
		end)
	end)

	helpers.it("keeps no record of a load its caller dropped", function()
		World.with(function(layer, world)
			local watched = setmetatable({}, { __mode = "k" })
			local function load_and_drop()
				local loaded, observation = world.load()
				helpers.assert_not_nil(observation)
				watched[loaded] = true
			end
			load_and_drop()
			collectgarbage()
			collectgarbage()
			helpers.assert_nil(next(watched), "the layer of a dropped observation is freed")
			helpers.assert_eq(type(layer.load), "function")
		end)
	end)
end)
