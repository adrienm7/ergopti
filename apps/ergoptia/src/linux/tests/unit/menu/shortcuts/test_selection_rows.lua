--- tests/unit/menu/shortcuts/test_selection_rows.lua

--- ==============================================================================
--- MODULE: Selection Rows Of The Shortcuts Submenu — Unit Tests (Linux)
--- DESCRIPTION:
--- CapsWord, the case changes, word and line selection, plain paste and the
--- « wrap while typing » switch: each runs its method, says so to the user, and
--- is grayed while the configuration is busy or the method is missing.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.menu.shortcuts.shortcuts_menu_world")
local T, H = World.T, World.H


local CAPS, WRAP = T("sg_actions.caps_word"), T("shortcuts.label_wrap_text")

-- Row, the manager's method behind it, and its command.
local OPERATIONS = {
	{ T("menu.shortcuts.to_uppercase"), "transform_uppercase" },
	{ T("menu.shortcuts.to_lowercase"), "transform_lowercase" },
	{ T("menu.shortcuts.to_titlecase"), "transform_titlecase" },
	{ T("menu.shortcuts.select_word"), "select_word" },
	{ T("sg_actions.select_line"), "select_line" },
	{ T("sg_actions.paste_plain"), "paste_plain" },
}

--- The provider row of a title: what still runs when a stale menu is clicked.
local function provider_action(w, title)
	for _, row in ipairs(w.providers.shortcuts_menu.selection_operations()) do
		if row.label == title then return row.action end
	end
	return nil
end

helpers.describe("selection rows (Linux)", function()
	helpers.it("runs the operation each row names", function()
		World.open(nil, function(w)
			w.took()
			for _, operation in ipairs(OPERATIONS) do
				helpers.assert_eq(w.click(operation[1]), true, operation[2])
				helpers.assert_eq(w.took(), operation[2])
			end
		end)
	end)

	helpers.it("reports an operation that did not run", function()
		World.open(nil, function(w)
			for _, operation in ipairs(OPERATIONS) do
				w.sc[operation[2]] = function() return nil end
				helpers.assert_eq(w.click(operation[1]), false, operation[2])
			end
		end)
	end)

	helpers.it("grays an operation whose method is missing, and only that one", function()
		for _, absent in ipairs(OPERATIONS) do
			World.open({ setup = function(w) w.sc[absent[2]] = nil end }, function(w)
				for _, operation in ipairs(OPERATIONS) do
					helpers.assert_eq(w.find(operation[1]).disabled, operation == absent or nil,
						operation[2] .. " without " .. absent[2])
				end
			end)
		end
	end)

	helpers.it("grays every operation and CapsWord while the configuration is not admitted", function()
		local states = {
			function(w) w.manager.admitted = false end,
			function(w) w.sc.configuration_admitted = function() return "busy" end end,
			function(w) w.sc.configuration_admitted = nil end,
		}
		for index, state in ipairs(states) do
			World.open({ setup = state }, function(w)
				w.took()
				for _, operation in ipairs(OPERATIONS) do
					helpers.assert_eq(w.find(operation[1]).disabled, true, operation[2] .. " in state " .. index)
					helpers.assert_eq(provider_action(w, operation[1])(), false)
				end
				helpers.assert_eq(w.find(CAPS).disabled, true)
				helpers.assert_eq(provider_action(w, CAPS)(), false)
				for _, key in ipairs({ "selection_case_commands", "selection_helper_commands", "selection_caps_word_control" }) do
					for command, run in pairs(w.commands[key]) do
						helpers.assert_eq(run(), false, command .. " refuses by itself, whatever drew its row")
					end
				end
				helpers.assert_eq(w.took(), "", "a refused click runs nothing")
			end)
		end
	end)
end)

