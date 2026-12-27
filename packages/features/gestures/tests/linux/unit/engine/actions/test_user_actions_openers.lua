--- tests/unit/gestures/engine/actions/test_user_actions_openers.lua

--- ==============================================================================
--- MODULE: Terminals and openers of the user actions (Linux)
--- DESCRIPTION:
--- Every known terminal opens a command with its own arguments, $TERMINAL wins
--- only when it names an installed one, and a file or folder opens with the
--- first installed opener or says why it did not.
--- ==============================================================================

local helpers = require("tests.helpers")

local World = require("tests.unit.gestures.engine.actions.user_actions_world")

local with_world, logged = World.with, World.logged

-- The terminals in preference order, with the arguments before the program.
local TERMINALS = {
	{ "x-terminal-emulator", "-e" }, { "gnome-terminal", "--" }, { "ptyxis", "--" }, { "konsole", "-e" },
	{ "xfce4-terminal", "-x" }, { "mate-terminal", "-x" }, { "kitty" }, { "alacritty", "-e" }, { "foot" },
	{ "wezterm", "start", "--" }, { "xterm", "-e" },
}

local FIELDS = { command = "htop", mode = "terminal", output = "none" }

helpers.describe("the terminal of a run_command window", function()
	for position, row in ipairs(TERMINALS) do
		helpers.it("runs the command in " .. row[1] .. " with its arguments", function()
			with_world(function(User, world)
				for index = position, #TERMINALS do world.installed[TERMINALS[index][1]] = true end
				helpers.assert_eq(User.run_command(FIELDS, 5), true)
				local words = { "/usr/bin/setsid" }
				for _, word in ipairs(row) do words[#words + 1] = "'" .. word .. "'" end
				for _, word in ipairs({ "/bin/sh", "-c", '/bin/sh -c "$1"; exec "${SHELL:-/bin/sh}"', "ergopti", "htop" }) do
					words[#words + 1] = "'" .. word .. "'"
				end
				words[#words + 1] = "</dev/null >/dev/null 2>&1 &"
				helpers.assert_eq(world.shell, { table.concat(words, " ") })
				helpers.assert_true(logged(world, "info Opened " .. row[1] .. " for a run_command binding."))
			end)
		end)
	end

	helpers.it("prefers an installed $TERMINAL, named or by path", function()
		with_world(function(User, world)
			world.installed = { ["x-terminal-emulator"] = true, foot = true }
			local has = function(binary) return world.installed[binary] == true end
			helpers.assert_eq(User.resolve_terminal(has, "foot").binary, "foot")
			helpers.assert_eq(User.resolve_terminal(has, "/usr/local/bin/foot").binary, "foot")
			helpers.assert_eq(User.resolve_terminal(has, "xterm").binary, "x-terminal-emulator")
			helpers.assert_eq(User.resolve_terminal(has, "").binary, "x-terminal-emulator")
			helpers.assert_eq(User.resolve_terminal(has, 3).binary, "x-terminal-emulator")
			helpers.assert_eq(User.resolve_terminal(function() return false end, "foot"), nil)
			world.terminal = "/usr/bin/foot"
			User.run_command(FIELDS, 5)
			helpers.assert_contains(world.shell[1], "'foot'")
		end)
	end)

	helpers.it("says when the terminal could not start", function()
		with_world(function(User, world)
			world.installed = { xterm = true }
			world.shell_ok = false
			helpers.assert_eq(User.run_command(FIELDS, 5), false)
			helpers.assert_eq(world.notices, { "user_actions.terminal_unavailable|{1}|{2}" })
			helpers.assert_true(logged(world, "error xterm could not start for a run_command binding."))
			world.shell_ok = "yes"
			helpers.assert_eq(User.run_command(FIELDS, 5), false)
			world.installed = {}
			helpers.assert_eq(User.run_command(FIELDS, 5), false)
			helpers.assert_true(logged(world, "error run_command: no known terminal is installed."))
		end)
	end)
end)

helpers.describe("open_path openers", function()
	helpers.it("opens with xdg-open and logs it", function()
		with_world(function(User, world)
			world.installed = { ["xdg-open"] = true, gio = true }
			world.present["/a"] = true
			helpers.assert_eq(User.open_path({ path = "/a" }), true)
			helpers.assert_eq(world.shell, { "/usr/bin/setsid 'xdg-open' '/a' </dev/null >/dev/null 2>&1 &" })
			helpers.assert_true(logged(world, "info Opened the stored file or folder of an open_path binding with xdg-open."))
		end)
	end)

	helpers.it("names the path when the opener could not start", function()
		with_world(function(User, world)
			world.installed = { gio = true }
			world.present["/a"] = true
			world.shell_ok = false
			helpers.assert_eq(User.open_path({ path = "/a" }), false)
			helpers.assert_eq(world.notices, { "user_actions.path_open_failed|/a|{2}" })
			helpers.assert_true(logged(world, "error gio could not start for an open_path binding."))
		end)
	end)

	helpers.it("names a missing path without opening it, and a missing opener", function()
		with_world(function(User, world)
			helpers.assert_eq(User.open_path({ path = "/gone" }, function() return false end), false)
			helpers.assert_true(logged(world, "warn open_path refused: its stored path no longer exists."))
			world.present["/a"] = true
			helpers.assert_eq(User.open_path({ path = "/a" }), false)
			helpers.assert_eq(world.notices,
				{ "user_actions.path_missing|/gone|{2}", "user_actions.opener_unavailable|{1}|{2}" })
			helpers.assert_true(logged(world, "error open_path: neither xdg-open nor gio is installed."))
			helpers.assert_eq(#world.shell, 0)
		end)
	end)

	helpers.it("shows the command and its arguments to a POSIX shell", function()
		with_world(function(User)
			helpers.assert_eq(User.shell_args("ls -a"), { "-c", "ls -a" })
			helpers.assert_eq(User.SHELL_BIN, "/bin/sh")
		end)
	end)
end)
