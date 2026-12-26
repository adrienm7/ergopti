--- tests/unit/ai/ui/menu/ollama/test_pull_failure_logged.lua

--- =============================================================================
--- MODULE: Ollama Pull Failure Logging Regression
--- DESCRIPTION:
--- A model pull that failed after its progress reached 100% (a digest or
--- manifest error printed last) showed an error to the user and left no line
--- in the log (field session 2026-10-27). Every failed pull now logs an ERROR
--- with its exit code and the last line the pull printed. A digest mismatch
--- (Ollama has already deleted the bad layer) is pulled once more, then fails
--- with its own named reason (field run 2026-10-31).
--- =============================================================================

local helpers = require("tests.helpers")

local with_fixture = require("tests.support.ai.ollama.ollama_pull_fixture").with_fixture

local function joined_errors(fixture)
	return table.concat(fixture.error_records, " | ")
end

--- Delivers the newest scheduled one-shot timer as TimerScheduler would.
--- @param f table Fixture.
local function deliver_last_timer(f)
	local handle = f.timers[#f.timers]
	helpers.assert_not_nil(handle, "a retry timer was scheduled")
	handle.timer = nil
	return handle.callback()
end

local DIGEST_FAILURE = "OLLAMA_PULL_STATUS verifying_digest\nOLLAMA_PULL_ERROR digest_mismatch\nOLLAMA_PULL_OUTCOME error_row\n"

helpers.describe("Ollama pull failure logging", function()
	helpers.it("pulls once more after a digest mismatch, then names the mismatch (ollama-digest-mismatch-retry)", function()
		with_fixture({}, function(f)
			local successes, cancels = 0, 0
			helpers.assert_true(f.manager.pull_model("granite4:350m-h", "granite4:350m-h",
				function() successes = successes + 1; return true end,
				function() cancels = cancels + 1; return true end,
				{ is_current = function() return true end }))
			f.pulls[1].on_done(1, DIGEST_FAILURE, "")
			helpers.assert_eq(cancels, 0, "the first mismatch is retried, not settled as a failure")
			helpers.assert_true(deliver_last_timer(f), "the retry starts")
			helpers.assert_eq(#f.pulls, 2, "Ollama removed the bad layer: a second pull downloads it afresh")
			helpers.assert_eq(f.notifications(), 0, "no failure is announced before the retry ends")

			f.pulls[2].on_done(1, DIGEST_FAILURE, "")
			helpers.assert_eq(#f.pulls, 2, "a second mismatch is not retried again")
			helpers.assert_eq(cancels, 1, "the second mismatch settles the pull as failed")
			local record = f.notification_records[#f.notification_records]
			helpers.assert_not_nil(record, "the failure is announced")
			helpers.assert_eq(record[2], "ollama.digest_mismatch", "the notice names the mismatch")
			helpers.assert_eq(successes, 0)
		end)
	end)

	-- Maintainer report 2026-12-18: an offline Mac got an ERROR line and an
	-- error notice for a model pull although nothing had failed. The pull's
	-- network report now picks the surface from its kind.
	for _, case in ipairs({
		{ kind = "offline", cause = "unreachable", level = "info" },
		{ kind = "error", cause = "certificate", level = "error" },
	}) do
		helpers.it("offline-model-download: a " .. case.cause .. " pull is announced at " .. case.level, function()
			local real = require("ai.engine.api.opaque_network_admission")
			local port = setmetatable({
				new = function()
					return { push = function() end, finish = function() return { synthetic = true } end }
				end,
				report = function()
					return { cause = case.cause, kind = case.kind, message_key = "network.failure." .. case.cause }
				end,
			}, { __index = real })
			with_fixture({ network_admission = port }, function(f)
				helpers.assert_true(f.manager.pull_model("granite4:350m-h", "granite4:350m-h",
					function() return true end, function() return true end,
					{ is_current = function() return true end }))
				f.pulls[1].on_done(1, "Error: pull model manifest: dial tcp: lookup registry.ollama.ai: no such host\n", "")
				local record = f.notification_records[#f.notification_records]
				helpers.assert_not_nil(record, "the failure is announced")
				helpers.assert_eq(record[2], "network.failure." .. case.cause, "the notice names the cause")
				helpers.assert_eq(record[3], case.level)
				local logged_error = false
				for _, line in ipairs(f.error_records) do
					if line:find("The Ollama pull of", 1, true) then logged_error = true end
				end
				helpers.assert_eq(logged_error, case.level == "error", "only a fault is an ERROR")
				if case.level == "info" then
					local calm = false
					for _, line in ipairs(f.info_records) do
						if line:find("found no network", 1, true) then calm = true end
					end
					helpers.assert_true(calm, "an offline Mac is logged at INFO")
				end
			end)
		end)
	end

	-- OLL-14: a pull that filled the disk showed the generic download failure.
	helpers.it("a pull that fills the disk names the full disk (ollama-pull-disk-full)", function()
		with_fixture({}, function(f)
			local cancels = 0
			helpers.assert_true(f.manager.pull_model("granite4:350m-h", "granite4:350m-h",
				function() return true end, function() cancels = cancels + 1; return true end,
				{ is_current = function() return true end }))
			f.pulls[1].on_done(1, "OLLAMA_PULL_STATUS downloading\nOLLAMA_PULL_ERROR no_space\nOLLAMA_PULL_OUTCOME error_row\n", "")
			helpers.assert_eq(#f.pulls, 1, "a full disk is not pulled again")
			helpers.assert_eq(cancels, 1)
			local record = f.notification_records[#f.notification_records]
			helpers.assert_not_nil(record, "the failure is announced")
			helpers.assert_eq(record[2], "ollama.pull_error.disk_full", "the notice names the full disk")
			helpers.assert_eq(record[3], "error", "a full disk stays an error notice")
		end)
	end)

	-- Maintainer report 2026-12-18: without a network receipt, the managed pull's
	-- own class names the missing network, calmly as the receipt would.
	helpers.it("offline-model-download: a managed pull that finds no host is announced at info", function()
		with_fixture({}, function(f)
			local cancels = 0
			helpers.assert_true(f.manager.pull_model("granite4:350m-h", "granite4:350m-h",
				function() return true end, function() cancels = cancels + 1; return true end,
				{ is_current = function() return true end }))
			f.pulls[1].on_done(1, "OLLAMA_PULL_STATUS pulling_manifest\nOLLAMA_PULL_ERROR dns\nOLLAMA_PULL_OUTCOME error_row\n", "")
			helpers.assert_eq(#f.pulls, 1, "a missing network is not pulled again")
			helpers.assert_eq(cancels, 1)
			local record = f.notification_records[#f.notification_records]
			helpers.assert_not_nil(record, "the failure is announced")
			helpers.assert_eq(record[2], "ollama.pull_error.offline", "the notice names the missing network")
			helpers.assert_eq(record[3], "info", "a missing network is no error notice")
			for _, line in ipairs(f.error_records) do
				helpers.assert_true(not line:find("The Ollama pull of", 1, true), "a missing network is no ERROR: " .. line)
			end
			local calm = false
			for _, line in ipairs(f.info_records) do
				if line:find("found no network", 1, true) and line:find("dns", 1, true) then calm = true end
			end
			helpers.assert_true(calm, "an offline Mac is logged at INFO with its class")
		end)
	end)

	helpers.it("another pull class keeps the generic download failure (ollama-pull-disk-full)", function()
		with_fixture({}, function(f)
			helpers.assert_true(f.manager.pull_model("granite4:350m-h", "granite4:350m-h",
				function() return true end, function() return true end,
				{ is_current = function() return true end }))
			f.pulls[1].on_done(1, "OLLAMA_PULL_STATUS downloading\nOLLAMA_PULL_ERROR max_retries\nOLLAMA_PULL_OUTCOME error_row\n", "")
			local record = f.notification_records[#f.notification_records]
			helpers.assert_not_nil(record, "the failure is announced")
			helpers.assert_eq(record[2], "ollama.download_error")
		end)
	end)

	-- Field run 2026-11-01: the log kept "OLLAMA_PULL_OUTCOME error_row", the
	-- worker's closing summary, and lost the class printed just before it.
	helpers.it("logs the error class and the stage of a managed pull, not its closing outcome (ollama-pull-class-logged)", function()
		with_fixture({}, function(f)
			helpers.assert_true(f.manager.pull_model("granite4:350m-h", "granite4:350m-h",
				function() return true end, function() return true end,
				{ is_current = function() return true end }))
			f.pulls[1].on_done(1, "OLLAMA_PULL_STATUS verifying_digest\nOLLAMA_PULL_STATUS writing_manifest\n"
				.. "OLLAMA_PULL_ERROR manifest\nOLLAMA_PULL_OUTCOME error_row\n", "")
			local errors = joined_errors(f)
			helpers.assert_true(errors:find("OLLAMA_PULL_ERROR manifest after writing_manifest", 1, true) ~= nil, errors)
		end)
	end)

	helpers.it("logs the exit code and the last printed line of a pull failing after 100%", function()
		with_fixture({}, function(f)
			helpers.assert_true(f.manager.pull_model("model-A", "model-A",
				function() return true end, function() return true end,
				{ is_current = function() return true end }))
			local task = f.pulls[1]
			task.on_done(1, "pulling manifest\nverifying sha256 digest 100%\n",
				"Error: digest mismatch, file must be downloaded again\n")
			local errors = joined_errors(f)
			helpers.assert_true(errors:find("code 1", 1, true) ~= nil,
				"the failed pull must log its exit code: " .. errors)
			helpers.assert_true(errors:find("digest mismatch", 1, true) ~= nil,
				"the failed pull must log the cause it printed last: " .. errors)
		end)
	end)
end)
