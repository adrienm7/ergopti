--- tests/unit/menu/ui/keyboard_layout/test_no_layout_bundle_provider.lua

--- ==============================================================================
--- MODULE: Regression — the tray installs no keyboard-layout bundle
--- DESCRIPTION:
--- The `layout_bundle` rows installed, upgraded and removed the macOS .bundle
--- from the tray. The layout manager window replaced them (maintainer decision,
--- 2026-12-20): it installs a layout, uninstalls it and adds it to the input
--- sources per layout. The menu builder must not register that provider again,
--- nor bring back the bundle discovery that only served it.
--- ==============================================================================

local helpers = require("tests.helpers")





-- ============================================
-- ============================================
-- ======= 1/ Registered List Providers =======
-- ============================================
-- ============================================

--- Builds the real layout menu and returns the list providers it registers.
--- @return table providers The provider table handed to ManifestMenu.build.
local function registered_providers()
	local captured
	helpers.with_fresh_modules({
		"core.timing.engine.deferred_work",
		"layouts.engine.input_sources",
		"layouts.engine.registry.install",
		"layouts.ui.menu.keyboard_layout",
		"menu.engine.manifest_menu",
		"core.ui.engine.notifications",
	}, function()
		local input_sources = helpers.load_with_stubs("layouts.engine.input_sources")
		local install = require("layouts.engine.registry.install")
		package.loaded["core.timing.engine.deferred_work"] = { after = function() return true end }
		package.loaded["core.ui.engine.notifications"] = { notify = function() return true end }
		input_sources.list_active_keyboard_layouts = function()
			return { { id = "French", name = "French", selected = true } }
		end
		input_sources.resolve_installed_ergopti_version = function() return nil end
		install.highest_installed = function() return nil end
		local actual_manifest = require("menu.engine.manifest_menu")
		package.loaded["menu.engine.manifest_menu"] = {
			template_rows = actual_manifest.template_rows,
			status_rows = actual_manifest.status_rows,
			group_row = actual_manifest.group_row,
			build = function(_menu_id, _label, _a, _b, _ctx, providers)
				captured = providers
				return {}
			end,
		}
		package.loaded["layouts.ui.menu.keyboard_layout"] = nil
		require("layouts.ui.menu.keyboard_layout").build({ updateMenu = function() end })
	end)
	return captured
end

helpers.describe("menu_keyboard_layout registers no layout_bundle provider", function()
	helpers.it("hands the renderer its list providers without layout_bundle (layout-bundle-row-removed)", function()
		local providers = registered_providers()
		helpers.assert_true(type(providers) == "table", "the builder must reach the manifest renderer")
		helpers.assert_true(type(providers.active_layouts) == "function",
			"the input-source list provider must still be registered")
		helpers.assert_true(type(providers.layout_switching) == "function",
			"the pause/resume switching provider must still be registered")
		helpers.assert_nil(providers.layout_bundle,
			"layout installation belongs to the layout manager window, not to a tray row")
	end)

	helpers.it("exposes no bundle discovery seam that only served the bundle rows", function()
		local layout = helpers.load_with_stubs("layouts.ui.menu.keyboard_layout")
		helpers.assert_nil(layout.pick_latest_bundle,
			"the tray no longer picks a shipped bundle to install")
	end)
end)
