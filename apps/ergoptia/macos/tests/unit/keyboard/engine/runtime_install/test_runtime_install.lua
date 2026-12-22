--- tests/unit/keyboard/engine/runtime_install/test_runtime_install.lua

--- ==============================================================================
--- MODULE: Owned Runtime First Install
--- DESCRIPTION:
--- Pins keyboard/adapters/runtime/install.lua with fake ports: the confirmed
--- install runs the signed launcher's install role once, reads its one answer
--- line, and only after the helper's full success asks pqrs' manager to
--- activate the driver.
---
--- ROOT CAUSE ENCODED: nothing could install the owned runtime, so a Mac
--- without a hand-installed runtime stayed at `runtime_not_installed` with its
--- tap-holds off (ADR 011, WP8). A half-finished helper reported as installed,
--- a cancelled prompt reported as a failure, or an activation before the
--- install would each mislead the user.
--- ==============================================================================

local helpers = require("tests.helpers")

local LAUNCHER = "/Applications/Ergoptia.app/Contents/MacOS/Ergoptia"
-- The launcher sources the shell must agree with, under the driver root.
local LAUNCHER_SOURCES = "/launcher/Sources/ErgoptiPlus/"

--- Builds an installer over a fake Mac.
--- @param answer function fn() -> code, stdout of the launcher role.
--- @param overrides table|nil { launcher, manager_present, manager_code }.
--- @return table installer
--- @return table world { commands }
--- @return table Install The module.
local function fake(answer, overrides)
	overrides = overrides or {}
	package.loaded["keyboard.adapters.runtime.install"] = nil
	local Install = require("keyboard.adapters.runtime.install")
	local world = { commands = {}, diagnosed = {} }
	local installer = Install.new({
		launcher = overrides.launcher or function() return LAUNCHER, nil, { ERGOPTI_LAUNCHER_EXECUTABLE = LAUNCHER } end,
		exists = function(path)
			if path == Install.DAEMON then return overrides.daemon_present ~= false end
			return overrides.manager_present ~= false
		end,
		fetch_driver = function(callback)
			world.fetches = (world.fetches or 0) + 1
			callback(overrides.fetch_ok ~= false, overrides.fetch_ok == false and "vhid_update_download_failed" or nil, "offline")
		end,
		diagnose_launcher = function(token) world.diagnosed[#world.diagnosed + 1] = token end,
		exec = function(executable, args, timeout, callback, environment)
			world.commands[#world.commands + 1] = { executable = executable, args = args, timeout = timeout,
				environment = environment }
			if executable == LAUNCHER then return callback(answer()) end
			callback(overrides.manager_code or 0, "", "")
		end,
	})
	return installer, world, Install
end

--- Runs one install and returns its settlement.
local function install(installer)
	local result
	installer.install(function(ok, reason, detail) result = { ok = ok, reason = reason, detail = detail } end)
	return assert(result, "the install must settle")
end

helpers.describe("owned runtime first install", function()
	helpers.it("runs the launcher role, then asks pqrs' manager to activate the driver", function()
		local installer, world, Install = fake(function()
			return 0, "OWNED_RUNTIME_INSTALL|1|files-published-services-observed-staging-retired\n"
		end)
		local result = install(installer)
		helpers.assert_eq(result.ok, true)
		helpers.assert_eq(#world.commands, 2)
		helpers.assert_eq(world.commands[1].executable, LAUNCHER)
		helpers.assert_eq(world.commands[1].args[1], "--request-owned-runtime-install")
		helpers.assert_eq(#world.commands[1].args, 1)
		helpers.assert_eq(world.commands[1].environment.ERGOPTI_LAUNCHER_EXECUTABLE, LAUNCHER)
		helpers.assert_eq(world.commands[1].timeout, Install.INSTALL_TIMEOUT_SEC)
		helpers.assert_eq(world.commands[2].executable, require("keyboard.adapters.runtime.vhid_update").MANAGER)
		helpers.assert_eq(world.commands[2].args[1], "activate")
	end)

	helpers.it("names each refusal and never activates after one", function()
		local cases = {
			{ 0, "OWNED_RUNTIME_INSTALL|1|files-published-service-cleanup-pending\n", "install_cleanup_pending" },
			{ 1, "OWNED_RUNTIME_INSTALL_REQUEST|1|cancelled\n", "install_cancelled" },
			{ 77, "OWNED_RUNTIME_INSTALL_REQUEST|1|refused|launcher_unsigned\n", "install_launcher_unsigned", "launcher_unsigned" },
			{ 77, "OWNED_RUNTIME_INSTALL_REQUEST|1|refused|launcher_path_translocated\n", "install_launcher_translocated",
				"launcher_path_translocated" },
			{ 77, "OWNED_RUNTIME_INSTALL_REQUEST|1|refused|launcher_signature_invalid-status--67054\n",
				"install_launcher_signature", "launcher_signature_invalid-status--67054" },
			{ 77, "OWNED_RUNTIME_INSTALL_REQUEST|1|refused|launcher_tree_refused-protection-acl-allow-entry\n",
				"install_launcher_location", "launcher_tree_refused-protection-acl-allow-entry" },
			{ 77, "OWNED_RUNTIME_INSTALL_REQUEST|1|refused|launcher_image_changed\n", "install_launcher_changed" },
			{ 77, "OWNED_RUNTIME_INSTALL_REQUEST|1|refused|launcher_identifier_mismatch\n", "install_launcher_identity" },
			{ 77, "OWNED_RUNTIME_INSTALL_REQUEST|1|refused|launcher_brand_new_guard\n", "install_unanswered",
				"unknown launcher refusal launcher_brand_new_guard" },
			{ 77, "OWNED_RUNTIME_INSTALL_REQUEST|1|refused|artifact_download_absent\n", "install_refused" },
			{ 75, "OWNED_RUNTIME_INSTALL_REQUEST|1|failed|77\n", "install_refused" },
			{ 75, "OWNED_RUNTIME_INSTALL_REQUEST|1|failed|75\n", "install_cleanup_pending" },
			{ 75, "OWNED_RUNTIME_INSTALL_REQUEST|1|failed|1\n", "install_failed" },
			{ 75, "OWNED_RUNTIME_INSTALL_REQUEST|1|failed|1|stage_signature\n", "install_failed",
				"administrator shell status 1 at step stage_signature" },
			{ 75, "OWNED_RUNTIME_INSTALL_REQUEST|1|failed|1|Stage\n", "install_unanswered" },
			{ 0, "", "install_unanswered" },
			{ 0, "OWNED_RUNTIME_INSTALL|1|files-published-services-observed-staging-retired\nextra\n", "install_unanswered" },
			{ 1, "OWNED_RUNTIME_INSTALL|1|files-published-services-observed-staging-retired\n", "install_unanswered" },
			{ 0, "OWNED_RUNTIME_INSTALL|1|files-published-staging-retired\n", "install_unanswered" },
		}
		for _, case in ipairs(cases) do
			local installer, world = fake(function() return case[1], case[2] end)
			local result = install(installer)
			helpers.assert_eq(result.ok, false, case[2])
			helpers.assert_eq(result.reason, case[3], case[2])
			if case[4] then helpers.assert_eq(result.detail, case[4]) end
			helpers.assert_eq(#world.commands, 1, "no activation after " .. case[2])
		end
	end)

	-- Field report 2026-11-15: every attempt read « the helper left cleanup pending » while the launcher's own log
	-- line named the helper trail's errno 24 (owned-install-trail-cause).
	helpers.it("names the helper trail's cause of a cleanup left pending", function()
		local trail = "fd-limit-256-to-10240,refused-source-root-dup-errno-24-fds-250-of-256:OwnedRuntimeInstallWorker.swift:239,"
			.. "publish-failed-source,refused-cleanupPending:OwnedRuntimeInstallJournal.swift:388"
		local installer, world = fake(function()
			return 75, "OWNED_RUNTIME_INSTALL_REQUEST|1|failed|75|helper|" .. trail .. "\n"
		end)
		local result
		installer.install(function(ok, reason, detail, cause)
			result = { ok = ok, reason = reason, detail = detail, cause = cause }
		end)
		helpers.assert_eq(result.reason, "install_cleanup_pending")
		helpers.assert_eq(result.cause, "source-root-dup-errno-24-fds-250-of-256")
		helpers.assert_eq(result.detail, "the helper left cleanup pending at step helper, trail " .. trail)
		helpers.assert_eq(#world.commands, 1, "no activation after a cleanup left pending")
		local Install = require("keyboard.adapters.runtime.install")
		helpers.assert_eq(Install.trail_cause("publish-failed-source"), "publish-failed-source")
		helpers.assert_nil(Install.trail_cause(nil))
		helpers.assert_eq(#Install.trail_cause("refused-" .. string.rep("x", 90)), Install.CAUSE_MAX_LENGTH)
		-- A line whose trail breaks the closed grammar is not read as a trail.
		local odd = install((fake(function() return 75, "OWNED_RUNTIME_INSTALL_REQUEST|1|failed|75|helper|a b\n" end)))
		helpers.assert_eq(odd.reason, "install_unanswered")
	end)

	-- Field report 2026-12-16: a reinstall over a complete install ended « files-published-service-cleanup-pending »
	-- with exit 0, so the shell's stderr, which carried the helper trail, was dropped and nothing named the step.
	helpers.it("names the service step a half-finished install relays after its result", function()
		local trail = "vhid-provision-failed-destination,refused-destination:OwnedRuntimeVirtualHIDProvisionOwner.swift:28"
		local installer, world = fake(function()
			return 0, "OWNED_RUNTIME_INSTALL|1|files-published-service-cleanup-pending|" .. trail .. "\n"
		end)
		local result
		installer.install(function(ok, reason, detail, cause)
			result = { ok = ok, reason = reason, detail = detail, cause = cause }
		end)
		helpers.assert_eq(result.ok, false)
		helpers.assert_eq(result.reason, "install_cleanup_pending")
		helpers.assert_eq(result.detail, "the runtime files were published but a service step did not finish, trail " .. trail)
		helpers.assert_eq(result.cause, "destination")
		helpers.assert_eq(#world.commands, 1, "no activation after a half-finished install")
		-- A full success never carries a trail: a line that does is not read as installed.
		local odd = install((fake(function()
			return 0, "OWNED_RUNTIME_INSTALL|1|files-published-services-observed-staging-retired|" .. trail .. "\n"
		end)))
		helpers.assert_eq(odd.reason, "install_unanswered")
	end)

	-- Field report 2026-11-23: the redaction read `refused-destination@OwnedRuntimeFirstInstallOwner.swift:62` as an
	-- e-mail address, so the log, the error dialog and the report all said `<email>:62` instead of the cause.
	helpers.it("keeps the helper trail's refusal through the diagnostics redaction", function()
		local trail = "refused-destination:OwnedRuntimeFirstInstallOwner.swift:62,publish-failed-destination"
		local result = install((fake(function()
			return 77, "OWNED_RUNTIME_INSTALL_REQUEST|1|failed|77|helper|" .. trail .. "\n"
		end)))
		helpers.assert_eq(result.reason, "install_refused")
		local Install = require("keyboard.adapters.runtime.install")
		helpers.assert_eq(Install.trail_cause(trail), "destination")
		-- The pinned 16.3.0-ergopti.6 helper still writes `@` before the file.
		helpers.assert_eq(Install.trail_cause("refused-destination@OwnedRuntimeFirstInstallOwner.swift:62"), "destination")
		local file = assert(io.open(helpers.shared("diagnostics/data/redaction.json"), "rb"))
		local rules = require("core.text.engine.json").decode(file:read("*a"))
		file:close()
		local redacted = require("diagnostics.engine.reports.redact").apply(result.detail, rules, {})
		helpers.assert_eq(redacted, result.detail)
		helpers.assert_true(redacted:find("refused-destination:OwnedRuntimeFirstInstallOwner.swift:62", 1, true) ~= nil, redacted)
	end)

	helpers.it("refuses without a launcher and when the manager is absent or fails", function()
		local installer, world = fake(function() error("unreachable") end,
			{ launcher = function() return nil, "no bundle" end })
		local result = install(installer)
		helpers.assert_eq(result.reason, "install_launcher_unavailable")
		helpers.assert_eq(#world.commands, 0)
		local success = function() return 0, "OWNED_RUNTIME_INSTALL|1|files-published-services-observed-staging-retired\n" end
		helpers.assert_eq(install((fake(success, { manager_present = false }))).reason, "install_activation_failed")
		helpers.assert_eq(install((fake(success, { manager_code = 1 }))).reason, "install_activation_failed")
	end)

	helpers.it("downloads pqrs' driver first when none is installed, and stops when it cannot", function()
		-- The live helper carries no driver payload: the role installs the verified download.
		local success = function() return 0, "OWNED_RUNTIME_INSTALL|1|files-published-services-observed-staging-retired\n" end
		local installer, world = fake(success, { daemon_present = false })
		helpers.assert_eq(install(installer).ok, true)
		helpers.assert_eq(world.fetches, 1)
		helpers.assert_eq(world.commands[1].executable, LAUNCHER, "the role runs after the download")
		local refused, refused_world = fake(function() error("unreachable") end, { daemon_present = false, fetch_ok = false })
		local result = install(refused)
		helpers.assert_eq(result.reason, "install_driver_failed")
		helpers.assert_eq(#refused_world.commands, 0, "no administrator prompt without the verified package")
		local present, present_world = fake(success)
		install(present)
		helpers.assert_nil(present_world.fetches, "an installed driver is not downloaded again")
		local digest = install((fake(function() return 75, "OWNED_RUNTIME_INSTALL_REQUEST|1|failed|78\n" end)))
		helpers.assert_eq(digest.reason, "install_driver_failed")
	end)

	helpers.it("lets a second caller wait for the running install", function()
		local pending
		package.loaded["keyboard.adapters.runtime.install"] = nil
		local installer = require("keyboard.adapters.runtime.install").new({
			launcher = function() return LAUNCHER end,
			exists = function() return true end,
			fetch_driver = function() error("the driver is installed: nothing to fetch") end,
			diagnose_launcher = function() end,
			exec = function(executable, _, _, callback)
				if executable == LAUNCHER then pending = callback else callback(0, "", "") end
			end,
		})
		local results = {}
		installer.install(function(ok) results[#results + 1] = ok end)
		installer.install(function(ok) results[#results + 1] = ok end)
		pending(0, "OWNED_RUNTIME_INSTALL|1|files-published-services-observed-staging-retired\n")
		helpers.assert_eq(#results, 2)
		helpers.assert_eq(results[1], true)
		helpers.assert_eq(results[2], true)
	end)

	-- Field report 2026-11-24: an earlier install's journal made every helper refuse at its exclusive create, and the
	-- dialog showed only the helper's trail. The administrator shell now retires that journal, and stops before
	-- touching anything when a live helper still holds it (stale-install-journal).
	helpers.it("names another install still running apart from a cleanup left pending (stale-install-journal)", function()
		local busy = install((fake(function() return 75, "OWNED_RUNTIME_INSTALL_REQUEST|1|failed|77|install_busy\n" end)))
		helpers.assert_eq(busy.reason, "install_busy")
		helpers.assert_true(busy.detail:find("nothing was stopped or removed", 1, true) ~= nil, busy.detail)
		local Install = require("keyboard.adapters.runtime.install")
		helpers.assert_eq(Install.REASON.BUSY, "install_busy")
		-- The same step under another status is not the busy refusal.
		local other = install((fake(function() return 75, "OWNED_RUNTIME_INSTALL_REQUEST|1|failed|1|install_busy\n" end)))
		helpers.assert_eq(other.reason, "install_failed")
		-- The step the shell names is the launcher's own constant.
		local source = assert(require("tests.support.source_file").read(helpers.driver_root()
			.. LAUNCHER_SOURCES .. "UninstallWorker.swift"))
		helpers.assert_true(source:find('static let busyStep = "' .. Install.BUSY_STEP .. '"', 1, true) ~= nil,
			"BUSY_STEP must match OwnedRuntimeUninstall.busyStep")
	end)

	helpers.it("tells the user what to do after a cleanup left pending or another install (stale-install-journal)", function()
		local Install = require("keyboard.adapters.runtime.install")
		local cases = {
			{ Install.REASON.CLEANUP_PENDING, "karabiner.owned_install.failed_cleanup_pending" },
			{ Install.REASON.BUSY, "karabiner.owned_install.failed_busy" },
			{ Install.REASON.FAILED, "karabiner.owned_install.failed" },
		}
		for _, case in ipairs(cases) do
			package.loaded["ai.ui.owned_runtime_install"] = nil
			local alerts, scheduled = {}, {}
			local dialog_util = { block_alert = function(title, body, first)
				alerts[#alerts + 1] = { title = title, body = body }
				return first
			end }
			local deferred = { after = function(_, fn) scheduled[#scheduled + 1] = fn; return true end }
			local Dialog = helpers.load_with_stubs("ai.ui.owned_runtime_install", {
				["core.ui.engine.dialog_util"] = dialog_util,
				["core.timing.engine.deferred_work"] = deferred,
			})
			package.loaded["core.ui.engine.dialog_util"] = dialog_util
			package.loaded["core.timing.engine.deferred_work"] = deferred
			local started = Dialog.open({
				install_owned_runtime = function(on_done) on_done(false, case[1], "detail"); return true end,
				owned_runtime_status = function() error("a failed install never checks the admission") end,
				OWNED_INSTALL_REASONS = {},
			}, function() error("a failed install never reloads") end)
			helpers.assert_eq(started, true)
			helpers.assert_eq(#scheduled, 1, case[1])
			scheduled[1]()
			-- The failure text leads; the log pointer follows it (install-progress-visible).
			helpers.assert_eq(alerts[2].body:sub(1, #case[2]), case[2], case[1])
			helpers.assert_true(alerts[2].body:find("karabiner.install_progress.log_hint", 1, true) ~= nil
				or alerts[2].body:find(".log", 1, true) ~= nil, "the failure names the log: " .. alerts[2].body)
			helpers.assert_nil(alerts[2].body:find("detail", 1, true), "the technical detail stays in the log")
			package.loaded["core.ui.engine.dialog_util"] = nil
			package.loaded["core.timing.engine.deferred_work"] = nil
			package.loaded["ai.ui.owned_runtime_install"] = nil
		end
	end)

	-- Field report 2026-12-18: « it installs, then the app restarts, then it asks me to install again ».
	helpers.it("admits in place after a success and journals every attempt (install-loop)", function()
		local Dialog, alerts, scheduled = nil, {}, {}
		local function load(answers)
			package.loaded["ai.ui.owned_runtime_install"] = nil
			local dialog_util = { block_alert = function(title, body, first)
				alerts[#alerts + 1] = { title = title, body = body }
				return answers and answers[#alerts] or first
			end }
			local deferred = { after = function(_, fn) scheduled[#scheduled + 1] = fn; return true end }
			Dialog = helpers.load_with_stubs("ai.ui.owned_runtime_install", {
				["core.ui.engine.dialog_util"] = dialog_util,
				["core.timing.engine.deferred_work"] = deferred,
			})
			package.loaded["core.ui.engine.dialog_util"] = dialog_util
			package.loaded["core.timing.engine.deferred_work"] = deferred
		end
		local record = nil
		local writes = {}
		local journal = {
			read = function() return record end,
			write = function(count, outcome) record = { count = count, outcome = outcome }; writes[#writes + 1] = count .. ":" .. outcome; return true end,
			clear = function() record = nil; return true end,
		}
		load()
		local readmitted, outcome = 0, nil
		local remap = {
			install_owned_runtime = function(on_done)
				helpers.assert_eq(record.outcome, "running", "the attempt is journaled before it runs")
				on_done(outcome == nil, outcome, "detail")
				return true
			end,
			readmit_owned_runtime = function() readmitted = readmitted + 1; return true end,
			owned_runtime_status = function() return { state = "ready" } end,
			OWNED_INSTALL_REASONS = { capture_identity_refused = true },
		}
		helpers.assert_eq(Dialog.open(remap, nil, journal), true)
		helpers.assert_eq(readmitted, 1, "a success admits the runtime in place, no restart")
		helpers.assert_eq(writes, { "1:running", "1:installed" })
		scheduled[#scheduled]()
		helpers.assert_eq(alerts[#alerts].title, "karabiner.owned_install.done_title", "the done title states the outcome")
		helpers.assert_eq(readmitted, 1, "the dialog does not admit twice")
		outcome = "install_failed"
		Dialog.open(remap, nil, journal)
		helpers.assert_eq(writes[#writes], "2:failed", "the count grows with every confirmed attempt")
		helpers.assert_eq(readmitted, 1, "a failure never readmits")
		-- The next launch explains the earlier attempt and retries with no second confirmation.
		alerts, scheduled = {}, {}
		load()
		outcome = nil
		helpers.assert_eq(Dialog.attempt_text({ count = 1, outcome = "cancelled" }), nil, "a closed prompt needs no explanation")
		helpers.assert_eq(Dialog.open_after_attempt(remap, record, nil, journal), true)
		helpers.assert_eq(#alerts, 1, "one dialog, then the administrator prompt")
		helpers.assert_contains(alerts[1].body, "karabiner.owned_install.previous_attempt")
		helpers.assert_true(alerts[1].body:find("karabiner.install_progress.log_hint", 1, true) ~= nil
			or alerts[1].body:find(".log", 1, true) ~= nil, "the explanation names the log")
		helpers.assert_eq(writes[#writes], "3:installed")
		alerts = {}
		load({ "common.later" })
		helpers.assert_eq(Dialog.open_after_attempt(remap, { count = 3, outcome = "failed" }, nil, journal), false)
		helpers.assert_eq(writes[#writes], "3:installed", "« Later » starts nothing")
		package.loaded["core.ui.engine.dialog_util"] = nil
		package.loaded["core.timing.engine.deferred_work"] = nil
		package.loaded["ai.ui.owned_runtime_install"] = nil
	end)

	-- Field report 2026-12-20: the helper published the runtime and the dialog said « installed », while the
	-- capture's proof refused the fresh tree; only the readmitted owner's admission is a success.
	helpers.it("counts an install as done only once the readmitted owner admits it (install-admission)", function()
		local Install = require("keyboard.adapters.runtime.install")
		local function run(statuses)
			package.loaded["ai.ui.owned_runtime_install"] = nil
			local alerts, scheduled, writes = {}, {}, {}
			-- The offer is confirmed; the result dialog is closed, so a failure's « Retry » is never taken.
			local dialog_util = { block_alert = function(title, body, first)
				alerts[#alerts + 1] = { title = title, body = body }
				return #alerts == 1 and first or nil
			end }
			local deferred = { after = function(_, fn) scheduled[#scheduled + 1] = fn; return true end }
			local Dialog = helpers.load_with_stubs("ai.ui.owned_runtime_install", {
				["core.ui.engine.dialog_util"] = dialog_util,
				["core.timing.engine.deferred_work"] = deferred,
			})
			package.loaded["core.ui.engine.dialog_util"] = dialog_util
			package.loaded["core.timing.engine.deferred_work"] = deferred
			local looks = 0
			local remap = {
				install_owned_runtime = function(on_done) on_done(true); return true end,
				readmit_owned_runtime = function() return true end,
				owned_runtime_status = function()
					looks = looks + 1
					return statuses[math.min(looks, #statuses)]
				end,
				OWNED_INSTALL_REASONS = { capture_identity_refused = true, runtime_not_installed = true },
			}
			local journal = { read = function() return nil end, clear = function() return true end,
				write = function(count, outcome) writes[#writes + 1] = count .. ":" .. outcome; return true end }
			helpers.assert_eq(Dialog.open(remap, function() end, journal), true)
			-- Run the polls, then the dialog the verdict scheduled.
			local guard = 0
			while #scheduled > 0 and guard < 1000 do
				guard = guard + 1
				table.remove(scheduled, 1)()
			end
			package.loaded["core.ui.engine.dialog_util"] = nil
			package.loaded["core.timing.engine.deferred_work"] = nil
			package.loaded["ai.ui.owned_runtime_install"] = nil
			return alerts[#alerts], writes, looks
		end
		local alert, writes = run({ { state = "starting" }, { state = "unavailable", reason = "capture_identity_refused" } })
		helpers.assert_eq(writes[#writes], "1:failed", "a refused runtime is no success")
		helpers.assert_true(alert.title ~= "karabiner.owned_install.done_title", "no done title for a refused runtime")
		helpers.assert_contains(alert.body, "karabiner.owned_install.failed")
		alert, writes = run({ { state = "starting" }, { state = "ready" } })
		helpers.assert_eq(writes[#writes], "1:installed")
		helpers.assert_eq(alert.title, "karabiner.owned_install.done_title")
		alert, writes = run({ { state = "unavailable", reason = "virtual_hid_not_active" } })
		helpers.assert_eq(writes[#writes], "1:installed", "a driver approval macOS still waits for follows a real install")
		-- The runtime installed, but this copy of the app fails the capture's proof: the app's reinstall is named.
		alert, writes = run({ { state = "starting" }, { state = "failed", reason = "capture_app_identity_refused" } })
		helpers.assert_eq(writes[#writes], "1:failed", "an app the proof refuses is no success")
		helpers.assert_true(alert.title ~= "karabiner.owned_install.done_title", "no done title for a refused app")
		local Dialog = require("ai.ui.owned_runtime_install")
		helpers.assert_eq(Dialog.admission_verdict({ state = "failed", reason = "capture_app_identity_refused" },
			{ capture_identity_refused = true }), "app_refused", "the app's own refusal is told apart")
		package.loaded["ai.ui.owned_runtime_install"] = nil
		local looks
		alert, writes, looks = run({ { state = "starting" } })
		helpers.assert_eq(writes[#writes], "1:failed", "no verdict before the owner's deadline is no success")
		helpers.assert_true(looks > 1, "the owner is asked again until its deadline")
		helpers.assert_eq(Install.REASON.NOT_ADMITTED, "install_not_admitted")
	end)

	-- Field report 2026-12-16: the French dialog embedded the English technical reason.
	helpers.it("gives every refusal a localized sentence and keeps the detail out of the dialog", function()
		local Install = require("keyboard.adapters.runtime.install")
		package.loaded["ai.ui.owned_runtime_install"] = nil
		local Dialog = require("ai.ui.owned_runtime_install")
		local own = { [Install.REASON.CANCELLED] = true, [Install.REASON.CLEANUP_PENDING] = true, [Install.REASON.BUSY] = true }
		local locale = assert(require("tests.support.source_file").read(helpers.driver_root()
			.. "../_shared/core/i18n/data/locales/en.json"))
		for name, reason in pairs(Install.REASON) do
			if not own[reason] then
				local key = Dialog.REASON_TEXT[reason]
				helpers.assert_true(type(key) == "string", name .. " needs a localized sentence")
				helpers.assert_true(locale:find('"' .. key .. '"', 1, true) ~= nil, key .. " must be in en.json")
			end
		end
		-- The progress window's other parts read their own sentences, never their token.
		for _, reason in ipairs({ "artifact_download_failed", "vhid_update_signature_refused", "approval_watch_stopped",
			"install_failed", "something_new" }) do
			local sentence = Dialog.reason_sentence(reason)
			helpers.assert_true(type(sentence) == "string" and sentence ~= "", reason)
			helpers.assert_nil(sentence:find(reason, 1, true), reason .. " must not be shown")
		end
		helpers.assert_true(Dialog.reason_sentence("artifact_digest_mismatch") ~= Dialog.reason_sentence("something_new"))
		package.loaded["ai.ui.owned_runtime_install"] = nil
	end)
end)

-- Field report 2026-12-20: a CI-signed launcher in ~/Applications answered `launcher_unsigned` for a refused home
-- folder ACL, and the dialog said « the downloaded engine failed its checks ».
helpers.describe("owned runtime install launcher refusals", function()
	helpers.it("maps every refusal token the launcher can write", function()
		local Install = require("keyboard.adapters.runtime.install")
		local source = assert(require("tests.support.source_file").read(helpers.driver_root()
			.. LAUNCHER_SOURCES .. "OwnedRuntimePublisherIdentity.swift"))
		local seen = 0
		for token in source:gmatch('return "(launcher_[%l_]+)') do
			seen = seen + 1
			helpers.assert_true(Install.LAUNCHER_REFUSAL[token] ~= nil, token .. " needs a reason")
		end
		local mapped = 0
		for _ in pairs(Install.LAUNCHER_REFUSAL) do mapped = mapped + 1 end
		helpers.assert_eq(seen, mapped, "every mapped token is one the launcher writes")
	end)

	helpers.it("relays the token as the field check's cause", function()
		local Install = require("keyboard.adapters.runtime.install")
		local installed, reason, detail, cause = Install.parse(77,
			"OWNED_RUNTIME_INSTALL_REQUEST|1|refused|launcher_tree_refused-protection-acl-allow-entry\n")
		helpers.assert_eq(installed, false)
		helpers.assert_eq(reason, Install.REASON.LAUNCHER_LOCATION)
		helpers.assert_eq(detail, "launcher_tree_refused-protection-acl-allow-entry")
		helpers.assert_eq(cause, "launcher_tree_refused-protection-acl-allow-entry")
	end)

	-- The maintainer runs no Terminal diagnostics: a launcher refusal makes the app collect the launcher's facts.
	helpers.it("collects the launcher's identity facts after a launcher refusal, and only then", function()
		local refused, world = fake(function()
			return 77, "OWNED_RUNTIME_INSTALL_REQUEST|1|refused|launcher_tree_refused-protection-acl-allow-entry\n"
		end)
		install(refused)
		helpers.assert_eq(world.diagnosed, { "launcher_tree_refused-protection-acl-allow-entry" })
		local helper_refused, helper_world = fake(function()
			return 77, "OWNED_RUNTIME_INSTALL_REQUEST|1|refused|helper_signature\n"
		end)
		install(helper_refused)
		helpers.assert_eq(helper_world.diagnosed, {}, "a helper refusal is not the launcher's")
	end)

	helpers.it("gives each launcher reason its own sentence", function()
		local Install = require("keyboard.adapters.runtime.install")
		package.loaded["ai.ui.owned_runtime_install"] = nil
		local Dialog = require("ai.ui.owned_runtime_install")
		local keys = {}
		for _, reason in pairs(Install.LAUNCHER_REFUSAL) do
			local key = Dialog.REASON_TEXT[reason]
			helpers.assert_true(type(key) == "string", reason)
			helpers.assert_true(key ~= Dialog.REASON_TEXT[Install.REASON.REFUSED], reason .. " must not read as a failed engine check")
			keys[key] = true
		end
		local count = 0
		for _ in pairs(keys) do count = count + 1 end
		helpers.assert_eq(count, 6, "six launcher reasons, six sentences")
		package.loaded["ai.ui.owned_runtime_install"] = nil
	end)
end)
