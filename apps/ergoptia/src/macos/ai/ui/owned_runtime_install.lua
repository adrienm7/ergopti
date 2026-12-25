--- ai/ui/owned_runtime_install.lua

--- ==============================================================================
--- MODULE: Owned Runtime Install Offer
--- DESCRIPTION:
--- Asks the user to install Ergopti's own Karabiner runtime (ADR 011, WP8),
--- then says what happened and admits the runtime again in place after a
--- success, so the owner admits it or names the driver approval macOS still
--- waits for, without restarting the app.
---
--- FEATURES & RATIONALE:
--- 1. Explicit Confirmation: nothing runs before the click, and the dialog
---    says that macOS asks for an administrator password and may then ask to
---    allow the driver in System Settings.
--- 2. The Remap Bridge Acts: the launcher role, the helper and the driver
---    activation belong to keyboard/adapters/runtime/install.lua through the
---    facade; this module only asks, reports and reloads.
--- 3. Deferred Report: the outcome arrives from a task callback, where no
---    modal dialog may run, so the report goes through the timer scheduler.
--- 4. A Cancelled Prompt Is Not An Error: closing the administrator prompt
---    changes nothing and shows nothing.
--- 5. Service Repair: « Réparer le service » (MRT-004) asks and reports the
---    same way for an installed runtime whose service is not loaded, with its
---    own texts and the facade's repair_owned_runtime.
--- 6. Actionable Failures: an install left half-way, or stopped because
---    another one is running, says what to do next (field report 2026-11-24).
--- 7. Retry And Log: a failure dialog offers « Retry », which runs the same
---    operation again without asking twice, and names the log file; the steps
---    themselves show in the progress window of
---    keyboard/ui/runtime_install_progress.lua (field report 2026-12-16).
--- 9. No Restart, No Loop (field report 2026-12-18: « it installs, then the app
---    restarts, then it asks me to install again »): a success admits the
---    runtime in place instead of reloading, since the offer only exists while
---    this launch's single-use capture is unspent. Every confirmed attempt is
---    written to a journal before it runs; the Tap-Holds row, the only door to
---    the install (no launch offers it, maintainer 2026-12-19), shows what
---    became of an earlier attempt, with the log path and « Retry », instead of
---    the plain offer.
--- 10. Admission In The Step Log: the in-place admission continues the
---    install's progress session, and the driver approval macOS may wait for
---    takes it over, so the window's step log shows both (field report
---    2026-12-21: they were only in the menu bar and the Tap-Holds title).
--- 8. Localized Reasons Only: every other refusal shows its own sentence in
---    the user's language (M.reason_sentence, the progress window's too). The
---    technical detail, English by contract, stays in the log the install
---    module writes; the dialog once showed it inside the French text (field
---    report 2026-12-16).
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.logger")
local i18n   = require("core.i18n.engine.i18n")

local LOG = "owned_runtime_install"

-- The reasons of keyboard/adapters/runtime/install.lua this module acts on.
local REASON = require("keyboard.adapters.runtime.install").REASON

--- The outcomes an attempt journal records.
M.OUTCOME = { RUNNING = "running", FAILED = "failed", INSTALLED = "installed", CANCELLED = "cancelled" }

-- The sentence of each outcome a later launch reports. Each key is spelt whole.
local OUTCOME_TEXT = {
	running = "karabiner.owned_install.previous.interrupted",
	failed = "karabiner.owned_install.previous.failed",
	installed = "karabiner.owned_install.previous.installed",
}




-- =====================================
-- ======= 1/ Internal helpers =========
-- =====================================

-- The failure text a reason has instead of the plain one, when its offer
-- defines it: what to do after an install left half-way or met another one.
local FAILED_TEXT_BY_REASON = {
	[REASON.CLEANUP_PENDING] = "failed_cleanup_pending",
	[REASON.BUSY] = "failed_busy",
}

