--- tests/unit/ai/ui/menu/offers/test_owned_runtime_update_results.lua

--- ==============================================================================
--- MODULE: Owned Runtime Update Results
--- DESCRIPTION:
--- What the user reads once the update of an outdated keyboard component has
--- run: the success, each refusal, and the request for Accessibility announced
--- in its own paragraph.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.ui.menu.offers_world")

local TAG = "owned_runtime_install"
local LOG_HINT = "\n\nkarabiner.install_progress.log_hint|" .. World.LOG_PATH
local CONFIRM = "karabiner.owned_update.confirm"

--- Confirms the update whose install answers `ok, reason`, then shows its result.
--- @param ok boolean
--- @param reason string|nil
--- @param permission_due boolean
--- @param check function Receives (world).
local function update(ok, reason, permission_due, check)
	World.run({ "ai.ui.owned_runtime_install", "keyboard.engine.runtime.install_progress" }, function(world)
		world.on_alert = function(_, _, first, second) if first == CONFIRM then return first end; return second end
		local Offer = require("ai.ui.owned_runtime_install")
		Offer.open_update({
			install_owned_runtime = function(on_done) on_done(ok, reason); return true end,
			owned_runtime_status = function() return { state = "ready" } end,
			OWNED_INSTALL_REASONS = {},
			readmit_owned_runtime = function() return true end,
		}, permission_due)
		world.fire()
		check(world)
	end)
end

helpers.describe("Owned runtime update: what the user reads", function()
	helpers.it("announces the Accessibility request in a paragraph of its own", function()
		update(true, nil, true, function(world)
			helpers.assert_eq(world.alerts[1], { "karabiner.owned_update.title",
				"karabiner.owned_update.body\n\nkarabiner.owned_update.permission", CONFIRM, "common.later",
				"informational" })
		end)
	end)

	helpers.it("says the component is installed, under the title of what happened", function()
		update(true, nil, false, function(world)
			helpers.assert_eq(world.alerts[2],
				{ "karabiner.owned_install.done_title", "karabiner.owned_install.done", "common.ok" })
			local logged = table.concat(world.take_logs(TAG), "\n")
			helpers.assert_contains(logged, "info: Owned runtime update confirmed by the user.")
		end)
	end)

	for _, case in ipairs({
		{ reason = "install_failed", body = "karabiner.owned_install.failed|karabiner.owned_runtime_reason.failed" },
		{ reason = "install_cleanup_pending", body = "karabiner.owned_install.failed_cleanup_pending" },
		{ reason = "install_busy", body = "karabiner.owned_install.failed_busy" },
	}) do
		helpers.it("explains the refusal " .. case.reason, function()
			update(false, case.reason, false, function(world)
				helpers.assert_eq(world.alerts[2], { "karabiner.owned_update.title", case.body .. LOG_HINT,
					"karabiner.install_progress.retry", "common.later", "warning" })
			end)
		end)
	end
end)
