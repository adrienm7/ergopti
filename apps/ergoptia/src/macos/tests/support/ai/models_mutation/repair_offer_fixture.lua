--- tests/support/ai/models_mutation/repair_offer_fixture.lua

--- ==============================================================================
--- MODULE: MLX Repair Offer Scenarios
--- DESCRIPTION:
--- Loads the real MLX repair offer over its recording doubles, so a test can
--- assert the exact calls, arguments, logs and state it produces.
--- ==============================================================================

local helpers = require("tests.helpers")
local Doubles = require("tests.support.ai.models_mutation.repair_offer_doubles")

local M = {}

local LOG_TAG = "menu_llm.mlx_repair_offer"
M.LOG_PATH = Doubles.LOG_PATH
M.VENV = Doubles.VENV

local OWNED = {
	"core.logger.engine.logger", "ai.engine.local_servers.mlx_bootstrap_diagnosis", "core.fs.engine.paths",
	"core.fs.adapters.file_system", "core.network.engine.failure", "core.process.adapters.shell_runner",
	"ai.engine.local_servers.mlx_deps_checker", "core.i18n.engine.i18n", "ai.ui.menu.runtime_install_offer",
	"ai.ui.menu", "core.ui.engine.dialog_util", "core.ui.engine.notifications",
	"core.timing.engine.deferred_work", "ai.ui.python_runtime_offer", "ai.ui.menu.models.mlx_repair_offer",
}





-- ============================
-- ============================
-- ======= 2/ Scenarios =======
-- ============================
-- ============================

--- Runs the oldest scheduled callback.
--- @param world table
function M.step(world)
	table.remove(world.deferred, 1).callback()
end

--- Offers one cause and runs its deferred dialog.
--- @param offer table Module under test.
--- @param world table
--- @param cause table|nil
function M.present(offer, world, cause)
	helpers.assert_eq(offer.offer(cause), true)
	M.step(world)
end

--- Lists the recorded logs of one level as their formatted messages.
--- @param world table
--- @param level string
--- @return table messages
function M.logged(world, level)
	local out = {}
	for _, entry in ipairs(world.logs) do
		helpers.assert_eq(entry[2], LOG_TAG)
		if entry[1] == level then out[#out + 1] = entry[3] end
	end
	return out
end

--- Runs a scenario against a freshly loaded offer and fresh doubles.
--- @param body function Receives (offer, world).
--- @return function test
function M.scenario(body)
	return function()
		local real_failure = require("core.network.engine.failure")
		helpers.with_fresh_modules(OWNED, function()
			local world = Doubles.new_world()
			Doubles.install(world, real_failure)
			body(require("ai.ui.menu.models.mlx_repair_offer"), world)
		end)
	end
end

return M
