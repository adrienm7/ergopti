--- tests/unit/keyboard/engine/install_reports/dialog_world.lua

--- ==============================================================================
--- MODULE: Recorded Dialogs World
--- DESCRIPTION:
--- Loads a menu dialog module over a recording dialog, deferred work queue and
--- log, with translations that echo their key and arguments. The first dialog
--- is the question; the later ones report its outcome.
--- ==============================================================================

local helpers = require("tests.helpers")
local Log = require("tests.support.onboarding.mutation_log")

local M = {}

--- Runs a scenario over one freshly loaded dialog module.
--- @param module_name string Module under test.
--- @param world table Receives `alerts`, `deferred` and `lines`; its `answer` is
---   the button clicked, `refuses_dialog` breaks every dialog after the first
---   and `refuses_defer` refuses the deferred work.
--- @param default_answer string Button clicked when the world names none.
--- @param run function fn(module).
function M.run(module_name, world, default_answer, run)
	local modules = { "core.i18n.engine.i18n", "core.logger.engine.logger", "core.timing.engine.deferred_work",
		"core.ui.engine.dialog_util", module_name }
	helpers.with_fresh_modules(modules, function()
		local logger
		logger, world.lines = Log.new()
		world.alerts, world.deferred = {}, {}
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.i18n.engine.i18n"] = {
			get = function(key) return key end,
			format = function(key, ...) return table.concat({ key, ... }, "|") end,
		}
		package.loaded["core.ui.engine.dialog_util"] = { block_alert = function(...)
			world.alerts[#world.alerts + 1] = { ... }
			if world.refuses_dialog and #world.alerts > 1 then error("no screen", 0) end
			return world.answer or default_answer
		end }
		package.loaded["core.timing.engine.deferred_work"] = { after = function(delay, fn, label)
			world.deferred[#world.deferred + 1] = { delay = delay, run = fn, label = label }
			return not world.refuses_defer
		end }
		run(require(module_name))
	end)
end

return M
