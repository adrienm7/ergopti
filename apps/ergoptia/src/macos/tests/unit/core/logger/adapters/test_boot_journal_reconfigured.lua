--- tests/unit/core/logger/adapters/test_boot_journal_reconfigured.lua

--- ==============================================================================
--- MODULE: Boot Journal Reconfigured
--- DESCRIPTION:
--- Proves that replacing the seams of the journal also forgets that the user's
--- log folder was ready, so the launcher log receives the lines again.
---
--- WHY:
--- A scenario that inherits a ready folder writes nothing to the launcher log,
--- and a test of the early boot would then pass or fail with the order it runs in.
--- ==============================================================================

local helpers = require("tests.helpers")

local LOGGER = "core.logger.engine.logger"

helpers.describe("boot journal: seams replaced after the log folder was ready", function()
	helpers.it("writes to the launcher log again", function()
		helpers.with_fresh_modules({ "core.logger.adapters.boot_journal", LOGGER }, function()
			package.loaded[LOGGER] = { redact_message = function(text) return text end }
			local journal = require("core.logger.adapters.boot_journal")
			local opened = {}
			journal.set_user_log_ready(true)
			journal.configure_for_tests({
				fallback_path = "/boot.log",
				clock = function() return "T" end,
				getenv = function() return "/launcher.log" end,
				open = function(path) opened[#opened + 1] = path; return nil, "refused" end,
			})
			journal.append("INFO", "text")
			helpers.assert_eq(opened, { "/boot.log", "/launcher.log" })
		end)
	end)
end)

return true