helpers.describe("CapsWord row (Linux)", function()
	helpers.it("ticks CapsWord from its state, switches it and redraws", function()
		World.open(nil, function(w)
			helpers.assert_eq(w.find(CAPS).checked, false)
			helpers.assert_eq(w.click(CAPS), true)
			helpers.assert_eq({ w.manager.caps, w.redraws }, { true, 1 })
			helpers.assert_eq(w.notices, { CAPS .. "=true" })
			helpers.assert_contains(w.logged("info"), "CapsWord toggled: true")
			w.build()
			helpers.assert_eq(w.find(CAPS).checked, true)
			w.ctx.on_menu_changed = nil
			helpers.assert_eq(w.click(CAPS), true, "without a menu to redraw")
			helpers.assert_eq(w.notices[2], CAPS .. "=false")
		end)
	end)

	helpers.it("announces nothing when CapsWord did not switch", function()
		World.open(nil, function(w)
			w.sc.toggle_caps_word = function() return false end
			helpers.assert_eq(w.click(CAPS), false)
			helpers.assert_eq({ #w.notices, w.redraws }, { 0, 0 })
		end)
	end)

	helpers.it("grays CapsWord when its switch or its state cannot be read", function()
		local states = {
			function(w) w.sc.toggle_caps_word = nil end,
			function(w) w.sc.is_caps_word_active = nil end,
			function(w) w.sc.is_caps_word_active = function() return nil end end,
			function(w) w.sc.is_caps_word_active = function() return "on" end end,
		}
		for index, state in ipairs(states) do
			World.open({ setup = state }, function(w)
				helpers.assert_eq({ w.find(CAPS).disabled, w.find(CAPS).checked }, { true, false }, "state " .. index)
			end)
		end
	end)

	helpers.it("names what is wrong when the manifest declares an operation the driver does not own", function()
		for key, message in pairs({ selection_case_commands = "Selection case command has no native owner",
			selection_helper_commands = "Selection helper command has no native owner" }) do
			World.open(nil, function(w)
				local manifest = w.modules["menu.engine.manifest_menu"]
				local declared = manifest.get_array
				manifest.get_array = function(name) return name == key and { { id = "unknown" } } or declared(name) end
				helpers.assert_contains(helpers.assert_throws(w.build), message)
			end)
		end
	end)

	helpers.it("keeps the other rows when one declaration is withdrawn", function()
		local none = function() return nil end
		for key, lost in pairs({ selection_caps_word_control = 1, selection_case_commands = 3,
			selection_helper_commands = 3 }) do
			World.open({ templates = { [key] = none } }, function(w)
				helpers.assert_eq(#w.providers.shortcuts_menu.selection_operations(), 9 - lost, key)
				helpers.assert_true(w.find(T("menu.shortcuts.chatgpt_url_item")) ~= nil)
			end)
		end
		for _, key in ipairs({ "selection_case_boundary", "selection_helper_boundary" }) do
			World.open({ templates = { [key] = none } }, function(w)
				helpers.assert_eq(type(w.row), "table", key)
				helpers.assert_eq(next(w.row), nil, "a missing separator withdraws the submenu: " .. key)
			end)
		end
	end)
end)

helpers.describe("wrap while typing switch (Linux)", function()
	helpers.it("is ticked from its state, switches it, says so and redraws", function()
		World.open(nil, function(w)
			helpers.assert_eq(w.find(WRAP).checked, true)
			helpers.assert_eq(w.click(WRAP), true)
			helpers.assert_eq({ w.manager.wrap, w.redraws }, { false, 1 })
			helpers.assert_eq(w.notices, { WRAP .. "=false" })
			w.build()
			helpers.assert_eq(w.find(WRAP).checked, false)
			w.ctx.on_menu_changed = nil
			helpers.assert_eq(w.click(WRAP), true, "without a menu to redraw")
			helpers.assert_eq(w.notices[2], WRAP .. "=true")
		end)
	end)

	helpers.it("announces nothing when the switch was not stored", function()
		World.open(nil, function(w)
			w.sc.set_wrap_on_type_enabled = function() return nil end
			helpers.assert_eq(w.click(WRAP), false)
			helpers.assert_eq({ #w.notices, w.redraws }, { 0, 0 })
		end)
	end)

	helpers.it("is grayed while it cannot be switched", function()
		local states = {
			function(w) w.manager.admitted = false end,
			function(w) w.sc.configuration_admitted = nil end,
			function(w) w.sc.set_wrap_on_type_enabled = nil end,
			function(w) w.manager.wrap = "unknown" end,
		}
		for index, state in ipairs(states) do
			World.open({ setup = state }, function(w)
				helpers.assert_eq(w.find(WRAP).disabled, true, "state " .. index)
			end)
		end
	end)
end)

helpers.describe("wrap while typing, late (Linux)", function()
	helpers.it("refuses a click that arrives after its state changed", function()
		local states = {
			function(w) w.manager.enabled = false end,
			function(w) w.sc.is_enabled = nil end,
			function(w) w.manager.admitted = false end,
			function(w) w.sc.configuration_admitted = nil end,
			function(w) w.sc.set_wrap_on_type_enabled = nil end,
			function(w) w.sc.is_wrap_on_type_enabled = nil end,
			function(w) w.manager.wrap = nil end,
			-- The configuration becomes busy while the state is read.
			function(w)
				w.sc.is_wrap_on_type_enabled = function() w.manager.admitted = false; return true end
			end,
		}
		for index, state in ipairs(states) do
			World.open(nil, function(w)
				local click = w.contexts.shortcuts_menu.feature_rows["shortcuts.wrap_text_if_selected"]().action
				local set = 0
				w.sc.set_wrap_on_type_enabled = function() set = set + 1; return true end
				state(w)
				helpers.assert_eq(click(), false, "state " .. index)
				helpers.assert_eq(w.commands.shortcut_wrap_live_control.shortcut_wrap_on_type(), false,
					"the command refuses by itself in state " .. index)
				helpers.assert_eq({ set, #w.notices, w.redraws }, { 0, 0, 0 }, "state " .. index)
			end)
		end
	end)

	helpers.it("is absent when the manager has no such state or the row is not one row", function()
		World.open({ setup = function(w) w.sc.is_wrap_on_type_enabled = nil end }, function(w)
			helpers.assert_nil(w.find(WRAP))
			helpers.assert_eq(w.logged("error"), "")
		end)
		for _, rows in ipairs({ function() return nil end, function() return {} end,
			function() return { { label = WRAP }, { label = "Second" } } end }) do
			World.open({ templates = { shortcut_wrap_live_control = rows } }, function(w)
				helpers.assert_nil(w.find(WRAP))
			end)
		end
	end)
end)
