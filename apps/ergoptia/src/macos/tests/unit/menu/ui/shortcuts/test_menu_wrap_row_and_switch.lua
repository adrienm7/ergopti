--- tests/unit/menu/ui/shortcuts/test_menu_wrap_row_and_switch.lua

--- ==============================================================================
--- MODULE: Shortcuts Submenu — Wrap Row and Category Switch
--- DESCRIPTION:
--- The two rows of shortcuts/ui/menu/shortcuts.lua that start or stop native
--- owners: the wrap-the-selection toggle and the Shortcuts switch, running and
--- paused. A refused native step or preference save puts the previous posture
--- back, and a refused restoration is retried before anything else changes.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.support.shortcuts.menu_desk")
local ConfigKeys = require("settings._generated.keys")

local TOGGLE = ConfigKeys.COMMAND.SHORTCUTS_TOGGLE
local WRAP = ConfigKeys.LEAF.WRAP_TEXT_IF_SELECTED

local case, logged = Desk.case, Desk.logged

--- The wrap row, as the wrap-symbols provider hands it first.
local function wrap_row(world)
	Desk.build(world)
	return Desk.root(world).providers.wrap_symbols_menu()[1]
end

--- The category switch command of a fresh build.
local function switch(world)
	Desk.build(world)
	return Desk.root(world).ctx.commands[TOGGLE]
end

