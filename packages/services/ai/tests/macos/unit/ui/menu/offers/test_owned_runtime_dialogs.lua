--- tests/unit/ai/ui/menu/offers/test_owned_runtime_dialogs.lua

--- ==============================================================================
--- MODULE: Owned Runtime Offer Dialogs
--- DESCRIPTION:
--- What the user reads and what runs behind each button of the install and
--- service-repair offers (ai/ui/owned_runtime_install.lua): every dialog with
--- its exact texts, buttons and style, the attempt journal, the retry, and the
--- refusal of an incomplete facade before any side effect.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.ui.menu.offers_world")

local TAG = "owned_runtime_install"
local LOG_HINT = "\n\nkarabiner.install_progress.log_hint|" .. World.LOG_PATH
local RETRY = "karabiner.install_progress.retry"

--- Runs a scenario over a fresh offer module and progress owner.
--- @param scenario function Receives (Offer, world).
local function with_offer(scenario)
	World.run({ "ai.ui.owned_runtime_install", "keyboard.engine.runtime.install_progress" }, function(world)
		scenario(require("ai.ui.owned_runtime_install"), world)
	end)
end

--- A dialog script that clicks the first button.
local function accept(_, _, first) return first end

--- A journal that keeps every write.
--- @param record table|nil Record of an earlier attempt.
--- @return table journal
--- @return table writes
local function journal_over(record)
	local writes = {}
	return {
		read = function() return record end,
		write = function(count, outcome)
			record = { count = count, outcome = outcome }
			writes[#writes + 1] = count .. ":" .. outcome
			return true
		end,
	}, writes
end

--- A facade whose install answers with the given outcome.
--- @param answers table Each call's { ok, reason }.
--- @return table remap
--- @return table calls Names of the operations run.
local function install_facade(answers)
	local calls = {}
	return {
		install_owned_runtime = function(on_done)
			calls[#calls + 1] = "install"
			local answer = answers[#calls]
			on_done(answer[1], answer[2])
			return true
		end,
		owned_runtime_status = function() return { state = "ready" } end,
		OWNED_INSTALL_REASONS = {},
	}, calls
end

local function never() error("must not be called") end

helpers.describe("Owned runtime offer: confirmation", function()
	helpers.it("asks with the install's texts and runs nothing on « Later »", function()
		with_offer(function(Offer, world)
			world.on_alert = function(_, _, _, second) return second end
			local journal, writes = journal_over(nil)
			local remap, calls = install_facade({})
			helpers.assert_eq(Offer.open(remap, never, journal), false)
			helpers.assert_eq(world.alerts, { { "karabiner.owned_install.title", "karabiner.owned_install.body",
				"karabiner.owned_install.confirm", "common.later", "informational" } })
			helpers.assert_eq(calls, {})
			helpers.assert_eq(writes, {})
			helpers.assert_eq(world.take_logs(TAG), { "info: Owned runtime install postponed." })
		end)
	end)

	helpers.it("asks with the repair's texts and never touches the install journal", function()
		with_offer(function(Offer, world)
			world.on_alert = accept
			local reloads = 0
			helpers.assert_eq(Offer.open_repair({
				repair_owned_runtime = function(on_done) on_done(true); return true end,
				owned_install_journal = never,
			}, function() reloads = reloads + 1 end), true)
			helpers.assert_eq(world.alerts[1], { "karabiner.owned_repair.title", "karabiner.owned_repair.body",
				"karabiner.owned_repair.confirm", "common.later", "informational" })
			helpers.assert_eq(reloads, 0, "the reload waits for the user to read the result")
			helpers.assert_eq(world.fire(), 0)
			helpers.assert_eq(world.alerts[2], { "karabiner.owned_repair.title", "karabiner.owned_repair.done",
				"common.ok" })
			helpers.assert_eq(reloads, 1)
			helpers.assert_eq(world.take_logs(TAG), {
				"info: Owned runtime service repair confirmed by the user.",
				"info: Showing the owned runtime service repair result of this run: done.",
			})
		end)
	end)

	helpers.it("refuses an incomplete facade before any dialog, naming what is missing at the caller", function()
		with_offer(function(Offer, world)
			local prefix = "test_owned_runtime_dialogs%.lua:%d+: owned_runtime_install: remap must provide "
			local complete = { install_owned_runtime = never, owned_runtime_status = never, OWNED_INSTALL_REASONS = {} }
			local function without(field)
				local remap = {}
				for name, value in pairs(complete) do if name ~= field then remap[name] = value end end
				return remap
			end
			local attempt = { count = 1, outcome = "failed" }
			for _, case in ipairs({
				{ nil, "install_owned_runtime$" },
				{ without("install_owned_runtime"), "install_owned_runtime$" },
				{ without("owned_runtime_status"), "owned_runtime_status and OWNED_INSTALL_REASONS$" },
				{ without("OWNED_INSTALL_REASONS"), "owned_runtime_status and OWNED_INSTALL_REASONS$" },
			}) do
				local plain = World.failure_of(function() local started = Offer.open(case[1]); return started end)
				helpers.assert_true(plain:find(prefix .. case[2]) ~= nil, plain)
				local after = World.failure_of(function()
					local started = Offer.open_after_attempt(case[1], attempt)
					return started
				end)
				helpers.assert_true(after:find(prefix .. case[2]) ~= nil, after)
			end
			local repair = World.failure_of(function() local started = Offer.open_repair(complete); return started end)
			helpers.assert_true(repair:find(prefix .. "repair_owned_runtime$") ~= nil, repair)
			helpers.assert_eq(world.alerts, {})
		end)
	end)
end)

helpers.describe("Owned runtime offer: a failed operation", function()
	helpers.it("shows the reason and the log file, and « Retry » runs it again without asking", function()
		with_offer(function(Offer, world)
			world.on_alert = accept
			local journal, writes = journal_over({ count = 4, outcome = "failed" })
			local remap, calls = install_facade({ { false, "install_failed" }, { false, "install_cancelled" } })
			helpers.assert_eq(Offer.open(remap, never, journal), true)
			helpers.assert_eq(writes, { "5:running", "5:failed" })
			helpers.assert_eq(#world.alerts, 1, "no modal runs inside the task callback")
			helpers.assert_eq(world.fire(), 0)
			helpers.assert_eq(world.alerts[2], { "karabiner.owned_install.title",
				"karabiner.owned_install.failed|karabiner.owned_runtime_reason.failed" .. LOG_HINT,
				RETRY, "common.later", "warning" })
			helpers.assert_eq(calls, { "install", "install" })
			helpers.assert_eq(writes, { "5:running", "5:failed", "6:running", "6:cancelled" })
			helpers.assert_eq(#world.timers, 0, "a closed administrator prompt shows nothing")
			helpers.assert_eq(#world.alerts, 2)
			helpers.assert_eq(world.take_logs(TAG), {
				"info: Owned runtime install confirmed by the user.",
				"info: Showing the owned runtime install result of this run: install_failed.",
				"info: Owned runtime install retried by the user after install_failed.",
			})
		end)
	end)

	helpers.it("runs nothing more when its result dialog is closed", function()
		with_offer(function(Offer, world)
			world.on_alert = accept
			local remap, calls = install_facade({ { false, "install_failed" } })
			Offer.open(remap, never, (journal_over(nil)))
			world.on_alert = function(_, _, _, second) return second end
			world.fire()
			helpers.assert_eq(calls, { "install" })
			helpers.assert_eq(#world.timers, 0)
		end)
	end)

	helpers.it("keeps each pending result's own text", function()
		with_offer(function(Offer, world)
			world.on_alert = accept
			local remap = install_facade({ { false, "install_failed" }, { false, "install_refused" } })
			Offer.open(remap, never)
			Offer.open(remap, never)
			world.on_alert = nil
			world.fire()
			world.fire()
			helpers.assert_eq({ world.alerts[3][2], world.alerts[4][2] }, {
				"karabiner.owned_install.failed|karabiner.owned_runtime_reason.failed" .. LOG_HINT,
				"karabiner.owned_install.failed|karabiner.owned_runtime_reason.refused" .. LOG_HINT,
			})
		end)
	end)
end)

helpers.describe("Owned runtime offer: a failed operation, part 2", function()
	helpers.it("says what to do next instead of the reason when the offer has its own text for it", function()
		for _, case in ipairs({
			{ "install_cleanup_pending", "karabiner.owned_install.failed_cleanup_pending" },
			{ "install_busy", "karabiner.owned_install.failed_busy" },
		}) do
			with_offer(function(Offer, world)
				world.on_alert = accept
				Offer.open((install_facade({ { false, case[1] } })), never, (journal_over(nil)))
				world.on_alert = nil
				world.fire()
				helpers.assert_eq(world.alerts[2][2], case[2] .. LOG_HINT)
			end)
		end
		with_offer(function(Offer, world)
			world.on_alert = accept
			Offer.open_repair({ repair_owned_runtime = function(on_done) on_done(false, "install_busy"); return true end }, never)
			world.on_alert = nil
			world.fire()
			helpers.assert_eq(world.alerts[2][2],
				"karabiner.owned_repair.failed|karabiner.owned_runtime_reason.unknown" .. LOG_HINT,
				"the repair has no text of its own for a busy helper")
		end)
	end)

	helpers.it("reports an operation the facade refuses to start as not offered", function()
		with_offer(function(Offer, world)
			world.on_alert = accept
			local journal, writes = journal_over(nil)
			helpers.assert_eq(Offer.open({ install_owned_runtime = function() return false end,
				owned_runtime_status = never, OWNED_INSTALL_REASONS = {} }, never, journal), false)
			helpers.assert_eq(writes, { "1:running", "1:failed" })
			world.on_alert = nil
			world.fire()
			helpers.assert_eq(world.alerts[2][2],
				"karabiner.owned_install.failed|karabiner.owned_runtime_reason.not_offered" .. LOG_HINT)
		end)
	end)

	helpers.it("logs a result no timer can show, and still reloads after a repair that worked", function()
		with_offer(function(Offer, world)
			world.on_alert = accept
			world.timer_committed = false
			local reloads, outcome = 0, true
			local remap = { repair_owned_runtime = function(on_done) on_done(outcome, "install_failed"); return true end }
			local function reload() reloads = reloads + 1 end
			Offer.open_repair(remap, reload)
			helpers.assert_eq(reloads, 1)
			helpers.assert_eq(#world.alerts, 1)
			helpers.assert_eq(world.take_logs(TAG)[3],
				"error: The owned runtime service repair result could not be shown to the user.")
			helpers.assert_eq(world.take_logs("deferred_work"),
				{ "error: Deferred work 'owned_runtime_install.report' did not commit: timer refused." })
			outcome = false
			Offer.open_repair(remap, reload)
			helpers.assert_eq(reloads, 1, "a failed repair never reloads")
		end)
	end)
end)

helpers.describe("Owned runtime offer: the attempt journal", function()
	helpers.it("comes from the facade unless the caller brings its own", function()
		with_offer(function(Offer, world)
			world.on_alert = accept
			local own, own_writes = journal_over(nil)
			local given, given_writes = journal_over({ outcome = "failed" })
			local remap = install_facade({ { false, "install_cancelled" }, { false, "install_cancelled" } })
			remap.owned_install_journal = function() return own end
			Offer.open(remap, never)
			helpers.assert_eq(own_writes, { "1:running", "1:cancelled" })
			Offer.open(remap, never, given)
			helpers.assert_eq(given_writes, { "1:running", "1:cancelled" }, "a record without a count counts from one")
			helpers.assert_eq(#own_writes, 2)
		end)
	end)

	helpers.it("is optional, and a write it refuses is logged without stopping the install", function()
		with_offer(function(Offer, world)
			world.on_alert = accept
			local remap, calls = install_facade({ { false, "install_cancelled" }, { false, "install_cancelled" } })
			helpers.assert_eq(Offer.open(remap, never), true)
			helpers.assert_eq(world.take_logs(TAG), { "info: Owned runtime install confirmed by the user." })
			helpers.assert_eq(Offer.open(remap, never, {
				read = function() return nil end, write = function() return false end,
			}), true)
			helpers.assert_eq(calls, { "install", "install" })
			helpers.assert_eq(world.take_logs(TAG), {
				"info: Owned runtime install confirmed by the user.",
				"error: The owned runtime install attempt 1 (running) could not be journaled.",
				("error: The owned runtime install attempt 1 (%s) could not be journaled."):format("cancelled"),
			})
		end)
	end)

	helpers.it("explains each outcome of an earlier attempt, except a closed prompt", function()
		with_offer(function(Offer)
			helpers.assert_eq(Offer.OUTCOME,
				{ RUNNING = "running", FAILED = "failed", INSTALLED = "installed", CANCELLED = "cancelled" })
			helpers.assert_eq(Offer.attempt_text({ outcome = "running" }), "karabiner.owned_install.previous.interrupted")
			helpers.assert_eq(Offer.attempt_text({ outcome = "failed" }), "karabiner.owned_install.previous.failed")
			helpers.assert_eq(Offer.attempt_text({ outcome = "installed" }), "karabiner.owned_install.previous.installed")
			helpers.assert_nil(Offer.attempt_text({ outcome = "cancelled" }))
			helpers.assert_nil(Offer.attempt_text(nil))
			helpers.assert_nil(Offer.attempt_text("failed"))
		end)
	end)

	helpers.it("shows the earlier attempt with the log file and installs only on « Retry »", function()
		with_offer(function(Offer, world)
			local attempt = { count = 2, outcome = "running" }
			local journal, writes = journal_over(attempt)
			local remap, calls = install_facade({ { false, "install_cancelled" } })
			world.on_alert = function(_, _, _, second) return second end
			helpers.assert_eq(Offer.open_after_attempt(remap, attempt, never, journal), false)
			helpers.assert_eq(world.alerts, { { "karabiner.owned_install.title",
				"karabiner.owned_install.previous_attempt|2|karabiner.owned_install.previous.interrupted" .. LOG_HINT,
				RETRY, "common.later", "warning" } })
			helpers.assert_eq(calls, {})
			helpers.assert_eq(writes, {})
			world.on_alert = accept
			helpers.assert_eq(Offer.open_after_attempt(remap, attempt, never, journal), true)
			helpers.assert_eq(#world.alerts, 2, "« Retry » is the consent")
			helpers.assert_eq(calls, { "install" })
			helpers.assert_eq(writes, { "3:running", "3:cancelled" })
			helpers.assert_eq(world.take_logs(TAG), {
				"info: Owned runtime install retry after attempt 2 (running) postponed.",
				"info: Owned runtime install retried by the user after attempt 2 (running).",
			})
			local refusal = World.failure_of(function() Offer.open_after_attempt(remap, { count = 1, outcome = "cancelled" }) end)
			helpers.assert_eq((refusal:gsub("^%S+%.lua:%d+: ", "")),
				"owned_runtime_install.open_after_attempt(): the attempt needs no explanation")
			helpers.assert_eq(#world.alerts, 2)
		end)
	end)
end)

helpers.describe("Owned runtime offer: refusal sentences", function()
	helpers.it("gives each reason its own sentence, by family for the other install parts", function()
		with_offer(function(Offer)
			local PREFIX = "karabiner.owned_runtime_reason."
			local Errors = require("keyboard.adapters.runtime.install").REASON
			for name, sentence in pairs({
				LAUNCHER = "launcher", REFUSED = "refused", FAILED = "failed", UNANSWERED = "unanswered",
				ACTIVATE = "activation", DRIVER = "driver", NOT_OFFERED = "not_offered",
				REPAIR_PENDING = "repair_pending", LAUNCHER_UNSIGNED = "launcher_unsigned",
				LAUNCHER_SIGNATURE = "launcher_signature", LAUNCHER_IDENTITY = "launcher_identity",
				LAUNCHER_CHANGED = "launcher_changed", LAUNCHER_LOCATION = "launcher_location",
				LAUNCHER_TRANSLOCATED = "launcher_translocated", NOT_ADMITTED = "not_admitted",
				UNCONFIRMED = "unconfirmed",
			}) do
				helpers.assert_eq(Offer.reason_sentence(Errors[name]), PREFIX .. sentence, name)
				helpers.assert_eq(Offer.REASON_TEXT[Errors[name]], PREFIX .. sentence, name)
			end
			for reason, sentence in pairs({
				artifact_x = "download", artifact_ = "download", artifact = "unknown",
				vhid_update_x = "driver", vhid_update = "unknown",
				approval_x = "activation", approval = "unknown",
				something_new = "unknown",
			}) do
				helpers.assert_eq(Offer.reason_sentence(reason), PREFIX .. sentence, reason)
			end
			helpers.assert_eq(Offer.reason_sentence(nil), PREFIX .. "unknown")
			helpers.assert_eq(Offer.reason_sentence(false), PREFIX .. "unknown")
		end)
	end)
end)
