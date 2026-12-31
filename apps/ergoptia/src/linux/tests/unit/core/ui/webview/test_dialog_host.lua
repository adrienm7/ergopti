--- tests/unit/core/ui/webview/test_dialog_host.lua

--- ==============================================================================
--- MODULE: Owned Native Dialog Host
--- DESCRIPTION:
--- The app's own GTK 3 dialog program replaced the host's zenity and kdialog.
--- Its command line is the zenity subset the call sites wrote, so these cases
--- pin the parse of every form a site uses, the refusals, the exit statuses a
--- caller reads, and the resolver that starts it with the daemon's interpreter.
---
--- ROOT CAUSE ENCODED:
--- Every dialog shelled out to a host program the package had to depend on and
--- the owned-runtimes policy forbids; a site that drops the owned prefix, or a
--- host that answers a refusal with the cancel status, fails here.
--- ==============================================================================

local h = require("tests.helpers")
local Host = h.load_module("core.ui.ui.dialog_host")
local NativeDialog = h.load_module("core.ui.ui.native_dialog")

--- Runs a shell that ends by SIGHUP. A shell cannot undo a signal it was started
--- with ignored, and a container may start its programs so: its supervisor
--- ignores SIGHUP. This process takes the default back while the shell starts.
--- @return any status, string|nil how, integer|nil code What os.execute gives.
local function hung_up_child()
	local ffi = require("ffi")
	local SIGHUP = 1
	local default = ffi.cast("void *", 0)
	pcall(ffi.cdef, "void *signal(int number, void *handler);")
	local previous = ffi.C.signal(SIGHUP, default)
	local result = { pcall(os.execute, "kill -HUP $$") }
	ffi.C.signal(SIGHUP, previous)
	if not result[1] then error(result[2], 0) end
	return result[2], result[3], result[4]
end

--- A writer double that keeps what it received.
--- @return table writer
local function sink()
	local writer = { text = "" }
	function writer:write(...)
		for index = 1, select("#", ...) do self.text = self.text .. tostring((select(index, ...))) end
		return self
	end
	function writer:flush() return self end
	return writer
end

