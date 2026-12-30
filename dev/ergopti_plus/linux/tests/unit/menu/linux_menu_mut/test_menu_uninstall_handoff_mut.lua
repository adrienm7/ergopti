--- tests/unit/menu/linux_menu_mut/test_menu_uninstall_handoff_mut.lua

--- ==============================================================================
--- MODULE: Uninstall Handoff Exact Commands (Linux)
--- DESCRIPTION:
--- The exact worker command lines of every removal path, the folders the erase
--- choice names, and what each refusal reports.
--- ==============================================================================

local helpers = require("tests.helpers")
local doubles = require("tests.support.menu.menu_mut_doubles")
local Fixture = require("tests.support.menu.menu_uninstall_handoff_mut_fixture")
local stat_line = Fixture.stat_line
local with_uninstall = Fixture.with_uninstall
local options = Fixture.options
local BASE = Fixture.BASE
local WORKER = Fixture.WORKER
local ERASE = Fixture.ERASE
local CHECK_ENV = Fixture.CHECK_ENV
local LAUNCHER = Fixture.LAUNCHER
local folders = Fixture.folders

helpers.describe("uninstall handoff: exact commands", function()
	helpers.it("checks, asks, then launches the worker in its own unit (menu-mut)", function()
		with_uninstall(function(Uninstall, world)
			local opts = options(world)
			world.env = { DISPLAY = ":1", WAYLAND_DISPLAY = "w0", XAUTHORITY = "", XDG_RUNTIME_DIR = "/run/u",
				DBUS_SESSION_BUS_ADDRESS = "unix:x" }
			helpers.assert_eq(Uninstall.run(opts), true)
			helpers.assert_eq(world.commands[1], BASE .. " --check")
			helpers.assert_eq(world.commands[2], CHECK_ENV)
			helpers.assert_eq(world.commands[3], LAUNCHER .. " --setenv='DISPLAY=:1' --setenv='WAYLAND_DISPLAY=w0'"
				.. " --setenv='XDG_RUNTIME_DIR=/run/u' --setenv='DBUS_SESSION_BUS_ADDRESS=unix:x' " .. WORKER)
			helpers.assert_eq(#world.commands, 3)
			helpers.assert_eq(world.quits, 1)
			helpers.assert_eq(#world.failed, 0)
			helpers.assert_eq(world.read_path, "/proc/self/stat")
			helpers.assert_eq(world.confirmation[1], "Remove")
			helpers.assert_eq(world.confirmation[2], "P=/h/config\n/h/data;L=/h/logs;I=/h/state\n/h/cache;C="
				.. "<dialog.uninstall.credentials_secret_service>")
			helpers.assert_eq(table.concat(world.question, "|", 1, 4), "Remove|<dialog.uninstall.erase_question>|"
				.. "<dialog.uninstall.erase_all>|<dialog.uninstall.keep_data>")
			helpers.assert_eq(world.question[5], true)
			helpers.assert_eq(world.lines[1], "info|menu.ui.transactions.uninstall|Uninstall confirmed; personal data kept.")
		end)
	end)

	helpers.it("appends every erase argument, and passes XAUTHORITY on (menu-mut)", function()
		with_uninstall(function(Uninstall, world)
			local opts = options(world)
			world.answers.erase = true
			world.env = { XAUTHORITY = "/a" }
			helpers.assert_eq(Uninstall.run(opts), true)
			helpers.assert_eq(world.commands[3], LAUNCHER .. " --setenv='XAUTHORITY=/a' " .. WORKER .. ERASE)
			helpers.assert_eq(world.lines[1],
				"info|menu.ui.transactions.uninstall|Uninstall confirmed; personal data will be erased.")
		end)
	end)

	helpers.it("detaches with setsid where there is no user service manager (menu-mut)", function()
		with_uninstall(function(Uninstall, world)
			local opts = options(world)
			world.answers.show = false
			helpers.assert_eq(Uninstall.run(opts), true)
			helpers.assert_eq(world.commands[3], "/bin-x/setsid " .. WORKER .. " </dev/null >/dev/null 2>&1 &")
			helpers.assert_eq(world.quits, 1)
			opts = options(world)
			world.answers.show, world.has_setsid = false, false
			helpers.assert_eq(Uninstall.run(opts), false)
			helpers.assert_eq(#world.commands, 2)
			helpers.assert_eq(world.failed[1], "Sorry")
			helpers.assert_eq(world.quits, 0)
		end)
	end)

	helpers.it("passes no prefix for the system packages' root (menu-mut)", function()
		with_uninstall(function(Uninstall, world)
			local opts = options(world, { root = "/usr/lib/ergopti" })
			helpers.assert_eq(Uninstall.run(opts), true)
			helpers.assert_eq(world.commands[1], "/bin/bash '/usr/lib/ergopti/uninstall.sh' --check")
		end)
	end)
end)


helpers.describe("uninstall handoff: exact commands", function()
	helpers.it("uses the daemon's own root, shell and reader by default (menu-mut)", function()
		with_uninstall(function(Uninstall, world)
			local opts = options(world, { root = false, run = false, read = false, getenv = false })
			local real_open, seen = io.open, nil
			doubles.with_fields(io, { open = function(path, mode)
				if path ~= "/proc/self/stat" then return real_open(path, mode) end
				seen = mode
				return { read = function(_, what) return what == "*a" and stat_line("9", "8") or nil end,
					close = function() return true end }
			end }, function()
				doubles.with_fields(os, { getenv = function(key) if key == "DISPLAY" then return ":9" end end }, function()
					helpers.assert_eq(Uninstall.run(opts), true)
				end)
			end)
			helpers.assert_eq(seen, "rb")
			helpers.assert_eq(world.default_run[1], BASE .. " --check")
			helpers.assert_true(world.default_run[3]:find(" --setenv='DISPLAY=:9' ", 1, true) ~= nil)
			helpers.assert_true(world.default_run[3]:find(" --wait-owner '9:8' ", 1, true) ~= nil)
		end)
	end)

	helpers.it("uses the driver's translations, paths and dialog by default (menu-mut)", function()
		with_uninstall(function(Uninstall, world)
			local opts = options(world, { i18n = false, paths = false, ask = false })
			local asked
			doubles.with_modules({
				["core.i18n.engine.i18n"] = { get = function(key) return "d:" .. key end },
				["settings.engine.paths"] = options(world).paths,
				["menu.ui.builder.dialogs"] = {
					plain_markup = function(text) return "m(" .. text .. ")" end,
					ask_yes_no = function(...) asked = { n = select("#", ...), ... }; return false end,
				},
			}, function()
				opts.run = function(command) world.commands[#world.commands + 1] = command; return true end
				helpers.assert_eq(Uninstall.run(opts), true)
			end)
			helpers.assert_eq(asked.n, 5)
			helpers.assert_eq(table.concat(asked, "|", 1, 4), "Remove|m(d:dialog.uninstall.erase_question)|"
				.. "d:dialog.uninstall.erase_all|d:dialog.uninstall.keep_data")
			helpers.assert_eq(asked[5], true)
		end)
	end)
end)


helpers.describe("uninstall handoff: refusals", function()
	helpers.it("reports the failure text for each refusal and keeps the daemon (menu-mut)", function()
		with_uninstall(function(Uninstall, world)
			local cases = {
				outside_layout = { root = "/somewhere" },
				check_fails = { run = function(command) world.commands[#world.commands + 1] = command; return false end },
				bad_folder = { paths = { get_config_dir = function() return "relative" end, data = function() return "/d" end,
					get_logs_dir = function() return "/l" end, state = function() return "/s" end,
					cache = function() return "/c" end } },
				no_pid = { read = function() return "x (y) " .. stat_line("41", "5550"):match("%) (.*)$") end },
				no_start = { read = function() return "41 (y) S 1 2" end },
				bad_start = { read = function() return stat_line("41", "55x") end },
			}
			for name, changes in pairs(cases) do
				local opts = options(world, changes)
				helpers.assert_eq(Uninstall.run(opts), false, name)
				helpers.assert_eq(#world.failed, 1, name)
				helpers.assert_eq(world.failed[1], "Sorry", name)
				helpers.assert_eq(world.quits, 0, name)
				for _, command in ipairs(world.commands) do
					helpers.assert_eq(command:find("--yes", 1, true), nil, name)
				end
			end
		end)
	end)

	helpers.it("says why a data folder was refused (menu-mut)", function()
		with_uninstall(function(Uninstall, world)
			local paths = options(world).paths
			paths.state = function() return "state" end
			local opts = options(world, { paths = paths })
			helpers.assert_eq(Uninstall.run(opts), false)
			helpers.assert_true(world.lines[1]:find("error|menu.ui.transactions.uninstall|Uninstall refused: ", 1, true) == 1)
			local why = "uninstall.data_locations: every data folder must be absolute."
			helpers.assert_eq(world.lines[1]:sub(-#why), why)
			helpers.assert_eq(world.confirmation, nil)
		end)
	end)

	helpers.it("does nothing at all for a source run (menu-mut)", function()
		with_uninstall(function(Uninstall, world)
			local opts = options(world, { root = "/checkout/linux", version_source = "local" })
			helpers.assert_eq(Uninstall.run(opts), false)
			helpers.assert_eq(#world.commands, 0)
			helpers.assert_eq(#world.failed, 0)
			helpers.assert_eq(world.lines[1], "info|menu.ui.transactions.uninstall|Uninstall ignored: this is a local "
				.. "version run from source, with nothing to remove.")
		end)
	end)

	helpers.it("keeps the daemon when nobody answers or the launch fails (menu-mut)", function()
		with_uninstall(function(Uninstall, world)
			local opts = options(world, { ask = function() return nil end })
			helpers.assert_eq(Uninstall.run(opts), false)
			helpers.assert_eq(#world.commands, 1)
			helpers.assert_eq(world.failed[1], "Sorry")
			helpers.assert_eq(world.quits, 0)
			opts = options(world)
			opts.run = function(command)
				world.commands[#world.commands + 1] = command
				return command:find("--yes", 1, true) == nil
			end
			helpers.assert_eq(Uninstall.run(opts), false)
			helpers.assert_eq(#world.commands, 3)
			helpers.assert_eq(world.failed[1], "Sorry")
			helpers.assert_eq(#world.failed, 1)
			helpers.assert_eq(world.quits, 0)
		end)
	end)
end)


helpers.describe("uninstall handoff: refusals", function()
	helpers.it("takes no identity from a proc file it could not open, read or close (menu-mut)", function()
		with_uninstall(function(Uninstall, world)
			local line = stat_line("41", "5550")
			local function file(read, close) return { read = read, close = close or function() return true end } end
			local cases = {
				unopened = function() return nil, "denied" end,
				-- A failure message shaped like a stat line is still a failure.
				read_raises = function() return file(function() error(line, 0) end) end,
				not_text = function() return file(function() return 5 end) end,
				close_refused = function() return file(function() return line end, function() return false end) end,
			}
			for name, open in pairs(cases) do
				local opts = options(world, { read = false })
				local real_open = io.open
				doubles.with_fields(io, { open = function(path, mode)
					if path ~= "/proc/self/stat" then return real_open(path, mode) end
					return open()
				end }, function()
					helpers.assert_eq(Uninstall.run(opts), false, name)
				end)
				helpers.assert_eq(world.failed[1], "Sorry", name)
				helpers.assert_eq(#world.commands, 1, name)
			end
		end)
	end)

	helpers.it("launches nothing when the confirmation is declined (menu-mut)", function()
		with_uninstall(function(Uninstall, world)
			local opts = options(world, { confirm = function() return false end })
			helpers.assert_eq(Uninstall.run(opts), false)
			helpers.assert_eq(#world.commands, 1)
			helpers.assert_eq(#world.failed, 0)
			helpers.assert_eq(world.question, nil)
		end)
	end)
end)


helpers.describe("uninstall handoff: the folders erasing names", function()
	helpers.it("groups the folders and keeps each owned tree once (menu-mut)", function()
		with_uninstall(function(Uninstall)
			local found = Uninstall.data_locations(folders("/a", "/a", "/s/logs", "/s", "/sx"))
			helpers.assert_eq(table.concat(found.personal, ","), "/a,/a")
			helpers.assert_eq(found.logs, "/s/logs")
			helpers.assert_eq(table.concat(found.internal, ","), "/s,/sx")
			helpers.assert_eq(table.concat(found.folders, ","), "/a,/s,/sx")
			helpers.assert_eq(table.concat(Uninstall.data_locations(folders("/p/q", "/p", "/l", "/c", "/c")).folders, ","),
				"/p,/l,/c")
		end)
	end)

	helpers.it("removes a folder named twice where it was first named (menu-mut)", function()
		with_uninstall(function(Uninstall)
			local found = Uninstall.data_locations(folders("/a", "/b", "/l", "/a", "/c"))
			helpers.assert_eq(table.concat(found.folders, ","), "/a,/b,/l,/c")
		end)
	end)

	helpers.it("refuses any folder that is not an absolute string, blaming the caller (menu-mut)", function()
		with_uninstall(function(Uninstall)
			local good = { "/a", "/b", "/c", "/d", "/e" }
			for index = 1, 5 do
				for _, bad in ipairs({ "rel", "", 7 }) do
					local args = { (table.unpack or unpack)(good) }
					args[index] = bad
					local ok, err = pcall(function()
						local found = Uninstall.data_locations(folders((table.unpack or unpack)(args)))
						return found
					end)
					helpers.assert_eq(ok, false)
					helpers.assert_true(tostring(err):find("test_menu_uninstall_handoff_mut", 1, true) ~= nil, tostring(err))
				end
			end
		end)
	end)
end)
