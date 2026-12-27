--- tests/unit/keyboard/engine/runtime_install/test_install_run_outcomes.lua

--- ==============================================================================
--- MODULE: Owned Runtime Install Run Outcomes
--- DESCRIPTION:
--- What an install and a repair run, what the progress window shows for each
--- answer of the launcher, what the log says and how the callers are answered.
--- ==============================================================================

local helpers = require("tests.helpers")
local Harness = require("tests.support.keyboard.runtime_ports_harness")

local MODULE = "keyboard.adapters.runtime.install"
local TAG = "remap.runtime_install"
local LAUNCHER = "/Applications/App.app/Contents/MacOS/App"
local ENVIRONMENT = { LAUNCHER_FACT = "1" }
local MANAGER = "/Applications/.Karabiner-VirtualHIDDevice-Manager.app/Contents/MacOS/Karabiner-VirtualHIDDevice-Manager"
local DAEMON = "/Library/Application Support/org.pqrs/Karabiner-DriverKit-VirtualHIDDevice/Applications/"
	.. "Karabiner-VirtualHIDDevice-Daemon.app/Contents/MacOS/Karabiner-VirtualHIDDevice-Daemon"
local INSTALLED = "OWNED_RUNTIME_INSTALL|1|files-published-services-observed-staging-retired\n"
local REPAIRED = "OWNED_RUNTIME_REPAIR|1|service-repaired-observed\n"

