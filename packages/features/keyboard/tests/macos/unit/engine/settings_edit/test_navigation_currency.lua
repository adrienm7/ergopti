--- tests/unit/keyboard/engine/settings_edit/test_navigation_currency.lua

--- ==============================================================================
--- MODULE: How Long A Navigation Inventory Stands
--- DESCRIPTION:
--- An inventory speaks for the rules that were deployed. It stops standing as
--- soon as one fact they were compiled from changes, even for the time of one
--- read, and a new one never comes from reading the changed facts again.
--- ==============================================================================

local helpers = require("tests.helpers")
package.loaded["tests.support.keyboard.navigation_inventory_fixture"] = nil
local Fixture = require("tests.support.keyboard.navigation_inventory_fixture")
local set, meta = Fixture.set, Fixture.meta

local PORTS = { "path", "config", "read", "observe", "current", "sealed" }

--- Runs an operation whose n-th port call finds a change that the next call no
--- longer finds.
--- @param desk table
--- @param operation function
--- @param at integer Port call making the change; 0 for none.
--- @param change function|nil Makes it and returns its inverse.
--- @return any result
--- @return table calls Port names, in order.
local function with_glimpse(desk, operation, at, change)
	local calls, put_back = {}, nil
	for _, name in ipairs(PORTS) do
		desk.hooks[name] = function()
			calls[#calls + 1] = name
			if put_back then put_back(); put_back = nil
			elseif #calls == at then put_back = change(desk) end
		end
	end
	local result = operation()
	desk.hooks = {}
	if put_back then put_back() end
	return result, calls
end

--- Puts an equal copy of the live settings in force.
local function other_settings_table(desk)
	local before = desk.state
	desk.replace_state(Fixture.clone(before))
	return function() desk.replace_state(before) end
end





helpers.describe("a navigation inventory stops standing", function()
	helpers.it("while a setting differs from the compiled one", function()
		local cases = { table = other_settings_table }
		for field, value in pairs({ enabled = false, tap_holds_enabled = false, key_combinations_enabled = false,
			mod_combos_enabled = false, combo_symmetric = true, nav_layer = {}, tap_hold_config = {}, mod_combos_config = {} }) do
			cases[field] = function(desk) return set(desk.state, field, value) end
		end
		for field, value in pairs({ tap = "layer", hold = "copy", combo = "copy", timeout_ms = 201 }) do
			cases["key " .. field] = function(desk) return set(desk.state.tap_hold_config.left_shift, field, value) end
		end
		for _, field in ipairs({ "tap", "hold", "combo" }) do
			cases["pair " .. field] = function(desk) return set(desk.state.mod_combos_config.left_pair, field, "leave") end
		end
		cases.stopped = function(desk) return desk.force("_running", false) end
		cases.stopping = function(desk) return desk.force("_shutdown_requested", true) end
		cases.switching = function(desk) return desk.force("_enabled_transition", {}) end
		cases.preparing_switch = function(desk) return desk.force("_enabled_preflight", {}) end
		cases.editing = function(desk) return desk.force("_bulk_settings_transaction", {}) end
		Fixture.assert_each_retires(cases)
	end)

	helpers.it("while its files differ or the layer no longer agrees", function()
		Fixture.assert_each_retires({
			place = function(desk) return set(desk, "path", "/elsewhere/tap_hold.toml") end,
			content = function(desk) return set(desk.source, "content", "# edited\n") end,
			status = function(desk) return set(desk.source, "status", "absent") end,
			layer = function(desk) return set(desk.nav, "current", false) end,
			layer_truthy = function(desk) return set(desk.nav, "current", 1) end,
			sealed = function(desk) return set(desk.nav, "sealed", false) end,
			sealed_truthy = function(desk) return set(desk.nav, "sealed", 1) end,
			record = function(desk) return set(desk.ports, "record", {}) end,
		})
	end)

	helpers.it("while a key, a combination or an action differs", function()
		local cases = {}
		for _, name in ipairs({ "TAP_HOLD_KEYS", "MOD_COMBOS" }) do
			local function change(label, make)
				cases[name .. " " .. label] = function(desk) return make(desk.remap[name], desk.remap) end
			end
			change("replaced", function(rows, remap) return set(remap, name, { table.unpack(rows) }) end)
			change("meta", function(rows) return meta(rows) end)
			change("added", function(rows) return set(rows, 3, { id = "extra" }) end)
			change("removed", function(rows) return set(rows, 2, nil) end)
			change("entry replaced", function(rows) return set(rows, 1, Fixture.clone(rows[1])) end)
			change("entry meta", function(rows) return meta(rows[1]) end)
			change("renamed", function(rows) return set(rows[1], "id", "renamed") end)
			change("from replaced", function(rows) return set(rows[1], "from", Fixture.clone(rows[1].from)) end)
			change("from meta", function(rows) return meta(rows[1].from) end)
			change("from key", function(rows) return set(rows[1].from, "key_code", "f1") end)
			change("hidden", function(rows) return set(rows[1], "menu_hidden", true) end)
		end
		local function change(name, label, make)
			cases[name .. " " .. label] = function(desk) return make(desk.remap[name], desk.remap) end
		end
		change("NON_CANONICAL_COMBOS", "replaced", function(rows, remap) return set(remap, "NON_CANONICAL_COMBOS", Fixture.clone(rows)) end)
		change("NON_CANONICAL_COMBOS", "meta", meta)
		change("NON_CANONICAL_COMBOS", "changed", function(rows) return set(rows, "left_pair", true) end)
		change("NON_CANONICAL_COMBOS", "added", function(rows) return set(rows, "extra", false) end)
		change("NON_CANONICAL_COMBOS", "removed", function(rows) return set(rows, "left_pair", nil) end)
		change("AVAILABLE_ACTIONS", "replaced", function(rows, remap) return set(remap, "AVAILABLE_ACTIONS", { table.unpack(rows) }) end)
		change("AVAILABLE_ACTIONS", "malformed", function(rows) return set(rows, 1, "none") end)
		change("AVAILABLE_ACTIONS", "added", function(rows) return set(rows, 5, { id = "extra" }) end)
		change("AVAILABLE_ACTIONS", "removed", function(rows) return set(rows, 4, nil) end)
		change("AVAILABLE_ACTIONS", "renamed", function(rows) return set(rows[4], "id", "renamed") end)
		change("AVAILABLE_ACTIONS", "leaves the layer", function(rows)
			return set(rows[3].karabiner_to[1].set_variable, "value", 0)
		end)
		change("AVAILABLE_ACTIONS", "enters another", function(rows)
			return set(rows[3].karabiner_to[1].set_variable, "name", "other")
		end)
		Fixture.assert_each_retires(cases)
	end)
end)

helpers.describe("a navigation inventory compiled by other modules stops standing", function()
	helpers.it("while a module it read through is not the one it was compiled with", function()
		local modules = {
			["keyboard.engine"] = function(desk) return desk.remap, { "capture_configured_navigation_inventory" } end,
			["keyboard.engine.runtime.config"] = function(desk) return desk.config, { "load_user_config", "save_user_config" } end,
			["core.fs.adapters.file_system"] = function(desk) return desk.files, { "read_with_status", "write_if_unchanged" } end,
			["keyboard.engine.layers.nav_layer"] = function(desk) return desk.nav_module, { "load", "capture_configured_inputs" } end,
		}
		local cases = {}
		for name, of in pairs(modules) do
			cases[name .. " replaced"] = function() return set(package.loaded, name, {}) end
			cases[name .. " meta"] = function(desk) return meta((of(desk))) end
			for index = 1, name == "keyboard.engine" and 1 or 2 do
				cases[name .. " function " .. index] = function(desk)
					local module, functions = of(desk)
					return set(module, functions[index], function() end)
				end
			end
		end
		Fixture.assert_each_retires(cases)
	end)
end)

helpers.describe("a change seen for the time of one read", function()
	helpers.it("refuses the compilation's inventory, whichever read saw it", function()
		Fixture.with_inventory(function(desk)
			local frame, calls = with_glimpse(desk, desk.prepare, 0)
			helpers.assert_type(frame, "table")
			helpers.assert_eq(calls[#calls], "sealed", "the layer has the last word")
			for at = 1, #calls - 1 do
				local label = calls[at] .. " " .. at
				helpers.assert_nil((with_glimpse(desk, desk.prepare, at, other_settings_table)), label)
				helpers.assert_nil(desk.ports.record, label)
			end
		end)
	end)

	helpers.it("retires a captured inventory for that question", function()
		Fixture.with_inventory(function(desk)
			local inventory = desk.capture()
			local current, calls = with_glimpse(desk, inventory.current, 0)
			helpers.assert_eq(current, true)
			for at = 1, #calls - 1 do
				local answer = with_glimpse(desk, inventory.current, at, other_settings_table)
				helpers.assert_eq(answer, false, calls[at] .. " " .. at)
			end
			helpers.assert_eq(inventory.current(), true)
		end)
	end)

	helpers.it("leaves the successor that a read brought in", function()
		Fixture.with_inventory(function(desk)
			local successor = { "successor" }
			local function succeed()
				desk.ports.record = successor
				return function() end
			end
			desk.hooks.sealed = succeed
			helpers.assert_nil(desk.prepare())
			helpers.assert_eq(desk.ports.record, successor)
			desk.hooks = {}

			local inventory = desk.capture()
			desk.hooks.sealed = succeed
			helpers.assert_eq(inventory.current(), false)
			desk.hooks = {}

			for _, accepted in ipairs({ true, false }) do
				local frame = desk.prepare()
				desk.hooks.sealed = succeed
				desk.ports.settle(frame, accepted)
				desk.hooks = {}
				helpers.assert_eq(desk.ports.record, successor)
				helpers.assert_nil(frame.eligible == true or nil, "a superseded compilation admits nothing")
			end
		end)
	end)
end)

helpers.describe("settling a compilation", function()
	helpers.it("admits its inventory only on a literal success that still stands", function()
		Fixture.with_inventory(function(desk)
			helpers.assert_type(desk.prepare(), "table")
			helpers.assert_nil(desk.remap.capture_configured_navigation_inventory(), "not settled yet")
			for name, accepted in pairs({ refused = false, truthy = "yes" }) do
				desk.ports.settle(desk.prepare(), accepted)
				helpers.assert_nil(desk.ports.record, name)
				helpers.assert_nil(desk.remap.capture_configured_navigation_inventory(), name)
			end
			local frame = desk.prepare()
			desk.nav.current = false
			desk.ports.settle(frame, true)
			desk.nav.current = true
			helpers.assert_nil(desk.remap.capture_configured_navigation_inventory(), "it no longer stood")
			frame = desk.prepare()
			desk.hooks.read = function() error("the disk went away") end
			desk.ports.settle(frame, true)
			desk.hooks = {}
			helpers.assert_nil(desk.remap.capture_configured_navigation_inventory(), "it could not be read")
		end)
	end)

	helpers.it("leaves another compilation alone, and an invalidation ends it", function()
		Fixture.with_inventory(function(desk)
			local earlier = desk.prepare()
			local inventory = desk.capture()
			desk.ports.settle(earlier, false)
			desk.ports.settle(nil, false)
			helpers.assert_eq(inventory.current(), true)
			desk.ports.invalidate()
			helpers.assert_eq(inventory.current(), false)
			helpers.assert_nil(desk.remap.capture_configured_navigation_inventory())
			desk.ports.settle(nil, true)
			helpers.assert_nil(desk.ports.record)

			desk.capture()
			desk.nav.current = false
			helpers.assert_nil(desk.prepare())
			desk.nav.current = true
			helpers.assert_nil(desk.remap.capture_configured_navigation_inventory(), "a refused compilation ends the last one")
		end)
	end)
end)