-- The localized sentence of each refusal; a reason outside the table reads as
-- unexpected. Each key is spelt whole, so the translation audit sees it in use.
local REASON_TEXT = {
	[REASON.LAUNCHER] = "karabiner.owned_runtime_reason.launcher",
	[REASON.REFUSED] = "karabiner.owned_runtime_reason.refused",
	[REASON.FAILED] = "karabiner.owned_runtime_reason.failed",
	[REASON.UNANSWERED] = "karabiner.owned_runtime_reason.unanswered",
	[REASON.ACTIVATE] = "karabiner.owned_runtime_reason.activation",
	[REASON.DRIVER] = "karabiner.owned_runtime_reason.driver",
	[REASON.NOT_OFFERED] = "karabiner.owned_runtime_reason.not_offered",
	[REASON.REPAIR_PENDING] = "karabiner.owned_runtime_reason.repair_pending",
	-- The launcher's own refusal names what to fix (field report 2026-12-20 read « failed its checks »).
	[REASON.LAUNCHER_UNSIGNED] = "karabiner.owned_runtime_reason.launcher_unsigned",
	[REASON.LAUNCHER_SIGNATURE] = "karabiner.owned_runtime_reason.launcher_signature",
	[REASON.LAUNCHER_IDENTITY] = "karabiner.owned_runtime_reason.launcher_identity",
	[REASON.LAUNCHER_CHANGED] = "karabiner.owned_runtime_reason.launcher_changed",
	[REASON.LAUNCHER_LOCATION] = "karabiner.owned_runtime_reason.launcher_location",
	[REASON.LAUNCHER_TRANSLOCATED] = "karabiner.owned_runtime_reason.launcher_translocated",
	[REASON.NOT_ADMITTED] = "karabiner.owned_runtime_reason.not_admitted",
	[REASON.UNCONFIRMED] = "karabiner.owned_runtime_reason.unconfirmed",
}
M.REASON_TEXT = REASON_TEXT

--- The user's sentence for a refusal reason, never the reason itself.
--- @param reason string|nil Stable refusal reason of keyboard/adapters/runtime/install.lua.
--- @return string sentence Localized.
function M.reason_sentence(reason)
	local key = REASON_TEXT[reason]
	if not key and type(reason) == "string" then
		-- The other parts the progress window reports: the artifact download, the driver-only update and the
		-- driver approval watch (keyboard/adapters/runtime/artifact_fetch.lua, vhid_update.lua, approval_watch.lua).
		if reason:sub(1, 9) == "artifact_" then key = "karabiner.owned_runtime_reason.download"
		elseif reason:sub(1, 12) == "vhid_update_" then key = "karabiner.owned_runtime_reason.driver"
		elseif reason:sub(1, 9) == "approval_" then key = "karabiner.owned_runtime_reason.activation" end
	end
	return i18n.get(key or "karabiner.owned_runtime_reason.unknown")
end

-- The two offers: their facade operation, their texts and their log wording.
-- Each key is spelt whole, so the translation audit sees every one in use.
local OFFERS = {
	install = { operation = "install_owned_runtime", name = "install", texts = {
		title = "karabiner.owned_install.title", body = "karabiner.owned_install.body",
		confirm = "karabiner.owned_install.confirm", done = "karabiner.owned_install.done",
		-- The title states what happened, not the offer's imperative (field report 2026-12-20).
		done_title = "karabiner.owned_install.done_title",
		failed = "karabiner.owned_install.failed",
		failed_cleanup_pending = "karabiner.owned_install.failed_cleanup_pending",
		failed_busy = "karabiner.owned_install.failed_busy",
	} },
	-- The same install, offered by a start whose earlier component no longer fits.
	update = { operation = "install_owned_runtime", name = "update", texts = {
		title = "karabiner.owned_update.title", body = "karabiner.owned_update.body",
		permission = "karabiner.owned_update.permission",
		confirm = "karabiner.owned_update.confirm", done = "karabiner.owned_install.done",
		done_title = "karabiner.owned_install.done_title",
		failed = "karabiner.owned_install.failed",
		failed_cleanup_pending = "karabiner.owned_install.failed_cleanup_pending",
		failed_busy = "karabiner.owned_install.failed_busy",
	} },
	repair = { operation = "repair_owned_runtime", name = "service repair", texts = {
		title = "karabiner.owned_repair.title", body = "karabiner.owned_repair.body",
		confirm = "karabiner.owned_repair.confirm", done = "karabiner.owned_repair.done",
		failed = "karabiner.owned_repair.failed",
	} },
}

