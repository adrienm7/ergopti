--- tests/unit/keyboard/engine/runtime_install/test_install_progress.lua

--- ==============================================================================
--- MODULE: Remap Engine Install Progress
--- DESCRIPTION:
--- Pins keyboard/engine/runtime/install_progress.lua, the reporters of every
--- part of the install (artifact fetch, install, driver update, approval watch)
--- and the presenter keyboard/ui/runtime_install_progress.lua with fakes.
---
--- ROOT CAUSE ENCODED: field report 2026-12-16 (release 1.2.0): « l'installation
--- du moteur de remappage se fait en arrière-plan, on n'a aucune information de
--- l'état d'avancement ». Each part ran in task callbacks that only logged: the
--- artifact download and the approval watch showed nothing at all, the install
--- only a final dialog. Every part now reports each step and its outcome, and
--- the presenter turns them into the window, the menu bar and a retry dialog
--- (install-progress-visible).
--- ==============================================================================

local helpers = require("tests.helpers")

-- The application's names and folders come from the products manifest (the
-- generated app_dirs and repo_paths), so a rename needs no edit here.
local AppDirs = require("core.fs._generated.app_dirs")
local STEM = require("core.text._generated.repo_paths").products["app.file_stem"]
local SLUG = require("core.text._generated.repo_paths").products["app.slug"]

--- Fills a test text's {LOGS}, {CACHE}, {SUPPORT}, {CONFIG} (the macOS
--- folders), {STEM} and {SLUG} with the application's names.
--- @param text string
--- @return string
local function named(text)
	local values = {
		LOGS = AppDirs.macos.relative, CACHE = AppDirs.macos.cache_relative,
		SUPPORT = AppDirs.macos.support_relative, CONFIG = AppDirs.config.macos_relative,
		STEM = STEM, SLUG = SLUG,
	}
	return (text:gsub("{(%u+)}", values))
end

local LAUNCHER = named("/Applications/{STEM}.app/Contents/MacOS/{STEM}")
local DIGEST = string.rep("ab", 32)