--- The names of the lifecycle calls, in order.
local function calls(world)
	local names = {}
	for _, call in ipairs(world.calls) do names[#names + 1] = call[1] .. " " .. tostring(call[2]) end
	return names
end

helpers.describe("the Shortcuts submenu's owner", function()
	case("publishes its defaults from the engine", function(world)
		helpers.assert_eq(world.menu.DEFAULT_STATE, { chatgpt_url = "https://default.test", shortcuts = true,
			wrap_symbol_states = {}, custom_wrap_symbols = {} })
		helpers.assert_eq(world.menu.scope_idle(), true)
	end)

	case("draws nothing without the module or its parent row", function(world)
		world.ctx.shortcuts = nil
		helpers.assert_nil(Desk.build(world))
		world.ctx.shortcuts, world.no_parent = world.shortcuts, true
		helpers.assert_nil(Desk.build(world))
		helpers.assert_nil(world.built.shortcuts_menu)
	end)

	case("ticks the parent from the stored preference and keeps it reachable", function(world)
		local item = Desk.build(world)
		helpers.assert_eq(item.checked, true)
		helpers.assert_nil(item.disabled)
		helpers.assert_true(world.decorated == item)
		world.state.shortcuts = false
		helpers.assert_nil(Desk.build(world).checked)
		helpers.assert_eq(Desk.root(world).category, "Shortcuts")
	end)

	case("draws the wrap row from the listed shortcut, by its behavior alone", function(world)
		local row = wrap_row(world)
		helpers.assert_eq(row.label, "Wrap ★")
		helpers.assert_eq(row.checked, true)
		helpers.assert_nil(row.disabled)
		helpers.assert_eq(type(row.action), "function")
	end)

	case("keeps the wrap row's own shortcut when others are listed after it", function(world)
		world.listed[#world.listed + 1] = { id = "ctrl_z", label = "Later", enabled = false }
		helpers.assert_eq(wrap_row(world).label, "Wrap ★")
	end)

	case("names the wrap row after the selection when its description is empty", function(world)
		world.listed = { { id = WRAP, enabled = false } }
		local row = wrap_row(world)
		helpers.assert_eq(row.label, "T:menu.shortcuts.selection_symbol")
		helpers.assert_nil(row.checked)
	end)

	case("draws no wrap row when the list cannot be read", function(world)
		for _, listing in ipairs({ function() error("unreadable") end, function() return "none" end,
			function() end, false }) do
			world.shortcuts.list_shortcuts = listing or nil
			local first = wrap_row(world)
			helpers.assert_eq(first.label, "T:menu.shortcuts.wrap_symbols (3)")
		end
	end)

	case("grays the wrap row, with no action, while Shortcuts is off", function(world)
		world.state.shortcuts = false
		local row = wrap_row(world)
		helpers.assert_eq(row.disabled, true)
		helpers.assert_nil(row.action)
	end)
end)

helpers.describe("the Shortcuts submenu's owner (2)", function()
	case("turns the wrap toggle off then on from the preference, saving each time", function(world)
		local row = wrap_row(world)
		helpers.assert_eq(row.action(), true)
		helpers.assert_eq(world.enabled[WRAP], false)
		helpers.assert_eq(row.action(), true)
		helpers.assert_eq(world.enabled[WRAP], true)
		helpers.assert_eq(world.saves, 2)
		helpers.assert_eq(world.updates, 2)
		helpers.assert_eq(world.notified, { { "T:menu.shortcuts.selection_symbol", false },
			{ "T:menu.shortcuts.selection_symbol", true } })
	end)
end)

helpers.describe("the Shortcuts submenu's owner (2)", function()
	case("takes the drawn posture when the owner keeps no preference reader", function(world)
		world.shortcuts.is_enabled = nil
		helpers.assert_eq(wrap_row(world).action(), true)
		helpers.assert_eq(calls(world), { "disable " .. WRAP })
		world.listed = { { id = WRAP, label = "Wrap", enabled = "yes" } }
		helpers.assert_eq(wrap_row(world).action(), false)
		helpers.assert_eq(#world.calls, 1, "an unknown posture changes nothing")
	end)

	for name, reader in pairs({
		["raises"] = function() error("broken reader") end,
		["answers no boolean"] = function() return "on" end,
	}) do
		case("changes nothing when the posture reader " .. name, function(world)
			world.shortcuts.is_enabled = reader
			helpers.assert_eq(wrap_row(world).action(), false)
			helpers.assert_eq(#world.calls, 0)
			helpers.assert_true(logged(world, "error", "posture could not be read"))
		end)
	end

	case("restores the toggle when its lifecycle refuses or is missing", function(world)
		world.refuse.disable = 1
		local row = wrap_row(world)
		helpers.assert_eq(row.action(), false)
		helpers.assert_eq(calls(world), { "disable " .. WRAP, "enable " .. WRAP })
		helpers.assert_true(logged(world, "error", "'" .. WRAP .. "' toggle did not commit"))
		helpers.assert_eq(world.saves, 0)
		world.shortcuts.disable = nil
		helpers.assert_eq(row.action(), false)
		helpers.assert_true(logged(world, "error", "toggle refused because its lifecycle is unavailable"))
		helpers.assert_eq(world.menu.scope_idle(), true)
	end)

	for _, answer in ipairs({ false, "raise", "yes" }) do
		case("restores the toggle when the save answers " .. tostring(answer), function(world)
			world.save_answer = answer
			helpers.assert_eq(wrap_row(world).action(), false)
			helpers.assert_eq(world.enabled[WRAP], true)
			helpers.assert_eq(#world.notified, 0)
			helpers.assert_true(logged(world, "error", "preference publication did not commit"))
		end)
	end

	case("keeps a failed restoration and pays it before the next change", function(world)
		local row = wrap_row(world)
		world.refuse.disable, world.refuse.enable = 1, 2
		helpers.assert_eq(row.action(), false)
		helpers.assert_eq(world.menu.scope_idle(), false)
		helpers.assert_true(logged(world, "error", "'" .. WRAP .. "' rollback did not commit"))
		helpers.assert_eq(row.action(), false, "the restoration is refused again")
		helpers.assert_true(logged(world, "error", "'" .. WRAP .. "' rollback retry did not commit"))
		helpers.assert_eq(world.saves, 0)
		helpers.assert_eq(world.menu.scope_idle(), false)
		helpers.assert_eq(row.action(), true)
		helpers.assert_eq(world.menu.scope_idle(), true)
		helpers.assert_eq(world.enabled[WRAP], false)
	end)
end)

helpers.describe("the Shortcuts switch", function()
	case("pauses then resumes the bindings and saves the choice", function(world)
		helpers.assert_eq(switch(world)(), true)
		helpers.assert_eq(world.state.shortcuts, false)
		helpers.assert_eq(switch(world)(), true)
		helpers.assert_eq(world.state.shortcuts, true)
		helpers.assert_eq(calls(world), { "pause feature_toggle", "resume feature_toggle" })
		helpers.assert_eq(world.saves, 2)
		helpers.assert_eq(world.updates, 2)
		helpers.assert_eq(world.notified,
			{ { "T:menu.shortcuts.title", false }, { "T:menu.shortcuts.title", true } })
	end)

	case("rolls the bindings back when the pause is refused", function(world)
		world.refuse.pause = true
		helpers.assert_eq(switch(world)(), false)
		helpers.assert_eq(world.state.shortcuts, true)
		helpers.assert_eq(world.saves, 0)
		helpers.assert_eq(calls(world), { "pause feature_toggle", "resume feature_toggle" })
		helpers.assert_true(logged(world, "error", "Shortcuts runtime toggle did not commit"))
		helpers.assert_eq(world.menu.scope_idle(), true)
	end)

	case("refuses and says so when the lifecycle is incomplete", function(world)
		world.shortcuts.pause_bindings = nil
		helpers.assert_eq(switch(world)(), false)
		helpers.assert_true(logged(world, "error", "lifecycle contract is incomplete. [menu_shortcuts]"))
	end)

	case("owes the restoration a refused rollback leaves, then pays it first", function(world)
		local toggle = switch(world)
		world.refuse.pause, world.refuse.resume = 1, 2
		helpers.assert_eq(toggle(), false)
		helpers.assert_eq(world.menu.scope_idle(), false)
		helpers.assert_true(logged(world, "error", "Shortcuts runtime rollback did not commit"))
		helpers.assert_eq(toggle(), false, "the restoration is refused again")
		helpers.assert_true(logged(world, "error", "Shortcuts runtime rollback retry did not commit"))
		helpers.assert_eq(world.menu.scope_idle(), false)
		helpers.assert_eq(toggle(), true)
		helpers.assert_eq(world.menu.scope_idle(), true)
		helpers.assert_eq(world.state.shortcuts, false)
	end)

	for _, answer in ipairs({ false, "raise" }) do
		case("restores the switch when the save answers " .. tostring(answer), function(world)
			world.save_answer = answer
			helpers.assert_eq(switch(world)(), false)
			helpers.assert_eq(world.state.shortcuts, true)
			helpers.assert_eq(calls(world), { "pause feature_toggle", "resume feature_toggle" })
			helpers.assert_eq(world.menu.scope_idle(), true)
			helpers.assert_true(logged(world, "error", "Shortcut preference publication did not commit"))
		end)
	end

	case("owes the bindings a refused save cannot give back", function(world)
		world.save_answer, world.refuse.resume = false, true
		helpers.assert_eq(switch(world)(), false)
		helpers.assert_eq(world.menu.scope_idle(), false)
		helpers.assert_true(logged(world, "error", "Shortcuts runtime preference rollback did not commit"))
	end)
end)

helpers.describe("the Shortcuts switch (2)", function()
	for name, pause in pairs({
		["the menu says paused"] = function(world) world.ctx.paused = true end,
		["script control says paused"] = function(world)
			world.ctx.script_control = { is_paused = function() return true end }
		end,
	}) do
		case("only records the choice when " .. name, function(world)
			pause(world)
			helpers.assert_eq(switch(world)(), true)
			helpers.assert_eq(calls(world), { "intent false" })
			helpers.assert_eq(world.state.shortcuts, false)
		end)
	end

	case("runs the bindings when script control is not paused", function(world)
		world.ctx.script_control = { is_paused = function() return false end }
		helpers.assert_eq(switch(world)(), true)
		helpers.assert_eq(calls(world), { "pause feature_toggle" })
	end)

	case("refuses a switch under a pause the owner cannot record", function(world)
		world.ctx.paused = true
		world.shortcuts.set_feature_intent_under_pause = nil
		helpers.assert_eq(switch(world)(), false)
		helpers.assert_true(logged(world, "error", "the pause contract is incomplete"))
		helpers.assert_eq(world.saves, 0)
	end)

	case("puts the choice back when the pause record is refused", function(world)
		world.ctx.paused = true
		world.refuse.intent = 1
		helpers.assert_eq(switch(world)(), false)
		helpers.assert_eq(calls(world), { "intent false", "intent true" })
		helpers.assert_eq(world.saves, 0)
		helpers.assert_true(logged(world, "error", "under pause toggle did not commit"))
		helpers.assert_true(not logged(world, "error", "left its previous posture unrestored"))
		world.refuse.intent = true
		helpers.assert_eq(switch(world)(), false)
		helpers.assert_true(logged(world, "error", "left its previous posture unrestored"))
		helpers.assert_true(logged(world, "error", "under pause rollback did not commit"))
		helpers.assert_eq(world.menu.scope_idle(), true, "a pause record is no native debt")
	end)

	case("owes no native restoration after a save refused under a pause", function(world)
		world.ctx.paused, world.save_answer = true, false
		local toggle = switch(world)
		world.shortcuts.set_feature_intent_under_pause = function(enabled) return enabled == false end
		toggle = switch(world)
		helpers.assert_eq(toggle(), false)
		helpers.assert_eq(world.menu.scope_idle(), true)
		helpers.assert_eq(world.state.shortcuts, true)
	end)

	case("records a choice under pause even while a restoration is owed", function(world)
		world.refuse.pause, world.refuse.resume = 1, 1
		helpers.assert_eq(switch(world)(), false)
		world.ctx.paused = true
		helpers.assert_eq(switch(world)(), true)
		helpers.assert_eq(calls(world)[3], "intent false")
	end)
end)