--- Whether an offer runs the install, whose success the owner must confirm.
--- @param offer table OFFERS entry.
--- @return boolean
local function installs(offer)
	return offer.operation == OFFERS.install.operation
end

--- Checks the remap facade before any side effect.
--- @param remap table Remap facade.
--- @param offer table OFFERS entry.
local function validate(remap, offer)
	if type(remap) ~= "table" or type(remap[offer.operation]) ~= "function" then
		error("owned_runtime_install: remap must provide " .. offer.operation, 3)
	end
	if installs(offer) and (type(remap.owned_runtime_status) ~= "function"
		or type(remap.OWNED_INSTALL_REASONS) ~= "table") then
		error("owned_runtime_install: remap must provide owned_runtime_status and OWNED_INSTALL_REASONS", 3)
	end
end

--- Records an attempt's outcome in the optional journal; a refused write is
--- logged, since the next launch then cannot tell what this attempt became.
--- @param journal table|nil { read, write, clear }.
--- @param count number Attempt number.
--- @param outcome string One of M.OUTCOME.
local function record(journal, count, outcome)
	if not journal then return end
	if journal.write(count, outcome) ~= true then
		Logger.error(LOG, "The owned runtime install attempt %d (%s) could not be journaled.", count, outcome)
	end
end

--- Shows the outcome on the timer scheduler, then admits the runtime again
--- after a success or runs the operation again when the user asks to retry.
--- @param offer table OFFERS entry.
--- @param ok boolean True when the operation finished.
--- @param reason string|nil Stable refusal reason.
--- @param reload function fn() admitting the runtime again in place.
--- @param retry function fn() running the operation again.
--- @return boolean scheduled
local function report(offer, ok, reason, reload, retry)
	if not ok and reason == REASON.CANCELLED then return false end
	local own = offer.texts[FAILED_TEXT_BY_REASON[reason]]
	local message
	if ok then message = i18n.get(offer.texts.done)
	else
		message = (own and i18n.get(own) or i18n.format(offer.texts.failed, M.reason_sentence(reason)))
			.. "\n\n" .. i18n.format("karabiner.install_progress.log_hint", tostring(Logger.today_log_path()))
	end
	-- Named in the log, so a fresh result is never mistaken for the journal's replay (open_after_attempt).
	Logger.info(LOG, "Showing the owned runtime %s result of this run: %s.", offer.name, ok and "done" or tostring(reason))
	local committed = require("core.timing.engine.deferred_work").after(0, function()
		local dialog_util = require("core.ui.engine.dialog_util")
		if ok then
			dialog_util.block_alert(i18n.get(offer.texts.done_title or offer.texts.title), message, i18n.get("common.ok"))
			return reload()
		end
		local retry_label = i18n.get("karabiner.install_progress.retry")
		local clicked = dialog_util.block_alert(i18n.get(offer.texts.title), message, retry_label,
			i18n.get("common.later"), "warning")
		if clicked ~= retry_label then return end
		Logger.info(LOG, "Owned runtime %s retried by the user after %s.", offer.name, tostring(reason))
		retry()
	end, "owned_runtime_install.report")
	if committed ~= true then
		Logger.error(LOG, "The owned runtime %s result could not be shown to the user.", offer.name)
		if ok then reload() end
	end
	return committed == true
end