h.describe("owned dialog host command line (owned-dialog-host)", function()
	h.it("(owned-dialog-host) a question keeps its labels, its plain text and its safe default", function()
		local request = assert(Host.parse({ "--question", "--no-markup", "--default-cancel", "--title=T",
			"--text=a < b", "--ok-label=Go", "--cancel-label", "Stop" }))
		h.assert_eq(request.kind, "question")
		h.assert_eq(request.options.title, "T")
		h.assert_eq(request.options.text, "a < b")
		h.assert_eq(request.options["ok-label"], "Go")
		h.assert_eq(request.options["cancel-label"], "Stop")
		h.assert_true(request.options["no-markup"])
		h.assert_true(request.options["default-cancel"])
	end)

	h.it("(owned-dialog-host) an entry keeps its masked seed and its offered values", function()
		local request = assert(Host.parse({ "--entry", "--title=T", "--text=Key", "--entry-text=", "--hide-text",
			"first", "second 'two'" }))
		h.assert_eq(request.options["entry-text"], "")
		h.assert_true(request.options["hide-text"])
		h.assert_eq(request.values, { "first", "second 'two'" })
	end)

	h.it("(owned-dialog-host) a separator preserves option-shaped choices", function()
		local entry = assert(Host.parse({ "--entry", "--", "--hide-text", "--", "--unknown=value" }))
		h.assert_eq(entry.values, { "--hide-text", "--", "--unknown=value" })
		h.assert_nil(entry.options["hide-text"])
		local list = assert(Host.parse({ "--list", "--column=Value", "--column=Label", "--",
			"--question", "--title=example" }))
		h.assert_eq(Host.rows(list), { { "--question", "--title=example" } })
	end)

	h.it("(owned-dialog-host) a list reads whole rows and its hidden printed column", function()
		local request = assert(Host.parse({ "--list", "--no-markup", "--hide-header", "--title=T", "--text=Pick",
			"--column=", "--column=", "--hide-column=1", "--print-column=1", "v1", "Label 1", "v2", "Label 2" }))
		h.assert_eq(request.columns, { "", "" })
		h.assert_eq(request.options["hide-column"], 1)
		h.assert_eq(request.options["print-column"], 1)
		h.assert_eq(Host.rows(request), { { "v1", "Label 1" }, { "v2", "Label 2" } })
	end)

	h.it("(owned-dialog-host) a file chooser keeps its folder mode, seed and filter", function()
		local request = assert(Host.parse({ "--file-selection", "--directory", "--title=T", "--filename=/home/me/",
			"--file-filter=*.desktop" }))
		h.assert_true(request.options.directory)
		h.assert_eq(request.options.filename, "/home/me/")
		local name, patterns = Host.file_filter(request.options["file-filter"])
		h.assert_eq(name, "*.desktop")
		h.assert_eq(patterns, { "*.desktop" })
		name, patterns = Host.file_filter("Pictures | *.png *.jpg")
		h.assert_eq(name, "Pictures")
		h.assert_eq(patterns, { "*.png", "*.jpg" })
	end)

	h.it("(owned-dialog-host) malformed command lines are refused, never shown", function()
		for _, argv in ipairs({
			{},
			{ "--title=T" },
			{ "--question", "--info" },
			{ "--question", "--bogus" },
			{ "--question", "stray" },
			{ "--list", "a", "b" },
			{ "--list", "--column=A", "--column=B", "only-one" },
			{ "--list", "--column=A", "--print-column=2", "x" },
			{ "--entry", "--width=0" },
			{ "--question", "--title" },
			{ "--info", "--extra-button=Remove" },
			{ "--question", "--extra-button=" },
		}) do
			local request, reason = Host.parse(argv)
			h.assert_nil(request, table.concat(argv, " "))
			h.assert_true(type(reason) == "string" and reason ~= "", "a refusal names its reason")
		end
	end)
end)

h.describe("owned dialog host save panel and private text (vault-dialog)", function()
	h.it("(vault-dialog) a save panel is a file chooser that asks before replacing", function()
		local request = assert(Host.parse({ "--file-selection", "--save", "--confirm-overwrite", "--filename=/home/me/a.x" }))
		h.assert_true(request.options.save)
		h.assert_true(request.options["confirm-overwrite"])
		h.assert_nil(Host.parse({ "--file-selection", "--directory", "--save" }))
		h.assert_nil(Host.parse({ "--question", "--save" }))
	end)

	h.it("(vault-dialog) a save panel opens in the folder with the proposed name, not on a file that must exist", function()
		local calls = {}
		local gtk = setmetatable({
			gtk_dialog_run = function() return -6 end,
			gtk_file_chooser_dialog_new = function(_, _, action) calls.action = action return {} end,
			gtk_file_chooser_set_current_folder = function(_, folder) calls.folder = folder end,
			gtk_file_chooser_set_current_name = function(_, name) calls.name = name end,
			gtk_file_chooser_set_do_overwrite_confirmation = function(_, confirm) calls.confirm = confirm end,
			gtk_file_chooser_set_filename = function() calls.exists = true end,
		}, { __index = function() return function() end end })
		local lib = { gtk = gtk, glib = { g_dgettext = function(_, id) return id end },
			ffi = { string = tostring, cast = function(_, value) return value end } }
		local status = Host.main({ "--file-selection", "--save", "--confirm-overwrite", "--filename=/home/me/a.x" },
			sink(), sink(), function() return lib end)
		h.assert_eq(status, Host.EXIT_CANCELLED)
		h.assert_eq(calls, { action = 1, folder = "/home/me/", name = "a.x", confirm = 1 })
	end)

	h.it("(vault-dialog) a text file is shown, deleted before the window opens, and never an argument with a text", function()
		local path = os.tmpname()
		local file = assert(io.open(path, "wb"))
		file:write("the code")
		file:close()
		local shown, there = nil, nil
		local gtk = setmetatable({
			gtk_dialog_run = function() return -6 end,
			gtk_message_dialog_new = function(_, _, _, _, _, text) shown = text return {} end,
		}, { __index = function() return function() end end })
		local lib = { gtk = gtk, glib = { g_dgettext = function(_, id) return id end }, ffi = { string = tostring } }
		local argv = { "--question", "--no-markup", "--text-file=" .. path }
		local status = Host.main(argv, sink(), sink(), function() there = io.open(path, "rb") return lib end)
		h.assert_eq(status, Host.EXIT_CANCELLED)
		h.assert_eq(shown, "the code")
		h.assert_nil(there, "the file is gone before the window opens")
		h.assert_eq(Host.main(argv, sink(), sink(), function() error("no window") end), Host.EXIT_IO_ERROR)
		h.assert_nil(Host.parse({ "--question", "--text=a", "--text-file=/b" }))
	end)
end)

