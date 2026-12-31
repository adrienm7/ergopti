--- tests/unit/menu/about/test_menu_uninstall.lua

--- ==============================================================================
--- MODULE: Menu Uninstall Handoff Tests
--- DESCRIPTION:
--- Exercises cancellation, ownership refusal and the independent removal worker
--- without stopping a real daemon or deleting an installed application.
--- ==============================================================================

local helpers = require("tests.helpers")
local Uninstall = require("menu.ui.transactions.uninstall")
local AppDirs = require("core.fs._generated.app_dirs")

-- The application's names come from the products manifest (generated
-- identifiers), as the worker's arguments do: the Linux folder name, its former
-- names, the Secret Service label older builds stored, and the display name.
local FOLDER = AppDirs.linux.folder_name
local ERASE_NAMES = table.concat({ FOLDER, (table.unpack or unpack)(AppDirs.migration.former_linux) }, ":")
local SECRET = require("core.text._generated.identifiers").linux_desktop.secret_service_application
local RepoPaths = require("core.text._generated.repo_paths")
local DISPLAY = RepoPaths.products["app.display"]

--- Fills a test text's {F} (folder), {N} (erased names), {S} (secret label) and
--- {D} (display name) with the application's names.
--- @param text string
--- @return string
local function named(text)
	local values = { F = FOLDER, N = ERASE_NAMES, S = SECRET, D = DISPLAY }
	return (text:gsub("{([FNSD])}", values))
end