-- The owner states that mean the capture admitted the installed runtime.
local ADMITTED_STATES = { admitted = true, peers_starting = true, ready = true }

-- The owner states it passes through before a verdict.
local PENDING_STATES = { uninitialized = true, idle = true, starting = true, stopping = true, stopped = true }

--- What the readmitted owner says about the installed runtime.
--- @param status table|nil { state, reason } of the facade's owned_runtime_status().
--- @param install_reasons table The owner reasons an install resolves (keyboard/engine OWNED_INSTALL_REASONS).
--- @return string verdict admitted, refused, app_refused or pending.
function M.admission_verdict(status, install_reasons)
	if type(status) ~= "table" or PENDING_STATES[status.state] then return "pending" end
	if ADMITTED_STATES[status.state] then return "admitted" end
	-- This copy of the app failed the capture's proof: the runtime installed, but only an app reinstall helps.
	if status.reason == require("keyboard.adapters.runtime.owner").REASON.APP_IDENTITY_REFUSED then
		return "app_refused"
	end
	-- Still blocked by what the install should have resolved: the install did not take.
	if install_reasons[status.reason] then return "refused" end
	-- Any other block (a driver approval macOS still waits for) follows a real install: the done text names it.
	return "admitted"
end

--- Readmits the runtime, then waits for the owner's verdict before the install counts as done.
--- @param remap table Remap facade { owned_runtime_status(), OWNED_INSTALL_REASONS }.
--- @param reload function fn() admitting the runtime again in place.
--- @param on_verdict function fn(admitted, reason|nil) called once.
local function confirm_admission(remap, reload, on_verdict)
	reload()
	local Owner = require("keyboard.adapters.runtime.owner")
	local deferred = require("core.timing.engine.deferred_work")
	local waited = 0
	local function look()
		local status = remap.owned_runtime_status()
		local verdict = M.admission_verdict(status, remap.OWNED_INSTALL_REASONS)
		if verdict == "admitted" then
			Logger.success(LOG, "The installed owned runtime is admitted (%s).", tostring(status.state))
			return on_verdict(true)
		end
		if verdict == "app_refused" then
			Logger.error(LOG, "The helper installed the owned runtime, but this copy of the app fails the capture's proof.")
			return on_verdict(false, REASON.LAUNCHER_IDENTITY)
		end
		if verdict == "refused" then
			Logger.error(LOG, "The helper installed the owned runtime, but the owner still refuses it (%s, %s).",
				tostring(status.state), tostring(status.reason))
			return on_verdict(false, REASON.NOT_ADMITTED)
		end
		if waited >= Owner.READY_TIMEOUT_SEC then
			Logger.error(LOG, "The installed owned runtime reached no verdict within %d s (%s).", Owner.READY_TIMEOUT_SEC,
				type(status) == "table" and tostring(status.state) or "no owner")
			return on_verdict(false, REASON.UNCONFIRMED)
		end
		waited = waited + Owner.READY_POLL_INTERVAL_SEC
		if deferred.after(Owner.READY_POLL_INTERVAL_SEC, look, "owned_runtime_install.confirm") ~= true then
			Logger.error(LOG, "The owned runtime admission check could not be scheduled.")
			return on_verdict(false, REASON.UNCONFIRMED)
		end
	end
	look()
end

