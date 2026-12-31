--- tests/unit/menu/ui/shortcuts/owner/test_shortcuts_menu_unexpected_owners.lua

--- ==============================================================================
--- MODULE: Shortcuts Submenu — Unexpected Owner Answers
--- DESCRIPTION:
--- Rows with unusual identifiers still build, only a function counts as a port,
--- and a click that re-enters a restoration keeps the newer debt it left.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.support.shortcuts.menu_desk")
local ConfigKeys = require("settings._generated.keys")

local TOGGLE = ConfigKeys.COMMAND.SHORTCUTS_TOGGLE
local WRAP = ConfigKeys.LEAF.WRAP_TEXT_IF_SELECTED

local case = Desk.case

local function callable(answer)
	return setmetatable({}, { __call = function(_, ...) return answer(...) end })
end

--- The first row the wrap-symbols provider hands the renderer.
local function first_row(world)
	Desk.build(world)
	return Desk.root(world).providers.wrap_symbols_menu()[1]
end

--- Makes `name` run `reenter` while it pays the first restoration.
local function reentrant_restore(world, name, reenter)
	local paying, done = false, false
	local restore = world.shortcuts[name]
	world.shortcuts[name] = function(...)
		if paying and not done then
			done = true
			reenter()
		end
		return restore(...)
	end
	return function() paying = true end
end





-- ================================
-- ================================
-- ======= 1/ Unusual rows ========
-- ================================
-- ================================

helpers.describe("the Shortcuts submenu with unusual owners", function()
	for _, id in ipairs({ "layer", "_" }) do
		case("builds beside a listed shortcut named '" .. id .. "'", function(world)
			table.insert(world.listed, 1, { id = id, label = "Odd", enabled = true })
			helpers.assert_eq(first_row(world).label, "Wrap ★")
		end)
	end

	case("lists no shortcut from a lister that is not a function", function(world)
		world.shortcuts.list_shortcuts = callable(function() return world.listed end)
		helpers.assert_eq(first_row(world).label, "T:menu.shortcuts.wrap_symbols (3)")
	end)

	case("hands no getter to a setter that is not a function", function(world)
		local handed = 0
		world.shortcuts.set_wrap_pairs_getter = callable(function() handed = handed + 1 end)
		first_row(world)
		helpers.assert_eq(handed, 0)
	end)

	case("counts no combination from a reader that is not a function", function(world)
		world.ctx.karabiner = {
			MOD_COMBOS = { { id = "pair", from = { simultaneous = { { key_code = "a" }, { key_code = "b" } } } } },
			get_combo_tap_action = callable(function() return "copy" end),
		}
		Desk.build(world)
		helpers.assert_eq(Desk.root(world).ctx.state_getters.key_combinations_total(), 0)
	end)

	case("tells the wrap frame its symbol count is shown", function(world)
		local menu = package.loaded["menu.engine.manifest_menu"]
		local render, getters = menu.template_rows, nil
		menu.template_rows = function(key, commands, state_getters, ...)
			if key == "shortcut_wrap_frame" then getters = state_getters end
			return render(key, commands, state_getters, ...)
		end
		first_row(world)
		helpers.assert_eq(getters.shortcut_count_present(), true)
		helpers.assert_eq(getters.shortcut_wrap_total(), 3)
	end)
end)





-- ====================================
-- ====================================
-- ======= 2/ Re-entrant clicks =======
-- ====================================
-- ====================================

helpers.describe("the Shortcuts submenu with a click inside a restoration", function()
	case("keeps the row restoration the inner click left owed", function(world)
		local row
		local arm = reentrant_restore(world, "enable", function()
			world.refuse.disable, world.refuse.enable = 1, nil
			local enable = world.shortcuts.enable
			local calls = 0
			world.shortcuts.enable = function(id)
				calls = calls + 1
				if calls == 2 then return false end
				return enable(id)
			end
			helpers.assert_eq(row.action(), false)
			world.shortcuts.enable = enable
		end)
		row = first_row(world)
		world.refuse.disable, world.refuse.enable = 1, 1
		helpers.assert_eq(row.action(), false)
		arm()
		row.action()
		helpers.assert_eq(world.menu.scope_idle(), false, "the inner click's restoration is still owed")
		helpers.assert_eq(world.enabled[WRAP] ~= nil, true)
	end)

	case("keeps the switch restoration the inner click left owed", function(world)
		local toggle
		local arm = reentrant_restore(world, "resume_bindings", function()
			world.refuse.pause = 1
			local resume = world.shortcuts.resume_bindings
			local calls = 0
			world.shortcuts.resume_bindings = function(claim)
				calls = calls + 1
				if calls == 2 then return false end
				return resume(claim)
			end
			helpers.assert_eq(toggle(), false)
			world.shortcuts.resume_bindings = resume
		end)
		Desk.build(world)
		toggle = Desk.root(world).ctx.commands[TOGGLE]
		world.refuse.pause, world.refuse.resume = 1, 1
		helpers.assert_eq(toggle(), false)
		arm()
		toggle()
		helpers.assert_eq(world.menu.scope_idle(), false, "the inner click's restoration is still owed")
	end)
end)
