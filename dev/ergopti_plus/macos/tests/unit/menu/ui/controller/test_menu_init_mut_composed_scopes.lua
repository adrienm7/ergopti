--- tests/unit/menu/ui/controller/test_menu_init_mut_composed_scopes.lua

--- ==============================================================================
--- MODULE: Menu Controller Composed Scope Tests
--- DESCRIPTION:
--- The gesture, narrowed, composed and global scopes, with their refusal
--- dialog, of the menu controller, over recording doubles of every module it
--- wires.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.menu.menu_init_world_mut")

--- Asserts the dialog a refused composition shows, and its failure.
--- @param w table World.
--- @param refresh function The composition's refresh port.
local function assert_refusal_dialog(w, refresh)
	w.clear()
	local report = { point = "commit" }
	refresh("odd", report)
	World.assert_redraws(w, 1)
	helpers.assert_true(w.last("reset_failure.message")[1] == report)
	helpers.assert_eq(w.last("reset_failure.message")[2]("x"), "t:x")
	local call = w.last("block_alert")
	helpers.assert_eq({ call[1], call[2], call[3], call[4] == nil, call[5] },
		{ "failed title", "failed message", "t:button.ok", true, "critical" })
	helpers.assert_eq(w.lines("error"), {})
	helpers.assert_eq(w.lines("info"), {})
	w.on["block_alert"] = function() error("no window", 0) end
	refresh(false, report)
	helpers.assert_eq(w.lines("error"),
		{ "Reset failure dialog could not be shown (no window): failed message." })
end





-- ================================
-- ================================
-- ======= 1/ Narrow Scopes =======
-- ================================
-- ================================

helpers.describe("menu controller gesture scope", function()
	helpers.it("creates its owner once and redraws after a commit", function()
		World.with_context(function(w, ctx, core)
			helpers.assert_eq(ctx.apply_gesture_scope("clear"), true)
			helpers.assert_eq(w.last("gestures_scope.apply")[1], "clear")
			helpers.assert_eq(w.lines("info")[1], "Scope gestures clear committed.")
			World.assert_redraws(w, 1)
			local deps = w.options("gestures_scope.new")
			World.assert_common(w, deps, core)
			helpers.assert_true(deps.gestures == w.gestures)
			helpers.assert_type(deps.demotions.persisted_view, "function")
			helpers.assert_eq(deps.backup_path(), "/cfg/ConfigTomlPath.gestures-7000000000-1.bak")
			helpers.assert_eq(deps.backup_path(), "/cfg/ConfigTomlPath.gestures-7000000000-2.bak")
			w.clear()
			w.on["gestures_scope.apply"] = "odd"
			helpers.assert_eq(ctx.apply_gesture_scope("recommended"), "odd")
			World.assert_redraws(w, 0)
			helpers.assert_eq(w.lines("info"), {})
			helpers.assert_eq(w.count("gestures_scope.new"), 0)
		end)
	end)

	helpers.it("has no owner in a read-only session", function()
		World.with_context(function(w, ctx)
			helpers.assert_eq(ctx.apply_gesture_scope("clear"), false)
			helpers.assert_eq(w.count("gestures_scope.new"), 0)
		end, World.read_only)
	end)
end)

