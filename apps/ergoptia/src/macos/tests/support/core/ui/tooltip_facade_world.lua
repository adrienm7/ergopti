--- tests/support/core/ui/tooltip_facade_world.lua

--- ==============================================================================
--- MODULE: Tooltip Facade Recording World
--- DESCRIPTION:
--- Loads the tooltip facade over two recording owners of the shared canvas. Each
--- call of an owner is recorded, can answer anything, and can run a hook that
--- calls back into the facade, as a native callback does.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

local MODULE = "core.ui.ui.tooltip"
local OWNERS = {
	MODULE, "core.ui.ui.tooltip.config", "core.ui.ui.tooltip.llm", "core.ui.ui.tooltip.hotstring",
	"core.ui.ui.tooltip.renderer", "core.logger.engine.logger",
}

--- Runs a scenario over recording owners. A hook named "llm.hide" runs inside
--- that call, after it is recorded; answers replace the default true.
--- @param callback function Receives the facade and the world.
function M.run(callback)
	helpers.with_fresh_modules(OWNERS, function()
		local world = { calls = {}, errors = {}, hooks = {}, answers = {} }
		local function owner(prefix, names)
			local double = {}
			for _, name in ipairs(names) do
				local label = prefix .. "." .. name
				double[name] = function(...)
					world.calls[#world.calls + 1] = label
					world.last = table.pack(...)
					local hook = world.hooks[label]
					if hook then hook(...) end
					local answer = world.answers[label]
					if answer ~= nil then return answer end
					return true
				end
			end
			return double
		end
		world.llm = owner("llm", { "hide", "hide_silent", "hide_session", "is_visible", "show_predictions", "navigate",
			"set_runtime_guard", "set_navigate_callback", "set_accept_callback", "set_cancel_callback",
			"set_enter_validates", "get_current_index", "make_diff_styled", "reset_timer", "set_chain_start",
			"mark_chain_complete" })
		world.hotstring = owner("hot", { "hide", "hide_forced", "is_visible", "show", "show_stacked", "show_loading",
			"dismiss_silent", "has_visible_rows", "has_visible_lease", "set_standard_canvas_owner" })
		world.config = owner("config", { "setup", "set_timeout", "set_llm_timeout", "set_colorization_enabled",
			"set_category_glyphs_enabled", "set_announcements_enabled", "tint", "glyph", "set_accent_color" })
		package.loaded["core.ui.ui.tooltip.llm"] = world.llm
		package.loaded["core.ui.ui.tooltip.hotstring"] = world.hotstring
		package.loaded["core.ui.ui.tooltip.config"] = world.config
		package.loaded["core.ui.ui.tooltip.renderer"] = owner("renderer", { "set_stack_below_hotstring" })
		local logger = helpers.make_logger_stub()
		logger.error = function(tag, message, ...) world.errors[#world.errors + 1] = { tag, message, ... } end
		package.loaded["core.logger.engine.logger"] = logger
		--- The calls since the last look.
		function world.take()
			local calls = world.calls
			world.calls = {}
			return calls
		end
		callback(require(MODULE), world)
	end)
end

--- Makes a hook run once.
function M.once(world, label, action)
	world.hooks[label] = function(...)
		world.hooks[label] = nil
		return action(...)
	end
end

return M
