--- ai/ui/owned_runtime_install.lua

--- ==============================================================================
--- MODULE: Owned Runtime Install Offer
--- DESCRIPTION:
--- Asks the user to install Ergopti's own Karabiner runtime (ADR 011, WP8),
--- then says what happened and reloads after a success, so the next start
--- admits the runtime or names the driver approval macOS still waits for.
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
---    another one is running, says what to do next; the detail stays in
---    parentheses for the diagnostics (field report 2026-11-24).
--- 7. Retry And Log: a failure dialog offers « Retry », which runs the same
---    operation again without asking twice, and names the log file; the steps
---    themselves show in the progress window of
---    keyboard/ui/runtime_install_progress.lua (field report 2026-12-16).
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.logger")
local i18n   = require("core.i18n.engine.i18n")

local LOG = "owned_runtime_install"

-- The reasons of keyboard/adapters/runtime/install.lua this module acts on.
local REASON = require("keyboard.adapters.runtime.install").REASON




-- =====================================
-- ======= 1/ Internal helpers =========
-- =====================================

-- The failure text a reason has instead of the plain one, when its offer
-- defines it: what to do after an install left half-way or met another one.
local FAILED_TEXT_BY_REASON = {
	[REASON.CLEANUP_PENDING] = "failed_cleanup_pending",
	[REASON.BUSY] = "failed_busy",
}

-- The two offers: their facade operation, their texts and their log wording.
-- Each key is spelt whole, so the translation audit sees every one in use.
local OFFERS = {
	install = { operation = "install_owned_runtime", name = "install", texts = {
		title = "karabiner.owned_install.title", body = "karabiner.owned_install.body",
		confirm = "karabiner.owned_install.confirm", done = "karabiner.owned_install.done",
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

--- Checks the remap facade before any side effect.
--- @param remap table Remap facade.
--- @param offer table OFFERS entry.
local function validate(remap, offer)
	if type(remap) ~= "table" or type(remap[offer.operation]) ~= "function" then
		error("owned_runtime_install: remap must provide " .. offer.operation, 3)
	end
end

--- Shows the outcome on the timer scheduler, then reloads after a success or
--- runs the operation again when the user asks to retry a failure.
--- @param offer table OFFERS entry.
--- @param ok boolean True when the operation finished.
--- @param reason string|nil Stable refusal reason.
--- @param detail string|nil What the refusal names.
--- @param reload function fn() reloading the driver.
--- @param retry function fn() running the operation again.
--- @return boolean scheduled
local function report(offer, ok, reason, detail, reload, retry)
	if not ok and reason == REASON.CANCELLED then return false end
	local failed = offer.texts[FAILED_TEXT_BY_REASON[reason]] or offer.texts.failed
	local message = ok and i18n.get(offer.texts.done) or (i18n.format(failed, tostring(detail or reason))
		.. "\n\n" .. i18n.format("karabiner.install_progress.log_hint", tostring(Logger.today_log_path())))
	local committed = require("core.timing.engine.deferred_work").after(0, function()
		local dialog_util = require("core.ui.engine.dialog_util")
		if ok then
			dialog_util.block_alert(i18n.get(offer.texts.title), message, i18n.get("common.ok"))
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

--- Runs the offer's operation and reports its outcome.
--- @param offer table OFFERS entry.
--- @param remap table Remap facade.
--- @param reload function fn() reloading the driver.
--- @return boolean started
local function run_offer(offer, remap, reload)
	local function retry() run_offer(offer, remap, reload) end
	local started = remap[offer.operation](function(ok, reason, detail)
		report(offer, ok == true, reason, detail, reload, retry)
	end)
	if started ~= true then
		report(offer, false, REASON.NOT_OFFERED, nil, reload, retry)
		return false
	end
	return true
end

--- Asks, then runs the offer on confirmation.
--- @param offer table OFFERS entry.
--- @param remap table Remap facade.
--- @param reload function|nil fn() reloading the driver; defaults to hs.reload.
--- @return boolean started
local function open_offer(offer, remap, reload)
	validate(remap, offer)
	reload = reload or function() hs.reload() end
	local confirm = i18n.get(offer.texts.confirm)
	local clicked = require("core.ui.engine.dialog_util").block_alert(i18n.get(offer.texts.title),
		i18n.get(offer.texts.body), confirm, i18n.get("common.later"), "informational")
	if clicked ~= confirm then
		Logger.info(LOG, "Owned runtime %s postponed.", offer.name)
		return false
	end
	Logger.info(LOG, "Owned runtime %s confirmed by the user.", offer.name)
	return run_offer(offer, remap, reload)
end




-- ==============================
-- ======= 2/ Public API ========
-- ==============================

--- Asks, then installs the owned runtime on confirmation (Tap-Holds menu row).
--- @param remap table Remap facade { install_owned_runtime(on_done) }.
--- @param reload function|nil fn() reloading the driver; defaults to hs.reload.
--- @return boolean started True when the install started.
function M.open(remap, reload)
	return open_offer(OFFERS.install, remap, reload)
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
