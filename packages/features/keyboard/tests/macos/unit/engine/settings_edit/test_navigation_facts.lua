--- tests/unit/keyboard/engine/settings_edit/test_navigation_facts.lua

--- ==============================================================================
--- MODULE: The Facts A Navigation Inventory Rests On
--- DESCRIPTION:
--- The inventory names the keys the deployed navigation layer takes. It is given
--- only when every fact the layer was compiled from is readable and well formed:
--- one malformed setting, key, action or file, and no key is claimed.
--- ==============================================================================

local helpers = require("tests.helpers")
package.loaded["tests.support.keyboard.navigation_inventory_fixture"] = nil
local Fixture = require("tests.support.keyboard.navigation_inventory_fixture")
local set, meta = Fixture.set, Fixture.meta





--- A change of the live settings table.
local function setting(field, value)
	return function(desk) return set(desk.state, field, value) end
end

--- A change of the left Shift binding.
local function binding(field, value)
	return function(desk) return set(desk.state.tap_hold_config.left_shift, field, value) end
end

--- A change of one catalogue of the remap.
local function catalogue(name, change)
	return function(desk) return change(desk.remap[name], desk.remap) end
end

--- Replaces one whole catalogue.
local function replaced(name, value)
	return function(desk) return set(desk.remap, name, value) end
end

helpers.describe("the navigation inventory of a well-formed compilation", function()
	helpers.it("names the layer's keys, detached, and stands", function()
		Fixture.with_inventory(function(desk)
			local inventory = desk.capture()
			helpers.assert_eq(inventory.codes, Fixture.CODES)
			helpers.assert_eq(inventory.current(), true)
			helpers.assert_eq(desk.observed, { desk.layer, "observation" })
			inventory.codes[1] = "borrowed"
			helpers.assert_eq(desk.remap.capture_configured_navigation_inventory().codes, Fixture.CODES)
		end)
	end)

	helpers.it("accepts every optional fact left out", function()
		Fixture.with_inventory(function(desk)
			local optional = {
				"tap_holds_enabled", "key_combinations_enabled", "mod_combos_enabled",
			}
			for _, field in ipairs(optional) do
				local put_back = set(desk.state, field, nil)
				helpers.assert_eq(desk.capture().codes, Fixture.CODES, field .. " unset is on")
				put_back()
			end
			desk.state.tap_hold_config.empty = {}
			desk.state.mod_combos_config = {}
			desk.source = { status = "absent" }
			helpers.assert_eq(desk.capture().codes, Fixture.CODES)
			package.loaded["keyboard.engine.runtime.defaults"].tap_dance_fields.all = { "double_tap" }
			desk.state.tap_hold_config.left_shift = { tap = "copy", double_tap = "layer" }
			helpers.assert_eq(desk.capture().codes, Fixture.CODES, "a tap dance can enter the layer")
			package.loaded["keyboard.engine.runtime.defaults"].tap_dance_fields.all = {}
		end)
	end)
end)

