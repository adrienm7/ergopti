--- tests/unit/menu/ui/keyboard_layout/test_async_actions.lua

--- ==============================================================================
--- MODULE: Keyboard-layout Menu Async Action Regression
--- DESCRIPTION:
--- A committed subprocess dispatch is not the result of a layout mutation. The
--- menu must wait for the async business callback before scheduling its refresh;
--- otherwise it redraws success-era state while the child is still running or
--- after the child later reports failure.
--- ==============================================================================

local helpers = require("tests.helpers")

--- The business-timing fixture delegates the actual new template ABI and retains native row dialect.
local function actual_layout_binding()
	local Json, Paths = require("core.text.engine.json"), require("core.fs.engine.paths")
	local file = assert(io.open(Paths.shared("core/i18n/data/locales/en.json"), "rb"))
	local labels = assert(Json.decode(assert(file:read("*a")))); assert(file:close())
	local i18n = require("core.i18n.engine.i18n")
	i18n.get = function(key) return labels[key] or key end
	package.loaded["menu.engine.manifest_menu"] = nil
	return require("menu.engine.manifest_menu")
end


helpers.describe("menu_keyboard_layout: async layout selection", function()
	helpers.it("waits for the business terminal instead of the dispatch result", function()
		helpers.with_fresh_modules({
			"core.timing.engine.deferred_work",
			"layouts.engine.input_sources",
			"layouts.engine.registry.install",
			"layouts.ui.menu.keyboard_layout",
			"menu.engine.manifest_menu",
			"core.ui.engine.notifications",
			"core.i18n.engine.i18n",
		}, function()
			local input_sources = helpers.load_with_stubs("layouts.engine.input_sources")
			local install = require("layouts.engine.registry.install")
			local scheduled = {}
			package.loaded["core.timing.engine.deferred_work"] = { after = function(delay, callback)
				scheduled[#scheduled + 1] = { delay = delay, callback = callback }
				return true
			end }

			local business_done = nil
			local dispatches = 0
			input_sources.list_active_keyboard_layouts = function()
				return { { id = "French", name = "French", selected = false } }
			end
			input_sources.resolve_installed_ergopti_version = function() return nil end
			input_sources.set_input_source_async = function(localised, raw, on_done)
				dispatches = dispatches + 1
				helpers.assert_eq(localised, "French")
				helpers.assert_eq(raw, "French")
				business_done = on_done
				return true
			end
			install.highest_installed = function() return nil end

			package.loaded["core.ui.engine.notifications"] = { notify = function() end }
			local actual_manifest = actual_layout_binding()
			package.loaded["menu.engine.manifest_menu"] = {
				template_rows = actual_manifest.template_rows,
				status_rows = actual_manifest.status_rows,
				group_row = actual_manifest.group_row,
				build = function(_menu_id, _label, _a, _b, _ctx, providers)
					return providers.active_layouts()
				end,
			}
			package.loaded["layouts.ui.menu.keyboard_layout"] = nil
			local menu = require("layouts.ui.menu.keyboard_layout")

			local refreshes = 0
			local built = menu.build({
				updateMenu = function() refreshes = refreshes + 1 end,
			})
			helpers.assert_eq(#built.submenu, 1, "the manifest provider must expose the active row")
			helpers.assert_true(type(built.submenu[1].action) == "function")

			built.submenu[1].action()
			helpers.assert_eq(dispatches, 0, "the TIS dispatch remains outside the menu callback frame")
			helpers.assert_eq(#scheduled, 1)
			scheduled[1].callback()
			helpers.assert_eq(dispatches, 1)
			helpers.assert_true(type(business_done) == "function")
			helpers.assert_eq(#scheduled, 1,
				"accepted=true must not schedule a refresh before the business terminal")
			helpers.assert_eq(refreshes, 0)

			business_done(false, nil, "process_failed")
			helpers.assert_eq(#scheduled, 2,
				"the terminal callback owns the one post-mutation refresh")
			helpers.assert_eq(refreshes, 0)
			scheduled[2].callback()
			helpers.assert_eq(refreshes, 1)
		end)
	end)
end)