--- Continues the install's progress session as the in-place admission, so the
--- window's step log shows it, and lets the driver approval watch it may start
--- take the session over (field report 2026-12-21: the admission was only in
--- the menu bar and the Tap-Holds title). Called while the install's session
--- still runs (keyboard/adapters/runtime/install.lua ends it after its waiters).
--- @return function settle fn(admitted, reason|nil) ending the admission's line.
local function admission_progress()
	local Progress = require("keyboard.engine.runtime.install_progress")
	local NOTE = Progress.NOTES.OWNER_ADMISSION
	local origin = Progress.ORIGIN.ADMISSION
	local held = Progress.hand_over(Progress.ORIGIN.INSTALL, origin)
	if held then
		Progress.note(origin, NOTE, "running")
		Progress.yield_to(origin, Progress.ORIGIN.APPROVAL)
	else
		Logger.warn(LOG, "The install's progress session was not running; the admission shows only in the menu.")
	end
	return function(admitted, reason)
		-- A session the approval watch took over is its own: these reports are then ignored.
		if not held then return end
		if admitted then
			Progress.note(origin, NOTE, "done")
			Progress.finish(origin, Progress.EVENT.DONE)
			return
		end
		Progress.note(origin, NOTE, "failed")
		Progress.finish(origin, Progress.EVENT.FAILED, reason, "the readmitted owner did not admit the installed runtime")
	end
end

--- Runs the offer's operation and reports its outcome.
--- @param offer table OFFERS entry.
--- @param remap table Remap facade.
--- @param reload function fn() admitting the runtime again in place.
--- @param journal table|nil Attempt journal of the install offer.
--- @return boolean started
local function run_offer(offer, remap, reload, journal)
	local function retry() run_offer(offer, remap, reload, journal) end
	local previous = journal and journal.read() or nil
	local count = (previous and previous.count or 0) + 1
	-- Written first: a launch that dies during the install still finds it (field report 2026-12-18).
	record(journal, count, M.OUTCOME.RUNNING)
	-- The detail is logged by keyboard/adapters/runtime/install.lua and never shown.
	local started = remap[offer.operation](function(ok, reason)
		if ok == true and installs(offer) then
			-- The helper's success is not the user's: only the readmitted owner's admission is (field report
			-- 2026-12-20: « installed » while the capture's proof refused the fresh tree).
			local settle_progress = admission_progress()
			return confirm_admission(remap, reload, function(admitted, why)
				settle_progress(admitted, why)
				record(journal, count, admitted and M.OUTCOME.INSTALLED or M.OUTCOME.FAILED)
				report(offer, admitted, why, function() end, retry)
			end)
		end
		if ok == true then record(journal, count, M.OUTCOME.INSTALLED)
		elseif reason == REASON.CANCELLED then record(journal, count, M.OUTCOME.CANCELLED)
		else record(journal, count, M.OUTCOME.FAILED) end
		report(offer, ok == true, reason, reload, retry)
	end)
	if started ~= true then
		record(journal, count, M.OUTCOME.FAILED)
		report(offer, false, REASON.NOT_OFFERED, reload, retry)
		return false
	end
	return true
end

--- The default way back after a success: admit the runtime again in place
--- (keyboard/engine/init.lua readmit_owned_runtime), reloading only when the
--- facade cannot.
--- @param remap table Remap facade.
--- @return function readmit
local function default_readmit(remap)
	return function()
		if type(remap.readmit_owned_runtime) == "function" and remap.readmit_owned_runtime() == true then return end
		Logger.warn(LOG, "The owned runtime could not be admitted in place; reloading instead.")
		hs.reload()
	end
end

--- Asks, then runs the offer on confirmation.
--- @param offer table OFFERS entry.
--- @param remap table Remap facade.
--- @param reload function|nil fn() admitting the runtime again; defaults to default_readmit.
--- @param journal table|nil Attempt journal { read, write, clear } of the install offer.
--- @param permission_due boolean|nil Whether the body also announces the Accessibility request.
--- @return boolean started
--- @return boolean|nil postponed True when the user chose « Later ».
local function open_offer(offer, remap, reload, journal, permission_due)
	validate(remap, offer)
	reload = reload or default_readmit(remap)
	if not journal and installs(offer) and type(remap.owned_install_journal) == "function" then
		journal = remap.owned_install_journal()
	end
	local confirm = i18n.get(offer.texts.confirm)
	local body = i18n.get(offer.texts.body)
	if permission_due then body = body .. "\n\n" .. i18n.get(offer.texts.permission) end
	local clicked = require("core.ui.engine.dialog_util").block_alert(i18n.get(offer.texts.title),
		body, confirm, i18n.get("common.later"), "informational")
	if clicked ~= confirm then
		Logger.info(LOG, "Owned runtime %s postponed.", offer.name)
		return false, true
	end
	Logger.info(LOG, "Owned runtime %s confirmed by the user.", offer.name)
	return run_offer(offer, remap, reload, journal)
