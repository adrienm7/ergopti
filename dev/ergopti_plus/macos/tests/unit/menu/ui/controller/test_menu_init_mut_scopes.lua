--- tests/unit/menu/ui/controller/test_menu_init_mut_scopes.lua

--- ==============================================================================
--- MODULE: Menu Controller Scope Tests
--- DESCRIPTION:
--- The scoped restore and clear owners, created on first use, of the menu
--- controller, over recording doubles of every module it wires.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.menu.menu_init_world_mut")

-- One row per category: scope id, factory port, backup infix, demotions wired.
local SCOPES = {
	{ "global", "script_scope", "script", false },
	{ "shortcuts", "shortcuts_scope", "shortcuts", true },
	{ "llm", "llm_scope", "llm", true },
	{ "metrics", "metrics_scope", "metrics", true },
	{ "hotstrings", "hotstrings_scope", "hotstrings", true },
	{ "keyboard_layout", "layout_scope", "layout", false },
}





-- ================================
-- ================================
-- ======= 1/ Scoped Owners =======
-- ================================
-- ================================

helpers.describe("menu controller scoped owners", function()
	for _, case in ipairs(SCOPES) do
		local scope, port, infix, demotes = case[1], case[2], case[3], case[4]

		helpers.it("creates the " .. scope .. " owner once, over the live session", function()
			World.with_context(function(w, ctx, core)
				helpers.assert_eq(ctx.apply_preference_scope(scope, "recommended"), true)
				helpers.assert_eq(w.last(port .. ".apply")[1], "recommended")
				helpers.assert_eq(w.lines("info")[1], "Scope " .. scope .. " recommended committed.")
				World.assert_redraws(w, 1)
				local deps = w.options(port .. ".new")
				World.assert_common(w, deps, core)
				if demotes then helpers.assert_type(deps.demotions.persisted_view, "function")
				else helpers.assert_nil(deps.demotions) end
				helpers.assert_eq(deps.backup_path(),
					"/cfg/ConfigTomlPath." .. infix .. "-" .. "7000000000-1.bak")
				helpers.assert_eq(deps.backup_path(),
					"/cfg/ConfigTomlPath." .. infix .. "-" .. "7000000000-2.bak")
				ctx.apply_preference_scope(scope, "clear")
				helpers.assert_eq(w.count(port .. ".new"), 1)
			end)
		end)

		helpers.it("redraws nothing after a refused " .. scope .. " scope", function()
			World.with_context(function(w, ctx)
				w.on[port .. ".apply"] = "odd"
				helpers.assert_eq(ctx.apply_preference_scope(scope, "clear"), "odd")
				World.assert_redraws(w, 0)
				helpers.assert_eq(w.lines("info"), {})
			end)
		end)

		helpers.it("has no " .. scope .. " owner in a read-only session", function()
			World.with_context(function(w, ctx)
				helpers.assert_eq(ctx.apply_preference_scope(scope, "clear"), false)
				helpers.assert_eq(w.count(port .. ".new"), 0)
			end, World.read_only)
		end)
	end

	helpers.it("knows no other scope", function()
		World.with_context(function(w, ctx)
			helpers.assert_eq(ctx.apply_preference_scope("gestures", "clear"), false)
			helpers.assert_eq(w.count("layout_scope.new"), 0)
		end)
	end)

	helpers.it("names the script settings backup after its own file backup", function()
		World.with_context(function(w, ctx)
			ctx.apply_preference_scope("global", "clear")
			local deps = w.options("script_scope.new")
			local refusal = "script settings backup has no primary owner"
			helpers.assert_eq(helpers.assert_throws(deps.storage_backup_path):sub(-#refusal), refusal)
			local backup = deps.backup_path()
			helpers.assert_eq(deps.storage_backup_path(), backup .. ".settings")
		end)
	end)
end)

helpers.describe("menu controller engine scopes", function()
	helpers.it("gives the Shortcuts owner its engines", function()
		World.with_context(function(w, ctx)
			ctx.apply_preference_scope("shortcuts", "clear")
			local deps = w.options("shortcuts_scope.new")
			local engine = w.mods["shortcuts.engine"]
			helpers.assert_true(deps.shortcuts == engine)
			helpers.assert_true(deps.gestures == w.gestures)
			helpers.assert_true(deps.bindings == w.mods["shortcuts.engine.bindings"])
			helpers.assert_true(deps.keyboard == w.mods["shortcuts.engine.keyboard_shortcuts"])
			helpers.assert_true(deps.tap_keys == w.mods["shortcuts.engine.tap_keys"])
			helpers.assert_true(deps.script_control == w.mods["shortcuts.engine.script_control"])
			helpers.assert_true(deps.idle == w.mods["shortcuts.ui.menu.shortcuts"].scope_idle)
			helpers.assert_eq(deps.start_script_control(), "script control")
			local call = w.last("start_script_control")
			helpers.assert_true(call[1] == w.keymap and call[2] == engine and call[3] == w.gestures
				and call[4] == w.karabiner)
		end)
	end)

	helpers.it("has no Shortcuts owner without its engine or its menu", function()
		for _, arrange in ipairs({
			function(w) w.break_module("shortcuts.engine") end,
			function(w) w.break_module("shortcuts.ui.menu.shortcuts") end,
			function(w) w.mods["shortcuts.ui.menu.shortcuts"].scope_idle = nil end,
		}) do
			World.with_context(function(w, ctx)
				helpers.assert_eq(ctx.apply_preference_scope("shortcuts", "clear"), false)
				helpers.assert_eq(w.count("shortcuts_scope.new"), 0)
			end, arrange)
		end
	end)

	helpers.it("gives the AI owner the handler's runtime and profiles, or has none", function()
		World.with_context(function(w, ctx)
			ctx.apply_preference_scope("llm", "clear")
			local deps = w.options("llm_scope.new")
			helpers.assert_true(deps.runtime == w.llm_handler.scope_runtime)
			helpers.assert_true(deps.profiles == w.llm_handler.scope_profiles)
		end)
		for _, arrange in ipairs({
			function(w) w.break_module("ai.ui.menu") end,
			function(w) w.llm_handler.scope_runtime = nil end,
		}) do
			World.with_context(function(w, ctx)
				helpers.assert_eq(ctx.apply_preference_scope("llm", "clear"), false)
				helpers.assert_eq(w.count("llm_scope.new"), 0)
			end, arrange)
		end
	end)

	helpers.it("gives the Metrics owner its engine, its displays and its pending start", function()
		World.with_context(function(w, ctx)
			ctx.apply_preference_scope("metrics", "clear")
			local deps = w.options("metrics_scope.new")
			helpers.assert_true(deps.core == w.mods["metrics.engine"])
			helpers.assert_true(deps.menubar == w.mods["metrics.ui.wpm.menubar"])
			helpers.assert_true(deps.widget == w.mods["metrics.ui.wpm.widget"])
			helpers.assert_true(deps.script_control == w.mods["shortcuts.engine"])
			helpers.assert_true(deps.activation_pending == w.mods["menu.ui.builder.state"].metrics_start_pending)
		end)
	end)
end)

helpers.describe("menu controller hotstrings scope", function()
	helpers.it("gives the Hotstrings owner its engine, its files and its editor", function()
		World.with_context(function(w, ctx)
			ctx.apply_preference_scope("hotstrings", "clear")
			local deps = w.options("hotstrings_scope.new")
			helpers.assert_true(deps.keymap == w.keymap)
			helpers.assert_true(deps.config == w.mods["hotstrings.engine.catalogue.config"])
			helpers.assert_true(deps.dynamic == w.dynamic)
			helpers.assert_true(deps.editor == w.mods["hotstrings.ui.hotstring_editor"])
			helpers.assert_eq(deps.is_personal("custom"), "personal")
			helpers.assert_eq(w.last("is_personal_group")[1], "custom")
			helpers.assert_eq(deps.start_engine(), "started")
			local call = w.last("ensure_started")
			helpers.assert_true(call[1].state == w.state and call[1].keymap == w.keymap)
			helpers.assert_eq(call[2], "hotstrings scope")
			helpers.assert_eq(deps.stop_engine(), true)
			w.on["keymap.stop"] = "odd"
			helpers.assert_eq(deps.stop_engine(), false)
			helpers.assert_eq(deps.remove("/cfg/x"), true)
			helpers.assert_eq(w.last("remove_exact")[1], "/cfg/x")
			w.on["remove_exact"] = "odd"
			helpers.assert_eq(deps.remove("/cfg/x"), false)
			helpers.assert_eq(deps.override_backup_path(), "/cfg/override.toml.hotstrings-7000000000-1.bak")
			helpers.assert_eq(deps.override_backup_path(), "/cfg/override.toml.hotstrings-7000000000-2.bak")
		end)
		World.with_context(function(w, ctx)
			helpers.assert_eq(ctx.apply_preference_scope("hotstrings", "clear"), false)
			helpers.assert_eq(w.count("hotstrings_scope.new"), 0)
		end, function(w) w.keymap = nil end)
	end)
end)





-- ===============================
-- ===============================
-- ======= 2/ Layout Scope =======
-- ===============================
-- ===============================

helpers.describe("menu controller layout scope", function()
	helpers.it("captures, applies and restores through the layout menu", function()
		World.with_context(function(w, ctx)
			ctx.apply_preference_scope("keyboard_layout", "clear")
			local deps = w.options("layout_scope.new")
			helpers.assert_eq(deps.scope, "keyboard_layout")
			helpers.assert_eq(deps.runtime.capture("ignored", "source"), "captured")
			helpers.assert_eq(deps.runtime.apply("ignored", "rows"), "applied")
			helpers.assert_eq(deps.runtime.restore("snapshot"), "restored")
			for port, argument in pairs({ capture_scope = "source", apply_scope = "rows", restore_scope = "snapshot" }) do
				local call = w.last(port)
				helpers.assert_true(call[1] == w.state)
				helpers.assert_eq(call[2], argument)
			end
			helpers.assert_eq(w.count("number_row.apply"), 0, "unchanged rows rebuild no layout")
		end)
	end)

	helpers.it("rebuilds the typing layout for changed rows alone", function()
		for _, change in ipairs({
			function(state) state.layout_number_row_mode = "symbols" end,
			function(state) state.layout_number_row_reorder_edges = true end,
		}) do
			World.with_context(function(w, ctx)
				w.state.layout_number_row_mode = "digits"
				w.on["layout_scope.apply"] = function() change(w.state); return true end
				ctx.apply_preference_scope("keyboard_layout", "recommended")
				local call = w.last("number_row.apply")
				helpers.assert_eq(call[1], { order = w.state.layout_number_row_mode,
					edges = w.state.layout_number_row_reorder_edges == true })
				World.assert_redraws(w, 1)
				call[2](true, "built")
				World.assert_redraws(w, 2)
				helpers.assert_eq(w.lines("warn"), {})
				call[2](false, "not_selected")
				World.assert_redraws(w, 3)
				helpers.assert_eq(w.lines("warn"), { "The keyboard layout scope stored rows the typing layout "
					.. "does not have yet: not_selected." })
			end)
		end
	end)

	helpers.it("compares the rows of the layout scope only, and counts only true as edges", function()
		World.with_context(function(w, ctx)
			w.on["metrics_scope.apply"] = function() w.state.layout_number_row_mode = "symbols"; return true end
			ctx.apply_preference_scope("metrics", "clear")
			w.on["layout_scope.apply"] = function() w.state.layout_number_row_reorder_edges = "odd"; return true end
			ctx.apply_preference_scope("keyboard_layout", "clear")
			helpers.assert_eq(w.count("number_row.apply"), 0)
		end)
	end)
end)