h.describe("owned dialog host exit statuses (owned-dialog-host)", function()
	h.it("(owned-dialog-host) refused arguments exit 2 before any display is opened", function()
		local out, err, bound = sink(), sink(), false
		local status = Host.main({ "--bogus" }, out, err, function() bound = true end)
		h.assert_eq(status, Host.EXIT_USAGE)
		h.assert_eq(bound, false)
		h.assert_eq(out.text, "")
		h.assert_true(err.text:find("unknown option --bogus", 1, true) ~= nil, err.text)
	end)

	h.it("(owned-dialog-output) refuses acceptance when stdout cannot flush", function()
		local full = io.open("/dev/full", "wb")
		if not full then return end
		local gtk = setmetatable({
			gtk_dialog_run = function() return -5 end,
			gtk_entry_get_text = function() return "selected answer" end,
		}, { __index = function() return function() return {} end end })
		local lib = { gtk = gtk, ffi = { string = function(value) return value end }, glib = {} }
		local ok, status = pcall(Host.main, { "--entry", "--ok-label=OK", "--cancel-label=Cancel" }, full, sink(), function() return lib end)
		pcall(full.close, full)
		h.assert_true(ok, tostring(status))
		h.assert_true(status ~= Host.EXIT_ACCEPTED and status ~= Host.EXIT_CANCELLED,
			"a lost answer is neither acceptance nor user cancellation")
	end)

	h.it("(owned-dialog-output) refuses a rejected write without logging the answer", function()
		local out, err = { write = function() return nil, "refused" end, flush = function() return true end }, sink()
		local gtk = setmetatable({
			gtk_dialog_run = function() return -5 end,
			gtk_entry_get_text = function() return "sensitive-answer-canary" end,
		}, { __index = function() return function() return {} end end })
		local lib = { gtk = gtk, ffi = { string = function(value) return value end }, glib = {} }
		local status = Host.main({ "--entry", "--ok-label=OK", "--cancel-label=Cancel" }, out, err, function() return lib end)
		h.assert_eq(status, Host.EXIT_IO_ERROR)
		h.assert_nil(err.text:find("sensitive-answer-canary", 1, true))
	end)

	h.it("(owned-dialog-host) no GTK 3 or no display exits 69, never the cancel status", function()
		local out, err = sink(), sink()
		local status = Host.main({ "--question", "--text=Q" }, out, err, function() return nil, "GTK 3 is not installed" end)
		h.assert_eq(status, Host.EXIT_UNAVAILABLE)
		h.assert_eq(status, NativeDialog.EXIT_UNAVAILABLE)
		h.assert_true(status ~= NativeDialog.EXIT_CANCELLED)
		h.assert_true(err.text:find("GTK 3 is not installed", 1, true) ~= nil, err.text)
	end)
end)