--- Builds an installer over a fake Mac where the driver is installed.
--- @param answer table Launcher answer { code, stdout }, or { "hold" }.
--- @param body function fn(world) with installer, commands, lines, events, diagnosed.
--- @param changes table|nil Replaced ports, and `manager` for the manager's answer.
local function with_installer(answer, body, changes)
	changes = changes or {}
	Harness.with_module(MODULE, function(Install, lines)
		local exec, commands = Harness.runner(function(executable)
			if executable == LAUNCHER then return answer[1], answer[2] end
			return table.unpack(changes.manager or { 0, "", "" }, 1, 3)
		end)
		local reporter, events = Harness.reporter(changes.without_notes)
		local diagnosed = {}
		local ports = {
			exec = exec, progress = reporter,
			launcher = function() return LAUNCHER, nil, ENVIRONMENT end,
			exists = function(path) return path == DAEMON or path == MANAGER end,
			fetch_driver = function() error("the driver is installed") end,
			diagnose_launcher = function(token) diagnosed[#diagnosed + 1] = token end,
		}
		for name, port in pairs(changes.ports or {}) do ports[name] = port end
		if changes.silent then ports.progress = nil end
		body({ installer = Install.new(ports), commands = commands, lines = lines, events = events,
			diagnosed = diagnosed, Install = Install })
	end)
end

--- Runs a role and returns its one answer.
local function run(world, role)
	local answers = {}
	world.installer[role](function(...) answers[#answers + 1] = table.pack(...) end)
	helpers.assert_eq(#answers, 1, "the caller is answered once")
	return { table.unpack(answers[1], 1, answers[1].n) }
end

--- The step and notes the window shows before a run ends.
local function shown(...)
	local events = { { "step", "install" }, { "note", "admin_password", "running" } }
	for _, event in ipairs({ ... }) do events[#events + 1] = event end
	return events
end

local START = "start " .. TAG .. ": Installing Ergopti's own Karabiner runtime on the user's request…"





-- ==============================
-- ==============================
-- ======= 1/ The Install =======
-- ==============================
-- ==============================

helpers.describe("owned runtime install: a run that succeeds", function()
	helpers.it("runs the role, then the activation, with their deadlines and environment", function()
		with_installer({ 0, INSTALLED }, function(world)
			helpers.assert_eq(run(world, "install"), { true })
			helpers.assert_eq(Harness.vectors(world.commands), {
				{ LAUNCHER, { "--request-owned-runtime-install" }, 900 }, { MANAGER, { "activate" }, 60 },
			})
			helpers.assert_eq(world.commands[1].environment, ENVIRONMENT)
			helpers.assert_eq(world.events, shown({ "note", "admin_password", "done" }, { "note", "old_runtime_retired", "done" },
				{ "note", "files_copied", "done" }, { "note", "services_started", "done" }, { "step", "activate" }, { "done" }))
			helpers.assert_eq(world.lines, { START,
				"success " .. TAG .. ": Owned runtime installed and the driver activation requested." })
		end)
	end)

	helpers.it("ends the progress session only after the callers were answered", function()
		with_installer({ 0, INSTALLED }, function(world)
			local last
			world.installer.install(function() last = world.events[#world.events] end)
			helpers.assert_eq(last, { "step", "activate" })
			helpers.assert_eq(world.events[#world.events], { "done" })
		end)
	end)

	helpers.it("downloads the missing driver before the role", function()
		local seen = {}
		with_installer({ 0, INSTALLED }, function(world)
			seen.commands = world.commands
			helpers.assert_eq(run(world, "install"), { true })
			helpers.assert_eq(seen.before, 0, "nothing runs before the download")
			helpers.assert_eq({ world.events[1], world.events[2] }, { { "step", "download" }, { "step", "install" } })
		end, { ports = {
			exists = function(path) return path == MANAGER end,
			fetch_driver = function(callback) seen.before = #seen.commands; callback(true) end,
		} })
	end)

	helpers.it("runs without a reporter, or with one that takes no notes", function()
		with_installer({ 0, INSTALLED }, function(world)
			helpers.assert_eq(run(world, "install"), { true })
		end, { silent = true })
		with_installer({ 0, INSTALLED }, function(world)
			helpers.assert_eq(run(world, "install"), { true })
		end, { silent = true, ports = { exists = function(path) return path == MANAGER end,
			fetch_driver = function(callback) callback(true) end } })
		for _, answer in ipairs({ { 1, "OWNED_RUNTIME_INSTALL_REQUEST|1|cancelled\n" }, { 0, "" } }) do
			with_installer(answer, function(world) helpers.assert_eq(run(world, "install")[1], false) end, { silent = true })
		end
		with_installer({ 0, INSTALLED }, function(world)
			helpers.assert_eq(run(world, "install"), { true })
			helpers.assert_eq(world.events, { { "step", "install" }, { "step", "activate" }, { "done" } })
		end, { without_notes = true })
	end)
end)

helpers.describe("owned runtime install: a run that is refused", function()
	helpers.it("shows what the administrator shell did before each failure", function()
		local password, retired = { "note", "admin_password", "done" }, { "note", "old_runtime_retired", "done" }
		local request = "OWNED_RUNTIME_INSTALL_REQUEST|1|"
		local cases = {
			{ 1, request .. "cancelled\n", "install_cancelled", {} },
			{ 1, "", "install_unanswered", {} },
			{ 77, request .. "refused|artifact_absent\n", "install_refused", {} },
			{ 75, request .. "failed|77|install_busy\n", "install_busy", { password } },
			{ 75, request .. "failed|1|stage\n", "install_failed", { password, retired, { "note", "files_copied", "running" } } },
			{ 75, request .. "failed|75|helper|refused-journal\n", "install_cleanup_pending",
				{ password, retired, { "note", "files_copied", "done" }, { "note", "services_started", "running" } } },
		}
		for _, case in ipairs(cases) do
			with_installer({ case[1], case[2] }, function(world)
				local answer = run(world, "install")
				helpers.assert_eq({ answer[1], answer[2] }, { false, case[3] })
				helpers.assert_eq(#world.commands, 1, "no activation")
				local expected = shown(table.unpack(case[4]))
				local cancelled = case[3] == "install_cancelled"
				expected[#expected + 1] = cancelled and { "cancelled" } or { "failed", case[3], answer[3] }
				helpers.assert_eq(world.events, expected, case[3])
				helpers.assert_eq(world.lines, { START, cancelled
					and "info " .. TAG .. ": Owned runtime install cancelled at the administrator prompt."
					or "error " .. TAG .. ": Owned runtime install refused (" .. case[3] .. "): " .. answer[3] })
				helpers.assert_eq(world.diagnosed, {})
			end)
		end
	end)

	helpers.it("hands the helper's cause to the caller", function()
		with_installer({ 75, "OWNED_RUNTIME_INSTALL_REQUEST|1|failed|75|helper|refused-journal\n" }, function(world)
			helpers.assert_eq(run(world, "install"), { false, "install_cleanup_pending",
				"the helper left cleanup pending at step helper, trail refused-journal", "journal" })
		end)
	end)

	helpers.it("collects the launcher's facts after each of its own refusals", function()
		for _, token in ipairs({ "launcher_unsigned", "launcher_signature_invalid", "launcher_not_app_bundle",
			"launcher_leaf_changed", "launcher_tree_refused", "launcher_path_translocated" }) do
			with_installer({ 77, "OWNED_RUNTIME_INSTALL_REQUEST|1|refused|" .. token .. "\n" }, function(world)
				run(world, "install")
				helpers.assert_eq(world.diagnosed, { token })
			end)
		end
	end)

	helpers.it("names a missing launcher and a driver that could not be downloaded", function()
		with_installer({ 0, INSTALLED }, function(world)
			helpers.assert_eq(run(world, "install"), { false, "install_launcher_unavailable", "no bundle" })
			helpers.assert_eq({ world.commands, world.diagnosed }, { {}, {} })
			helpers.assert_eq(world.lines, { "error " .. TAG
				.. ": Owned runtime install refused (install_launcher_unavailable): no bundle" })
			helpers.assert_eq(world.events, { { "failed", "install_launcher_unavailable", "no bundle" } })
		end, { ports = { launcher = function() return nil, "no bundle" end } })
		with_installer({ 0, INSTALLED }, function(world)
			helpers.assert_eq(run(world, "install"), { false, "install_driver_failed", "vhid_update_download_failed: offline" })
			helpers.assert_eq(world.commands, {})
		end, { ports = { exists = function() return false end,
			fetch_driver = function(callback) callback(false, "vhid_update_download_failed", "offline") end } })
	end)

	helpers.it("names an activation that could not be asked for", function()
		local cases = {
			{ { manager = { 3, "", "denied \n\n" } }, "the manager answered status 3: denied", 2 },
			{ { manager = { 3, "", "" } }, "the manager answered status 3", 2 },
			{ { manager = {} }, "the manager answered status nil", 2 },
			{ { ports = { exists = function(path) return path == DAEMON end } },
				"pqrs' VirtualHIDDevice manager is not installed", 1 },
		}
		for _, case in ipairs(cases) do
			with_installer({ 0, INSTALLED }, function(world)
				helpers.assert_eq(run(world, "install"), { false, "install_activation_failed", case[2] })
				helpers.assert_eq(#world.commands, case[3])
				helpers.assert_eq(world.events[#world.events], { "failed", "install_activation_failed", case[2] })
			end, case[1])
		end
	end)
end)





-- ===============================
-- ===============================
-- ======= 2/ The Repair =========
-- ===============================
-- ===============================

helpers.describe("owned runtime repair: its outcomes", function()
	helpers.it("runs only its role and logs each outcome", function()
		local start = "start " .. TAG .. ": Repairing the service of Ergopti's own Karabiner runtime on the user's request…"
		local request = "OWNED_RUNTIME_REPAIR_REQUEST|1|"
		local cases = {
			{ { 0, REPAIRED }, { true }, "success " .. TAG .. ": Owned runtime service repaired." },
			{ { 1, request .. "cancelled\n" }, { false, "install_cancelled" },
				"info " .. TAG .. ": Owned runtime service repair cancelled at the administrator prompt." },
			{ { 77, request .. "refused|driver_absent\n" }, { false, "install_refused", "driver_absent" },
				"error " .. TAG .. ": Owned runtime service repair refused (install_refused): driver_absent" },
		}
		for _, case in ipairs(cases) do
			with_installer(case[1], function(world)
				helpers.assert_eq(run(world, "repair"), case[2])
				helpers.assert_eq(Harness.vectors(world.commands), { { LAUNCHER, { "--request-owned-runtime-repair" }, 900 } })
				helpers.assert_eq(world.commands[1].environment, ENVIRONMENT)
				helpers.assert_eq(world.lines, { start, case[3] })
			end)
		end
	end)

	helpers.it("names a missing launcher without running anything", function()
		with_installer({ 0, REPAIRED }, function(world)
			helpers.assert_eq(run(world, "repair"), { false, "install_launcher_unavailable", "no bundle" })
			helpers.assert_eq(world.commands, {})
			helpers.assert_eq(world.lines, { "error " .. TAG
				.. ": Owned runtime service repair refused (install_launcher_unavailable): no bundle" })
		end, { ports = { launcher = function() return nil, "no bundle" end } })
	end)
end)





-- ==================================
-- ==================================
-- ======= 3/ Waiting Callers =======
-- ==================================
-- ==================================

helpers.describe("owned runtime install and repair: their callers", function()
	helpers.it("refuses one while the other runs, even when the refused caller raises", function()
		local sides = {
			{ "install", "repair", "an install is running", "service repair" },
			{ "repair", "install", "a service repair is running", "install" },
		}
		for _, side in ipairs(sides) do
			with_installer({ "hold" }, function(world)
				world.installer[side[1]](function() end)
				helpers.assert_eq(run(world, side[2]), { false, "install_refused", side[3] })
				local logged = #world.lines
				helpers.assert_eq(logged, 1, "a refused caller that answers normally logs nothing")
				world.installer[side[2]](function() error("broken caller", 0) end)
				helpers.assert_eq({ world.lines[logged + 1], #world.lines }, { "error " .. TAG .. ": Owned runtime "
					.. side[4] .. " callback failed: broken caller.", logged + 1 })
				helpers.assert_eq(#world.commands, 1)
			end)
		end
	end)

	helpers.it("answers every waiter although one raises, then runs again when asked", function()
		for role, words in pairs({ install = "install", repair = "service repair" }) do
			with_installer({ "hold" }, function(world)
				local answered = 0
				world.installer[role](function() error("broken caller", 0) end)
				world.installer[role](function() answered = answered + 1 end)
				world.installer[role](function() answered = answered + 1 end)
				helpers.assert_eq(#world.commands, 1, "the waiters share one run")
				world.commands[1].callback(1, "")
				helpers.assert_eq(answered, 2, role)
				helpers.assert_eq(world.lines[#world.lines],
					"error " .. TAG .. ": Owned runtime " .. words .. " callback failed: broken caller.")
				world.installer[role](function() end)
				helpers.assert_eq(#world.commands, 2, "a settled run leaves the installer free")
			end)
		end
	end)

	helpers.it("names each missing port, a broken reporter and a missing callback", function()
		Harness.with_module(MODULE, function(Install)
			Harness.assert_raises("Missing owned runtime install ports", Install.new, nil)
			local names = { "launcher", "exec", "exists", "fetch_driver", "diagnose_launcher" }
			local function ports(missing)
				local offered = {}
				for _, name in ipairs(names) do offered[name] = name ~= missing and function() end or nil end
				return offered
			end
			for _, name in ipairs(names) do
				Harness.assert_raises("Missing owned runtime install port: " .. name, Install.new, ports(name))
			end
			local broken = ports()
			broken.progress = 5
			Harness.assert_raises("Invalid owned runtime install port: progress", Install.new, broken)
			local installer = Install.new(ports())
			Harness.assert_raises("Missing owned runtime install callback", installer.install, nil)
			Harness.assert_raises("Missing owned runtime repair callback", installer.repair, nil)
		end)
	end)
end)
