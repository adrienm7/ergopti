--- tests/unit/onboarding/privacy_settings/test_privacy_settings_probe_mutation.lua

--- ==============================================================================
--- MODULE: Privacy Settings Probe, Exact Behaviour
--- DESCRIPTION:
--- Pins every read, request, pane, drag target and the restart of the
--- assistant's ports: the exact children spawned, the closed answers for each
--- outcome, and the diagnostic left by each failure.
--- ==============================================================================

local helpers = require("tests.helpers")
local Log = require("tests.support.onboarding.mutation_log")

local TAG = "onboarding.adapters.privacy_settings_probe"
local CORE = "/Lib/Run Time/Core.app/Contents/MacOS/Core"
local MODULES = { "core.logger.engine.logger", "onboarding.adapters.privacy_settings_probe",
	"core.timing.engine.timings", "diagnostics.adapters.field_check_ports", "keyboard.adapters.karabiner.ke_paths",
	"keyboard.adapters.karabiner.lease_helper", "core.fs.adapters.file_system",
	"onboarding.adapters.accessibility_permission", "diagnostics.adapters.runtime_owner_ports",
	"onboarding.adapters.privacy_settings", "core.process.adapters.shell_runner",
	"updater.engine.release_installer", "core.lifecycle.engine.shutdown.termination_coordinator",
	"keyboard.adapters.runtime.vhid" }

local SECONDS = { privacy_access_read_timeout_ms = 4, privacy_access_request_timeout_ms = 60,
	permissions_relaunch_wait_ms = 2.1 }