h.describe("owned dialog resolver (owned-dialog-host)", function()
	h.it("(owned-dialog-host) the command is the daemon's interpreter and the host beside this module", function()
		local command = NativeDialog.command({
			exepath = function() return "/opt/ergopti/runtime/bin/luajit" end,
			driver_root = function() return "/usr/lib/ergopti" end,
			quote = function(value) return "<" .. value .. ">" end,
		})
		h.assert_eq(command, "</opt/ergopti/runtime/bin/luajit> </usr/lib/ergopti/core/ui/ui/dialog_host.lua>")
		-- The real resolution names an existing host file under the driver root
		local real = NativeDialog.command()
		local resolved = real:match("'([^']+)'$") or real:match("(%S+)$")
		h.assert_true(resolved:sub(1, #h.driver_root() + 1) == h.driver_root() .. "/", real)
		local host = io.open(resolved, "rb")
		h.assert_true(host ~= nil, "the resolved host exists: " .. resolved)
		host:close()
	end)

	h.it("(owned-dialog-host) a relative interpreter or root is refused", function()
		h.assert_eq(false, pcall(NativeDialog.command, { exepath = function() return "luajit" end,
			driver_root = function() return "/root" end, quote = tostring }))
		h.assert_eq(false, pcall(NativeDialog.command, { exepath = function() return "/bin/luajit" end,
			driver_root = function() return nil end, quote = tostring }))
	end)

	h.it("(owned-dialog-host) os.execute results read as the host's exit code on every interpreter", function()
		if jit then
			local status, how, code = hung_up_child()
			if how == nil then
				h.assert_eq(status, 1, "the child really terminated by SIGHUP")
			else
				-- A LuaJIT built with LUA52COMPAT (Fedora, Alpine) reports the
				-- signal as Lua 5.2 does instead of a raw wait status.
				h.assert_eq({ status = status, how = how, code = code }, { how = "signal", code = 1 },
					"the child really terminated by SIGHUP")
			end
			h.assert_nil(NativeDialog.exit_code(status, how, code), "a killed dialog is not a user cancellation")
		end
		h.assert_eq(NativeDialog.exit_code(0), 0)
		h.assert_eq(NativeDialog.exit_code(true), 0)
		h.assert_eq(NativeDialog.exit_code(256), NativeDialog.EXIT_CANCELLED)
		h.assert_eq(NativeDialog.exit_code(nil, "exit", 1), NativeDialog.EXIT_CANCELLED)
		h.assert_eq(NativeDialog.exit_code(69 * 256), NativeDialog.EXIT_UNAVAILABLE)
		h.assert_eq(NativeDialog.exit_code(nil, "signal", 9), nil)
		h.assert_eq(NativeDialog.exit_code(256 + 9), nil)
	end)

	h.it("(owned-dialog-host) text read as markup is escaped once", function()
		h.assert_eq(NativeDialog.plain_markup("a < b & c > d"), "a &lt; b &amp; c &gt; d")
	end)
end)


--- A GTK double recording every call, its handles distinct tables.
--- @return table lib, table calls
local function recording_lib()
	local calls = {}
	local gtk = setmetatable({
		gtk_dialog_run = function() return -6 end,
	}, { __index = function(_, name)
		return function(...)
			calls[#calls + 1] = { name = name, args = { ... } }
			return { from = name }
		end
	end })
	local ffi = {
		new = function() return {} end,
		cast = function(_, value) return value end,
		string = function(value) return value end,
	}
	return { gtk = gtk, ffi = ffi, glib = {}, gobject = { g_signal_connect_data = function() return 0 end } }, calls
end

--- The arguments of the recorded calls to one GTK function.
--- @param calls table
--- @param name string
--- @return table
local function calls_to(calls, name)
	local found = {}
	for _, call in ipairs(calls) do
		if call.name == name then found[#found + 1] = call.args end
	end
	return found
end

h.describe("owned dialog host third answer (dialog-extra-button)", function()
	--- Runs a three-button question whose dialog answers response.
	--- @param response number The GTK response the double returns.
	--- @return number status, string stdout, table calls
	local function ask(response)
		local lib, calls = recording_lib()
		lib.gtk.gtk_dialog_run = function() return response end
		local out = sink()
		local status = Host.main({ "--question", "--text=Q", "--ok-label=Use", "--extra-button=Remove",
			"--cancel-label=Cancel" }, out, sink(), function() return lib end)
		return status, out.text, calls
	end

	h.it("(dialog-extra-button) shows Cancel, the extra answer, then OK, OK the default", function()
		local _, _, calls = ask(-6)
		local labels = {}
		for _, args in ipairs(calls_to(calls, "gtk_dialog_add_button")) do labels[#labels + 1] = args[2] end
		h.assert_eq(labels, { "Cancel", "Remove", "Use" })
		h.assert_eq(calls_to(calls, "gtk_dialog_set_default_response")[1][2], -5)
	end)

	h.it("(dialog-extra-button) the extra answer prints its label with the cancellation status, as zenity does", function()
		local status, text = ask(1)
		h.assert_eq(status, Host.EXIT_CANCELLED)
		h.assert_eq(text, "Remove\n")
	end)

	h.it("(dialog-extra-button) OK and Cancel print nothing", function()
		local status, text = ask(-5)
		h.assert_eq(status, Host.EXIT_ACCEPTED)
		h.assert_eq(text, "")
		status, text = ask(-6)
		h.assert_eq(status, Host.EXIT_CANCELLED)
		h.assert_eq(text, "")
	end)
end)

h.describe("tray three-way question (dialog-extra-button)", function()
	--- Runs dialogs.ask_choice against a shell double answering as given.
	--- @param result table { ok, output, reason, status } exec_checked returns.
	--- @return string|nil answer, string|nil command
	local function choose(result)
		local Errors = require("diagnostics._generated.adapter_errors")
		local Shell = require("core.process.adapters.shell_runner")
		local saved_modal, saved_dialogs = package.loaded["core.ui.ui.modal"], package.loaded["menu.ui.builder.dialogs"]
		package.loaded["core.ui.ui.modal"] = { run = function(fn) return fn() end }
		package.loaded["menu.ui.builder.dialogs"] = nil
		local command
		Shell._set_runner(function(cmd)
			command = cmd
			return { ok = result.ok, output = result.output, error = result.ok and nil or "failed",
				reason = result.status and Errors.COMMAND_EXITED_NONZERO or nil, status = result.status }
		end)
		local ok, answer = pcall(function()
			return require("menu.ui.builder.dialogs").ask_choice("T", "Q", "Use", "Uninstall", "Cancel")
		end)
		Shell._reset_runner()
		package.loaded["core.ui.ui.modal"], package.loaded["menu.ui.builder.dialogs"] = saved_modal, saved_dialogs
		if not ok then error(answer, 0) end
		return answer, command
	end

	h.it("(dialog-extra-button) names the three buttons on the host's command line", function()
		local answer, command = choose({ ok = true, output = "" })
		h.assert_eq(answer, "ok")
		h.assert_true(command:find(" --question ", 1, true) ~= nil, command)
		local caption = require("core.text.engine.utils_core").shell_quote(require("core.ui._generated.window_titles").compose("T"))
		h.assert_true(command:find("--title=" .. caption, 1, true) ~= nil, "the caption is branded: " .. command)
		h.assert_true(command:find("--ok-label='Use'", 1, true) ~= nil, command)
		h.assert_true(command:find("--extra-button='Uninstall'", 1, true) ~= nil, command)
		h.assert_true(command:find("--cancel-label='Cancel'", 1, true) ~= nil, command)
	end)

	h.it("(dialog-extra-button) the printed extra label is the second action, a silent cancel is Cancel", function()
		h.assert_eq(choose({ ok = false, output = "Uninstall\n", status = Host.EXIT_CANCELLED }), "extra")
		h.assert_eq(choose({ ok = false, output = "", status = Host.EXIT_CANCELLED }), "cancel")
	end)

	h.it("(dialog-extra-button) no display is nobody answering, never Cancel", function()
		h.assert_nil(choose({ ok = false, output = "", status = Host.EXIT_UNAVAILABLE }))
	end)
end)

h.describe("owned dialog host names its windows and fields (a11y-dialog-host)", function()
	h.it("(a11y-dialog-host) a window without a title is named after the product", function()
		h.assert_eq(Host.window_title({ options = {} }), "Ergoptia")
		h.assert_eq(Host.window_title({ options = { title = "" } }), "",
			"an empty title the caller gives is the unbranded-titles choice, kept")
		h.assert_eq(Host.window_title({ options = { title = "Clé" } }), "Clé")
		local lib, calls = recording_lib()
		Host.main({ "--question", "--no-markup", "--text=Q", "--ok-label=Y", "--cancel-label=N" }, sink(), sink(),
			function() return lib end)
		h.assert_eq(calls_to(calls, "gtk_window_set_title")[1][2], "Ergoptia")
	end)

	h.it("(a11y-dialog-host) an entry's caption names its text field", function()
		local lib, calls = recording_lib()
		Host.main({ "--entry", "--no-markup", "--text=Key", "--ok-label=OK", "--cancel-label=Cancel" }, sink(), sink(),
			function() return lib end)
		local bound = calls_to(calls, "gtk_label_set_mnemonic_widget")
		h.assert_eq(#bound, 1, "the caption is bound to exactly one field")
		h.assert_eq(bound[1][1].from, "gtk_label_new")
		h.assert_eq(bound[1][2].from, "gtk_entry_new")
	end)

	h.it("(a11y-dialog-host) an entry with offered values binds the combo's own entry", function()
		local lib, calls = recording_lib()
		Host.main({ "--entry", "--no-markup", "--text=Key", "--ok-label=OK", "--cancel-label=Cancel", "a", "b" },
			sink(), sink(), function() return lib end)
		h.assert_eq(calls_to(calls, "gtk_label_set_mnemonic_widget")[1][2].from, "gtk_bin_get_child")
	end)

	h.it("(a11y-dialog-host) a list's caption names its table", function()
		local lib, calls = recording_lib()
		Host.main({ "--list", "--no-markup", "--text=Pick", "--column=Value", "--ok-label=OK", "--cancel-label=Cancel",
			"one" }, sink(), sink(), function() return lib end)
		local bound = calls_to(calls, "gtk_label_set_mnemonic_widget")
		h.assert_eq(#bound, 1)
		h.assert_eq(bound[1][2].from, "gtk_tree_view_new_with_model")
	end)

	h.it("(a11y-dialog-host) no caption, no binding", function()
		local lib, calls = recording_lib()
		Host.main({ "--entry", "--ok-label=OK", "--cancel-label=Cancel" }, sink(), sink(), function() return lib end)
		h.assert_eq(#calls_to(calls, "gtk_label_set_mnemonic_widget"), 0)
	end)
end)

-- ==============================================================================
-- The host reads its guard's names from the shared tree in every launch mode.
-- ==============================================================================

local quote = require("core.text.engine.utils_core").shell_quote

--- The file a module loads from, and its path inside its tree.
--- @param name string Dotted module name.
--- @return string file Absolute source file.
--- @return string relative Its path below the tree root.
local function module_file(name)
	local file = assert(package.searchpath(name, package.path), "module unresolved: " .. name)
	return file, (name:gsub("%.", "/")) .. ".lua"
end

--- Copies one module into a tree at its own relative path.
--- @param name string Dotted module name.
--- @param tree string Destination root.
local function copy_module(name, tree)
	local file, relative = module_file(name)
	local target = tree .. "/" .. relative
	assert(os.execute("mkdir -p " .. quote(target:match("^(.*)/[^/]+$")) .. " && cp " .. quote(file) .. " "
		.. quote(target)), "copy " .. name)
end

--- Copies the path owner a plain run loads to locate the shared tree.
--- @param tree string Destination driver root.
local function copy_resolver(tree)
	copy_module("core.fs.engine.paths", tree)
	copy_module("core.fs.engine.regular_file_reader", tree)
end

--- Copies the file the path owner probes to accept a shared tree.
--- @param shared string Destination shared root.
local function copy_shared_probe(shared)
	local relative = "core/i18n/data/locales/en.json"
	local target = shared .. "/" .. relative
	assert(os.execute("mkdir -p " .. quote(target:match("^(.*)/[^/]+$")) .. " && cp "
		.. quote(assert(require("core.fs.engine.paths").shared(relative))) .. " " .. quote(target)), "copy probe")
end

--- A fresh, empty directory.
--- @return string path
local function fresh_directory()
	local path = os.tmpname()
	os.remove(path)
	assert(os.execute("mkdir -p " .. quote(path)), "temporary directory")
	return path
end

--- Starts a host script under the guard as a child, in the given environment.
--- @param prefix string Shell words before the interpreter (cd and env).
--- @param host string The host script as the child names it.
--- @return number|nil code The host's exit code.
--- @return string|nil recorded What the guarded host recorded.
local function run_guarded(prefix, host)
	local record = os.tmpname()
	os.remove(record)
	local command = prefix .. " env -u LUA_INIT -u LUA_INIT_5_1 " .. Host.GUARD_VARIABLE .. "=" .. quote(record) .. " "
		.. Host.GUARD_CASE_VARIABLE .. "=mode " .. quote(require("luv").exepath()) .. " " .. quote(host)
		.. " --error --title=T 2>/dev/null"
	local code = NativeDialog.exit_code(os.execute(command))
	local file = io.open(record, "rb")
	local recorded = file and file:read("*a")
	if file then file:close() end
	os.remove(record)
	return code, recorded
end

-- What a guarded host records for the request run_guarded sends.
local EXPECTED_RECORD = "mode\t--error T\n"

-- No launcher variable reaches the child unless the mode exports it.
local CLEAN = "env -u LUA_PATH -u ERGOPTI_LITERAL_DRIVER_ROOT -u ERGOPTI_LITERAL_SHARED_ROOT -u ERGOPTI_LITERAL_DIRECT"
	.. " -u ERGOPTI_LITERAL_DAEMON -u ERGOPTI_LITERAL_NATIVE_MODULES"

h.describe("owned dialog host launch modes (dialog-host-shared-names)", function()
	local host_file, host_relative = module_file("core.ui.ui.dialog_host")
	local root = host_file:sub(1, #host_file - #host_relative - 1)

	h.it("(dialog-host-shared-names) a checkout run without LUA_PATH finds the sibling shared tree", function()
		local code, recorded = run_guarded(CLEAN, host_file)
		h.assert_eq(code, Host.EXIT_UNAVAILABLE)
		h.assert_eq(recorded, EXPECTED_RECORD)
	end)

	h.it("(dialog-host-shared-names) a relative run from the driver directory finds it too", function()
		local code, recorded = run_guarded("cd " .. quote(root) .. " && " .. CLEAN, host_relative)
		h.assert_eq(code, Host.EXIT_UNAVAILABLE)
		h.assert_eq(recorded, EXPECTED_RECORD)
	end)

	h.it("(dialog-host-shared-names) a system package nests the shared tree in the driver", function()
		local base = fresh_directory()
		local package_root = base .. "/ergopti"
		copy_module("core.ui.ui.dialog_host", package_root)
		copy_resolver(package_root)
		copy_module("core.text._generated.identifiers", package_root .. "/_shared")
		copy_shared_probe(package_root .. "/_shared")
		local bare_code, bare = run_guarded(CLEAN .. " LUA_PATH=';;'", package_root .. "/" .. host_relative)
		local exported = package_root .. "/?.lua;" .. package_root .. "/_shared/?.lua;;"
		local wrapped_code, wrapped = run_guarded(CLEAN .. " LUA_PATH=" .. quote(exported),
			package_root .. "/" .. host_relative)
		os.execute("rm -rf " .. quote(base))
		h.assert_eq(bare_code, Host.EXIT_UNAVAILABLE)
		h.assert_eq(bare, EXPECTED_RECORD)
		h.assert_eq(wrapped_code, Host.EXIT_UNAVAILABLE, "the AppImage and package wrappers export LUA_PATH")
		h.assert_eq(wrapped, EXPECTED_RECORD)
	end)

	h.it("(dialog-host-shared-names) a root with template bytes resolves through the literal loader", function()
		local base = fresh_directory()
		local install = base .. "/a;b?c"
		copy_module("core.ui.ui.dialog_host", install .. "/linux")
		copy_module("core.lifecycle.engine.literal_module_loader", install .. "/linux")
		copy_module("core.text._generated.identifiers", install .. "/_shared")
		local code, recorded = run_guarded(CLEAN .. " LUA_PATH=';;' ERGOPTI_LITERAL_DRIVER_ROOT=" .. quote(install .. "/linux")
			.. " ERGOPTI_LITERAL_SHARED_ROOT=" .. quote(install .. "/_shared"), install .. "/linux/" .. host_relative)
		os.execute("rm -rf " .. quote(base))
		h.assert_eq(code, Host.EXIT_UNAVAILABLE)
		h.assert_eq(recorded, EXPECTED_RECORD)
	end)

	h.it("(dialog-host-shared-names) a tree without its shared names fails before any window", function()
		local base = fresh_directory()
		copy_module("core.ui.ui.dialog_host", base .. "/ergopti")
		copy_resolver(base .. "/ergopti")
		local code, recorded = run_guarded(CLEAN .. " LUA_PATH=';;'", base .. "/ergopti/" .. host_relative)
		os.execute("rm -rf " .. quote(base))
		h.assert_true(code ~= Host.EXIT_UNAVAILABLE and code ~= Host.EXIT_ACCEPTED, tostring(code))
		h.assert_nil(recorded, "the host stopped before reading the guard")
	end)
end)

-- The « add a wrap symbol » entry keeps OK insensitive until its field holds
-- exactly one user-perceived character; the closing symbol may also be empty
-- (wrap-symbol-two-chars-2026-12-20).
h.describe("owned dialog host answer rules (wrap-symbol-two-chars-2026-12-20)", function()
	h.it("(wrap-symbol-two-chars-2026-12-20) an entry names a known answer rule", function()
		local request = assert(Host.parse({ "--entry", "--title=T", "--text=One", "--accept=symbol" }))
		h.assert_eq(request.options.accept, "symbol")
		h.assert_true(assert(Host.parse({ "--entry", "--accept=symbol-or-empty" })).options.accept == "symbol-or-empty")
		local unknown, why = Host.parse({ "--entry", "--accept=anything" })
		h.assert_nil(unknown)
		h.assert_true(tostring(why):find("unknown --accept rule", 1, true) ~= nil, tostring(why))
		local misplaced, reason = Host.parse({ "--question", "--accept=symbol" })
		h.assert_nil(misplaced)
		h.assert_true(tostring(reason):find("entry only", 1, true) ~= nil, tostring(reason))
	end)

	h.it("(wrap-symbol-two-chars-2026-12-20) the symbol rule enables OK for one character only", function()
		local symbol, optional = Host.ACCEPT_RULES.symbol, Host.ACCEPT_RULES["symbol-or-empty"]
		for _, one in ipairs({ "(", "\194\171", "\240\159\145\141\240\159\143\189", "e\204\129" }) do
			h.assert_true(symbol(one), "one character: " .. one)
		end
		for _, other in ipairs({ "", "ab", "((", "e\204\129a", "\t" }) do
			h.assert_eq(symbol(other), false, "not one character: " .. other)
		end
		h.assert_true(optional(""), "an empty closing symbol means symmetric")
		h.assert_eq(optional("ab"), false, "two closing characters keep OK insensitive")
	end)
end)
