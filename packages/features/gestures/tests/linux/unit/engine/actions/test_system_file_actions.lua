--- tests/unit/gestures/engine/actions/test_system_file_actions.lua

--- ==============================================================================
--- MODULE: System File Actions (Linux)
--- DESCRIPTION:
--- Opening a terminal or a new text file in the file manager's folder and
--- making its selection executable: what runs, and what the user and the log
--- are told when it cannot.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.gestures.system_actions_probe")
local SystemCommands = require("core.process.engine.system_commands")
local ShellRunner = require("core.process.adapters.shell_runner")

local with_actions, ports, text = Fixture.with_actions, Fixture.ports, Fixture.text

local FOLDER = "core.fs.adapters.file_manager_folder"
local SELECTION = "shortcuts.engine.open_selection"

--- A folder owner answering `folder`, or refusing with `refusal`.
local function folder_owner(answer)
	return {
		available = function() return answer.unavailable == nil, answer.unavailable end,
		read_active_folder = function() return answer.folder, answer.refusal, answer.name end,
		reveal_command = function(folder, path) return "reveal " .. folder.path .. " " .. path end,
	}
end

--- Runs one folder action; returns the probe's log with the shell commands.
local function in_folder(action, answer, modules, env)
	local result = { shell = {} }
	modules = modules or {}
	modules[FOLDER] = folder_owner(answer)
	ShellRunner._set_runner(function(command)
		result.shell[#result.shell + 1] = command
		return answer.shell_ok ~= false
	end)
	local ok, err = pcall(with_actions, { modules = modules, env = env }, function(Actions, log)
		result.ports = ports()
		Actions.HANDLERS[action](result.ports.deps)
		result.lines, result.notices = log.lines, log.notices
	end)
	ShellRunner._reset_runner()
	if not ok then error(err, 0) end
	return result
end

--- A user-action owner that resolves `binary` and records what it was asked.
local function terminals(binary, asked)
	return {
		resolve_terminal = function(has_command, preferred)
			asked.has_command, asked.preferred = has_command, preferred
			return binary and { binary = binary } or nil
		end,
		detached_command = function(argv) return "detach " .. table.concat(argv, " ") end,
	}
end

helpers.describe("a terminal in the file manager folder (system-files)", function()
	local HERE = { folder = { path = "/home/ana/My dir" } }

	helpers.it("starts the preferred terminal detached there", function()
		local asked = {}
		local result = in_folder("open_terminal_here", HERE,
			{ ["gestures.engine.user_actions"] = terminals("kitty", asked) }, { TERMINAL = "kitty" })
		helpers.assert_eq(asked.preferred, "kitty")
		helpers.assert_true(asked.has_command == ShellRunner.has_command)
		helpers.assert_eq(result.shell, { "cd -- '/home/ana/My dir' && detach kitty" })
		helpers.assert_eq(result.lines, { "info Opened kitty in the file manager folder." })
		helpers.assert_eq(result.notices, {})
	end)

	helpers.it("reports a terminal that cannot start", function()
		local result = in_folder("open_terminal_here", { folder = HERE.folder, shell_ok = false },
			{ ["gestures.engine.user_actions"] = terminals("kitty", {}) })
		helpers.assert_eq(result.lines, { "error open_terminal_here: kitty could not start in the folder." })
		helpers.assert_eq(result.notices, { { body = text("user_actions.terminal_unavailable"), level = "error" } })
	end)

	helpers.it("reports that no terminal is installed", function()
		local result = in_folder("open_terminal_here", HERE, { ["gestures.engine.user_actions"] = terminals(nil, {}) })
		helpers.assert_eq(result.shell, {})
		helpers.assert_eq(result.lines, { "error open_terminal_here: no known terminal is installed." })
		helpers.assert_eq(result.notices, { { body = text("user_actions.terminal_unavailable"), level = "error" } })
	end)

	helpers.it("says why the folder cannot be used", function()
		local unreadable = in_folder("open_terminal_here", { unavailable = "no_dbus" })
		helpers.assert_eq(unreadable.lines,
			{ "warn open_terminal_here: the file manager folder cannot be read in this session (no_dbus)." })
		helpers.assert_eq(unreadable.notices,
			{ { body = text("platform_reason.action_file_manager_folder_is_unreadable_on_linux"), level = "info" } })
		local named = in_folder("new_text_file_here", { refusal = "unsupported_file_manager", name = "Thunar" })
		helpers.assert_eq(named.lines, { "info new_text_file_here refused: unsupported_file_manager (Thunar)." })
		helpers.assert_eq(named.notices, { { body = text("system_actions.file_manager_unsupported")
			:gsub("{1}", "Thunar"), level = "info" } })
		local plain = in_folder("open_terminal_here", { refusal = "no_window" })
		helpers.assert_eq(plain.lines, { "info open_terminal_here refused: no_window." })
		helpers.assert_eq(plain.notices, { { body = text("system_actions.no_folder"), level = "info" } })
	end)

	helpers.it("gives each refusal the sentence that explains it", function()
		local sentences = {
			no_folder = { "no_window", "not_file_manager", "no_folder" },
			folder_tabs_ambiguous = { "ambiguous_tabs" },
			folder_not_local = { "not_local", "not_directory" },
			folder_changed = { "focus_changed" },
			folder_unreadable = { "query_failed" },
		}
		for sentence, refusals in pairs(sentences) do
			for _, refusal in ipairs(refusals) do
				local result = in_folder("open_terminal_here", { refusal = refusal })
				helpers.assert_eq(result.notices, { { body = text("system_actions." .. sentence), level = "info" } }, refusal)
			end
		end
	end)

	helpers.it("raises on a refusal it has no notice for", function()
		local ok, err = pcall(in_folder, "open_terminal_here", { refusal = "brand_new" })
		helpers.assert_eq(ok, false)
		helpers.assert_contains(tostring(err), "system_actions: no notice for the folder refusal 'brand_new'")
	end)
end)

helpers.describe("a new text file in the file manager folder (system-files)", function()
	helpers.it("reveals the file it created and logs it", function()
		local dir = os.tmpname()
		os.remove(dir)
		os.execute("mkdir '" .. dir .. "'")
		local result = in_folder("new_text_file_here", { folder = { path = dir } })
		local path = dir .. "/" .. text("system_actions.new_text_file_name") .. ".txt"
		os.execute("rm -rf '" .. dir .. "'")
		helpers.assert_eq(result.ports.commands, { "reveal " .. dir .. " " .. path })
		helpers.assert_eq(result.lines, { "info Created a text file in the file manager folder." })
	end)

	helpers.it("tries numbered names, and logs why none was created", function()
		with_actions({}, function(Actions, log)
			local base = text("system_actions.new_text_file_name")
			local tried = {}
			local path = Actions.create_new_text_file("/srv/x", function(candidate, content)
				tried[#tried + 1] = candidate
				helpers.assert_eq(content, "")
				return #tried == 3, "EEXIST"
			end)
			helpers.assert_eq(path, "/srv/x/" .. base .. " 3.txt")
			helpers.assert_eq(tried, { "/srv/x/" .. base .. ".txt", "/srv/x/" .. base .. " 2.txt", path })
			helpers.assert_nil(Actions.create_new_text_file("/", function(candidate)
				helpers.assert_eq(candidate, "/" .. base .. ".txt")
				return false, "EACCES"
			end))
			helpers.assert_nil(Actions.create_new_text_file("/srv/x", function() return false, 17 end))
			helpers.assert_eq(Actions.create_new_text_file("/srv/x/", function() return true end),
				"/srv/x/" .. base .. ".txt", "a folder that ends with a slash gets no second one")
			helpers.assert_eq(log.lines, {
				"error A new text file could not be created in the folder (EACCES).",
				"error The folder already holds " .. Actions.NEW_FILE_NAME_ATTEMPTS .. " new text files: none created.",
			})
		end)
	end)
end)

helpers.describe("make the selection executable (system-files)", function()
	--- Runs the action over a scripted selection.
	local function run(case)
		local result = { copies = {} }
		local admitted = 0
		local modules = { [SELECTION] = { capture_file_manager = function()
			if case.unfocused then return nil end
			return function()
				admitted = admitted + 1
				return admitted <= (case.focused_checks or math.huge)
			end
		end } }
		with_actions({ modules = modules }, function(Actions, log)
			result.ports = ports()
			result.ports.deps.clipboard = { read_selection_uri_list = function(emit)
				result.copies[1] = emit("ctrl+c")
				return case.ok, case.list, case.reason
			end }
			Actions.HANDLERS.make_executable_selection(result.ports.deps)
			result.lines, result.notices = log.lines, log.notices
		end)
		return result
	end

	helpers.it("copies the selection and quotes every path", function()
		local result = run({ ok = true, list = "file:///srv/a%20b\r\nfile:///srv/c\r\n" })
		helpers.assert_eq(result.ports.combos, { "ctrl+c" })
		helpers.assert_eq(result.copies, { true })
		helpers.assert_eq(result.ports.commands, { SystemCommands.path("chmod") .. " +x '/srv/a b' '/srv/c'" })
		helpers.assert_eq(result.lines, { "info Making 2 selected item(s) executable." })
		helpers.assert_eq(result.notices, {})
	end)

	helpers.it("does nothing without a focused file manager", function()
		local result = run({ unfocused = true })
		helpers.assert_eq(result.ports.commands, {})
		helpers.assert_eq(result.copies, {})
		helpers.assert_eq(result.lines, { "warn make_executable_selection: no focused file manager; copy refused." })
	end)

	helpers.it("never copies or acts once the focus moved", function()
		local before = run({ focused_checks = 0, ok = true, list = "file:///srv/c" })
		helpers.assert_eq(before.copies, { false })
		helpers.assert_eq(before.ports.combos, {})
		helpers.assert_eq(before.ports.commands, {})
		local after = run({ focused_checks = 1, ok = true, list = "file:///srv/c" })
		helpers.assert_eq(after.ports.combos, { "ctrl+c" })
		helpers.assert_eq(after.ports.commands, {})
		helpers.assert_eq(after.lines, {})
	end)

	helpers.it("tells the user that nothing is selected", function()
		local nothing = { { body = text("system_actions.no_file_selected"), level = "info" } }
		local none = run({ ok = false, reason = "no_file_selection" })
		helpers.assert_eq(none.notices, nothing)
		helpers.assert_eq(none.lines, { "info make_executable_selection: no file is selected." })
		local empty = run({ ok = true, list = "" })
		helpers.assert_eq(empty.notices, nothing)
		helpers.assert_eq(empty.ports.commands, {})
	end)

	helpers.it("logs a selection it cannot read", function()
		local failed = run({ ok = false, reason = "no_clipboard_tool" })
		helpers.assert_eq(failed.lines,
			{ "error make_executable_selection: the selection could not be read (no_clipboard_tool)." })
		helpers.assert_eq(failed.notices, {})
		local remote = run({ ok = true, list = "sftp://host/srv/c" })
		local _, why = require("core.fs.engine.file_selection").parse_uri_list("sftp://host/srv/c")
		helpers.assert_eq(remote.ports.commands, {})
		helpers.assert_eq(remote.lines,
			{ "error make_executable_selection refused: unreadable selection (" .. why .. ")." })
	end)
end)