end




-- ==============================
-- ======= 2/ Public API ========
-- ==============================

--- Asks, then installs the owned runtime on confirmation (Tap-Holds menu row).
--- @param remap table Remap facade { install_owned_runtime(on_done), readmit_owned_runtime() }.
--- @param reload function|nil fn() admitting the runtime again; defaults to the facade's readmit.
--- @param journal table|nil Attempt journal { read() -> {count, outcome}|nil, write(count, outcome), clear() }.
--- @return boolean started True when the install started.
function M.open(remap, reload, journal)
	return open_offer(OFFERS.install, remap, reload, journal)
end

--- Tells that the component an earlier version installed must be updated, and
--- why, in the one message of an update of the app: it also announces that
--- macOS asks for Accessibility again when that is due.
--- @param remap table Remap facade, as for M.open.
--- @param permission_due boolean Whether the Accessibility permission is missing.
--- @return boolean started True when the update started.
--- @return boolean|nil postponed True when the user chose « Later ».
function M.open_update(remap, permission_due)
	return open_offer(OFFERS.update, remap, nil, nil, permission_due == true)
end

--- The sentence a later launch shows for an earlier attempt, or nil when that
--- attempt needs none (cancelled at the prompt: the plain offer is right).
--- @param attempt table|nil Journal record { count, outcome }.
--- @return string|nil key Translation key.
function M.attempt_text(attempt)
	if type(attempt) ~= "table" then return nil end
	return OUTCOME_TEXT[attempt.outcome]
end

--- Tells what became of the earlier attempt, with the log path, and runs the
--- install again only when the user asks: the one administrator prompt follows
--- « Retry » directly (field report 2026-12-18: the plain offer came back at
--- every launch, so a failed install looped).
--- @param remap table Remap facade.
--- @param attempt table Journal record { count, outcome } with an attempt_text.
--- @param reload function|nil fn() admitting the runtime again; defaults to the facade's readmit.
--- @param journal table Attempt journal.
--- @return boolean started True when the install started.
function M.open_after_attempt(remap, attempt, reload, journal)
	validate(remap, OFFERS.install)
	local key = M.attempt_text(attempt)
	assert(key ~= nil, "owned_runtime_install.open_after_attempt(): the attempt needs no explanation")
	reload = reload or default_readmit(remap)
	local retry = i18n.get("karabiner.install_progress.retry")
	local body = i18n.format("karabiner.owned_install.previous_attempt", attempt.count, i18n.get(key))
		.. "\n\n" .. i18n.format("karabiner.install_progress.log_hint", tostring(Logger.today_log_path()))
	local clicked = require("core.ui.engine.dialog_util").block_alert(i18n.get(OFFERS.install.texts.title), body,
		retry, i18n.get("common.later"), "warning")
	if clicked ~= retry then
		Logger.info(LOG, "Owned runtime install retry after attempt %d (%s) postponed.", attempt.count, attempt.outcome)
		return false
	end
	Logger.info(LOG, "Owned runtime install retried by the user after attempt %d (%s).", attempt.count, attempt.outcome)
	return run_offer(OFFERS.install, remap, reload, journal)
end

--- Asks, then repairs the installed runtime's service on confirmation
--- (« Réparer le service », Tap-Holds menu row).
--- @param remap table Remap facade { repair_owned_runtime(on_done) }.
--- @param reload function|nil fn() reloading the driver; defaults to hs.reload.
--- @return boolean started True when the repair started.
function M.open_repair(remap, reload)
	return open_offer(OFFERS.repair, remap, reload)
end

return M
