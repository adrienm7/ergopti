--- tests/unit/gestures/engine/actions/test_desktop_state_answers.lua

--- ==============================================================================
--- MODULE: Desktop State Answers (Linux)
--- DESCRIPTION:
--- Every desktop's « do not disturb » switch run against stub tools, and what
--- the voice, the switch and the hidden files actions press, run, say and log.
--- ==============================================================================

local helpers = require("tests.helpers")
local SystemCommands = require("core.process.engine.system_commands")
local Timings = require("core.timing.engine.timings")
local run_with_stubs = require("tests.support.gestures.stub_tools").run

local LOGGER = "core.logger.engine.shim"

--- Runs `body` with a private module whose log lines are recorded.
local function with_state(body)
	local lines, tag = {}, {}
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "info", "warn", "error" }) do
		logger[level] = function(module, message, ...)
			tag.name = module
			lines[#lines + 1] = level .. " " .. string.format(message, ...)
		end
	end
	local saved = package.loaded[LOGGER]
	package.loaded[LOGGER] = logger
	local ok, err = pcall(function()
		body(helpers.fresh_module("gestures.engine.desktop_state_actions"), lines, tag)
	end)
	package.loaded[LOGGER] = saved
	if not ok then error(err, 0) end
end

--- The ports of one handler run, recording what it does.
local function ports(case)
	local seen = { commands = {}, notices = {}, combos = {} }
	seen.deps = {
		run_background = function(command) seen.commands[#seen.commands + 1] = command end,
		notify = function(key) seen.notices[#seen.notices + 1] = key end,
		emit_combo = function(combo)
			seen.combos[#seen.combos + 1] = combo
			return case.emitted ~= false
		end,
		capture_file_manager = function() return case.still_focused end,
		has_command = function(program) return program == case.program end,
		timings = Timings,
		clipboard = { read_primary = function() return case.ok ~= false, case.text end },
	}
	return seen
end

local function has(...)
	local names = {}
	for _, name in ipairs({ ... }) do names[name] = true end
	return function(name) return names[name] == true end
end

--- Runs a switch against failing or silent stubs; returns the calls and stderr.
local function switched(command, stubs)
	local log, dir = run_with_stubs("{ " .. SystemCommands.fill(command) .. '; } 2>"$STUBS/err"', stubs)
	local file = assert(io.open(dir .. "/err", "rb"))
	local errors = file:read("*a")
	file:close()
	os.execute("rm -rf '" .. dir .. "'")
	return log, errors
end

helpers.describe("linux do not disturb, desktop by desktop (desktop-state-answers)", function()
	helpers.it("switches each GSettings desktop's own key, both ways and silently", function()
		local settings = {
			GNOME = "org.gnome.desktop.notifications show-banners",
			Unity = "org.gnome.desktop.notifications show-banners",
			["ubuntu:Budgie"] = "org.gnome.desktop.notifications show-banners",
			["X-Cinnamon"] = "org.cinnamon.desktop.notifications display-notifications",
			Cinnamon = "org.cinnamon.desktop.notifications display-notifications",
			MATE = "org.mate.NotificationDaemon do-not-disturb",
		}
		with_state(function(State)
			for session, target in pairs(settings) do
				local command = State.do_not_disturb_command(session, has("gsettings"))
				for read, written in pairs({ ["true"] = "false", ["false"] = "true" }) do
					local log, errors = switched(command,
						{ gsettings = 'echo complaint >&2; [ "$1" = get ] && echo ' .. read .. " || true" })
					helpers.assert_eq(log, "gsettings get " .. target .. "\ngsettings set " .. target .. " " .. written
						.. "\n", session)
					helpers.assert_eq(errors, "complaint\n", session .. ": only the write is heard")
				end
			end
		end)
	end)

	helpers.it("needs the desktop's own tool", function()
		with_state(function(State)
			for _, session in ipairs({ "GNOME", "Unity", "Budgie", "X-Cinnamon", "Cinnamon", "MATE", "KDE", "XFCE" }) do
				helpers.assert_nil(State.do_not_disturb_command(session, has()), session)
			end
		end)
	end)

	helpers.it("uses the Plasma tools of the version that is installed", function()
		with_state(function(State)
			for _, version in ipairs({ "6", "5" }) do
				local command = State.do_not_disturb_command("KDE", has("kwriteconfig" .. version))
				local log = switched(command, { ["kreadconfig" .. version] = "echo 2999,1,1,0,0,0",
					["kwriteconfig" .. version] = "", date = "exec " .. helpers.program("date") .. ' "$@"' })
				helpers.assert_contains(log, "kreadconfig" .. version .. " --file plasmanotifyrc --group DoNotDisturb")
				helpers.assert_contains(log, "kwriteconfig" .. version .. " --notify --file plasmanotifyrc --group "
					.. "DoNotDisturb --key Until --delete")
			end
			local both = State.do_not_disturb_command("KDE", has("kwriteconfig6", "kwriteconfig5"))
			helpers.assert_eq(both, State.do_not_disturb_command("KDE", has("kwriteconfig6")))
		end)
	end)

end)

helpers.describe("linux do not disturb daemons and action (desktop-state-answers)", function()
	helpers.it("creates the Xfce switch the first time it is used", function()
		with_state(function(State)
			local command = State.do_not_disturb_command("XFCE", has("xfconf-query"))
			local base = "xfconf-query -c xfce4-notifyd -p /do-not-disturb "
			local log, errors = switched(command, { ["xfconf-query"] = 'case "$*" in *--toggle) echo absent >&2; '
				.. "exit 1;; esac" })
			helpers.assert_eq(log, base .. "--toggle\n" .. base .. "--create --type bool --set true\n")
			helpers.assert_eq(errors, "")
		end)
	end)

	helpers.it("asks every installed notification daemon until one answers", function()
		with_state(function(State)
			local command = State.do_not_disturb_command("sway", has("dunstctl", "swaync-client"))
			local log, errors = switched(command, { dunstctl = "echo absent >&2; exit 1",
				["swaync-client"] = "echo absent >&2; exit 1" })
			helpers.assert_eq(log, "dunstctl set-paused toggle\nswaync-client --toggle-dnd --skip-wait\n")
			helpers.assert_eq(errors, "")
			log = switched(command, { dunstctl = "", ["swaync-client"] = "" })
			helpers.assert_eq(log, "dunstctl set-paused toggle\n")
			log = switched(State.do_not_disturb_command("sway", has("swaync-client")),
				{ ["swaync-client"] = "", dunstctl = "" })
			helpers.assert_eq(log, "swaync-client --toggle-dnd --skip-wait\n")
		end)
	end)

	helpers.it("the action reads the running desktop, runs its switch and logs it", function()
		local real = os.getenv
		os.getenv = function(name)
			if name == "XDG_CURRENT_DESKTOP" then return "MATE" end
			return real(name)
		end
		local ok, err = pcall(with_state, function(State, lines)
			local seen = ports({ program = "gsettings" })
			State.HANDLERS.do_not_disturb_toggle(seen.deps)
			local command = State.do_not_disturb_command("MATE", has("gsettings"))
			helpers.assert_eq(seen.commands, { "{ " .. SystemCommands.fill(command) .. "; }" })
			helpers.assert_eq(seen.notices, {})
			local none = ports({})
			State.HANDLERS.do_not_disturb_toggle(none.deps)
			helpers.assert_eq(none.commands, {})
			helpers.assert_eq(lines, { "info Switching do not disturb.",
				"warn do_not_disturb_toggle: this desktop offers no such setting." })
		end)
		os.getenv = real
		if not ok then error(err, 0) end
	end)
end)

helpers.describe("linux voice (desktop-state-answers)", function()
	local LONGEST = Timings.count("gestures", "speech_max_bytes")

	--- Runs speak_selection and returns what it asked for.
	local function spoken(State, case)
		local seen = ports(case)
		State.HANDLERS.speak_selection(seen.deps)
		return seen
	end

	helpers.it("reads the whole selection up to the longest the voice takes", function()
		with_state(function(State, lines)
			local text = ("a"):rep(LONGEST)
			local seen = spoken(State, { text = text })
			helpers.assert_eq(seen.commands, { "{ " .. State.speech_command(text) .. "; }" })
			helpers.assert_eq(lines, { "info speak_selection: reading " .. LONGEST
				.. " byte(s), or stopping the reading." })
		end)
	end)

	helpers.it("cuts a longer selection and says how much is read", function()
		with_state(function(State, lines)
			local seen = spoken(State, { text = ("a"):rep(LONGEST + 1) })
			helpers.assert_eq(seen.commands, { "{ " .. State.speech_command(("a"):rep(LONGEST)) .. "; }" })
			helpers.assert_eq(lines[1], "warn speak_selection: the selection holds " .. (LONGEST + 1)
				.. " bytes; the first " .. LONGEST .. " are read.")
		end)
	end)

	helpers.it("never cuts inside a character, whatever its bytes", function()
		with_state(function(State)
			local head = ("a"):rep(LONGEST - 1)
			for _, character in ipairs({ "\194\128", "\194\191" }) do
				local seen = spoken(State, { text = head .. character })
				helpers.assert_eq(seen.commands, { "{ " .. State.speech_command(head) .. "; }" })
			end
			for _, next_byte in ipairs({ "\127", "\192" }) do
				local whole = ("a"):rep(LONGEST)
				local seen = spoken(State, { text = whole .. next_byte })
				helpers.assert_eq(seen.commands, { "{ " .. State.speech_command(whole) .. "; }" })
			end
		end)
	end)

	helpers.it("reads nothing from bytes that hold no character", function()
		with_state(function(State)
			local seen = spoken(State, { text = ("\128"):rep(LONGEST + 1) })
			helpers.assert_eq(seen.commands, { "{ " .. State.speech_command("") .. "; }" })
		end)
	end)

	helpers.it("says so when there is no selection to read", function()
		with_state(function(State, lines)
			for _, case in ipairs({ { ok = false, text = "kept from before" }, { text = 12 }, { text = " \t\n" } }) do
				local seen = spoken(State, case)
				helpers.assert_eq(seen.commands, {})
				helpers.assert_eq(seen.notices, { "system_actions.speak_no_selection" })
			end
			helpers.assert_eq(lines[1], "info speak_selection: nothing is selected.")
			helpers.assert_eq(#lines, 3)
		end)
	end)

	helpers.it("holds its lock in the driver's session folder", function()
		with_state(function(State)
			local _, dir = run_with_stubs(State.speech_command("text"), { ["spd-say"] = "" })
			local folder = require("core.fs._generated.app_dirs").linux.folder_name
			local lock = require("luv").fs_stat(dir .. "/" .. folder .. "/speech.lock")
			os.execute("rm -rf '" .. dir .. "'")
			helpers.assert_true(lock ~= nil)
		end)
	end)
end)

helpers.describe("linux hidden files (desktop-state-answers)", function()
	helpers.it("presses Ctrl+H only while the file manager keeps the focus, and reports a refusal", function()
		with_state(function(State, lines, tag)
			local focused = function() return true end
			local sent = ports({ still_focused = focused })
			State.HANDLERS.hidden_files_toggle(sent.deps)
			helpers.assert_eq(sent.combos, { "ctrl+h" })
			helpers.assert_eq(sent.notices, {})
			helpers.assert_eq(lines, {})
			local refused = ports({ still_focused = focused, emitted = false })
			State.HANDLERS.hidden_files_toggle(refused.deps)
			helpers.assert_eq(#lines, 1)
			helpers.assert_eq(lines[1], "error hidden_files_toggle: Ctrl+H could not be pressed.")
			helpers.assert_eq(tag.name, "gestures.engine.desktop_state_actions", "the log names its module")
			for _, still in ipairs({ false, function() return false end }) do
				local away = ports({ still_focused = still or nil })
				State.HANDLERS.hidden_files_toggle(away.deps)
				helpers.assert_eq(away.combos, {})
				helpers.assert_eq(away.notices, { "system_actions.no_folder" })
				helpers.assert_eq(lines[#lines], "info hidden_files_toggle: no file manager is focused.")
			end
		end)
	end)
end)
