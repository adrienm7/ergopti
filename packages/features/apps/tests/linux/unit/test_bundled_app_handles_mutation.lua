--- tests/unit/apps/test_bundled_app_handles_mutation.lua

--- ==============================================================================
--- MODULE: Bundled App Handles and Refused Ports Tests (Linux)
--- DESCRIPTION:
--- The bundled apps close every file and pipe they open, refuse a dialog whose
--- shell left no receipt, keep the drop target's folder refusal, and read the
--- desktop formats at their edges.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_modules = require("tests.support.apps.module_overrides").with
local quote = require("core.text.engine.utils_core").shell_quote
local APP_FOLDER = require("core.fs._generated.app_dirs").linux.folder_name
local Core = require("apps.cloner_core")
local Flow = require("apps.cloner")
local Dialogs = require("apps.dialogs")
local Strings = require("apps.strings")

local function work_dir()
	local pipe = assert(io.popen(helpers.program("mktemp") .. " -d"))
	local dir = pipe:read("*l")
	pipe:close()
	return dir
end

local function with_dir(body)
	local dir = work_dir()
	local ok, err = pcall(body, dir)
	os.execute("rm -rf " .. quote(dir))
	if not ok then error(err, 0) end
end

local function write(path, text)
	local file = assert(io.open(path, "wb"))
	file:write(text)
	file:close()
end