--- Loads a fresh progress engine and records every event.
--- @return table Progress The engine.
--- @return table events Recorded events.
local function fresh_progress()
	package.loaded["keyboard.engine.runtime.install_progress"] = nil
	local Progress = require("keyboard.engine.runtime.install_progress")
	local events = {}
	Progress.subscribe(function(event) events[#events + 1] = event end)
	return Progress, events
end

--- The kinds and steps of recorded events, as "kind:step" strings; the notes
--- of actions inside a step have their own trail (note_trail).
--- @param events table Recorded events.
--- @return table trail
local function trail(events)
	local out = {}
	for _, event in ipairs(events) do
		if event.kind ~= "note" then out[#out + 1] = event.kind .. ":" .. tostring(event.step) end
	end
	return out
end

--- The notes of recorded events, as "note:outcome" strings.
--- @param events table Recorded events.
--- @return table trail
local function note_trail(events)
	local out = {}
	for _, event in ipairs(events) do
		if event.kind == "note" then out[#out + 1] = event.note .. ":" .. event.outcome end
	end
	return out
end

--- Builds an owned runtime installer reporting to a fresh engine.
--- @param answer function fn() -> code, stdout of the launcher role.
--- @param overrides table|nil { daemon_present, launcher }.
--- @return table installer
--- @return table events
local function installer(answer, overrides)
	overrides = overrides or {}
	local Progress, events = fresh_progress()
	package.loaded["keyboard.adapters.runtime.install"] = nil
	local installer_ = require("keyboard.adapters.runtime.install").new({
		launcher = overrides.launcher or function() return LAUNCHER, nil, {} end,
		exists = function(path)
			if path == require("keyboard.adapters.runtime.install").DAEMON then return overrides.daemon_present == true end
			return true
		end,
		fetch_driver = function(callback) callback(true) end,
		diagnose_launcher = function() end,
		exec = function(executable, _, _, callback)
			if executable == LAUNCHER then return callback(answer()) end
			callback(0, "", "")
		end,
		progress = Progress.reporter("install"),
	})
	return installer_, events
end

--- Runs one install and waits for its settlement.
--- @param installer_ table Installer.
--- @return table result
local function install(installer_)
	local result
	installer_.install(function(ok, reason) result = { ok = ok, reason = reason } end)
	return assert(result, "the install must settle")
end

helpers.describe("remap engine install progress (install-progress-visible)", function()
	helpers.it("orders the steps, refuses a second origin and a step backwards", function()
		local Progress, events = fresh_progress()
		helpers.assert_eq(Progress.current(), nil)
		helpers.assert_eq(Progress.step("install", "download"), true)
		helpers.assert_eq(Progress.step("approval", "approval"), false, "another origin waits for the end")
		helpers.assert_eq(Progress.step("install", "install"), true)
		helpers.assert_eq(Progress.step("install", "download"), false, "no step backwards")
		helpers.assert_eq(Progress.step("install", "nonsense"), false)
		helpers.assert_eq(Progress.current().index, 3)
		helpers.assert_eq(Progress.current().total, #Progress.STEPS)
		helpers.assert_eq(Progress.finish("install", "done"), true)
		helpers.assert_eq(Progress.current(), nil)
		helpers.assert_eq(Progress.finish("install", "done"), false, "no session, nothing published")
		helpers.assert_eq(trail(events), { "step:download", "step:install", "done:install" })
	end)

	helpers.it("still tells every observer when one of them throws", function()
		local Progress, events = fresh_progress()
		Progress.subscribe(function() error("broken observer") end)
		local after = {}
		Progress.subscribe(function(event) after[#after + 1] = event.kind end)
		Progress.step("install", "install")
		helpers.assert_eq(#events, 1)
		helpers.assert_eq(after, { "step" })
	end)

	helpers.it("reports the install's steps through to done", function()
		local installer_, events = installer(function()
			return 0, "OWNED_RUNTIME_INSTALL|1|files-published-services-observed-staging-retired\n"
		end)
		helpers.assert_eq(install(installer_).ok, true)
		helpers.assert_eq(trail(events), { "step:download", "step:install", "step:activate", "done:activate" })
		-- Field report 2026-12-18: the window's log area stayed empty during the install.
		helpers.assert_eq(note_trail(events), { "admin_password:running", "admin_password:done",
			"old_runtime_retired:done", "files_copied:done", "services_started:done" })
	end)

	helpers.it("names the failed step and its reason, and a cancel is not a failure", function()
		local failing, events = installer(function() return 75, "OWNED_RUNTIME_INSTALL_REQUEST|1|failed|1\n" end,
			{ daemon_present = true })
		install(failing)
		helpers.assert_eq(trail(events), { "step:install", "failed:install" })
		helpers.assert_eq(events[#events].reason, "install_failed")
		local notes = note_trail(events)
		helpers.assert_eq(notes[#notes], "files_copied:running", "the failure lands on the action it stopped")
		local cancelled, cancel_events = installer(function() return 1, "OWNED_RUNTIME_INSTALL_REQUEST|1|cancelled\n" end,
			{ daemon_present = true })
		install(cancelled)
		helpers.assert_eq(trail(cancel_events), { "step:install", "cancelled:install" })
		helpers.assert_eq(note_trail(cancel_events), { "admin_password:running" }, "a closed prompt notes nothing more")
		-- Field report 2026-12-20: a launcher refused before the prompt showed the password typed and the old runtime
		-- retired, although no prompt was shown.
		local refused, refused_events = installer(function()
			return 77, "OWNED_RUNTIME_INSTALL_REQUEST|1|refused|launcher_tree_refused-protection-acl-allow-entry\n"
		end, { daemon_present = true })
		install(refused)
		helpers.assert_eq(trail(refused_events), { "step:install", "failed:install" })
		helpers.assert_eq(refused_events[#refused_events].reason, "install_launcher_location")
		helpers.assert_eq(refused_events[#refused_events].detail, "launcher_tree_refused-protection-acl-allow-entry")
		helpers.assert_eq(note_trail(refused_events), { "admin_password:running" }, "a refusal before the prompt notes no password")
		local no_launcher, none = installer(function() error("never runs") end,
			{ launcher = function() return nil, "unsigned" end })
		helpers.assert_eq(install(no_launcher).reason, "install_launcher_unavailable")
		helpers.assert_eq(#none, 0, "a refusal before any step is the dialog's to report")
	end)

	helpers.it("shows the artifact download with its size, then its checks, then hands over", function()
		local Progress, events = fresh_progress()
		package.loaded["keyboard.adapters.karabiner.ke_paths"] = nil
		package.loaded["keyboard.adapters.runtime.artifact_fetch"] = nil
		local Fetch = require("keyboard.adapters.runtime.artifact_fetch")
		local files = {}
		local digest_ok = true
		local listing = table.concat({ Fetch.HELPER .. "/", Fetch.PRODUCTS[1], Fetch.PRODUCTS[2], Fetch.PRODUCTS[3],
			Fetch.PRODUCTS[4] }, "\n") .. "\n"
		local verbose = string.rep("-rwxr-xr-x 0 0 0 9 Jan 1 1970 x\n", 5)
		local fetcher = Fetch.new({
			network_command = function(args) return "/usr/bin/curl", args end,
			exec = function(executable, args, _, callback)
				local name = executable:match("[^/]+$")
				if name == "stat" then return callback(0, "4096\n") end
				if name == "shasum" then return callback(0, (digest_ok and DIGEST or string.rep("cd", 32)) .. "  x\n") end
				if name == "tar" and args[1] == "-tvzf" then return callback(0, verbose) end
				if name == "tar" and args[1] == "-tzf" then return callback(0, listing) end
				if name == "tar" then
					for _, product in ipairs(Fetch.PRODUCTS) do files[args[4] .. "/" .. product] = true end
				end
				if name == "mv" then
					local moved = {}
					for path in pairs(files) do
						if path:sub(1, #args[1]) == args[1] then moved[#moved + 1] = path end
					end
					for _, path in ipairs(moved) do files[args[2] .. path:sub(#args[1] + 1)] = true; files[path] = nil end
				end
				callback(0, "", "")
			end,
			exists = function(path) return files[path] ~= nil end,
			read = function(path) return type(files[path]) == "string" and files[path] or nil end,
			write = function(path, content) files[path] = content; return true end,
			expand = function(path) return (path:gsub("^~", "/Users/test")) end,
			progress = Progress.reporter("artifact_fetch"),
		})
		local pin = { version = "16.3.0-ergopti.1", file_name = "R.tar.gz", sha256 = DIGEST, size = 4096,
			source_url = "https://example.invalid/R.tar.gz" }
		local result
		fetcher.ensure(pin, function(ok) result = ok end)
		helpers.assert_eq(result, true)
		helpers.assert_eq(trail(events), { "step:download", "step:verify", "released:verify" })
		helpers.assert_eq(events[1].transfer.bytes, 4096)
		helpers.assert_true(events[1].transfer.path:find("R.tar.gz.partial", 1, true) ~= nil, events[1].transfer.path)
		-- A kept payload runs no step, so it reports nothing.
		local before = #events
		fetcher.ensure(pin, function(ok) result = ok end)
		helpers.assert_eq(#events, before)
		-- A digest refusal names the verify step and its reason.
		files = {}
		digest_ok = false
		fetcher.ensure(pin, function(ok) result = ok end)
		helpers.assert_eq(result, false)
		helpers.assert_eq(events[#events].kind, "failed")
		helpers.assert_eq(events[#events].step, "verify")
		helpers.assert_eq(events[#events].reason, Fetch.REASON.DIGEST)
	end)

	helpers.it("shows the approval wait, its end before the reload, and a deadline passed", function()
		local Progress, events = fresh_progress()
		package.loaded["keyboard.adapters.runtime.approval_watch"] = nil
		local Watch = require("keyboard.adapters.runtime.approval_watch")
		local allowed, clock, pending, reload_trail = false, 0, nil, nil
		local enabled = "*\t*\tG43BCU2T37\torg.pqrs.Karabiner-DriverKit-VirtualHIDDevice (8.5.0/8.5.0)\t"
			.. "org.pqrs.Karabiner-DriverKit-VirtualHIDDevice\t[activated enabled]\n"
		local function watch()
			return Watch.new({
				listing = function(callback) callback(allowed and enabled or "") end,
				now = function() return clock end,
				after = function(seconds, fn) pending = function() clock = clock + seconds; fn() end; return "h", true end,
				cancel = function() end,
				open_settings = function() return true end,
				reload = function() reload_trail = trail(events) end,
				version = function() return "8.5.0" end,
				progress = Progress.reporter("approval", function() end),
			})
		end
		watch().start()
		helpers.assert_eq(trail(events), { "step:approval" })
		helpers.assert_eq(type(events[1].retry), "function", "the approval offers a retry")
		allowed = true
		pending()
		helpers.assert_eq(reload_trail, { "step:approval", "done:approval" }, "done is told before the reload")
		allowed, clock = false, 0
		watch().start()
		while pending and clock < Watch.APPROVAL_TIMEOUT_SEC + Watch.APPROVAL_POLL_SEC do
			local next_look = pending
			pending = nil
			next_look()
		end
		helpers.assert_eq(events[#events].kind, "failed")
		helpers.assert_eq(events[#events].reason, Watch.REASON_TIMEOUT)
	end)

	helpers.it("reports the driver-only update's steps", function()
		local Progress, events = fresh_progress()
		package.loaded["keyboard.adapters.runtime.vhid_update"] = nil
		local Update = require("keyboard.adapters.runtime.vhid_update")
		local sha = "d73d6d9428f0f80b87b8a8ba8a1031f2cbc3bc1fa6b74842d1f1b764b2916fc9"
		local updater = Update.new({
			network_command = function(args) return "/usr/bin/curl", args end,
			exec = function(executable, _, _, callback)
				local name = executable:match("[^/]+$")
				if name == "stat" then return callback(0, "2089117\n") end
				if name == "shasum" then return callback(0, sha .. "  x\n") end
				callback(0, "", "")
			end,
			expand = function(path) return (path:gsub("^~", "/Users/test")) end,
			progress = Progress.reporter("driver_update"),
		})
		local file = "Karabiner-DriverKit-VirtualHIDDevice-8.5.0.pkg"
		local result
		updater.update({ version = "8.5.0", team_identifier = "G43BCU2T37", file_name = file, sha256 = sha,
			size = 2089117, source_url = "https://github.com/pqrs-org/Karabiner-DriverKit-VirtualHIDDevice/releases/"
				.. "download/v8.5.0/" .. file }, function(ok) result = ok end)
		helpers.assert_eq(result, true)
		helpers.assert_eq(trail(events), { "step:download", "step:install", "step:activate", "done:activate" })
	end)

	helpers.it("shows the window, the menu bar and a retry dialog for each event", function()
		local Progress = fresh_progress()
		package.loaded["keyboard.ui.runtime_install_progress"] = nil
		local Presenter = require("keyboard.ui.runtime_install_progress")
		local calls, menubar, timers, deferred, alerts, retried, logs = {}, {}, {}, {}, {}, 0, {}
		local session, active = 0, false
		local window = {
			show = function(opts) session = session + 1; active = true; calls[#calls + 1] = "show:" .. opts.kind; return true end,
			session_id = function() return session end,
			is_active = function() return active end,
			hide = function() active = false; calls[#calls + 1] = "hide" end,
			set_step = function(text) calls[#calls + 1] = "step:" .. text end,
			set_progress = function(pct) calls[#calls + 1] = "progress:" .. tostring(pct) end,
			transfer = function(done, total) calls[#calls + 1] = "transfer:" .. done .. "/" .. total end,
			complete = function(ok) calls[#calls + 1] = "complete:" .. tostring(ok) end,
			set_error = function(text) calls[#calls + 1] = "error:" .. text end,
			set_step_log = function(lines) logs[#logs + 1] = lines end,
		}
		Presenter.attach({
			window = window,
			now = function() return 0 end,
			every = function(_, fn) timers[#timers + 1] = fn; return #timers end,
			cancel = function(handle) timers[handle] = function() error("a stopped measure ran") end end,
			frame_sec = 0.25,
			size = function() return 1024 end,
			defer = function(fn) deferred[#deferred + 1] = fn; return true end,
			alert = function(title, body, first) alerts[#alerts + 1] = { title = title, body = body }; return first end,
			menubar = function(text, tooltip) menubar[#menubar + 1] = { text = text, tooltip = tooltip } end,
			log_path = function() return "/Users/test/Documents/runtime-install.log" end,
		})
		helpers.assert_throws(function() Presenter.attach({}) end)

		local reporter = Progress.reporter("artifact_fetch", function() retried = retried + 1 end)
		reporter.step("download", { path = "/tmp/a.partial", bytes = 4096 })
		helpers.assert_eq(calls[1], "show:" .. Presenter.KIND)
		helpers.assert_true(calls[2]:find("^step:") ~= nil, calls[2])
		helpers.assert_eq(calls[3], "transfer:0/4096")
		helpers.assert_eq(menubar[1].text, Presenter.MENUBAR_GLYPH .. " 1/" .. #Progress.STEPS)
		helpers.assert_true(type(menubar[1].tooltip) == "string" and menubar[1].tooltip ~= "")
		timers[1]()
		helpers.assert_eq(calls[#calls], "transfer:1024/4096", "the download is measured")
		reporter.step("verify")
		helpers.assert_eq(#calls, 6, "one window, a new step and its fill")
		helpers.assert_eq(calls[6], "progress:20")
		reporter.failed("artifact_digest_mismatch", "bad digest")
		helpers.assert_true(calls[#calls]:find("^error:") ~= nil, calls[#calls])
		helpers.assert_eq(logs[#logs][#logs[#logs]].state, "failed", "the step log ends on the failure")
		helpers.assert_eq(menubar[#menubar].text, nil, "the menu bar status is cleared")
		helpers.assert_eq(#deferred, 1, "the failure dialog waits for the run loop")
		deferred[1]()
		helpers.assert_true(alerts[1].body:find("runtime-install.log", 1, true) ~= nil, "the dialog names the log: "
			.. alerts[1].body)
		helpers.assert_eq(retried, 1, "« Retry » runs the part again")

		-- The install's own dialog reports its failure: no second dialog.
		local install = Progress.reporter("install")
		install.step("install")
		install.failed("install_failed", "status 1")
		helpers.assert_eq(#deferred, 1)
		install.step("install")
		install.done()
		helpers.assert_eq(calls[#calls], "complete:true")
		Presenter.detach()
	end)

	-- Field report 2026-12-18: the window showed « Préparation… » above an empty black area.
	helpers.it("fills the log area with a live step log and names the current action in the menu bar", function()
		local Progress = fresh_progress()
		package.loaded["keyboard.ui.runtime_install_progress"] = nil
		local Presenter = require("keyboard.ui.runtime_install_progress")
		local logs, menubar, clock, session, active = {}, {}, 10, 0, false
		Presenter.attach({
			window = {
				show = function() session = session + 1; active = true; return true end,
				session_id = function() return session end,
				is_active = function() return active end,
				hide = function() active = false end,
				set_step = function() end, set_progress = function() end, transfer = function() end,
				complete = function() end, set_error = function() end,
				set_step_log = function(lines) logs[#logs + 1] = lines end,
			},
			now = function() return clock end,
			every = function() return 1 end, cancel = function() end, frame_sec = 0.25,
			size = function() return nil end, defer = function() return true end,
			alert = function() return nil end,
			menubar = function(text, tooltip) menubar[#menubar + 1] = { text = text, tooltip = tooltip } end,
			log_path = function() return named("/Users/test/{LOGS}/today.log") end,
		})
		local reporter = Progress.reporter("install")
		reporter.step("install")
		reporter.note(Progress.NOTES.ADMIN_PASSWORD, "running")
		local current = logs[#logs]
		helpers.assert_eq(#current, 2)
		helpers.assert_eq(current[1].state, "done", "the step line yields to its first action")
		helpers.assert_eq(current[2].state, "running")
		helpers.assert_true(current[2].text:find("karabiner.install_progress.note.admin_password", 1, true) ~= nil
			or current[2].text:find("administrat", 1, true) ~= nil, current[2].text)
		helpers.assert_true(menubar[#menubar].tooltip:find("administrat", 1, true) ~= nil
			or menubar[#menubar].tooltip:find("admin_password", 1, true) ~= nil, "the menu bar names the action")
		clock = 14
		reporter.note(Progress.NOTES.ADMIN_PASSWORD, "done")
		reporter.note(Progress.NOTES.FILES_COPIED, "running")
		reporter.failed("install_failed", "administrator shell status 1")
		current = logs[#logs]
		helpers.assert_eq(current[2].state, "done")
		helpers.assert_eq(current[3].state, "failed", "the failing action is the red line")
		helpers.assert_eq(current[#current].state, "failed")
		helpers.assert_true(current[#current].text:find("today.log", 1, true) ~= nil, "the failure names the log")
		Presenter.detach()
	end)

	-- Field report 2026-12-21: the log ended at the install's outcome; the in-place admission that follows, and the
	-- driver approval it may wait for, showed only in the menu bar and the Tap-Holds title (install-admission-log).
	helpers.it("keeps the in-place admission in the install's step log (install-admission-log)", function()
		local function run(statuses)
			local installer_, events = installer(function()
				return 0, "OWNED_RUNTIME_INSTALL|1|files-published-services-observed-staging-retired\n"
			end, { daemon_present = true })
			local scheduled = {}
			local dialog_util = { block_alert = function(_, _, first) return first end }
			local deferred = { after = function(_, fn) scheduled[#scheduled + 1] = fn; return true end }
			package.loaded["ai.ui.owned_runtime_install"] = nil
			package.loaded["core.ui.engine.dialog_util"] = dialog_util
			package.loaded["core.timing.engine.deferred_work"] = deferred
			local Offer = require("ai.ui.owned_runtime_install")
			local looks, at_readmit = 0, nil
			local remap = {
				install_owned_runtime = function(on_done) installer_.install(on_done); return true end,
				readmit_owned_runtime = function() return true end,
				owned_runtime_status = function()
					looks = looks + 1
					return statuses[math.min(looks, #statuses)]
				end,
				OWNED_INSTALL_REASONS = { capture_identity_refused = true, runtime_not_installed = true },
			}
			local journal = { read = function() return nil end, clear = function() return true end,
				write = function() return true end }
			Offer.open(remap, function() at_readmit = trail(events) end, journal)
			local guard = 0
			while #scheduled > 0 and guard < 1000 do
				guard = guard + 1
				-- The result dialog is closed, so a failure's « Retry » is never taken.
				dialog_util.block_alert = function() return nil end
				table.remove(scheduled, 1)()
			end
			package.loaded["core.ui.engine.dialog_util"] = nil
			package.loaded["core.timing.engine.deferred_work"] = nil
			package.loaded["ai.ui.owned_runtime_install"] = nil
			return events, at_readmit
		end
		local events, at_readmit = run({ { state = "starting" }, { state = "ready" } })
		helpers.assert_eq(at_readmit, { "step:install", "step:activate" }, "the install's session is still open")
		helpers.assert_eq(trail(events), { "step:install", "step:activate", "done:activate" })
		helpers.assert_eq(events[#events].origin, "admission", "the admission ends the install's session")
		local notes = note_trail(events)
		helpers.assert_eq(notes[#notes - 1], "owner_admission:running")
		helpers.assert_eq(notes[#notes], "owner_admission:done")
		events = run({ { state = "starting" }, { state = "unavailable", reason = "capture_identity_refused" } })
		helpers.assert_eq(trail(events), { "step:install", "step:activate", "failed:activate" })
		helpers.assert_eq(events[#events].reason, "install_not_admitted")
		notes = note_trail(events)
		helpers.assert_eq(notes[#notes], "owner_admission:failed", "the refusal lands on the admission's line")
	end)

	helpers.it("lets the driver approval take over the admission's session, in one step log (install-admission-log)", function()
		local Progress, events = fresh_progress()
		local StepLog = require("keyboard.engine.runtime.install_step_log")
		local log = StepLog.new(function() return 0 end)
		Progress.subscribe(log.apply)
		helpers.assert_eq(Progress.hand_over("install", "admission"), false, "no session, nothing handed")
		Progress.step("install", "activate")
		helpers.assert_eq(Progress.hand_over("install", "admission"), true)
		helpers.assert_eq(Progress.current().origin, "admission")
		helpers.assert_eq(Progress.finish("install", "done"), false, "the install's own end is then ignored")
		Progress.note("admission", Progress.NOTES.OWNER_ADMISSION, "running")
		helpers.assert_eq(Progress.step("approval", "approval"), false, "no take-over before the yield")
		helpers.assert_eq(Progress.yield_to("admission", "approval"), true)
		helpers.assert_eq(Progress.step("approval", "approval", nil, function() end), true)
		helpers.assert_eq(Progress.current().origin, "approval")
		helpers.assert_eq(Progress.finish("admission", "done"), false, "the admission's end is the approval's now")
		helpers.assert_eq(Progress.finish("approval", "done"), true)
		helpers.assert_eq(trail(events), { "step:activate", "step:approval", "done:approval" })
		local kinds = {}
		for _, line in ipairs(log.lines()) do kinds[#kinds + 1] = line.kind .. ":" .. tostring(line.name) .. ":" .. line.state end
		helpers.assert_eq(kinds, { "step:activate:done", "note:owner_admission:done", "step:approval:done",
			"outcome:nil:done" }, "one log from the activation to the approval")
		helpers.assert_eq(Progress.ORIGIN, require("keyboard.engine.runtime_install_names").ORIGIN)
	end)

	helpers.it("reads its step notes from the shared names, which refuse a typo", function()
		local Progress = fresh_progress()
		local Names = require("keyboard.engine.runtime_install_names")
		helpers.assert_eq(Progress.NOTES, Names.NOTE, "the notes are the common table, not a driver copy")
		helpers.assert_eq(Progress.NOTES.FILES_COPIED, "files_copied")
		local ok = pcall(function() return Progress.NOTES.FILE_COPIED end)
		helpers.assert_true(not ok, "an unknown note name raises instead of reading as nil")
	end)

	helpers.it("gives the Tap-Holds title the warning dot while an install runs", function()
		local Progress = fresh_progress()
		package.loaded["tap_hold.ui.tap_holds_status"] = nil
		local Status = require("tap_hold.ui.tap_holds_status")
		local karabiner = { owned_runtime_status = function() return { state = "unavailable", reason = "runtime_not_installed" } end }
		helpers.assert_eq(Status.read(karabiner, false, false), "unreachable")
		Progress.step("install", "install")
		helpers.assert_eq(Status.read(karabiner, false, false), "warming")
		helpers.assert_eq(Status.read(karabiner, true, false), "warming")
		Progress.finish("install", "done")
	end)

	helpers.it("keeps the menu bar status across every redraw", function()
		local source = assert(helpers.read_driver_source("M.set_status_text = function(text, tooltip)"))
		local declared = source:find("local _status_text, _status_tooltip = nil, nil", 1, true)
		local icon = source:find("local function update_icon(custom_text)", 1, true)
		local kept = source:find("custom_text = custom_text or _status_text", 1, true)
		helpers.assert_true(declared ~= nil and icon ~= nil and kept ~= nil, "update_icon must read the lasting status")
		helpers.assert_true(declared < icon and icon < kept, "the status local is declared above the closure")
		helpers.assert_true(source:find("M.set_status_text = function(text, tooltip)", 1, true) ~= nil)
	end)
end)