--- Runs a case against a fresh probe over recording collaborators.
--- @param fn function Receives the probe and the world.
local function with_probe(fn)
	helpers.with_fresh_modules(MODULES, function()
		local logger, lines = Log.new()
		package.loaded["core.logger.engine.logger"] = logger
		local w = { lines = lines, execs = {}, launcher = "/L", trusted = true, runtime = "owned", exists = true,
			paths_asked = {}, opened = {}, open_result = true, app_path = "/Applications/E.app", spawns = {},
			start_result = true, exit_accepted = true, exits = {} }
		package.loaded["core.timing.engine.timings"] = { sec = function(category, key)
			assert(category == "adapters", "unexpected timing category " .. tostring(category))
			return assert(SECONDS[key], "unexpected timing key " .. tostring(key))
		end }
		package.loaded["diagnostics.adapters.field_check_ports"] = { exec = function(...)
			w.execs[#w.execs + 1] = table.pack(...)
		end }
		package.loaded["keyboard.adapters.karabiner.ke_paths"] = {
			OWNED = { CORE_SERVICE = CORE }, RUNTIME_OWNED = "owned", EXTENSIONS_SETTINGS_URL = "extensions:url",
			selected_runtime = function() return w.runtime end,
		}
		package.loaded["keyboard.adapters.karabiner.lease_helper"] = { resolve = function()
			if w.launcher then return w.launcher, nil, { ENV = "1" } end
			return nil, "not packaged"
		end }
		package.loaded["core.fs.adapters.file_system"] = { exists = function(path)
			w.paths_asked[#w.paths_asked + 1] = path
			return w.exists
		end }
		package.loaded["onboarding.adapters.accessibility_permission"] = {
			is_trusted = function() return w.trusted end,
			request_prompt = function() return table.unpack(w.prompt) end,
			grant_app_path = function() return w.app_path, w.app_error end,
		}
		package.loaded["diagnostics.adapters.runtime_owner_ports"] = {
			virtual_hid_extension_version = function() return "6.2.0" end,
		}
		package.loaded["onboarding.adapters.privacy_settings"] = { url = function(pane) return "url:" .. pane end }
		package.loaded["core.process.adapters.shell_runner"] = {
			open = function(url) w.opened[#w.opened + 1] = url; return w.open_result end,
			spawn = function(executable, argv, done)
				w.spawns[#w.spawns + 1] = { executable = executable, argv = argv, done = done }
				return { start = function() return w.start_result end }
			end,
		}
		package.loaded["updater.engine.release_installer"] = { launcher_pid = function() return "4242" end }
		package.loaded["core.lifecycle.engine.shutdown.termination_coordinator"] = {
			request_user_exit = function(reason) w.exits[#w.exits + 1] = reason; return w.exit_accepted end,
		}
		fn(require("onboarding.adapters.privacy_settings_probe"), w)
	end)
end

local function line(level, text) return level .. "|" .. TAG .. "|" .. text end





-- =================================
-- =================================
-- ======= 1/ Closed answers =======
-- =================================
-- =================================

local function register_answer_parsing()
	helpers.it("accepts one word from a clean exit only", function()
		with_probe(function(Probe)
			helpers.assert_eq(Probe.launcher_status(0, "granted"), "granted")
			helpers.assert_eq(Probe.launcher_status(0, "denied"), "missing")
			helpers.assert_eq(Probe.launcher_status(0, "unknown \n"), "missing")
			helpers.assert_eq(Probe.launcher_status(1, "denied"), "failed")
			helpers.assert_eq(Probe.launcher_status(0, " granted"), "failed")
			helpers.assert_eq(Probe.launcher_status(0, "restricted"), "failed")
			helpers.assert_eq(Probe.launcher_status(0, nil), "failed")
		end)
	end)

	helpers.it("fails an unreadable or incompatible driver", function()
		with_probe(function(Probe)
			helpers.assert_eq(Probe.driver_status("0 extension(s)\n", "6.2.0"), "failed")
			helpers.assert_eq(Probe.driver_status(12, "6.2.0"), "failed")
			helpers.assert_eq(Probe.driver_status("0 extension(s)\n", 6), "failed")
			local Vhid = require("keyboard.adapters.runtime.vhid")
			helpers.assert_eq(Probe.driver_status("1 extension(s)\n\t\t" .. Vhid.TEAM_ID .. "\t" .. Vhid.EXTENSION_ID
				.. " (6.2.0/6.2.0)\tVHID\t[activated waiting for user]\n", "6.2.0"), "missing")
		end)
	end)

	helpers.it("cuts the remap core executable down to its bundle", function()
		with_probe(function(Probe)
			helpers.assert_eq(table.pack(Probe.remap_core_app_path()), { n = 1, "/Lib/Run Time/Core.app" })
			package.loaded["keyboard.adapters.karabiner.ke_paths"].OWNED.CORE_SERVICE = "/usr/bin/core"
			helpers.assert_contains(Log.raised(function() Probe.remap_core_app_path() end),
				": remap core path is not inside an app bundle")
		end)
	end)

	helpers.it("applies the runtime's grants only when it is selected and installed", function()
		with_probe(function(Probe, w)
			for _, id in ipairs({ "driver_extension", "remap_input_monitoring" }) do
				w.runtime, w.exists = "owned", true
				helpers.assert_eq(Probe.applicable(id), true)
				w.exists = "yes"
				helpers.assert_eq(Probe.applicable(id), false)
				w.exists, w.runtime = true, "shared"
				helpers.assert_eq(Probe.applicable(id), false)
			end
			helpers.assert_eq(w.paths_asked, { CORE, CORE, CORE, CORE })
			for _, id in ipairs({ "accessibility", "input_monitoring", "screen_recording" }) do
				helpers.assert_eq(Probe.applicable(id), true)
			end
			helpers.assert_eq(Probe.applicable("camera"), false)
		end)
	end)
end

local function register_reads()
	helpers.it("reads Accessibility from the runtime itself", function()
		with_probe(function(Probe, w)
			for _, case in ipairs({ { true, "granted" }, { false, "missing" }, { nil, "failed" }, { "x", "failed" } }) do
				w.trusted = case[1]
				local answer
				Probe.read("accessibility", function(status) answer = status end)
				helpers.assert_eq(answer, case[2])
			end
			helpers.assert_eq(#w.execs, 0)
		end)
	end)

	helpers.it("reads the launcher's grants from a new child each time", function()
		with_probe(function(Probe, w)
			for i, case in ipairs({ { "input_monitoring", "listen_event" }, { "screen_recording", "screen_capture" } }) do
				local answers = {}
				Probe.read(case[1], function(status) answers[#answers + 1] = status end)
				local run = w.execs[i]
				helpers.assert_eq(run[1], "/L")
				helpers.assert_eq(run[2], { "--privacy-access", "status", case[2] })
				helpers.assert_eq(run[3], 4)
				helpers.assert_eq(run[5], { ENV = "1" })
				run[4](0, "granted\n", "")
				helpers.assert_eq(w.lines, {})
				helpers.assert_eq(answers, { "granted" })
			end
		end)
	end)

	helpers.it("logs a failed launcher answer with its exit and both outputs", function()
		with_probe(function(Probe, w)
			local answer
			Probe.read("input_monitoring", function(status) answer = status end)
			w.execs[1][4](9, "noise", "crash")
			helpers.assert_eq(answer, "failed")
			helpers.assert_eq(w.lines, { line("error",
				"The launcher's status of listen_event failed: exit 9, output \"noise\", error \"crash\".") })
		end)
	end)

	helpers.it("answers failed at once without a launcher", function()
		with_probe(function(Probe, w)
			w.launcher = nil
			local answer
			Probe.read("screen_recording", function(status) answer = status end)
			helpers.assert_eq(answer, "failed")
			helpers.assert_eq(Probe.request("input_monitoring", function() end), false, "nothing was started")
			table.remove(w.lines)
			table.remove(w.lines)
			helpers.assert_eq(#w.execs, 0)
			helpers.assert_eq(w.lines, { line("error", "The launcher cannot status screen_capture: not packaged.") })
		end)
	end)

	helpers.it("reads the driver from a clean system extension listing only", function()
		with_probe(function(Probe, w)
			local Vhid = require("keyboard.adapters.runtime.vhid")
			local listing = "1 extension(s)\n*\t*\t" .. Vhid.TEAM_ID .. "\t" .. Vhid.EXTENSION_ID
				.. " (6.2.0/6.2.0)\tVHID\t[activated enabled]\n"
			local answers = {}
			Probe.read("driver_extension", function(status) answers[#answers + 1] = status end)
			local run = w.execs[1]
			helpers.assert_eq({ run[1], run[2], run[3] }, { "/usr/bin/systemextensionsctl", { "list" }, 4 })
			run[4](0, listing)
			run[4](1, listing)
			helpers.assert_eq(answers, { "granted", "failed" })
		end)
	end)

	helpers.it("refuses to read what has no reader, blamed on the caller", function()
		with_probe(function(Probe)
			local err = Log.raised(function() Probe.read("remap_input_monitoring", function() end) end)
			helpers.assert_contains(err, ": privacy_settings_probe.read: unreadable permission remap_input_monitoring")
			helpers.assert_contains(err, "test_privacy_settings_probe_mutation.lua:")
		end)
	end)
end

helpers.describe("privacy probe: closed answers", function()
	register_answer_parsing()
	register_reads()
end)





-- ==============================================
-- ==============================================
-- ======= 2/ Requests, panes and restart =======
-- ==============================================
-- ==============================================

local function register_requests()
	helpers.it("hands the Accessibility prompt's result on", function()
		with_probe(function(Probe, w)
			for _, case in ipairs({ { { true }, true }, { { false, "no api" }, false }, { { "yes", "odd" }, false } }) do
				w.prompt = case[1]
				local got
				helpers.assert_eq(Probe.request("accessibility", function(...) got = table.pack(...) end), true)
				helpers.assert_eq(got, { n = 2, case[2], case[1][2] })
			end
		end)
	end)

	helpers.it("asks the launcher to prompt, with the longer timeout", function()
		with_probe(function(Probe, w)
			local answers = {}
			local function done(ok, status) answers[#answers + 1] = { ok, status } end
			helpers.assert_eq(Probe.request("screen_recording", done), true)
			local run = w.execs[1]
			helpers.assert_eq(run[2], { "--privacy-access", "request", "screen_capture" })
			helpers.assert_eq(run[3], 60)
			run[4](0, "denied", "")
			helpers.assert_eq(w.lines, { line("info", "macOS's screen_recording request answered missing.") })
			run[4](1, "", "")
			helpers.assert_eq(answers, { { true, "missing" }, { false, "failed" } })
			helpers.assert_contains(w.lines[2], "The launcher's request of screen_capture failed: exit 1")
		end)
	end)

	helpers.it("refuses a grant macOS has no prompt for", function()
		with_probe(function(Probe)
			local err = Log.raised(function() Probe.request("driver_extension", function() end) end)
			helpers.assert_contains(err, ": privacy_settings_probe.request: macOS has no prompt for driver_extension")
			helpers.assert_contains(err, "test_privacy_settings_probe_mutation.lua:")
		end)
	end)

	helpers.it("opens the extensions page or the privacy pane, true only on a true start", function()
		with_probe(function(Probe, w)
			helpers.assert_eq(Probe.open_pane("driver_extensions"), true)
			w.open_result = "yes"
			helpers.assert_eq(Probe.open_pane("input_monitoring"), false)
			helpers.assert_eq(w.opened, { "extensions:url", "url:input_monitoring" })
		end)
	end)

	helpers.it("names what to drag for each list", function()
		with_probe(function(Probe, w)
			helpers.assert_eq(Probe.drag_target("remap_core"), "/Lib/Run Time/Core.app")
			helpers.assert_eq(Probe.drag_target("app"), "/Applications/E.app")
			w.app_path, w.app_error = nil, "no path"
			helpers.assert_eq({ Probe.drag_target("app") }, { nil, "no path" })
			local err = Log.raised(function() Probe.drag_target("folder") end)
			helpers.assert_contains(err, ": privacy_settings_probe.drag_target: unknown drag target folder")
			helpers.assert_contains(err, "test_privacy_settings_probe_mutation.lua:")
		end)
	end)
end

local function register_restart()
	helpers.it("waits for the launcher to leave, five looks a second, before reopening", function()
		with_probe(function(Probe)
			helpers.assert_eq(Probe.relaunch_argv("/My.app", "42"), { "-c",
				"(/bin/sh -c 'i=0; while kill -0 42 2>/dev/null && [ $i -lt 11 ]; do /bin/sleep 0.2; i=$((i+1)); done; "
					.. "exec /usr/bin/open \"$0\"' \"$0\" </dev/null >/dev/null 2>&1 &)", "/My.app" })
			helpers.assert_eq(Probe.relaunch_argv("/My.app", nil), { "-c",
				"(/bin/sh -c '/bin/sleep 3; exec /usr/bin/open \"$0\"' \"$0\" </dev/null >/dev/null 2>&1 &)", "/My.app" })
		end)
	end)

	helpers.it("starts the reopen shell, then asks for the controlled exit", function()
		with_probe(function(Probe, w)
			helpers.assert_eq(Probe.relaunch(), true)
			helpers.assert_eq(#w.spawns, 1)
			helpers.assert_eq(w.spawns[1].executable, "/bin/sh")
			helpers.assert_eq(w.spawns[1].argv, Probe.relaunch_argv("/Applications/E.app", "4242"))
			helpers.assert_eq(w.exits, { "permissions_relaunch" })
			helpers.assert_eq(w.lines, {
				line("start", "Restarting /Applications/E.app for the permissions macOS applies at launch…"),
				line("success", "The app is restarting.") })
			w.spawns[1].done(0)
			helpers.assert_eq(#w.lines, 2)
			w.spawns[1].done(2)
			helpers.assert_eq(w.lines[3], line("error", "The reopen shell exited with 2."))
		end)
	end)

	helpers.it("keeps the app running when it cannot be reopened", function()
		with_probe(function(Probe, w)
			w.app_path, w.app_error = nil, "no path"
			helpers.assert_eq(Probe.relaunch(), false)
			helpers.assert_eq(#w.spawns, 0)
			helpers.assert_eq(w.exits, {})
			helpers.assert_eq(w.lines, { line("error", "The app cannot be reopened: no path.") })
		end)
		with_probe(function(Probe, w)
			w.start_result = "pending"
			helpers.assert_eq(Probe.relaunch(), false)
			helpers.assert_eq(w.exits, {})
			helpers.assert_eq(w.lines[2], line("error", "The reopen shell could not start; the app keeps running."))
		end)
		with_probe(function(Probe, w)
			w.exit_accepted = "later"
			helpers.assert_eq(Probe.relaunch(), false)
			helpers.assert_eq(w.lines[2], line("error", "The exit for the restart was refused; the app keeps running."))
			helpers.assert_eq(#w.lines, 2)
		end)
	end)
end

helpers.describe("privacy probe: requests, panes and restart", function()
	register_requests()
	register_restart()
end)
