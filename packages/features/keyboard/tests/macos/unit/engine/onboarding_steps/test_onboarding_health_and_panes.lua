--- tests/unit/keyboard/engine/onboarding_steps/test_onboarding_health_and_panes.lua

--- ==============================================================================
--- MODULE: Karabiner Onboarding Health And Settings Panes
--- DESCRIPTION:
--- Pins what keyboard/engine/runtime/onboarding.lua reads to say each part of
--- the Karabiner stack is ready, for both runtimes, and the System Settings
--- panes it opens.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.keyboard.engine.onboarding_steps.karabiner_onboarding_world")
local Paths = require("keyboard.adapters.karabiner.ke_paths")

local APP = "/Applications/Karabiner-Elements.app"
local EXTENSION = "org.pqrs.Karabiner-DriverKit-VirtualHIDDevice"
local ENABLED = "activated enabled"
local LISTING = "/usr/bin/systemextensionsctl list 2>&1"

--- Runs a scenario over the module as shipped, on a Mac described by its files,
--- its extension listing and its running daemon.
--- @param mac table { files, listing = { output, ok }, running, jobs }.
--- @param run function fn(world).
local function on_mac(mac, run)
	local files = {}
	for _, path in ipairs(mac.files or {}) do files[path] = true end
	local answers = { systemextensionsctl = mac.listing or { "", true } }
	for _, label in ipairs({ Paths.OWNED.VIRTUAL_HID_LABEL, Paths.OWNED.CORE_LABEL }) do
		answers["system/" .. label .. " "] = { "", (mac.jobs or {})[label] == true }
	end
	World.run({ bare = true, files = files, answers = answers }, function(world)
		package.loaded["keyboard.adapters.karabiner.ke_lifecycle"] = {
			is_grabber_running = function() return mac.running == true end,
		}
		run(world)
	end)
end





-- =================================
-- =================================
-- ======= 1/ Shared Runtime =======
-- =================================
-- =================================

