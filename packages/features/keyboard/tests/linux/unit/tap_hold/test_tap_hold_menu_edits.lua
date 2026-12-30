--- tests/unit/keyboard/tap_hold/test_tap_hold_menu_edits.lua

--- ==============================================================================
--- MODULE: Linux Tap-Holds Submenu, what a key's rows change
--- DESCRIPTION:
--- The tap and hold pickers, the native row and the delay rows of one key: what
--- they offer, what they write, that a commit refreshes the menu once, and
--- that a missing port or a retired edit changes nothing.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.keyboard.tap_hold_menu_fixture")
local T = Fixture.text

local NATIVE, TAP, HOLD, DELAY, USE_GLOBAL = 1, 3, 4, 6, 7

--- Runs body(world, rows) over the submenu of the Tab key.
local function on_tab(spec, body)
	Fixture.with_menu(spec, function(world)
		body(world, Fixture.key_row(world, "tab").menu)
	end)
end

--- The name, key and value of each write.
local function written(world)
	local out = {}
	for _, call in ipairs(world.writer.calls) do out[#out + 1] = { call[1], call[2], call[3] } end
	return out
end

--- How many failed saves were told to the person.
local function save_failures(world)
	local count = 0
	for _, shown in ipairs(world.dialogs.errors) do
		if shown.message == T("dialog.bulk_toggle.save_failed") then
			helpers.assert_eq(shown.title, T("common.error_title"))
			count = count + 1
		end
	end
	return count
end

local function logged(world, level)
	for _, line in ipairs(world.lines) do
		if line.level == level and line.tag == "tap_hold.ui.menu_tap_holds" then return line.text end
	end
	return nil
end

helpers.describe("tap_hold (linux): a key's tap picker", function()
	helpers.it("offers every action by its name, sorted, with the key's own as current", function()
		on_tab({ actions = { "paste", "copy" }, keys = { tab = { tap_action = "paste" } } }, function(world, rows)
			rows[TAP].fn()
			local spec = world.picker.opens[1].spec
			local items = {}
			for _, item in ipairs(spec.items) do items[#items + 1] = { item.type, item.id, item.label } end
			local expected = { { "action", "copy", T("sg_actions.copy") }, { "action", "paste", T("sg_actions.paste") } }
			table.sort(expected, function(left, right) return left[3] < right[3] end)
			helpers.assert_eq(items, expected)
			local name = require("platform.input.keycodes.key_names").label("tab", "linux",
				require("core.i18n.engine.i18n").get)
			helpers.assert_eq({ spec.presentation_id, spec.presentation_suffix, spec.current, spec.allow_native,
				spec.native_label }, { "tap_hold_action", name, "paste", true, T("tap_hold.tap.none") })
		end)
	end)

	helpers.it("writes the pick, an empty tap for the native one, and refreshes once each", function()
		on_tab({}, function(world, rows)
			rows[TAP].fn()
			helpers.assert_eq(world.picker.opens[1].spec.current, "__native__")
			helpers.assert_eq(world.picker.opens[1].pick("copy"), true)
			helpers.assert_eq(world.picker.opens[1].pick("__native__"), true)
			helpers.assert_eq(written(world), { { "set_tap", "tab", "copy" }, { "set_tap", "tab", "" } })
			helpers.assert_eq(type(world.writer.calls[1][4]), "function", "the writer gets the guard")
			helpers.assert_eq(world.refreshes, 2)
			helpers.assert_eq(save_failures(world), 0)
		end)
	end)

	helpers.it("tells a refused or failed save and keeps the picker open", function()
		for _, failing in ipairs({ { result = false }, { raises = true } }) do
			on_tab({}, function(world, rows)
				world.writer.result, world.writer.raises = failing.result, failing.raises
				rows[TAP].fn()
				helpers.assert_eq(world.picker.opens[1].pick("copy"), false)
				helpers.assert_eq({ save_failures(world), world.refreshes }, { 1, 1 })
			end)
		end
	end)
end)

helpers.describe("tap_hold (linux): a tap picker that may not write", function()
	helpers.it("writes nothing once the menu it belongs to is stale", function()
		local stale = {
			["the engine moved"] = function(world) world.manager.live = false end,
			["another manager took over"] = function(world) world.ctx.tap_holds = {} end,
			["another capture port"] = function(world)
				world.manager.capture_configuration_edit = function() return function() return true end end
			end,
			["another writer"] = function() package.loaded["tap_hold.engine.writer"] = {} end,
			["another setter"] = function(world) world.writer.set_tap = function() return true end end,
		}
		for name, retire in pairs(stale) do
			on_tab({}, function(world, rows)
				rows[TAP].fn()
				retire(world)
				helpers.assert_eq(world.picker.opens[1].pick("copy"), false, name)
				helpers.assert_eq({ #world.writer.calls, world.refreshes }, { 0, 1 }, name)
			end)
		end
	end)

	helpers.it("opens no picker without a capture port, a setter or a live scope", function()
		local missing = {
			["no capture port"] = function(world) world.manager.capture_configuration_edit = nil end,
			["a capture that fails"] = function(world)
				world.manager.capture_configuration_edit = function() error("paused") end
			end,
			["no scope"] = function(world) world.manager.capture_configuration_edit = function() return nil end end,
			["a dead scope"] = function(world) world.manager.live = false end,
			["a scope that fails"] = function(world)
				world.manager.capture_configuration_edit = function() return function() error("gone") end end
			end,
			["no setter"] = function(world) world.writer.set_tap = nil end,
		}
		for name, break_it in pairs(missing) do
			Fixture.with_menu({}, function(world)
				break_it(world)
				-- The ports are read when the row is clicked, over the manager the menu was built on.
				local rows = Fixture.key_row(world, "tab").menu
				rows[TAP].fn()
				helpers.assert_eq({ #world.picker.opens, #world.writer.calls, world.refreshes }, { 0, 0, 1 }, name)
				helpers.assert_eq(save_failures(world), 1, name)
			end)
		end
	end)

	helpers.it("opens nothing when the edit is retired while the list is built", function()
		local world_ref
		local gestures = { get_action_label = function() world_ref.manager.live = false return "label" end }
		on_tab({ actions = { "custom" }, ctx = { gestures = gestures } }, function(world, rows)
			world_ref = world
			rows[TAP].fn()
			helpers.assert_eq({ #world.picker.opens, world.refreshes }, { 0, 1 })
		end)
	end)

	helpers.it("logs an unavailable picker", function()
		on_tab({}, function(world, rows)
			world.picker.open = nil
			rows[TAP].fn()
			helpers.assert_true((logged(world, "error") or ""):find("tab", 1, true) ~= nil)
			helpers.assert_eq(world.refreshes, 0)
		end)
	end)
end)

helpers.describe("tap_hold (linux): a key's hold picker", function()
	helpers.it("lists the holds with the key's own as current and writes the pick", function()
		on_tab({ keys = { tab = { hold_modifier = "ctrl" } } }, function(world, rows)
			helpers.assert_eq(rows[HOLD].fn(), true)
			local open = world.picker.opens[1]
			helpers.assert_eq({ open.spec.presentation_id, open.spec.current }, { "tap_hold_hold_action", "ctrl" })
			helpers.assert_true(#open.spec.items > 2)
			helpers.assert_eq(open.pick("nav"), true)
			helpers.assert_eq(open.pick("none"), true)
			helpers.assert_eq(written(world), { { "set_hold", "tab", "layer" }, { "set_hold", "tab", "none" } })
			helpers.assert_eq(world.writer.calls[1][4], "nav")
			helpers.assert_eq(world.refreshes, 2)
		end)
		on_tab({}, function(world, rows)
			rows[HOLD].fn()
			helpers.assert_eq(world.picker.opens[1].spec.current, "none")
		end)
	end)

	helpers.it("refuses a hold it does not offer, writing nothing", function()
		on_tab({}, function(world, rows)
			rows[HOLD].fn()
			helpers.assert_eq(world.picker.opens[1].pick("copy"), false)
			helpers.assert_eq(world.picker.opens[1].pick(nil), false)
			helpers.assert_eq({ #world.writer.calls, world.refreshes }, { 0, 0 })
			helpers.assert_true((logged(world, "error") or ""):find("copy", 1, true) ~= nil)
		end)
	end)

	helpers.it("tells a refused or failed save", function()
		for _, failing in ipairs({ { result = false }, { raises = true } }) do
			on_tab({}, function(world, rows)
				world.writer.result, world.writer.raises = failing.result, failing.raises
				rows[HOLD].fn()
				helpers.assert_eq(world.picker.opens[1].pick("nav"), false)
				helpers.assert_eq({ save_failures(world), world.refreshes }, { 1, 1 })
			end)
		end
	end)

	helpers.it("answers that no picker opened, and logs why", function()
		on_tab({}, function(world, rows)
			world.picker.opened = false
			helpers.assert_eq(rows[HOLD].fn(), false)
			helpers.assert_true((logged(world, "error") or ""):find("tab", 1, true) ~= nil)
		end)
		on_tab({}, function(world, rows)
			world.picker.open = nil
			helpers.assert_eq(rows[HOLD].fn(), false)
			helpers.assert_true((logged(world, "error") or ""):find("tab", 1, true) ~= nil)
		end)
	end)

	helpers.it("lets another window open the tap and hold pickers", function()
		on_tab({}, function(world)
			local Editors = require("keyboard.engine.setting_editors")
			helpers.assert_eq(Editors.open({ family = "tap_hold", key = "tab", slot = "tap" }), true)
			helpers.assert_eq(Editors.open({ family = "tap_hold", key = "tab", slot = "hold" }), true)
			helpers.assert_eq({ world.picker.opens[1].spec.presentation_id, world.picker.opens[2].spec.presentation_id },
				{ "tap_hold_action", "tap_hold_hold_action" })
		end)
	end)
end)

helpers.describe("tap_hold (linux): a key's native and delay rows", function()
	helpers.it("gives the key back to the system", function()
		on_tab({ keys = { tab = { tap_action = "copy" } } }, function(world, rows)
			rows[NATIVE].fn()
			helpers.assert_eq(written(world), { { "set_native", "tab" } })
			helpers.assert_eq({ world.refreshes, save_failures(world) }, { 1, 0 })
		end)
		on_tab({ keys = { tab = { tap_action = "copy" } } }, function(world, rows)
			world.writer.result = false
			rows[NATIVE].fn()
			helpers.assert_eq({ world.refreshes, save_failures(world) }, { 1, 1 })
		end)
	end)

	helpers.it("writes the delay typed for the key", function()
		on_tab({}, function(world, rows)
			helpers.assert_eq(rows[DELAY].fn(), true)
			helpers.assert_eq(world.dialogs.prompts[1].answer("320"), true)
			helpers.assert_eq(written(world), { { "set_threshold", "tab", 0.32 } })
			helpers.assert_eq(world.refreshes, 1)
		end)
	end)

	helpers.it("removes the key's own delay", function()
		on_tab({ own_delay = { tab = true }, keys = { tab = { tap_action = "copy" } } }, function(world, rows)
			helpers.assert_eq(rows[USE_GLOBAL].fn(), true)
			helpers.assert_eq(written(world), { { "set_threshold", "tab" } })
			helpers.assert_eq(type(world.writer.calls[1][4]), "function")
			helpers.assert_eq({ world.refreshes, save_failures(world) }, { 1, 0 })
		end)
		for _, failing in ipairs({ { result = false }, { raises = true }, { retired = true } }) do
			on_tab({ own_delay = { tab = true }, keys = { tab = { tap_action = "copy" } } }, function(world, rows)
				world.writer.result, world.writer.raises = failing.result, failing.raises
				if failing.retired then world.manager.live = false end
				helpers.assert_eq(rows[USE_GLOBAL].fn(), false)
				helpers.assert_eq({ world.refreshes, save_failures(world) }, { 1, 1 })
				helpers.assert_eq(#world.writer.calls, failing.retired and 0 or 1)
			end)
		end
	end)
end)