--- Runs the body and returns every handle `library[name]` opened meanwhile.
--- The list keeps each handle alive, so no collection can close one for it.
local function opened(library, name, body)
	local real, handles = library[name], {}
	library[name] = function(target, ...)
		local handle, reason = real(target, ...)
		if handle then handles[#handles + 1] = { handle = handle, target = target } end
		return handle, reason
	end
	local ok, err = pcall(body)
	library[name] = real
	if not ok then error(err, 0) end
	return handles
end

local function assert_all_closed(handles, count)
	helpers.assert_eq(#handles, count)
	for _, entry in ipairs(handles) do
		helpers.assert_eq(io.type(entry.handle), "closed file", entry.target)
	end
end





-- =========================================
-- =========================================
-- ======= 1/ Files and pipes closed =======
-- =========================================
-- =========================================

helpers.describe("Bundled apps: handles", function()
	helpers.it("closes the file the clone flow reads", function()
		with_dir(function(dir)
			write(dir .. "/a.desktop", "text")
			local ports = Flow.native_ports()
			assert_all_closed(opened(io, "open", function()
				helpers.assert_eq(ports.read(dir .. "/a.desktop"), "text")
			end), 1)
		end)
	end)

	helpers.it("closes the shared families catalogue", function()
		assert_all_closed(opened(io, "open", function() Core.load_families() end), 1)
	end)

	helpers.it("closes each locale catalogue and reads English only once", function()
		with_dir(function(dir)
			write(dir .. "/en.json", '{"a":"A"}')
			write(dir .. "/fr.json", '{"a":"B"}')
			assert_all_closed(opened(io, "open", function() Strings.load(dir, "fr") end), 2)
			assert_all_closed(opened(io, "open", function() Strings.load(dir, "en") end), 1)
		end)
	end)

	helpers.it("closes the pipe of the marker probe", function()
		local ports = Flow.native_ports()
		assert_all_closed(opened(io, "popen", function()
			ports.has_marker("sh", "no-such-marker")
		end), 1)
	end)

	helpers.it("closes the pipe of a dialog", function()
		local dialogs = Dialogs.new({ command = function() return "true" end })
		assert_all_closed(opened(io, "popen", function() dialogs.entry("T", "x") end), 1)
	end)
end)





-- ==================================
-- ==================================
-- ======= 2/ Refused answers =======
-- ==================================
-- ==================================

--- Runs the marker probe over a doubled popen, recording shell tests.
local function probe(pipe)
	local ports = Flow.native_ports()
	local real_popen, real_execute, executed, answer = io.popen, os.execute, 0, nil
	io.popen = function() return pipe end
	os.execute = function() executed = executed + 1; return 0 end
	local ok, err = pcall(function() answer = ports.has_marker("app", "resources/app.asar") end)
	io.popen, os.execute = real_popen, real_execute
	if not ok then error(err, 0) end
	return answer, executed
end

helpers.describe("Bundled apps: refused answers", function()
	helpers.it("finds no marker when the program cannot be looked up", function()
		helpers.assert_eq({ probe(nil) }, { false, 0 })
		helpers.assert_eq({ probe({ read = function() return "" end, close = function() end }) }, { false, 0 })
	end)

	helpers.it("takes no dialog output for the shell's own receipt", function()
		-- The host ends the shell itself: its last line looks like a status.
		local dialogs = Dialogs.new({ command = function() return "printf 'typed\\n0\\n'; exit 0;" end })
		local ok, err = pcall(dialogs.entry, "T", "x")
		helpers.assert_eq(ok, false)
		helpers.assert_contains(err, "(status nil)")
	end)
end)





-- ===============================
-- ===============================
-- ======= 3/ Format edges =======
-- ===============================
-- ===============================

helpers.describe("Bundled apps: format edges", function()
	helpers.it("keeps a quoted backslash before an ordinary character", function()
		helpers.assert_eq(Core.exec_words('app "\\a$" "\\a"'), { "app", "\\a$", "\\a" })
	end)

	helpers.it("accepts an open item that begins with its scheme separator", function()
		local messages, plan = {}, nil
		local entries = { "Work", "://x", "" }
		local outcome = Flow.run({
			t = function(key) return key end, catalogue = Core.load_families(), home = "/h", data_home = "/d",
			read = function() return "[Desktop Entry]\nExec=firefox\n" end,
			exists = function() return false end,
			write = function(written) plan = written; return true end,
			dialogs = {
				file = function() return "/a.desktop" end,
				entry = function() return table.remove(entries, 1) end,
				question = function() return true end,
				message = function(kind) messages[#messages + 1] = kind; return true end,
			},
		})
		helpers.assert_eq(outcome, "created")
		helpers.assert_eq(messages, { "info" })
		helpers.assert_contains(plan.launcher_text, "'://x'")
	end)

	helpers.it("runs the program file when it is given no argument at all", function()
		local path = assert(package.searchpath("apps.cloner", package.path))
		local chunk = assert(loadfile(path))
		local real_arg, real_exit, stderr, status = arg, os.exit, io.stderr, nil
		rawset(_G, "arg", { [0] = "/x/apps/cloner.lua" })
		os.exit = function(code) status = code; error("exit-sentinel", 0) end
		io.stderr = { write = function() end }
		local ok, err = pcall(chunk)
		rawset(_G, "arg", real_arg)
		os.exit, io.stderr = real_exit, stderr
		if not ok and err ~= "exit-sentinel" then error(err, 0) end
		helpers.assert_eq(status, 64)
	end)
end)





-- =====================================
-- =====================================
-- ======= 4/ Drop target folder =======
-- =====================================
-- =====================================

--- Opens the Encryptor over the default write port, its folders already made,
--- while the folder command answers `status`.
--- @return table warnings, boolean launcher_written
local function open_with_mkdir_status(status)
	local warnings, written = {}, false
	with_dir(function(data_home)
		local root = data_home .. "/" .. APP_FOLDER .. "/apps"
		assert(os.execute("mkdir -p " .. quote(root) .. " " .. quote(data_home .. "/applications")
			.. " " .. quote(data_home .. "/mime/packages")))
		local silent = function() end
		local real_paths = require("core.fs.engine.paths")
		with_modules({
			["core.logger.engine.shim"] = { start = silent, success = silent, error = silent,
				warn = function(_, message, ...) warnings[#warnings + 1] = string.format(message, ...) end },
			luv = { exepath = function() return "/the/luajit" end, os_environ = function() return {} end,
				spawn = function() return { is_closing = function() return false end, close = silent } end,
				unref = silent },
			["core.fs.engine.paths"] = { driver_root = function() return "/the/driver" end, shared = real_paths.shared },
			["core.i18n.engine.i18n"] = { get_locale = function() return "fr" end, get = function(key) return key end },
			["settings.engine.paths"] = { data_home = function() return data_home end },
		}, function()
			local Apps = helpers.fresh_module("apps.ui.bundled_apps")
			helpers.with_available_programs({ ["update-mime-database"] = false, ["xdg-mime"] = false }, function()
				local real_execute = os.execute
				os.execute = function() return status end
				local ok, result = pcall(Apps.launch, Apps.APPS[2])
				os.execute = real_execute
				if not ok then error(result, 0) end
				helpers.assert_eq(result, true, "the app opens with or without its drop target")
			end)
		end)
		local launcher = io.open(root .. "/ergopti-encryptor.sh", "rb")
		if launcher then
			written = true
			launcher:close()
		end
	end)
	return warnings, written
end

helpers.describe("Bundled apps: drop target folder", function()
	helpers.it("writes nothing when its folder command is refused", function()
		local warnings, written = open_with_mkdir_status(256)
		helpers.assert_eq(warnings, { "The desktop entry of 'Encryptor' could not be written." })
		helpers.assert_eq(written, false)
	end)

	helpers.it("accepts both os.execute success answers", function()
		for _, status in ipairs({ 0, true }) do
			local warnings, written = open_with_mkdir_status(status)
			helpers.assert_eq(warnings, {}, tostring(status))
			helpers.assert_eq(written, true)
		end
	end)
end)
