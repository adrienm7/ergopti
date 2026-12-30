--- tests/unit/menu/ui/scope/test_absent_remap.lua

--- ==============================================================================
--- MODULE: The Menu Without a Remap Engine
--- DESCRIPTION:
--- In a session whose remap engine did not load, the menu still saves what the
--- user changes, resets nothing it could not restore, and shows no tap-hold or
--- key-combination row.
--- ==============================================================================

local helpers = require("tests.helpers")
local TapHoldWorld = require("tests.support.menu.tap_hold_world")

local TRANSACTION = "menu.ui.transactions.global_actions_transaction"

local function answer_true() return true end
local function unused() error("must not run") end

--- The menu's transaction owner over the stand-in; `moved` counts file moves.
local function transaction_owner(moved)
	local function move()
		moved.count = moved.count + 1
		return true
	end
	return require(TRANSACTION).create({
		state = {}, capture_preferences = function() return {} end, sync_runtime = answer_true,
		restore_state = answer_true, settings = { get = answer_true, set = move, get_keys = function() return {} end },
		file_mover = { capture = move, move = move, restore = move },
		reset_journal = { prepare = move, mark_commit = move, mark_prepared = move, clear = move },
		gestures = { get_action = unused, set_action = unused, enable_all = unused, disable_all = unused },
		shortcuts = { set_shortcut_action = unused, get_keyboard_action = unused, set_keyboard_action = unused,
			get_keyboard_assignments = function() return {} end },
		karabiner = require("keyboard.engine.absent"),
		request_reload = unused, terminal_pending = function() return false end,
	})
end

helpers.describe("the menu without a remap engine", function()
	helpers.it("still saves a change, twice in a row", function()
		local owner = transaction_owner({ count = 0 })
		helpers.assert_eq(owner.is_exclusive_blocked(), false)
		helpers.assert_eq(owner.run_exclusive("Preference save", answer_true), true)
		helpers.assert_eq(owner.run_exclusive("Preference save", answer_true), true)
	end)

	helpers.it("refuses a factory reset before it changes anything, and stays usable", function()
		local moved = { count = 0 }
		local owner = transaction_owner(moved)
		helpers.assert_eq(owner.reset_defaults(), false)
		helpers.assert_eq(moved.count, 0)
		helpers.assert_eq(owner.is_pending(), false)
		helpers.assert_eq(owner.run_exclusive("Preference save", answer_true), true)
	end)

	helpers.it("refuses a direct reset or restore with the reason", function()
		local absent = require("keyboard.engine.absent")
		for _, name in ipairs({ "reset_to_defaults", "restore_settings" }) do
			local accepted, reason = absent[name]({}, unused)
			helpers.assert_eq(accepted, false)
			helpers.assert_eq(reason, "remap_engine_not_loaded")
		end
		local snapshot, reason = absent.snapshot_settings()
		helpers.assert_nil(snapshot)
		helpers.assert_eq(reason, "remap_engine_not_loaded")
	end)

	helpers.it("shows neither tap-holds nor key combinations, and says why in the log", function()
		TapHoldWorld.run(function(world)
			world.ctx.karabiner = require("keyboard.engine.absent")
			helpers.assert_nil(world.menu.build(world.ctx))
			helpers.assert_nil(world.menu.build_key_combinations(world.ctx))
			helpers.assert_true(TapHoldWorld.logged(world, "warn", "tap-holds submenu skipped") ~= nil)
			helpers.assert_true(TapHoldWorld.logged(world, "warn", "key-combinations group skipped") ~= nil)
			helpers.assert_eq(TapHoldWorld.lines(world, "error"), {})
		end)
	end)
end)
