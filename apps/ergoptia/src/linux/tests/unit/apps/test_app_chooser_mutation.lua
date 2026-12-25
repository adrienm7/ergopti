--- tests/unit/apps/test_app_chooser_mutation.lua

--- ==============================================================================
--- MODULE: Application Chooser and Desktop Resolution Boundary Tests (Linux)
--- DESCRIPTION:
--- Pins apps/ui/chooser.lua (commands, reasons, refusal notice), the bounded
--- lookup apps/ui/desktop_application_resolution.lua and its one-shot Gio
--- worker, each over doubles that record every native call.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_modules = require("tests.support.apps.module_overrides").with
local GioWorker = require("tests.support.apps.gio_worker_harness")
local Chooser = require("apps.ui.chooser")
local APP = require("core.text.engine.identifiers").product_names.app

local RESOLUTION = "apps.ui.desktop_application_resolution"
local WORKER = "apps.ui.desktop_application_resolution_worker"
local SHELL = "core.process.adapters.shell_runner"
local MODAL = "core.ui.ui.modal"
local DIALOG = "core.ui.ui.native_dialog"
local LOGGER = "core.logger.engine.shim"

local function quote(value) return "<" .. value .. ">" end

--- A shell double answering queued results.
local function shell(...)
	local answers, commands = { ... }, {}
	return {
		quote = quote,
		exec_checked = function(command)
			commands[#commands + 1] = command
			local answer = table.remove(answers, 1) or { false }
			return answer[1], answer[2]
		end,
	}, commands
end

local ENTRY = "/usr/share/applications/e.desktop"
local NOTICE_LOG = "apps.ui.chooser Application selection verification was refused."

--- Dialog, modal and logger doubles.
local function doubles(extra)
	local seen = { logs = {}, modal = 0 }
	local modules = {
		[DIALOG] = { command = function() return "DIALOG" end },
		[MODAL] = { run = function(fn)
			seen.modal = seen.modal + 1
			return fn()
		end },
		[LOGGER] = { error = function(tag, message) seen.logs[#seen.logs + 1] = tag .. " " .. message end },
		["core.i18n.engine.i18n"] = { get = function(key) return "{" .. key .. "}" end },
	}
	for name, value in pairs(extra or {}) do modules[name] = value end
	return modules, seen
end

local function found() return ENTRY, "found" end





-- ==============================
-- ==============================
-- ======= 1/ Desktop ids =======
-- ==============================
-- ==============================

helpers.describe("Application chooser: ids", function()
	helpers.it("derives no id from a value that is not a plain installed entry", function()
		helpers.assert_eq(Chooser.APPLICATIONS_DIR, "/usr/share/applications/")
		helpers.assert_eq(Chooser.desktop_id(ENTRY), "e")
		for _, path in ipairs({ false, 3, "", ENTRY .. "/", "/usr/share/applications/a\nb.desktop",
			"/usr/share/applications/a\127.desktop", "/usr/share/applications/a\0.desktop",
			"/usr/share/applications/ a.desktop", "x" .. ENTRY, "/", "/usr/share/applications", "/usr/share/applications/vendor/.desktop" }) do
			helpers.assert_nil(Chooser.desktop_id(path or nil), tostring(path))
		end
	end)
end)





-- ===================================
-- ===================================
-- ======= 2/ Application pick =======
-- ===================================
-- ===================================

local COMMAND = "DIALOG --file-selection --title=<" .. APP .. " — T>"
	.. " --filename=</usr/share/applications/> --file-filter=<*.desktop> 2>/dev/null"

local function pick(answers, opts, extra)
	local modules, seen = doubles(extra)
	local runner, commands = shell(unpack(answers))
	with_modules(modules, function()
		seen.result = { Chooser.pick(runner, "T", opts) }
	end)
	seen.commands = commands
	return seen
end

local function register_pick_dialog()
	helpers.it("refuses a shell that cannot run or quote", function()
		for _, runner in ipairs({ false, { quote = quote }, { exec_checked = function() end },
			{ quote = "q", exec_checked = function() end }, { quote = quote, exec_checked = true } }) do
			helpers.assert_eq({ Chooser.pick(runner or nil, "T") }, { nil, "shell runner is unavailable" })
		end
	end)

	helpers.it("runs one modal dialog and returns the verified id alone", function()
		local seen = pick({ { true, ENTRY .. "\n" } }, { resolve = function(id)
			helpers.assert_eq(id, "e")
			return "/usr//share/applications/e.desktop", "found"
		end })
		helpers.assert_eq(seen.result, { "e" })
		helpers.assert_eq(seen.commands, { COMMAND })
		helpers.assert_eq(seen.modal, 1)
	end)

	helpers.it("states why nothing was chosen and stays silent about a cancel", function()
		for _, case in ipairs({
			{ { false, ENTRY }, "application selection was cancelled or refused" },
			{ { 1, ENTRY }, "application selection was cancelled or refused" },
			{ { true }, "application selection was cancelled or refused" },
			{ { true, 4 }, "application selection was cancelled or refused" },
			{ { true, "" }, "application selection was cancelled" },
			{ { true, "\n" }, "application selection was cancelled" },
		}) do
			local seen = pick({ case[1] }, { resolve = found })
			helpers.assert_eq(seen.result, { nil, case[2] })
			helpers.assert_eq(#seen.commands, 1)
			helpers.assert_eq(seen.logs, {})
		end
	end)
end

local function register_pick_verification()
	helpers.it("tells the refusal in the chooser's title, through the modal dialog", function()
		local seen = pick({ { true, "/x\n" }, { true, "" } })
		helpers.assert_eq(seen.result, { nil, "the chosen file is not a desktop entry" })
		helpers.assert_eq(seen.commands[2], "DIALOG --error --no-markup --title=<" .. APP .. " — T>"
			.. " --text=<{dialog.app_picker.selection_unverified}> 2>/dev/null")
		helpers.assert_eq(seen.modal, 2)
		helpers.assert_eq(seen.logs, {})
	end)

	helpers.it("logs a notice the user did not acknowledge", function()
		helpers.assert_eq(pick({ { true, "/x\n" }, { false, "" } }).logs, { NOTICE_LOG })
		for _, notify in ipairs({ function() return false end, function() return 1 end,
			function() error("no display") end }) do
			local seen = pick({ { true, "/x\n" } }, { notify = notify })
			helpers.assert_eq(seen.logs, { NOTICE_LOG })
			helpers.assert_eq(#seen.commands, 1)
		end
		helpers.assert_eq(pick({ { true, "/x\n" } }, { notify = function() return true end }).logs, {})
	end)

	helpers.it("accepts only an entry the lookup found at the chosen path", function()
		for _, resolve in ipairs({ function() return ENTRY, "unavailable" end, function() return nil, "found" end,
			function() return "/other/e.desktop", "found" end, function() error("lookup") end, "not a function" }) do
			local seen = pick({ { true, ENTRY .. "\n" }, { true, "" } }, { resolve = resolve })
			helpers.assert_eq(seen.result,
				{ nil, "the selected application is not the effective native desktop entry" })
			helpers.assert_eq(#seen.commands, 2)
		end
	end)

	helpers.it("uses the bounded native lookup when no port is given", function()
		for _, opts in ipairs({ false, {} }) do
			local asked
			local seen = pick({ { true, ENTRY .. "\n" } }, opts or nil,
				{ [RESOLUTION] = { resolve = function(id) asked = id; return ENTRY, "found" end } })
			helpers.assert_eq(seen.result, { "e" })
			helpers.assert_eq(asked, "e")
		end
		for _, owner in ipairs({ false, "not a table", {} }) do
			local seen = pick({ { true, ENTRY .. "\n" }, { true, "" } }, {}, { [RESOLUTION] = owner })
			helpers.assert_eq(seen.result,
				{ nil, "the selected application is not the effective native desktop entry" })
		end
	end)
end

helpers.describe("Application chooser: pick", function()
	register_pick_dialog()
	register_pick_verification()
end)





-- ============================
-- ============================
-- ======= 3/ Path pick =======
-- ============================
-- ============================

helpers.describe("Application chooser: paths", function()
	helpers.it("builds each picker's command line", function()
		with_modules(doubles(), function()
			local runner = shell()
			local tail = " --title=<T> --filename=</s> 2>/dev/null"
			helpers.assert_eq(Chooser.path_picker_command(runner, "T", false, "/s"),
				"DIALOG --file-selection" .. tail)
			helpers.assert_eq(Chooser.path_picker_command(runner, "T", true, "/s", {}),
				"DIALOG --file-selection --directory" .. tail)
			helpers.assert_eq(Chooser.path_picker_command(runner, "T", false, "/s",
				{ save = true, filter = "*.json" }),
				"DIALOG --file-selection --save --confirm-overwrite --file-filter=<*.json>" .. tail)
		end)
	end)

	helpers.it("returns the printed path, composed title and only a true folder flag", function()
		local modules, seen = doubles()
		with_modules(modules, function()
			local runner, commands = shell({ true, "/a\nb\n\n" }, { true, "/c" })
			helpers.assert_eq({ Chooser.pick_path(runner, "T", true, "/s") }, { "/a\nb\n" })
			helpers.assert_eq({ Chooser.pick_path(runner, "T", "yes", "/s", nil, { save = true }) }, { "/c" })
			helpers.assert_eq(commands, {
				"DIALOG --file-selection --directory --title=<" .. APP .. " — T> --filename=</s> 2>/dev/null",
				"DIALOG --file-selection --save --confirm-overwrite --title=<" .. APP .. " — T> --filename=</s> 2>/dev/null",
			})
			helpers.assert_eq(seen.modal, 2)
		end)
	end)

	helpers.it("runs through the given modal port and states each refusal", function()
		local ran = 0
		local function modal(fn) ran = ran + 1; return fn() end
		with_modules(doubles({ [MODAL] = { run = function() error("the port replaces it") end } }), function()
			local refused = "path selection was cancelled or refused"
			for _, case in ipairs({ { { false, "/a" }, refused }, { { true }, refused }, { { true, 2 }, refused },
				{ { true, "" }, "path selection was cancelled" }, { { true, "\n" }, "path selection was cancelled" } }) do
				local runner = shell(case[1])
				helpers.assert_eq({ Chooser.pick_path(runner, "T", false, "/s", modal) }, { nil, case[2] })
			end
		end)
		helpers.assert_eq(ran, 5)
		for _, runner in ipairs({ false, { quote = quote }, { exec_checked = function() end } }) do
			helpers.assert_eq({ Chooser.pick_path(runner or nil, "T", false, "/s") },
				{ nil, "shell runner is unavailable" })
		end
	end)
end)





-- =================================
-- =================================
-- ======= 4/ Bounded lookup =======
-- =================================
-- =================================

--- Resolves an id over doubles.
--- @param case table { luv, answer, chunkname }
local function resolve(id, case)
	local seen = { modal = 0, commands = {} }
	local luv = case.luv
	if luv == nil then luv = { exepath = function() return "/bin/lj" end } end
	with_modules({
		luv = luv,
		[SHELL] = { quote = quote, exec_checked = function(command)
			seen.commands[#seen.commands + 1] = command
			return unpack(case.answer or { true, "/p/e.desktop\n" })
		end },
		[MODAL] = { run = function(fn) seen.modal = seen.modal + 1; return fn() end },
	}, function()
		local module = helpers.fresh_module(RESOLUTION)
		seen.result = { module.resolve(id) }
	end)
	return seen
end

local UNAVAILABLE = { [2] = "unavailable" }

helpers.describe("Bounded desktop entry lookup", function()
	helpers.it("runs the worker under timeout with the quoted interpreter, path and id", function()
		local seen = resolve("my id", {})
		helpers.assert_eq(seen.result, { "/p/e.desktop", "found" })
		local path = assert(package.searchpath(WORKER, package.path))
		helpers.assert_eq(seen.commands, { require("core.process.engine.system_commands").path("timeout")
			.. " --foreground --kill-after=1s 2s </bin/lj> <" .. path .. "> <my id> 2>/dev/null" })
		helpers.assert_eq(seen.modal, 1)
	end)

	helpers.it("starts nothing for an id it cannot pass or without an interpreter", function()
		for _, id in ipairs({ 3, "", "a\0b", "a\rb", "a\nb" }) do
			local seen = resolve(id, {})
			helpers.assert_eq(seen.result, UNAVAILABLE)
			helpers.assert_eq(seen.commands, {})
		end
		for _, luv in ipairs({ false, {}, { exepath = "x" }, { exepath = function() error("no") end },
			{ exepath = function() return nil end }, { exepath = function() return 5 end },
			{ exepath = function() return "lj" end } }) do
			local seen = resolve("id", { luv = luv })
			helpers.assert_eq(seen.result, UNAVAILABLE)
			helpers.assert_eq(seen.commands, {})
		end
	end)

	helpers.it("trusts only one whole absolute line from a successful worker", function()
		for _, answer in ipairs({ { false, "/p\n" }, { 1, "/p\n" }, { true }, { true, 4 }, { true, "" },
			{ true, "/p" }, { true, "p\n" }, { true, "\n" }, { true, "/p\nq\n" }, { true, "/p\r\n" },
			{ true, "/p\0\n" } }) do
			helpers.assert_eq(resolve("id", { answer = answer }).result, UNAVAILABLE)
		end
		helpers.assert_eq(resolve("id", { answer = { true, "/\n" } }).result, { "/", "found" })
	end)

	helpers.it("is unavailable when loaded without an absolute driver root", function()
		local source = assert(helpers.read_module_source(RESOLUTION))
		local chunk = assert(loadstring(source, "@apps/ui/desktop_application_resolution.lua"))
		with_modules({
			luv = { exepath = function() return "/bin/lj" end },
			[SHELL] = { quote = quote, exec_checked = function() error("nothing may run") end },
			[MODAL] = { run = function(fn) return fn() end },
		}, function()
			helpers.assert_eq({ chunk().resolve("id") }, UNAVAILABLE)
		end)
	end)
end)





-- =============================
-- =============================
-- ======= 5/ Gio worker =======
-- =============================
-- =============================

--- Runs the worker file under one scripted case.
local function worker(case) return GioWorker.run(case, WORKER) end

helpers.describe("Gio desktop lookup worker", function()
	helpers.it("prints the effective file of the suffixed id and releases the entry", function()
		local seen = worker({})
		helpers.assert_nil(seen.status)
		helpers.assert_eq(seen.out, { "/a/e.desktop\n" })
		helpers.assert_eq(seen.asked, "org.e.desktop")
		helpers.assert_eq(seen.loaded, { "gio.so", "gobject.so" })
		helpers.assert_eq(seen.released, { true })
		helpers.assert_eq(seen.runtime_path, seen.root .. "/_generated/native_runtime.lua")
		for _, symbol in ipairs({ "g_desktop_app_info_new", "g_desktop_app_info_get_filename", "g_object_unref" }) do
			helpers.assert_contains(seen.declared, symbol)
		end
	end)

	helpers.it("keeps an explicit .desktop suffix", function()
		helpers.assert_eq(worker({ arg = { "e.desktop" } }).asked, "e.desktop")
		helpers.assert_eq(worker({ arg = { "e.desktop.x" } }).asked, "e.desktop.x.desktop")
	end)

	--- Every failure exits with its status and prints nothing.
	local function refused(status, cases)
		for index, case in ipairs(cases) do
			local seen = worker(case)
			helpers.assert_eq(seen.status, status, "case " .. index)
			helpers.assert_eq(seen.out, {}, "case " .. index)
		end
	end

	helpers.it("exits 69 without its root or a usable native runtime", function()
		refused(69, {
			{ chunkname = "@apps/ui/desktop_application_resolution_worker.lua" },
			{ runtime_missing = true }, { runtime = false }, { runtime = {} },
			{ runtime = { network_runtime = 1 } }, { runtime = { network_runtime = {} } },
			{ runtime = { network_runtime = { libraries = "gio" } } },
		})
	end)

	helpers.it("exits 2 without an id it can pass", function()
		refused(2, { { arg = false }, { arg = {} }, { arg = { "" } }, { arg = { "a\0b" } }, { arg = { 4 } } })
	end)

	helpers.it("exits 69 when Gio cannot answer", function()
		refused(69, {
			{ no_ffi = true }, { cdef_fails = true }, { missing = "gio.so" }, { missing = "gobject.so" },
			{ new_fails = true }, { no_info = true }, { filename = false }, { read_fails = true },
			{ unref_fails = true }, { filename = "/a\nb" }, { filename = "/a\rb" },
		})
		helpers.assert_eq(worker({ read_fails = true }).released, { true }, "the entry is released anyway")
	end)

	helpers.it("exits 74 when the answer cannot be delivered", function()
		for _, case in ipairs({ { write_fails = true }, { write_raises = true }, { flush_fails = true },
			{ flush_raises = true } }) do
			helpers.assert_eq(worker(case).status, 74)
		end
	end)
end)
