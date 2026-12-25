--- tests/unit/diagnostics/ui/healthcheck/test_appleevents_edges.lua

--- ==============================================================================
--- MODULE: AppleEvent Probe And Probe Run Edges (macOS)
--- DESCRIPTION:
--- The probe's log tag, the refusal of a nonce that is not text, and a
--- cancelled run that cancels no watchdog it never held.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.diagnostics.appleevents_world")
local Probes = require("tests.support.core.diagnostics_healthcheck.probes_world")

helpers.describe("AppleEvent probe: tag and nonce", function()
	World.case("logs its start and retirement under its own tag", {}, function(_, world)
		local tags, logger = {}, package.loaded["core.logger.engine.logger"]
		for _, level in ipairs({ "trace", "done" }) do
			logger[level] = function(tag) tags[#tags + 1] = tag end
		end
		world.start(0)
		world.complete(0, World.OK_LINE, "")
		helpers.assert_eq(tags, { "healthcheck.appleevents", "healthcheck.appleevents" })
	end)

	-- An object that answers gsub like a string is still not the native nonce
	local impostor = { gsub = function() return "0123456789abcdef0123456789abcdef" end }
	World.case("starts no native task for a nonce that is not text", { uuid = impostor }, function(_, world)
		world.start(0)
		helpers.assert_eq(#world.tasks, 0)
		helpers.assert_eq(world.replies[1].detail, "native_operation_refused")
	end)
end)

helpers.describe("diagnostics probes: a cancelled run", function()
	Probes.case("cancels no watchdog a settled probe never held", function(module, world)
		local run = Probes.start(module, world)
		-- Every probe answers by its timeout, so only the finishers are left to run
		for index = 1, #world.timers do world.timers[index].callback() end
		helpers.assert_eq(world.published.github_api.result.state, "timeout")
		local scheduler = package.loaded["core.events.timer_scheduler"]
		local cancel, missing = scheduler.cancel, 0
		scheduler.cancel = function(timer)
			if timer == nil then
				missing = missing + 1
				return false
			end
			return cancel(timer)
		end
		run.cancel()
		helpers.assert_eq(missing, 0)
	end)
end)
