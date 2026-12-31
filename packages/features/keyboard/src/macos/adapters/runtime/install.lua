--- keyboard/adapters/runtime/install.lua

--- ==============================================================================
--- MODULE: Owned Runtime First Install
--- DESCRIPTION:
--- Installs the app's own Karabiner runtime on this Mac after the user
--- confirmed it (ADR 011, WP8): the signed launcher's
--- `--request-owned-runtime-install` role stages the installer helper of the
--- verified download behind the macOS administrator prompt, the helper
--- publishes the runtime, starts its Core service and loads the
--- VirtualHIDDevice daemon job (installing pqrs' driver package when none is
--- installed), then pqrs' manager asks macOS to activate the driver.
---
--- FEATURES & RATIONALE:
--- 1. One Answer Line: the launcher prints exactly one line; anything else is
---    `install_unanswered`, never a guessed success.
--- 2. Named Refusals: an unsigned launcher, a missing download, a closed
---    prompt, a refused or half-finished helper each have their own reason.
--- 3. A Cancelled Prompt Is Not An Error: closing it changes nothing.
--- 4. Activation Last: installing a DriverKit package only stages it; macOS
---    may still wait for the user's approval in System Settings, which the
---    owner then names as `virtual_hid_not_active`.
--- 5. One Install At A Time: callers that ask while one runs wait for it.
--- 6. Ports Only: every effect goes through the ports given to `new`.
--- 7. Service Repair (MRT-004): an already published runtime whose job is not
---    loaded has its own role, `--request-owned-runtime-repair`, because the
---    first install refuses an existing runtime by design. It installs no
---    driver package and requests no activation: it restarts the services of
---    the installed copy, and the next owner names any approval still due.
--- 8. A Stale Runtime Is Retired: the install is offered only when an
---    installed file is missing or unreadable, so its administrator shell
---    first stops the Core job and removes what an earlier install left at the
---    Runtime path; otherwise the helper refused every retry
---    (`refused-destination`, field report 2026-11-23).
--- 9. Interrupted Installs Are Retired Too: that shell also removes the
---    install journal and copy stages an earlier helper left, which the next
---    helper otherwise refused forever (`refused-cleanupPending`, field report
---    2026-11-24). A journal a live helper still holds stops it at the
---    `install_busy` step, reported under the reason of the same name, so the
---    user is told another install is running.
--- 10. Visible Steps: the optional `progress` port hears each step (driver
---    download, administrator install, activation) and the outcome, so the
---    user watches the install instead of waiting on a silent background run
---    (keyboard/engine/runtime/install_progress.lua, field report 2026-12-16).
--- ==============================================================================

local M = {}

local AdapterErrors = require("diagnostics._generated.adapter_errors")
local Logger = require("core.logger.engine.logger")
local Update = require("keyboard.adapters.runtime.vhid_update")

local LOG = "remap.runtime_install"

--- The launcher role (OwnedRuntimeInstallMainOperation.swift).
M.FLAG = "--request-owned-runtime-install"

--- pqrs' daemon program, which the driver package installs
--- (OwnedVirtualHIDDaemonReportReference.daemonExecutable).
M.DAEMON = "/Library/Application Support/org.pqrs/Karabiner-DriverKit-VirtualHIDDevice/Applications/"
	.. "Karabiner-VirtualHIDDevice-Daemon.app/Contents/MacOS/Karabiner-VirtualHIDDevice-Daemon"

--- The administrator prompt, the helper and pqrs' installer together take as
--- long as the driver-only update's prompt and installer.
M.INSTALL_TIMEOUT_SEC = Update.INSTALL_TIMEOUT_SEC

--- pqrs' manager submits the activation request within one local step, as in
--- the driver-only update.
local ACTIVATE_TIMEOUT_SEC = require("keyboard.adapters.runtime.artifact_fetch").STEP_TIMEOUT_SEC

--- The helper's closed result values (OwnedRuntimeIdleServiceEntry.swift).
M.RESULT = {
	INSTALLED = "files-published-services-observed-staging-retired",
	CLEANUP_PENDING = "files-published-service-cleanup-pending",
}