helpers.describe("karabiner onboarding: shared runtime health", function()
	helpers.it("finds the application and any of its daemon names", function()
		on_mac({}, function(world)
			helpers.assert_eq(world.onboarding.is_ke_app_installed(), false)
			helpers.assert_eq(world.onboarding.is_grabber_binary_present(), false)
			helpers.assert_eq(world.onboarding.is_grabber_running(), false)
		end)
		on_mac({ files = { APP }, running = true }, function(world)
			helpers.assert_eq(world.onboarding.is_ke_app_installed(), true)
			helpers.assert_eq(world.onboarding.is_grabber_binary_present(), false)
			helpers.assert_eq(world.onboarding.is_grabber_running(), true)
		end)
		for _, path in ipairs({ Paths.GRABBER, Paths.CORE_SERVICE, Paths.CLI }) do
			on_mac({ files = { path } }, function(world)
				helpers.assert_eq(world.onboarding.is_grabber_binary_present(), true, path)
			end)
		end
	end)

	helpers.it("opens each file for reading only and closes it", function()
		on_mac({}, function(world)
			local opened, closed = {}, 0
			io.open = function(path, mode)
				opened[#opened + 1] = path .. " " .. mode
				return { close = function() closed = closed + 1 end }
			end
			world.onboarding.is_ke_app_installed()
			helpers.assert_eq(opened, { APP .. " r" })
			helpers.assert_eq(closed, 1)
		end)
	end)

	helpers.it("never calls an unknown or empty path present", function()
		World.run({ bare = true, before_load = function()
			package.loaded[World.PATHS_MODULE] = { GRABBER = "", CLI = 3 }
		end }, function(world)
			io.open = function() return { close = function() end } end
			helpers.assert_eq(world.onboarding.is_grabber_binary_present(), false)
		end)
	end)
end)

helpers.describe("karabiner onboarding: shared runtime extension", function()
	helpers.it("calls the extension active only when its own line says so", function()
		for _, case in ipairs({
			{ EXTENSION .. " (8.5.0/8.5.0) [" .. ENABLED .. "]", true },
			{ ENABLED .. " " .. EXTENSION, true },
			{ "header\n*\t*\t" .. EXTENSION .. "\t[" .. ENABLED .. "]\nfooter", true },
			{ EXTENSION .. " [activated waiting for user]", false },
			{ "com.other [" .. ENABLED .. "]", false },
			{ EXTENSION .. " [terminated]\ncom.other [" .. ENABLED .. "]", false },
			{ "", false },
		}) do
			on_mac({ listing = { case[1], true } }, function(world)
				helpers.assert_eq(world.onboarding.is_sysext_activated(), case[2], case[1])
				helpers.assert_eq(world.commands, { LISTING })
				helpers.assert_eq(world.lines, {})
			end)
		end
	end)

	helpers.it("calls the extension inactive when it cannot be listed, and logs it", function()
		for _, listing in ipairs({ { EXTENSION .. " " .. ENABLED, false }, { false, true } }) do
			on_mac({ listing = listing }, function(world)
				helpers.assert_eq(world.onboarding.is_sysext_activated(), false)
				helpers.assert_eq(world.lines, { "debug|" .. World.TAG .. "|is_sysext_activated: systemextensionsctl ok="
					.. tostring(listing[2]) .. " — assuming inactive." })
			end)
		end
	end)

	helpers.it("is ready only with the application, its daemon and the extension", function()
		local active = { EXTENSION .. " " .. ENABLED, true }
		for _, case in ipairs({
			{ app = true, binary = true, running = true, extension = true },
			{ app = false, binary = true, running = true, extension = true },
			{ app = true, binary = false, running = true, extension = true },
			{ app = true, binary = true, running = false, extension = true },
			{ app = true, binary = true, running = true, extension = false },
		}) do
			local files = { case.app and APP or "/none", case.binary and Paths.CLI or "/none" }
			on_mac({ files = files, running = case.running, listing = case.extension and active or nil }, function(world)
				local ready = case.app and case.binary and case.running and case.extension
				for _, runtime in ipairs({ false, "shared" }) do
					helpers.assert_eq(world.onboarding.health_check(runtime or nil), { ke_installed = case.app,
						grabber_present = case.binary, grabber_running = case.running, sysext_activated = case.extension,
						all_ok = ready })
					World.assert_last_line(world, "debug", ("Health check: ke=%s grabber_bin=%s grabber_run=%s sysext=%s all_ok=%s.")
						:format(case.app, case.binary, case.running, case.extension, ready))
				end
			end)
		end
	end)

	helpers.it("refuses a runtime it does not know", function()
		on_mac({}, function(world)
			local message = World.raised(function() world.onboarding.health_check("both") end)
			helpers.assert_true(message:find("unknown Karabiner runtime: both", 1, true) ~= nil, message)
		end)
	end)
end)





-- ================================
-- ================================
-- ======= 2/ Owned Runtime =======
-- ================================
-- ================================

helpers.describe("karabiner onboarding: owned runtime health", function()
	helpers.it("is ready only with its files, its two services and the extension", function()
		local owned = Paths.OWNED
		local all_files = { owned.CLI, owned.CORE_SERVICE, owned.CONSOLE, owned.CORE_JOB_FILE }
		local active = { EXTENSION .. " " .. ENABLED, true }
		--- Checks the report of one Mac.
		local function check(missing_file, missing_job, listing)
			local files, jobs = {}, { [owned.VIRTUAL_HID_LABEL] = true, [owned.CORE_LABEL] = true }
			for _, path in ipairs(all_files) do if path ~= missing_file then files[#files + 1] = path end end
			if missing_job then jobs[missing_job] = false end
			on_mac({ files = files, jobs = jobs, listing = listing }, function(world)
				local installed, loaded, extension = missing_file == nil, missing_job == nil, listing ~= nil
				local ready = installed and loaded and extension
				helpers.assert_eq(world.onboarding.health_check("owned"), { runtime_installed = installed,
					jobs_loaded = loaded, sysext_activated = extension, all_ok = ready })
				helpers.assert_eq(world.commands, {
					"/bin/launchctl print system/" .. owned.VIRTUAL_HID_LABEL .. " >/dev/null 2>&1",
					"/bin/launchctl print system/" .. owned.CORE_LABEL .. " >/dev/null 2>&1", LISTING })
				helpers.assert_eq(world.lines, { "debug|" .. World.TAG
					.. ("|Owned health check: installed=%s jobs=%s sysext=%s all_ok=%s."):format(installed, loaded, extension, ready) })
			end)
		end
		check(nil, nil, active)
		for _, path in ipairs(all_files) do check(path, nil, active) end
		check(nil, owned.VIRTUAL_HID_LABEL, active)
		check(nil, owned.CORE_LABEL, active)
		check(nil, nil, nil)
	end)
end)





-- ==================================
-- ==================================
-- ======= 3/ System Settings =======
-- ==================================
-- ==================================

helpers.describe("karabiner onboarding: settings panes", function()
	helpers.it("opens the pane of each approval", function()
		for call, case in pairs({
			open_input_monitoring_pane = { "pane:input_monitoring", "Opening Input Monitoring pane…" },
			open_accessibility_pane = { "pane:accessibility", "Opening Accessibility pane…" },
			open_system_extensions_pane = { Paths.EXTENSIONS_SETTINGS_URL, "Opening System Extensions pane…" },
		}) do
			World.run({ bare = true }, function(world)
				package.loaded["onboarding.adapters.privacy_settings"] = { url = function(pane) return "pane:" .. pane end }
				world.onboarding[call]()
				helpers.assert_eq(world.commands, { "/usr/bin/open '" .. case[1] .. "'" }, call)
				helpers.assert_eq(world.lines, { "info|" .. World.TAG .. "|" .. case[2] }, call)
			end)
		end
	end)
end)