helpers.describe("no navigation inventory is given", function()
	helpers.it("for malformed settings", function()
		Fixture.assert_each_refuses({
			settings_meta = function(desk) return meta(desk.state) end,
			enabled = setting("enabled", "yes"),
			tap_holds_enabled = setting("tap_holds_enabled", "yes"),
			key_combinations_enabled = setting("key_combinations_enabled", "yes"),
			mod_combos_enabled = setting("mod_combos_enabled", "yes"),
			combo_symmetric = setting("combo_symmetric", "no"),
			no_keys = setting("tap_hold_config", nil),
			no_combinations = setting("mod_combos_config", nil),
			combinations_word = setting("mod_combos_config", "none"),
			keys_meta = function(desk) return meta(desk.state.tap_hold_config) end,
			numbered_key = function(desk) return set(desk.state.tap_hold_config, 1, { tap = "copy" }) end,
			key_word = function(desk) return set(desk.state.tap_hold_config, "tab", "copy") end,
			key_meta = function(desk) return meta(desk.state.tap_hold_config.left_shift) end,
			tap = binding("tap", 1), hold = binding("hold", false), combo = binding("combo", 1),
			unknown_word = binding("from_the_future", "copy"),
			delay_word = binding("timeout_ms", "200"), delay_zero = binding("timeout_ms", 0),
			delay_negative = binding("timeout_ms", -200), delay_half = binding("timeout_ms", 200.5),
			delay_nan = binding("timeout_ms", 0 / 0), delay_elsewhere = binding("delay_ms", 200),
		})
	end)

	helpers.it("for malformed key and combination catalogues", function()
		local cases = {}
		for _, name in ipairs({ "TAP_HOLD_KEYS", "MOD_COMBOS" }) do
			cases[name .. " missing"] = replaced(name, "keys")
			cases[name .. " meta"] = catalogue(name, meta)
			cases[name .. " named entry"] = catalogue(name, function(rows) return set(rows, "extra", { id = "extra" }) end)
			cases[name .. " zeroth entry"] = catalogue(name, function(rows) return set(rows, 0, { id = "extra" }) end)
			cases[name .. " half entry"] = catalogue(name, function(rows) return set(rows, 1.5, { id = "extra" }) end)
			cases[name .. " hole"] = catalogue(name, function(rows) return set(rows, 4, { id = "extra" }) end)
			cases[name .. " word"] = catalogue(name, function(rows) return set(rows, 3, "extra") end)
			cases[name .. " entry meta"] = catalogue(name, function(rows) return meta(rows[1]) end)
			cases[name .. " no id"] = catalogue(name, function(rows) return set(rows[1], "id", nil) end)
			cases[name .. " from word"] = catalogue(name, function(rows) return set(rows[1], "from", "tab") end)
			cases[name .. " from meta"] = catalogue(name, function(rows) return meta(rows[1].from) end)
		end
		cases["halves missing"] = replaced("NON_CANONICAL_COMBOS", "none")
		cases["halves meta"] = catalogue("NON_CANONICAL_COMBOS", meta)
		cases["halves numbered"] = catalogue("NON_CANONICAL_COMBOS", function(rows) return set(rows, 1, true) end)
		cases["halves word"] = catalogue("NON_CANONICAL_COMBOS", function(rows) return set(rows, "left_pair", "yes") end)
		Fixture.assert_each_refuses(cases)
	end)

	helpers.it("for malformed actions", function()
		local function action(change)
			return catalogue("AVAILABLE_ACTIONS", change)
		end
		Fixture.assert_each_refuses({
			missing = replaced("AVAILABLE_ACTIONS", "actions"),
			list_meta = action(meta),
			named = action(function(rows) return set(rows, "extra", { id = "extra" }) end),
			zeroth = action(function(rows) return set(rows, 0, { id = "extra" }) end),
			half = action(function(rows) return set(rows, 1.5, { id = "extra" }) end),
			hole = action(function(rows) return set(rows, 6, { id = "extra" }) end),
			word = action(function(rows) return set(rows, 5, "extra") end),
			entry_meta = action(function(rows) return meta(rows[1]) end),
			no_id = action(function(rows) return set(rows[1], "id", 7) end),
			twice = action(function(rows) return set(rows, 5, { id = "copy" }) end),
			events_word = action(function(rows) return set(rows[1], "karabiner_to", "c") end),
			events_meta = action(function(rows) return meta(rows[2].karabiner_to) end),
			event_word = action(function(rows) return set(rows[2].karabiner_to, 1, "c") end),
			event_meta = action(function(rows) return meta(rows[2].karabiner_to[1]) end),
			variable_word = action(function(rows) return set(rows[2].karabiner_to[2], "set_variable", "other") end),
			variable_meta = action(function(rows) return meta(rows[2].karabiner_to[2].set_variable) end),
		})
	end)
end)

helpers.describe("no navigation inventory is given either", function()
	helpers.it("for a settings file that is not the one in force", function()
		local function loaded(answer)
			return function(desk)
				return set(desk, "loaded", function(path) return answer(desk, path) end)
			end
		end
		local function source(path, status, content)
			return { path = path, status = status, content = content }
		end
		Fixture.assert_each_refuses({
			place = function(desk) return set(desk, "path", 7) end,
			raised = loaded(function() error("unreadable") end),
			other_settings = loaded(function(desk, path)
				local other = Fixture.clone(desk.state)
				other.tap_hold_config.left_shift.hold = "none"
				return other, "ok", source(path, "ok", desk.source.content)
			end),
			unreadable = loaded(function(desk, path) return desk.state, "error", source(path, "error", desk.source.content) end),
			no_receipt = loaded(function(desk) return desk.state, "ok" end),
			other_place = loaded(function(desk) return desk.state, "ok", source("/other", "ok", desk.source.content) end),
			other_status = loaded(function(desk, path) return desk.state, "ok", source(path, "absent", desk.source.content) end),
			no_content = function(desk) return set(desk, "source", { status = "ok" }) end,
			other_content = loaded(function(desk, path) return desk.state, "ok", source(path, "ok", "other bytes") end),
			gone_since = loaded(function(desk, path) return desk.state, "absent", source(path, "absent", desk.source.content) end),
		})
	end)

	helpers.it("for a layer that was not observed whole", function()
		local function observed(answer)
			return function(desk) return set(desk, "observation", answer) end
		end
		local function yes() return true end
		Fixture.assert_each_refuses({
			raised = observed(function() error("no layer") end),
			nothing = observed(function() return nil end),
			no_codes = observed(function() return { current = yes, sealed = yes } end),
			no_current = observed(function() return { codes = {}, sealed = yes } end),
			no_sealed = observed(function() return { codes = {}, current = yes } end),
			stale = function(desk) return set(desk.nav, "current", false) end,
			truthy_current = function(desk) return set(desk.nav, "current", 1) end,
			unsealed = function(desk) return set(desk.nav, "sealed", false) end,
			truthy_sealed = function(desk) return set(desk.nav, "sealed", 1) end,
		})
	end)

	helpers.it("for another layer, another start or a bridge without settings", function()
		Fixture.assert_each_refuses({
			layer = function(desk) return set(desk, "layer", { "layer" }) end,
			epoch = function(desk) return set(desk, "epoch", desk.epoch + 1) end,
			module = function(desk) return set(desk.ports, "capture", function() end) end,
		})
		Fixture.with_inventory(function(desk)
			desk.replace_state(nil)
			helpers.assert_nil(desk.prepare())
			desk.replace_state(desk.state)
			helpers.assert_type(desk.capture(), "table")
		end)
	end)
end)