helpers.describe("menu controller narrowed Shortcuts scopes", function()
	helpers.it("narrows the scope to the script chords", function()
		World.with_context(function(w, ctx)
			helpers.assert_eq(ctx.apply_script_chords_scope("clear"), true)
			local call = w.last("shortcuts_scope.apply")
			helpers.assert_eq(call[1], "clear")
			helpers.assert_true(call[2] == w.mods["shortcuts.ui.menu.scope"].script_chord_rows)
			helpers.assert_eq(w.lines("info")[1], "Scope shortcuts.script_chords clear committed.")
			World.assert_redraws(w, 1)
			w.clear()
			w.on["shortcuts_scope.apply"] = "odd"
			helpers.assert_eq(ctx.apply_script_chords_scope("clear"), "odd")
			World.assert_redraws(w, 0)
			helpers.assert_eq(w.lines("info"), {})
		end)
	end)

	helpers.it("narrows the scope to one keyboard group", function()
		World.with_context(function(w, ctx)
			helpers.assert_eq(ctx.apply_keyboard_group_scope("alt", "recommended"), true)
			helpers.assert_eq(w.last("available_keyboard_slots")[1], "alt")
			local rows = w.last("keyboard_group_rows")
			helpers.assert_eq(rows[1], { "alt_a", "alt_b" })
			helpers.assert_true(rows[2] == w.mods["shortcuts.engine"].keyboard_binding_id)
			local call = w.last("shortcuts_scope.apply")
			helpers.assert_eq({ call[1], call[2] }, { "recommended", { rows = { "alt_a", "alt_b" } } })
			helpers.assert_eq(w.lines("info")[1], "Scope shortcuts.alt recommended committed.")
			World.assert_redraws(w, 1)
			w.clear()
			w.on["shortcuts_scope.apply"] = "odd"
			helpers.assert_eq(ctx.apply_keyboard_group_scope("alt", "clear"), "odd")
			World.assert_redraws(w, 0)
			helpers.assert_eq(w.lines("info"), {})
			w.on["available_keyboard_slots"] = function() return { { id = "only" } } end
			w.on["shortcuts_scope.apply"] = nil
			helpers.assert_eq(ctx.apply_keyboard_group_scope("alt", "clear"), true)
		end)
	end)

	helpers.it("refuses a group without a slot", function()
		World.with_context(function(w, ctx)
			w.on["available_keyboard_slots"] = function() return {} end
			helpers.assert_eq(ctx.apply_keyboard_group_scope("alt", "clear"), false)
			helpers.assert_eq(w.lines("error"), { "Keyboard group 'alt' has no slot: its clear is refused." })
			helpers.assert_eq(w.count("shortcuts_scope.apply"), 0)
		end)
	end)

	helpers.it("refuses both without a Shortcuts owner", function()
		World.with_context(function(_, ctx)
			helpers.assert_eq(ctx.apply_script_chords_scope("clear"), false)
			helpers.assert_eq(ctx.apply_keyboard_group_scope("alt", "clear"), false)
		end, World.read_only)
	end)
end)





-- ==================================
-- ==================================
-- ======= 2/ Composed Scopes =======
-- ==================================
-- ==================================

helpers.describe("menu controller global scope", function()
	helpers.it("composes every category once, over the remap engine and the live rows", function()
		World.with_context(function(w, _, _, actions)
			helpers.assert_eq(actions.reset_defaults(), true)
			helpers.assert_eq(w.last("global_scope.apply")[1], "recommended")
			local deps = w.options("global_scope.new")
			helpers.assert_eq(actions.clear_to_system(), true)
			helpers.assert_eq(w.last("global_scope.apply")[1], "clear")
			helpers.assert_eq(w.count("global_scope.new"), 1)
			w.on["global_scope.apply"] = "odd"
			helpers.assert_eq(actions.reset_defaults(), false)
			helpers.assert_eq(actions.clear_to_system(), false)

			helpers.assert_nil(deps.scope)
			helpers.assert_true(deps.remap == w.karabiner)
			helpers.assert_true(deps.layout.live == w.mods["layouts.engine.emulation.number_row_live"])
			w.state.layout_number_row_mode = "digits"
			w.state.layout_number_row_reorder_edges = true
			helpers.assert_eq(deps.layout.rows(), { order = "digits", edges = true })
			helpers.assert_eq(deps.backup_path("tap_holds"), "/cfg/TapHoldConfigPath.global-tap_holds-7000000000-1.bak")
			helpers.assert_eq(deps.backup_path("shortcuts"), "/cfg/TapHoldConfigPath.global-shortcuts-7000000000-2.bak")
			local continuation = function() end
			helpers.assert_eq(deps.defer(continuation), true)
			local call = w.last("defer")
			helpers.assert_eq({ call[1], call[3] }, { 0, "menu.global_scope" })
			helpers.assert_true(call[2] == continuation)
			w.on["defer"] = "odd"
			helpers.assert_eq(deps.defer(continuation), false)

			local names = {}
			for name, provider in pairs(deps.owners) do names[name] = provider().name end
			helpers.assert_eq(names, { gestures = "gestures_scope", shortcuts = "shortcuts_scope",
				keyboard_layout = "layout_scope", hotstrings = "hotstrings_scope", llm = "llm_scope",
				metrics = "metrics_scope", global = "script_scope" })
		end)
	end)

	helpers.it("skips a Hotstrings owner that cannot serve its files, and says why", function()
		World.with_context(function(w, _, _, actions)
			actions.reset_defaults()
			local provider = w.options("global_scope.new").owners.hotstrings
			w.on["hotstrings_scope.unavailable"] = "override unreadable"
			helpers.assert_nil(provider())
			helpers.assert_eq(w.lines("warn"), { "Global scope skips hotstrings: override unreadable." })
		end)
		World.with_context(function(w, _, _, actions)
			actions.reset_defaults()
			helpers.assert_nil(w.options("global_scope.new").owners.hotstrings())
		end, function(w) w.keymap = nil end)
	end)

	helpers.it("redraws after its terminal and explains a refusal", function()
		World.with_context(function(w, _, _, actions)
			actions.reset_defaults()
			local refresh = w.options("global_scope.new").refresh
			w.clear()
			refresh(true, {})
			World.assert_redraws(w, 1)
			helpers.assert_eq(w.count("block_alert"), 0)
			assert_refusal_dialog(w, refresh)
		end)
	end)

	helpers.it("is refused in a read-only session", function()
		World.with_context(function(w, _, _, actions)
			helpers.assert_eq(actions.reset_defaults(), false)
			helpers.assert_eq(actions.clear_to_system(), false)
			helpers.assert_eq(w.count("global_scope.new"), 0)
		end, World.read_only)
	end)
end)

