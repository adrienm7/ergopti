--- tests/unit/diagnostics/ui/field_check/test_field_report_window_edges.lua

--- ==============================================================================
--- MODULE: Field Report Window Host Edges (macOS)
--- DESCRIPTION:
--- A first opening logs no failure, a missing page folder is not invented and a
--- factory that fails after another window took its place leaves that window.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULES = { "core.logger.engine.logger", "core.ui.ui.builder", "core.fs.engine.paths",
	"core.ui.adapters.webview_channel", "diagnostics.ui.field_check.field_report_window" }

local function view()
	local window = { deleted = 0 }
	function window:delete() self.deleted = self.deleted + 1 end
	function window:evaluateJavaScript() return self end
	return window
end

local function owner()
	return { bind = function() end, on_closed = function() end, detach = function() end }
end

--- Loads the host over a factory the case scripts.
local function with_host(body)
	helpers.with_stub_scope(MODULES, function()
		local world = { errors = {}, opts = {}, views = {} }
		local logger = helpers.make_logger_stub()
		logger.error = function(_, format, ...) world.errors[#world.errors + 1] = string.format(format, ...) end
		package.loaded[MODULES[1]] = logger
		package.loaded[MODULES[3]] = { shared = function() return world.shared end }
		package.loaded[MODULES[4]] = { resizable_style = function() return 1 end, new = function()
			local usercontent = {}
			function usercontent:setCallback() return self end
			return usercontent
		end }
		package.loaded[MODULES[2]] = {
			get_app_geometry = function() return { width = 1, height = 1 } end,
			get_centered_frame = function() return {} end,
			show_webview = function(opts)
				world.opts[#world.opts + 1] = opts
				local made = view()
				world.views[#world.views + 1] = made
				opts.on_webview_created(made)
				if world.after_create then
					local hook = world.after_create
					world.after_create = nil
					return hook()
				end
				return made
			end,
		}
		package.loaded[MODULES[5]] = nil
		body(require(MODULES[5]), world)
	end)
end

helpers.describe("field report window: edges", function()
	helpers.it("opens a first window without logging a failure, from no page folder", function()
		with_host(function(Host, world)
			helpers.assert_eq(Host.open(owner()), true)
			helpers.assert_eq(world.errors, {})
			helpers.assert_eq(world.opts[1].assets_dir, "/")
		end)
	end)

	helpers.it("leaves the window that replaced a factory that then fails", function()
		with_host(function(Host, world)
			world.after_create = function()
				Host.open(owner())
				error("factory broke", 0)
			end
			helpers.assert_eq(Host.open(owner()), false)
			helpers.assert_eq(world.views[2].deleted, 0)
			helpers.assert_eq(Host.is_open(), true)
		end)
	end)
end)