--- Builds inert dependencies and a record of every external operation.
--- @return table opts, table log
local function fixture()
	local log = { commands = {}, quit = 0, failures = 0, erase = false }
	local fields = { "S" }
	for _ = 2, 19 do fields[#fields + 1] = "0" end
	fields[20] = "987654"
	return {
		root = "/home/user's files/prefix/lib/ergopti/linux",
		title = "Uninstall", confirmation = "Confirm", failure = "Failed", missing_program = "Missing {1}",
		run = function(command) log.commands[#log.commands + 1] = command; return true end,
		read = function(path)
			helpers.assert_eq(path, "/proc/self/stat")
			return "123 (a process with ) parentheses) " .. table.concat(fields, " ")
		end,
		getenv = function(key) if key == "DISPLAY" then return ":7" end end,
		confirm = function(_, text) log.confirmation = text; return true end,
		i18n = { get = function(key) return key end },
		paths = {
			get_config_dir = function() return named("/home/user/.config/{F}") end,
			data = function() return named("/home/user/.local/share/{F}") end,
			get_logs_dir = function() return log.logs_dir or named("/home/user/.local/state/{F}/logs") end,
			state = function() return named("/home/user/.local/state/{F}") end,
			cache = function() return named("/home/user/.cache/{F}") end,
		},
		ask = function(_, text, ok_label, cancel_label, default_cancel)
			log.question = { text, ok_label, cancel_label, default_cancel }
			return log.erase
		end,
		fail = function() log.failures = log.failures + 1 end,
		quit = function() log.quit = log.quit + 1 end,
	}, log
end

helpers.describe("Linux menu uninstall", function()
	-- The About row is greyed on a source run; a click that still reaches the
	-- action does nothing: no command, and no « could not be uninstalled ».
	helpers.it("does nothing for a local version run from source (menu-uninstall)", function()
		local opts, log = fixture()
		opts.root = "/checkout/" .. RepoPaths.ids["ergoptia.linux"]
		opts.version_source = "local"
		helpers.assert_eq(Uninstall.run(opts), false)
		helpers.assert_eq(#log.commands, 0)
		helpers.assert_eq(log.quit, 0)
		helpers.assert_eq(log.failures, 0, "no failure dialog for a removal that was never possible")
	end)
	helpers.it("refuses a stamped build outside every install layout (menu-uninstall)", function()
		local opts, log = fixture()
		opts.root = "/tmp/ergopti-release/linux"
		opts.version_source = "build"
		helpers.assert_eq(Uninstall.run(opts), false)
		helpers.assert_eq(#log.commands, 0)
		helpers.assert_eq(log.quit, 0)
		helpers.assert_eq(log.failures, 1)
	end)
	helpers.it("cancellation retains the running application (menu-uninstall)", function()
		local opts, log = fixture()
		opts.confirm = function() return false end
		helpers.assert_eq(Uninstall.run(opts), false)
		helpers.assert_eq(#log.commands, 1)
		helpers.assert_true(log.commands[1]:find(" --check", 1, true) ~= nil)
		helpers.assert_eq(log.quit, 0)
	end)
	helpers.it("moves removal outside the daemon service and waits for its exact identity (menu-uninstall)", function()
		local opts, log = fixture()
		helpers.assert_true(Uninstall.run(opts))
		local command = log.commands[3]
		helpers.assert_true(command:find("systemd-run --user --collect", 1, true) ~= nil)
		helpers.assert_true(command:find(" --wait-owner '123:987654'", 1, true) ~= nil)
		helpers.assert_true(command:find(named(" --gui '{D} — Uninstall' 'Failed' 'Missing {1}'"), 1, true) ~= nil,
			"the independent worker receives composed chrome, unchanged failure body and the missing-program template")
		helpers.assert_true(command:find(" --setenv='DISPLAY=:7'", 1, true) ~= nil)
		helpers.assert_true(command:find("/home/user'\\''s files/prefix'", 1, true) ~= nil)
		helpers.assert_eq(log.quit, 1)
		helpers.assert_eq(log.failures, 0)
	end)
	helpers.it("names every data location in the confirmation (uninstall-erase-data)", function()
		local opts, log = fixture()
		opts.confirmation = "A {1} B {2} C {3} D {4}"
		log.erase = false
		helpers.assert_true(Uninstall.run(opts))
		helpers.assert_eq(log.confirmation, named("A /home/user/.config/{F}\n/home/user/.local/share/{F}")
			.. named(" B /home/user/.local/state/{F}/logs C /home/user/.local/state/{F}\n/home/user/.cache/{F}")
			.. " D dialog.uninstall.credentials_secret_service")
		helpers.assert_eq(table.concat(log.question, "|", 1, 3),
			"dialog.uninstall.erase_question|dialog.uninstall.erase_all|dialog.uninstall.keep_data")
		helpers.assert_eq(log.question[4], true, "keeping the data is the default answer")
		helpers.assert_eq(log.commands[3]:find("--erase", 1, true), nil, "keeping the data erases nothing")
	end)
	helpers.it("hands every owned folder and the secrets to the worker when erasing (uninstall-erase-data)", function()
		local opts, log = fixture()
		log.erase = true
		helpers.assert_true(Uninstall.run(opts))
		local command = log.commands[3]
		for _, part in ipairs({ named(" --erase-names '{N}'"),
			named(" --erase-secrets 'application' '{S}'"), " --erase-incomplete 'dialog.uninstall.erase_incomplete'",
			named(" --erase-data '/home/user/.config/{F}' --erase-data '/home/user/.local/share/{F}'")
				.. named(" --erase-data '/home/user/.local/state/{F}' --erase-data '/home/user/.cache/{F}'") }) do
			helpers.assert_true(command:find(part, 1, true) ~= nil, "missing" .. part)
		end
		helpers.assert_eq(command:find(named("{F}/logs"), 1, true), nil, "the default logs folder goes with its state folder")
		log.commands, log.logs_dir = {}, named("/mnt/logs/{F}")
		helpers.assert_true(Uninstall.run(opts))
		helpers.assert_true(log.commands[3]:find(named(" --erase-data '/mnt/logs/{F}'"), 1, true) ~= nil,
			"a moved logs folder is named on its own")
	end)
	helpers.it("keeps the daemon running when nobody can answer the data question (uninstall-erase-data)", function()
		local opts, log = fixture()
		log.erase = nil
		opts.ask = function() return nil end
		helpers.assert_eq(Uninstall.run(opts), false)
		helpers.assert_eq(#log.commands, 1)
		helpers.assert_eq(log.failures, 1)
		helpers.assert_eq(log.quit, 0)
	end)
	helpers.it("does not close the application when worker launch fails (menu-uninstall)", function()
		local opts, log = fixture()
		opts.run = function(command)
			log.commands[#log.commands + 1] = command
			return not command:find("systemd-run", 1, true)
		end
		helpers.assert_eq(Uninstall.run(opts), false)
		helpers.assert_eq(log.quit, 0)
		helpers.assert_eq(log.failures, 1)
	end)
	helpers.it("refuses an unreadable process identity (menu-uninstall)", function()
		local opts, log = fixture()
		opts.read = function() return nil end
		helpers.assert_eq(Uninstall.run(opts), false)
		helpers.assert_eq(log.quit, 0)
		helpers.assert_eq(#log.commands, 1)
	end)
	helpers.it("keeps the daemon running without a detached worker command (menu-uninstall)", function()
		local opts, log = fixture()
		opts.run = function(command)
			log.commands[#log.commands + 1] = command
			return command:find(" --check", 1, true) ~= nil
		end
		-- Without systemd the detached worker needs setsid, which the trusted resolver lacks.
		local result = helpers.with_available_programs({ setsid = false }, function() return Uninstall.run(opts) end)
		helpers.assert_eq(result, false)
		helpers.assert_eq(log.quit, 0)
		helpers.assert_eq(log.failures, 1)
		helpers.assert_eq(#log.commands, 2, "nothing is launched once setsid is known missing")
	end)
end)

for _, fault in ipairs({ "read_throw", "read_nil", "close_false", "close_throw" }) do
	helpers.it("uninstall refuses a failed proc identity " .. fault, function()
		local opts, log = fixture()
		opts.read = nil
		local original_open, closes = io.open, 0
		io.open = function(path, mode)
			if path ~= "/proc/self/stat" then return original_open(path, mode) end
			return {
				read = function()
					if fault == "read_throw" then error("injected read failure") end
					if fault == "read_nil" then return nil, "injected read failure" end
					return "123 (fixture) S " .. string.rep("0 ", 18) .. "987654"
				end,
				close = function()
					closes = closes + 1
					if fault == "close_throw" then error("injected close failure") end
					return fault ~= "close_false"
				end,
			}
		end
		local called, result = pcall(Uninstall.run, opts)
		io.open = original_open
		helpers.assert_true(called, "identity I/O refusal must not escape the menu")
		helpers.assert_eq(result, false)
		helpers.assert_eq(log.failures, 1)
		helpers.assert_eq(log.quit, 0)
		helpers.assert_eq(#log.commands, 1, "only the prerequisite check may run")
		helpers.assert_eq(closes, 1, "every opened proc stream is closed")
	end)
end
