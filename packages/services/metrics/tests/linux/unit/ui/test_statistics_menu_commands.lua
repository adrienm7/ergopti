--- tests/unit/metrics/ui/test_statistics_menu_commands.lua

--- ==============================================================================
--- MODULE: Statistics Submenu Commands (Linux)
--- DESCRIPTION:
--- What a click on each row of the tray's statistics submenu asks for, when the
--- menu is rebuilt, and what the log says when a row cannot act.
--- ==============================================================================

local H = require("tests.helpers")
local World = require("tests.support.metrics.module_world")
local Menu = require("tests.support.metrics.menu_world")

local function names(calls)
	local out = {}
	for index, call in ipairs(calls) do out[index] = call[1] end
	return out
end

H.describe("statistics submenu collection row", function()
	H.it("turns collection off or on and rebuilds the menu (menu-collect)", function()
		for _, enabled in ipairs({ true, false }) do
			Menu.with({ enabled = enabled }, function(menu)
				H.assert_eq(menu.row("Activer les métriques").fn(), true)
				H.assert_eq(menu.calls, { { "set_enabled", not enabled } })
				H.assert_eq(menu.changes(), 1)
			end)
		end
	end)

	H.it("says a change could not be saved and keeps the menu (menu-collect-unsaved)", function()
		Menu.with({ save = false }, function(menu)
			H.assert_eq(menu.row("Activer les métriques").fn(), false)
			local get = require("core.i18n.engine.i18n").get
			H.assert_eq(menu.calls[2], { "error", get("dialog.personal_info.save_failed_title"),
				get("common.error_title") })
			H.assert_eq(menu.changes(), 0)
			H.assert_contains(World.said(menu.lines, "error"), "could not be saved")
		end)
	end)

	H.it("does nothing over statistics that cannot answer (menu-collect-broken)", function()
		Menu.with({ keystats = { set_enabled = false } }, function(menu)
			H.assert_eq(menu.row("Activer les métriques").fn(), false)
			H.assert_contains(World.said(menu.lines, "error"), "no set_enabled")
		end)
		for _, later in ipairs({ function() return "yes" end, function() error("x") end }) do
			local broken = false
			Menu.with({ keystats = { is_enabled = function()
				if broken then return later() end
				return true
			end } }, function(menu)
				local row = menu.row("Activer les métriques")
				broken = true
				H.assert_eq(row.fn(), false)
				H.assert_eq(menu.calls, {})
			end)
		end
	end)

	H.it("works without a rebuild callback (menu-collect-silent)", function()
		Menu.with({ context = { on_menu_changed = false } }, function(menu)
			H.assert_eq(menu.row("Activer les métriques").fn(), true)
		end)
	end)
end)

H.describe("statistics submenu actions", function()
	H.it("Restore asks the statistics settings for the recommended values (menu-restore)", function()
		Menu.with({}, function(menu)
			H.assert_eq(menu.row("Restaurer les valeurs").fn(), true)
			H.assert_eq(menu.calls, { { "scope", "recommended" } })
			H.assert_eq(menu.changes(), 1)
		end)
		Menu.with({ answers = { scope = false } }, function(menu)
			H.assert_eq(menu.row("Restaurer les valeurs").fn(), false)
			H.assert_eq(menu.changes(), 0)
		end)
	end)

	H.it("each dashboard row opens its window, or says it cannot (menu-windows)", function()
		Menu.with({}, function(menu)
			menu.row("métriques de frappe").fn()
			menu.row("temps sur les applications").fn()
			H.assert_eq(menu.calls, { { "show", "metrics_typing" }, { "show", "metrics_apps" } })
		end)
		for _, webview in ipairs({ false, {} }) do
			Menu.with({ context = { webview = webview } }, function(menu)
				menu.row("métriques de frappe").fn()
				H.assert_contains(World.said(menu.lines, "error"), "cannot open 'metrics_typing'")
			end)
		end
	end)

	H.it("each vault row runs its own command and follows its changes (menu-vault)", function()
		Menu.with({}, function(menu)
			for _, label in ipairs({ "code de secours", "Transférer", "Importer", "Garder une copie" }) do
				menu.row(label).fn()
			end
			H.assert_eq(names(menu.calls), { "vault.show_code", "vault.transfer", "vault.import", "vault.backup" })
			H.assert_true(rawequal(menu.vault_changed, menu.on_menu_changed))
		end)
	end)

	H.it("the encryption notice rows are drawn by the shared renderer (menu-notice)", function()
		Menu.with({}, function(menu)
			menu.build()
			local seen
			local Manifest = require("menu.engine.manifest_menu")
			local original = Manifest.template_rows
			Manifest.template_rows = function(...) seen = { ... }; return "rows" end
			local ok, out = pcall(menu.notice_render, "commands", "getters")
			Manifest.template_rows = original
			H.assert_eq({ ok, out }, { true, "rows" })
			H.assert_eq(seen, { "metrics_vault_notice_rows", "commands", "getters" })
		end)
	end)

	H.it("a privacy filter row flips the current value and rebuilds (menu-filters)", function()
		local Leaf = require("settings._generated.keys").LEAF
		Menu.with({ privacy = { [Leaf.PRIVATE_FILTER_ENABLED] = true, [Leaf.SECURE_FILTER_ENABLED] = "yes" } },
			function(menu)
				H.assert_eq(menu.row("navigation privée").checked, true)
				H.assert_eq(menu.row("mot de passe").checked, false)
				H.assert_eq(menu.row("navigation privée").fn(), true)
				menu.row("mot de passe").fn()
				menu.row("authentifications système").fn()
				H.assert_eq(menu.calls, { { "private", false }, { "secure", true }, { "sysauth", true } })
				H.assert_eq(menu.changes(), 3)
			end)
	end)
end)

H.describe("statistics submenu actions, continued", function()
	H.it("a filter without a setter says so, and reads as off without a state (menu-filters-broken)", function()
		Menu.with({ keystats = { set_private_filter_enabled = false, get_privacy_state = false } }, function(menu)
			local row = menu.row("navigation privée")
			H.assert_eq(row.checked, false)
			row.fn()
			H.assert_eq(menu.changes(), 0)
			H.assert_contains(World.said(menu.lines, "error"), "No setter for privacy flag")
			menu.row("mot de passe").fn()
			H.assert_eq(menu.calls, { { "secure", true } })
		end)
		Menu.with({ context = { on_menu_changed = false } }, function(menu)
			H.assert_eq(menu.row("navigation privée").fn(), true)
		end)
	end)
end)
