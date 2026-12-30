--- tests/support/layouts/engine/keyboard_layout_scope_stage.lua

--- ==============================================================================
--- MODULE: Keyboard Layout Scope Stage
--- DESCRIPTION:
--- Loads the layout scope over a scripted transaction, number-row owner and
--- layout emulation, so a test decides each answer the scope waits for:
--- whether a write is pending, a rollback accepted, a layout loaded. The real
--- transaction is exercised by tests/unit/settings/scope/.
--- ==============================================================================

local helpers = require("tests.helpers")
local Logged = require("tests.support.layouts.engine.logged_module")

local M = {}

--- The scripted collaborators of one stage, by module name.
--- @param stage table
--- @return table doubles
local function doubles_of(stage)
	local function called(name) stage.calls[#stage.calls + 1] = name end
	local logger, logged = Logged.logger()
	stage.logged = logged
	return {
		["core.logger.engine.shim"] = logger,
		["settings.engine.paths"] = { config = function(name) return "/cfg/" .. name end },
		["settings.engine.scope.registry"] = { register = function(name, probe) stage.probe_name, stage.probe = name, probe end },
		["settings.engine.scope.transaction"] = { new = function(options)
			stage.built[#stage.built + 1] = options
			return {
				apply = function(scope, mode)
					called("apply " .. scope .. " " .. mode)
					if stage.apply == "raise" then error("the disk is gone", 0) end
					return stage.apply[1], stage.apply[2]
				end,
				revert = function() called("revert"); return stage.revert[1], stage.revert[2] end,
				release = function() called("release") end,
				pending = function() return stage.pending end,
				retry_restore = function() called("retry"); return stage.retry end,
			}
		end },
		["layouts.engine.emulation.number_row_live"] = {
			stored = function() return #stage.rows > 1 and table.remove(stage.rows, 1) or stage.rows[1] end,
			available = function() return true, nil end,
			apply_stored = function(on_done)
				stage.loads = stage.loads + 1
				stage.answer = function(ok, code) on_done(ok, "live_apply_failed", "not loaded", code, nil) end
				return stage.dispatched
			end,
		},
		["layouts.engine.registry.emulation"] = { reload_if_started = function() stage.reloads = stage.reloads + 1; return true end },
	}
end

--- Runs a body with a fresh scope over scripted collaborators.
--- @param body function body(Scope, stage). stage holds the answers the test
---   sets (pending, retry, revert, apply, dispatched, rows) and what happened
---   (built, calls, reloads, loads, logged, probe); stage.answer(ok, code) ends
---   the last load.
function M.run(body)
	local stage = { pending = false, retry = true, revert = { true }, apply = { true }, dispatched = true,
		built = {}, calls = {}, reloads = 0, loads = 0,
		rows = { { order = "digits", edges = true }, { order = "native", edges = false } } }
	local doubles, previous = doubles_of(stage), {}
	for name, double in pairs(doubles) do previous[name], package.loaded[name] = package.loaded[name], double end
	local ok, problem = xpcall(function()
		body(helpers.fresh_module("layouts.engine.keyboard_layout_scope"), stage)
	end, debug.traceback)
	for name in pairs(doubles) do package.loaded[name] = previous[name] end
	if not ok then error(problem, 0) end
end

--- A settlement callback that keeps each answer it gets.
--- @return table answers
--- @return function done
function M.answers()
	local answers = {}
	return answers, function(ok, detail) answers[#answers + 1] = { ok, detail } end
end

return M
