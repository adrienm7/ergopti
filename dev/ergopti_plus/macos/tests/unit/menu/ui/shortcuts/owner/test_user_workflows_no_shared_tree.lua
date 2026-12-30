--- tests/unit/menu/ui/shortcuts/owner/test_user_workflows_no_shared_tree.lua

--- ==============================================================================
--- MODULE: User Workflows Window Without The Shared Page
--- DESCRIPTION:
--- When the path owner cannot name the shared page folder, the window builder is
--- given no invented folder.
--- ==============================================================================

local helpers = require("tests.helpers")

helpers.describe("the macOS user workflows window without its shared page", function()
	helpers.it("hands the builder the bare root, not a made-up folder", function()
		helpers.with_fresh_modules({ "shortcuts.ui.menu.user_workflows", "core.fs.engine.paths",
			"core.logger.engine.logger", "core.ui.ui.builder", "core.ui.adapters.webview_channel",
			"shortcuts.engine.workflows.editor_host" }, function()
			local options
			local paths = require("core.fs.engine.paths")
			package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
			package.loaded["shortcuts.engine.workflows.editor_host"] = { APP_ID = "user_workflows",
				BRIDGE = "hsWorkflows" }
			local shared = paths.shared
			paths.shared = function(relative)
				if relative == "ui/user_workflows" then return nil end
				return shared(relative)
			end
			package.loaded["core.ui.adapters.webview_channel"] = {
				new = function() return { setCallback = function() end } end,
				resizable_style = function() return 0 end,
			}
			package.loaded["core.ui.ui.builder"] = {
				get_app_geometry = function() return { width = 1, height = 1 } end,
				get_app_frame = function() return {} end,
				show_webview = function(opts) options = opts end,
			}
			local window = require("shortcuts.ui.menu.user_workflows")
			local opened = window.open()
			paths.shared = shared
			helpers.assert_eq(opened, false)
			helpers.assert_eq(options.assets_dir, "/")
		end)
	end)
end)