--- The launcher's service repair role (OwnedRuntimeInstallMainOperation.swift Mode.repair).
M.REPAIR_FLAG = "--request-owned-runtime-repair"

--- The repair helper's closed result values (OwnedRuntimeServiceRepairEntry.swift).
M.REPAIR_RESULT = {
	REPAIRED = "service-repaired-observed",
	PENDING = "service-repair-pending",
}

--- Stable reasons of a refused install, the closed ids of vocabulary.json adapter_errors.
M.REASON = {
	LAUNCHER = AdapterErrors.INSTALL_LAUNCHER_UNAVAILABLE,
	REFUSED = AdapterErrors.INSTALL_REFUSED,
	CANCELLED = AdapterErrors.INSTALL_CANCELLED,
	FAILED = AdapterErrors.INSTALL_FAILED,
	CLEANUP_PENDING = AdapterErrors.INSTALL_CLEANUP_PENDING,
	UNANSWERED = AdapterErrors.INSTALL_UNANSWERED,
	ACTIVATE = AdapterErrors.INSTALL_ACTIVATION_FAILED,
	-- pqrs' driver package could not be downloaded, verified or installed.
	DRIVER = AdapterErrors.INSTALL_DRIVER_FAILED,
	-- The facade refused to start: the owned runtime is not blocked by a missing install.
	NOT_OFFERED = AdapterErrors.INSTALL_NOT_OFFERED,
	-- The repair restarted part of the services and left the rest for a retry.
	REPAIR_PENDING = AdapterErrors.REPAIR_PENDING,
	-- A live helper still holds the journal of another install, so nothing was stopped or removed.
	BUSY = AdapterErrors.INSTALL_BUSY,
	-- The launcher refused to vouch for the helper (OwnedRuntimePublisherRefusal): one reason per thing to fix.
	LAUNCHER_UNSIGNED = AdapterErrors.INSTALL_LAUNCHER_UNSIGNED,
	LAUNCHER_SIGNATURE = AdapterErrors.INSTALL_LAUNCHER_SIGNATURE,
	LAUNCHER_IDENTITY = AdapterErrors.INSTALL_LAUNCHER_IDENTITY,
	LAUNCHER_CHANGED = AdapterErrors.INSTALL_LAUNCHER_CHANGED,
	LAUNCHER_LOCATION = AdapterErrors.INSTALL_LAUNCHER_LOCATION,
	LAUNCHER_TRANSLOCATED = AdapterErrors.INSTALL_LAUNCHER_TRANSLOCATED,
	-- The helper published the runtime, but the readmitted owner still refuses it (field report 2026-12-20:
	-- « installed » while the capture's proof refused the fresh tree): never a success.
	NOT_ADMITTED = AdapterErrors.INSTALL_NOT_ADMITTED,
	-- The readmitted owner reached no verdict before its own ready deadline.
	UNCONFIRMED = AdapterErrors.INSTALL_UNCONFIRMED,
}
local REASON = M.REASON

--- The launcher's refusal tokens (OwnedRuntimePublisherRefusal.token, the part before the first `-`) and the
--- reason each one gives. Field report 2026-12-20: a dozen guards all answered `launcher_unsigned`, which was
--- false for a CI-signed app whose home folder the tree check refused.
M.LAUNCHER_REFUSAL = {
	launcher_unsigned = REASON.LAUNCHER_UNSIGNED,
	launcher_signature_invalid = REASON.LAUNCHER_SIGNATURE,
	launcher_code_unavailable = REASON.LAUNCHER_SIGNATURE,
	launcher_requirement_unavailable = REASON.LAUNCHER_SIGNATURE,
	launcher_requirement_mismatch = REASON.LAUNCHER_IDENTITY,
	launcher_identifier_mismatch = REASON.LAUNCHER_IDENTITY,
	launcher_not_app_bundle = REASON.LAUNCHER_IDENTITY,
	launcher_process_identity = REASON.LAUNCHER_IDENTITY,
	launcher_stage_location = REASON.LAUNCHER_IDENTITY,
	launcher_leaf_changed = REASON.LAUNCHER_CHANGED,
	launcher_image_changed = REASON.LAUNCHER_CHANGED,
	launcher_path_mismatch = REASON.LAUNCHER_LOCATION,
	launcher_tree_refused = REASON.LAUNCHER_LOCATION,
	launcher_executable_refused = REASON.LAUNCHER_LOCATION,
	launcher_path_translocated = REASON.LAUNCHER_TRANSLOCATED,
}

-- The reasons a launcher refusal gives, which the launcher identity diagnostic explains.
local LAUNCHER_REASONS = {}
for _, reason in pairs(M.LAUNCHER_REFUSAL) do LAUNCHER_REASONS[reason] = true end

--- The administrator shell's step that finds another install's journal still
--- held (OwnedRuntimeUninstall.busyStep, UninstallWorker.swift).
M.BUSY_STEP = REASON.BUSY

-- The administrator shell's exit statuses the helper uses (InstallerMain.swift).
local HELPER_REFUSED = 77
local HELPER_CLEANUP = 75

-- The role's own exit status of a refusal before any prompt (OwnedRuntimeInstallMainOperation.refuse).
local ROLE_REFUSED = 77





-- =================================
-- =================================
-- ======= 1/ Answer Parsing =======
-- =================================
-- =================================

-- Each role's line kind and the helper results that settle it: true for the
-- full success, a reason and a detail for a half-finished one.
local KINDS = {
	install = {
		kind = "OWNED_RUNTIME_INSTALL",
		results = {
			[M.RESULT.INSTALLED] = true,
			[M.RESULT.CLEANUP_PENDING] = { REASON.CLEANUP_PENDING,
				"the runtime files were published but a service step did not finish" },
		},
		refused = "the staged helper failed its checks or refused the install (an earlier install is still on this Mac)",
	},
	repair = {
		kind = "OWNED_RUNTIME_REPAIR",
		results = {
			[M.REPAIR_RESULT.REPAIRED] = true,
			[M.REPAIR_RESULT.PENDING] = { REASON.REPAIR_PENDING,
				"a service of the installed runtime was restarted but another step did not finish" },
		},
		refused = "the staged helper failed its checks or refused the repair (the installed runtime is not this release's"
			.. " exact copy, or an owned service file is not the app's own)",
	},
}

--- The longest cause: the field check reports it as one step value.
M.CAUSE_MAX_LENGTH = require("diagnostics.engine.field_check.report").MAX_VALUE_LENGTH

--- The helper trail's first refusal, or else its last note, as one closed
--- token: `refused-source-root-dup-errno-24:OwnedRuntimeInstallWorker.swift:239`
--- reads `source-root-dup-errno-24`. The full trail stays in the detail. The
--- helper of the pinned 16.3.0-ergopti.6 artifact still puts an `@` before the
--- file, which the diagnostics redaction reads as an e-mail address; later
--- helpers write `:` (OwnedRuntimeInstallTrail.refusal).
--- @param trail string|nil Comma-joined notes the launcher relayed.
--- @return string|nil cause Letters, digits and `_.:+-` only, at most CAUSE_MAX_LENGTH long.
function M.trail_cause(trail)
	if type(trail) ~= "string" or trail == "" then return nil end
	local first_refusal, last
	for note in trail:gmatch("[^,]+") do
		if not first_refusal and note:sub(1, 8) == "refused-" then first_refusal = note:sub(9) end
		last = note
	end
	local cause = ((first_refusal or last or ""):gsub("[@:][^@:,]+:%d+$", ""):gsub("[^%w_%.:%+%-]", ""))
	if cause == "" then return nil end
	return cause:sub(1, M.CAUSE_MAX_LENGTH)
end

--- Reads one role's answer line.
--- @param role table KINDS entry.
--- @param code any Exit status.
--- @param stdout any Standard output.
--- @return boolean done, string|nil reason, string|nil detail, string|nil cause
local function parse_role(role, code, stdout)
	local line = type(stdout) == "string" and stdout:match("^([^\n]*)\n?$") or nil
	if line == nil then return false, REASON.UNANSWERED, "no answer line" end
	local result, relayed = line:match("^" .. role.kind .. "|1|([%w%-]+)|([%w%._@:%+,%-]+)$")
	if not result then result = line:match("^" .. role.kind .. "|1|([%w%-]+)$") end
	if result and code == 0 then
		local settled = role.results[result]
		if settled == true and relayed == nil then return true end
		-- Field report 2026-12-16: a half-finished result said only « a service step did not finish »; the launcher
		-- now relays the helper's trail after it, which names that step.
		if type(settled) == "table" then
			return false, settled[1], settled[2] .. (relayed and (", trail " .. relayed) or ""), M.trail_cause(relayed)
		end
		return false, REASON.UNANSWERED, "unknown helper result " .. line:sub(#role.kind + 4)
	end
	local request = role.kind .. "_REQUEST|1|"
	if line == request .. "cancelled" then return false, REASON.CANCELLED, nil end
	local refused = line:match("^" .. request .. "refused|([%w_%-]+)$")
	if refused then
		-- Empty for a token that begins otherwise: raising here would leave every waiter unanswered.
		local family = refused:match("^[%l_]*")
		if family:sub(1, 9) == "launcher_" then
			-- The launcher and this port ship together: a token outside the table is a contract break, not a
			-- refusal to soften into « the engine failed its checks ».
			local reason = M.LAUNCHER_REFUSAL[family]
			if not reason then return false, REASON.UNANSWERED, "unknown launcher refusal " .. refused, refused end
			return false, reason, refused, refused
		end
		return false, REASON.REFUSED, refused, refused
	end
	local status, step, trail = line:match("^" .. request .. "failed|(%-?[%w]+)|([%l_]+)|([%w%._@:%+,%-]+)$")
	if not status then status, step = line:match("^" .. request .. "failed|(%-?[%w]+)|([%l_]+)$") end
	if not status then status = line:match("^" .. request .. "failed|(%-?[%w]+)$") end
	if status then
		local number = math.tointeger(tonumber(status))
		local cause = M.trail_cause(trail)
		-- Field report 2026-11-15: the driver log and the field check said only « cleanup pending »; the helper's
		-- trail named the descriptor exhaustion that left it.
		local traced = trail and (", trail " .. trail) or ""
		if number == HELPER_REFUSED and step == M.BUSY_STEP then
			return false, REASON.BUSY, "another install's helper still holds its journal, so nothing was stopped or removed"
		end
		if number == HELPER_REFUSED then
			return false, REASON.REFUSED, role.refused .. (step and (" at step " .. step) or "") .. traced, cause
		end
		if number == HELPER_CLEANUP then
			return false, REASON.CLEANUP_PENDING, "the helper left cleanup pending" .. (step and (" at step " .. step) or "")
				.. traced, cause
		end
		if number == Update.EXIT_DIGEST or number == Update.EXIT_SIGNATURE then
			return false, REASON.DRIVER, "the kept VirtualHIDDevice package failed its "
				.. (number == Update.EXIT_DIGEST and "digest" or "signature") .. " check as root"
		end
		-- The staged program names the step that failed (field reports 2026-11-05 and 2026-11-06 had only "1").
		return false, REASON.FAILED, "administrator shell status " .. status .. (step and (" at step " .. step) or "")
			.. traced, cause
	end
	return false, REASON.UNANSWERED, "unexpected answer: " .. line
end

--- Reads the install role's one answer line.
--- @param code any Exit status.
--- @param stdout any Standard output.
--- @return boolean installed True only for the helper's full success.
--- @return string|nil reason Stable reason when not installed.
--- @return string|nil detail The refusal or status the line names.
--- @return string|nil cause The helper trail's closed cause (trail_cause), when the launcher relayed one.
function M.parse(code, stdout)
	return parse_role(KINDS.install, code, stdout)
end

--- Reads the service repair role's one answer line (MRT-004).
--- @param code any Exit status.
--- @param stdout any Standard output.
--- @return boolean repaired True only when the helper observed every service.
--- @return string|nil reason Stable reason when not repaired.
--- @return string|nil detail The refusal or status the line names.
--- @return string|nil cause The helper trail's closed cause (trail_cause), when the launcher relayed one.
function M.parse_repair(code, stdout)
	return parse_role(KINDS.repair, code, stdout)
end





-- ==============================
-- ==============================
-- ======= 2/ Install Run =======
-- ==============================
-- ==============================

--- Creates an installer bound to its ports.
--- Port contracts:
---   launcher() -> executable|nil, detail, environment: the signed launcher (keyboard/adapters/karabiner/lease_helper.lua);
---   exec(executable, args, timeout, fn(code|nil, stdout, stderr), environment) runs one command;
---   exists(path) -> boolean;
---   fetch_driver(fn(ok, reason|nil, detail|nil)) downloads and verifies pqrs' pinned package into
---     the app's folder (vhid_update.lua fetch), which the role installs when no driver is;
---   diagnose_launcher(token) collects and logs the launcher's identity facts after it refused
---     (keyboard/adapters/runtime/launcher_identity_diagnostic.lua);
---   progress (optional) a reporter of keyboard/engine/runtime/install_progress.lua.
--- @param ports table launcher, exec, exists, fetch_driver, diagnose_launcher, progress.
--- @return table installer { install, repair }.
function M.new(ports)
	assert(type(ports) == "table", "Missing owned runtime install ports")
	for _, name in ipairs({ "launcher", "exec", "exists", "fetch_driver", "diagnose_launcher" }) do
		assert(type(ports[name]) == "function", "Missing owned runtime install port: " .. name)
	end
	require("keyboard.engine.runtime.install_progress").check_reporter(ports.progress, "owned runtime install")
	local progress = ports.progress
	local Notes = require("keyboard.engine.runtime.install_progress").NOTES
	local installer = {}

	--- Notes one action inside the current step, when the reporter takes notes.
	--- @param name string One of install_progress.NOTES.
	--- @param outcome string running, done or failed.
	local function note(name, outcome)
		if progress and progress.note then progress.note(name, outcome) end
	end

	--- Notes what the administrator shell did, from its answer: the line that
	--- stays running is the action a failure stopped at (field report 2026-12-18).
	--- @param installed boolean The helper's full success.
	--- @param reason string|nil Stable reason when not installed.
	--- @param code any The role's exit status.
	local function note_answer(installed, reason, code)
		if reason == REASON.CANCELLED or reason == REASON.LAUNCHER or reason == REASON.UNANSWERED then return end
		-- A refusal before the prompt asked for no password: field report 2026-12-20 showed the password done and
		-- the old runtime retired for a launcher the role had refused first.
		if code == ROLE_REFUSED then return end
		note(Notes.ADMIN_PASSWORD, "done")
		if reason == REASON.BUSY then return end
		note(Notes.OLD_RUNTIME_RETIRED, "done")
		if installed or reason == REASON.CLEANUP_PENDING then
			note(Notes.FILES_COPIED, "done")
			note(Notes.SERVICES_STARTED, installed and "done" or "running")
			return
		end
		note(Notes.FILES_COPIED, "running")
	end
	local waiters
	local repair_waiters

	--- Settles every waiter of the running install once.
	local function settle(ok, reason, detail, cause)
		local pending = waiters
		waiters = nil
		if ok then
			Logger.success(LOG, "Owned runtime installed and the driver activation requested.")
		elseif reason == REASON.CANCELLED then
			Logger.info(LOG, "Owned runtime install cancelled at the administrator prompt.")
			if progress then progress.cancelled() end
		else
			Logger.error(LOG, "Owned runtime install refused (%s): %s", tostring(reason), tostring(detail))
			-- The maintainer runs no Terminal diagnostics: the app collects the launcher's facts itself.
			if LAUNCHER_REASONS[reason] then ports.diagnose_launcher(detail) end
			if progress then progress.failed(reason, detail) end
		end
		for _, waiter in ipairs(pending or {}) do
			local called, failure = pcall(waiter, ok, reason, detail, cause)
			if not called then Logger.error(LOG, "Owned runtime install callback failed: %s.", tostring(failure)) end
		end
		-- Ended after the waiters: one that admits the runtime in place continues the session instead
		-- (install_progress.hand_over), so its admission shows in the same step log.
		if ok and progress then progress.done() end
	end

	--- Asks pqrs' manager to activate the driver the package staged.
	local function activate()
		if ports.exists(Update.MANAGER) ~= true then
			return settle(false, REASON.ACTIVATE, "pqrs' VirtualHIDDevice manager is not installed")
		end
		if progress then progress.step("activate") end
		ports.exec(Update.MANAGER, { "activate" }, ACTIVATE_TIMEOUT_SEC, function(code, _, stderr)
			if code ~= 0 then
				return settle(false, REASON.ACTIVATE, "the manager answered status " .. tostring(code)
					.. ((type(stderr) == "string" and stderr ~= "") and (": " .. stderr:gsub("%s+$", "")) or ""))
			end
			settle(true)
		end)
	end

	--- Installs the owned runtime, then requests the driver's activation.
	--- @param callback function fn(ok, reason|nil, detail|nil, cause|nil) called once.
	function installer.install(callback)
		assert(type(callback) == "function", "Missing owned runtime install callback")
		if waiters then
			waiters[#waiters + 1] = callback
			return
		end
		if repair_waiters then
			-- The repair's helper holds the lifecycle lock; the install would only be refused behind it.
			local called, failure = pcall(callback, false, REASON.REFUSED, "a service repair is running")
			if not called then Logger.error(LOG, "Owned runtime install callback failed: %s.", tostring(failure)) end
			return
		end
		waiters = { callback }
		local executable, detail, environment = ports.launcher()
		if not executable then return settle(false, REASON.LAUNCHER, detail) end
		Logger.start(LOG, "Installing the app's own Karabiner runtime on the user's request…")
		local function run_role()
			-- One step: the role asks for the administrator password, then its helper installs.
			if progress then progress.step("install") end
			note(Notes.ADMIN_PASSWORD, "running")
			ports.exec(executable, { M.FLAG }, M.INSTALL_TIMEOUT_SEC, function(code, stdout)
				local installed, reason, why, cause = M.parse(code, stdout)
				note_answer(installed, reason, code)
				if not installed then return settle(false, reason, why, cause) end
				activate()
			end, environment)
		end
		if ports.exists(M.DAEMON) == true then return run_role() end
		-- No pqrs driver yet: the role installs the pinned package in the same administrator prompt.
		if progress then progress.step("download") end
		ports.fetch_driver(function(fetched, reason, why)
			if fetched ~= true then
				return settle(false, REASON.DRIVER, tostring(reason) .. ": " .. tostring(why))
			end
			run_role()
		end)
	end

	--- Settles every waiter of the running repair once.
	local function settle_repair(ok, reason, detail)
		local pending = repair_waiters
		repair_waiters = nil
		if ok then
			Logger.success(LOG, "Owned runtime service repaired.")
		elseif reason == REASON.CANCELLED then
			Logger.info(LOG, "Owned runtime service repair cancelled at the administrator prompt.")
		else
			Logger.error(LOG, "Owned runtime service repair refused (%s): %s", tostring(reason), tostring(detail))
		end
		for _, waiter in ipairs(pending or {}) do
			local called, failure = pcall(waiter, ok, reason, detail)
			if not called then Logger.error(LOG, "Owned runtime service repair callback failed: %s.", tostring(failure)) end
		end
	end

	--- Restarts the services of the installed runtime (MRT-004).
	--- @param callback function fn(ok, reason|nil, detail|nil) called once.
	function installer.repair(callback)
		assert(type(callback) == "function", "Missing owned runtime repair callback")
		if repair_waiters then
			repair_waiters[#repair_waiters + 1] = callback
			return
		end
		if waiters then
			-- The install's own helper holds the lifecycle lock; the repair would only be refused behind it.
			local called, failure = pcall(callback, false, REASON.REFUSED, "an install is running")
			if not called then Logger.error(LOG, "Owned runtime service repair callback failed: %s.", tostring(failure)) end
			return
		end
		repair_waiters = { callback }
		local executable, detail, environment = ports.launcher()
		if not executable then return settle_repair(false, REASON.LAUNCHER, detail) end
		Logger.start(LOG, "Repairing the service of the app's own Karabiner runtime on the user's request…")
		ports.exec(executable, { M.REPAIR_FLAG }, M.INSTALL_TIMEOUT_SEC, function(code, stdout)
			settle_repair(M.parse_repair(code, stdout))
		end, environment)
	end

	return installer
end

return M