helpers.describe("menu controller composed Shortcuts scope", function()
	helpers.it("composes the Shortcuts rows and the chords once", function()
		World.with_context(function(w, ctx)
			w.on["global_scope.apply"] = "accepted"
			helpers.assert_eq(ctx.apply_shortcuts_scope("clear"), "accepted")
			helpers.assert_eq(w.last("global_scope.apply")[1], "clear")
			local deps = w.options("global_scope.new")
			ctx.apply_shortcuts_scope("recommended")
			helpers.assert_eq(w.count("global_scope.new"), 1)
			helpers.assert_eq(deps.scope, "shortcuts")
			helpers.assert_true(deps.remap == w.karabiner)
			helpers.assert_eq(deps.owners.shortcuts().name, "shortcuts_scope")
			helpers.assert_eq(deps.backup_path("key_combinations"),
				"/cfg/TapHoldConfigPath.shortcuts-key_combinations-7000000000-1.bak")
			helpers.assert_eq(deps.backup_path("shortcuts"),
				"/cfg/TapHoldConfigPath.shortcuts-shortcuts-7000000000-2.bak")
			local continuation = function() end
			helpers.assert_eq(deps.defer(continuation), true)
			local call = w.last("defer")
			helpers.assert_eq({ call[1], call[3] }, { 0, "menu.shortcuts_scope" })
			helpers.assert_true(call[2] == continuation)
			w.on["defer"] = "odd"
			helpers.assert_eq(deps.defer(continuation), false)
		end)
	end)

	helpers.it("logs a commit, redraws after its terminal and explains a refusal", function()
		World.with_context(function(w, ctx)
			ctx.apply_shortcuts_scope("clear")
			local refresh = w.options("global_scope.new").refresh
			w.clear()
			refresh(true, { mode = "clear" })
			refresh(true)
			World.assert_redraws(w, 2)
			helpers.assert_eq(w.lines("info"),
				{ "Scope shortcuts clear committed.", "Scope shortcuts nil committed." })
			helpers.assert_eq(w.count("block_alert"), 0)
			assert_refusal_dialog(w, refresh)
		end)
	end)

	helpers.it("is refused in a read-only session", function()
		World.with_context(function(w, ctx)
			helpers.assert_eq(ctx.apply_shortcuts_scope("clear"), false)
			helpers.assert_eq(w.count("global_scope.new"), 0)
		end, World.read_only)
	end)
end)
