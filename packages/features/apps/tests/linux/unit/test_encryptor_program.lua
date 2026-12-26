--- tests/unit/apps/test_encryptor_program.lua

--- ==============================================================================
--- MODULE: Linux Encryptor Program
--- DESCRIPTION:
--- The command line of apps/encryptor.lua: its refusals and exit statuses, the
--- ports it builds, the dialog shown without OpenSSL, the folder it opens and
--- the program file run as a script.
--- ==============================================================================

local helpers = require("tests.helpers")
local LoaderProbe = require("tests.support.apps.literal_loader_probe")

local function with_modules(modules, body)
	local previous, stderr, written = {}, io.stderr, {}
	for name, value in pairs(modules) do
		previous[name] = package.loaded[name]
		package.loaded[name] = value
	end
	io.stderr = { write = function(_, ...)
		for index = 1, select("#", ...) do written[#written + 1] = tostring((select(index, ...))) end
	end }
	local ok, err = pcall(body, written)
	io.stderr = stderr
	for name in pairs(modules) do package.loaded[name] = previous[name] end
	if not ok then error(err, 0) end
end

--- Runs main with scripted collaborators.
--- @param openssl string What the owned-programs resolver answers.
--- @return number status, table seen
local function main_with(openssl)
	local seen = { messages = {}, loads = {}, runs = {}, opened = {}, resolved = {} }
	local dialogs = { message = function(...) seen.messages[#seen.messages + 1] = { ... } end }
	local strings = function(key) return "[" .. key .. "]" end
	local format = {}
	local status
	with_modules({
		["apps.dialogs"] = { new = function() return dialogs end },
		["apps.strings"] = { load = function(dir, locale) seen.loads[#seen.loads + 1] = { dir, locale } return strings end },
		["apps.encryptor_core"] = {
			load_format = function() return format end,
			run = function(files, ports) seen.runs[#seen.runs + 1] = { files, ports } end,
		},
		["settings.engine.preferences.owned_programs"] = {
			resolve = function(name) seen.resolved[#seen.resolved + 1] = name return openssl end,
		},
	}, function()
		status = helpers.fresh_module("apps.encryptor").main({ "--locales-dir", "/l", "--locale", "de", "/d/a b", "-x" })
	end)
	seen.dialogs, seen.strings, seen.format = dialogs, strings, format
	return status, seen
end

--- Runs the program file as a script would, with a given arg table.
--- @return number|nil status The os.exit status, nil when the load returned.
local function load_as(script_arg, getenv)
	local path = assert(package.searchpath("apps.encryptor", package.path))
	local chunk = assert(loadfile(path))
	local real_arg, real_exit, real_getenv = arg, os.exit, os.getenv
	local status
	rawset(_G, "arg", script_arg)
	os.exit = function(code) status = code; error("exit-sentinel", 0) end
	if getenv then os.getenv = getenv end
	local ok, result = pcall(chunk)
	rawset(_G, "arg", real_arg)
	os.exit, os.getenv = real_exit, real_getenv
	if not ok and result ~= "exit-sentinel" then error(result, 0) end
	return status
end

helpers.describe("Linux Encryptor program (encryptor-program)", function()
	helpers.it("reads options, files and everything after the separator", function()
		local parse = helpers.fresh_module("apps.encryptor").parse_arguments
		helpers.assert_eq(parse({ "a", "--locales-dir", "/l", "--locale", "fr", "-b", "--", "--locale", "c" }),
			{ locales_dir = "/l", locale = "fr", files = { "a", "-b", "--locale", "c" } })
		helpers.assert_eq(parse({ "--locales-dir", "/l" }), { locales_dir = "/l", files = {} })
	end)

	helpers.it("refuses a bad command line with status 64 and the reason", function()
		local module = helpers.fresh_module("apps.encryptor")
		for _, case in ipairs({
			{ {}, "--locales-dir is required" }, { { "--locales-dir" }, "--locales-dir needs a value" },
			{ { "--locales-dir", "" }, "--locales-dir needs a value" },
			{ { "--locale" }, "--locale needs a value" }, { { "--nope" }, "unknown option --nope" },
		}) do
			with_modules({}, function(written)
				helpers.assert_eq(module.main(case[1]), 64)
				helpers.assert_eq(table.concat(written), "encryptor.lua: " .. case[2] .. "\n")
			end)
		end
	end)

	helpers.it("hands the files and the ports to the core", function()
		local status, seen = main_with("/bin/sh")
		helpers.assert_eq(status, 0)
		helpers.assert_eq(seen.messages, {})
		helpers.assert_eq(seen.resolved, { "openssl" })
		helpers.assert_eq(seen.loads, { { "/l", "de" } })
		helpers.assert_eq(seen.runs[1][1], { "/d/a b", "-x" })
		local ports = seen.runs[1][2]
		helpers.assert_true(ports.dialogs == seen.dialogs and ports.t == seen.strings and ports.format == seen.format)
		helpers.assert_eq(ports.openssl, "/bin/sh")
		helpers.assert_eq(type(ports.reveal), "function")
	end)

	helpers.it("finds an openssl given by name on the path", function()
		local status, seen = main_with("sh")
		helpers.assert_eq(status, 0)
		helpers.assert_eq(#seen.runs, 1)
	end)

	helpers.it("probes for OpenSSL without running it", function()
		-- « false » fails when run: only its presence is asked.
		for _, openssl in ipairs({ helpers.program("false"), "false" }) do
			local status, seen = main_with(openssl)
			helpers.assert_eq(status, 0, openssl)
			helpers.assert_eq(#seen.runs, 1, openssl)
		end
	end)

	helpers.it("prints nothing while it looks for an openssl given by name", function()
		local script = os.tmpname()
		local file = assert(io.open(script, "wb"))
		file:write("package.path = " .. string.format("%q", package.path) .. "\n" .. [[
package.loaded["apps.dialogs"] = { new = function() return {} end }
package.loaded["apps.strings"] = { load = function() return function(key) return key end end }
package.loaded["apps.encryptor_core"] = { load_format = function() return {} end, run = function() end }
package.loaded["settings.engine.preferences.owned_programs"] = { resolve = function() return "sh" end }
os.exit(require("apps.encryptor").main({ "--locales-dir", "/l" }))
]])
		file:close()
		local interpreter, index = arg[-1], -1
		while arg[index - 1] do index = index - 1 interpreter = arg[index] end
		local pipe = assert(io.popen(helpers.program(interpreter:match("[^/]*$")) .. " " .. script .. "; echo status $?"))
		local printed = pipe:read("*a")
		pipe:close()
		os.remove(script)
		helpers.assert_eq(printed, "status 0\n")
	end)

	helpers.it("says the cipher is unavailable, with status 69, and converts nothing", function()
		-- « /etc/passwd » is a file that is there and cannot be run.
		for _, openssl in ipairs({ "/nowhere/openssl", "/etc/passwd", "ergopti-no-such-program" }) do
			local status, seen = main_with(openssl)
			helpers.assert_eq(status, 69, openssl)
			helpers.assert_eq(seen.messages, { { "error", "[apps.encryptor.title_encrypt]",
				"[apps.encryptor.err_cipher_unavailable]" } }, openssl)
			helpers.assert_eq(seen.runs, {}, openssl)
		end
	end)

	helpers.it("opens the folder of a result in the file manager", function()
		local _, seen = main_with("/bin/sh")
		local reveal = seen.runs[1][2].reveal
		local commands, execute = {}, os.execute
		local Commands = require("core.process.engine.system_commands")
		local path = Commands.path
		Commands.path = function(name) return "/usr/bin/" .. name end
		os.execute = function(command) commands[#commands + 1] = command return 0 end
		local ok, err = pcall(function()
			reveal("/d/it's/a.enc")
			reveal("/a.enc")
			reveal("a.enc")
		end)
		os.execute, Commands.path = execute, path
		helpers.assert_true(ok, tostring(err))
		helpers.assert_eq(commands, {
			"/usr/bin/xdg-open '/d/it'\\''s' >/dev/null 2>&1 &",
			"/usr/bin/xdg-open '/' >/dev/null 2>&1 &",
			"/usr/bin/xdg-open '/' >/dev/null 2>&1 &",
		})
	end)

	helpers.it("runs only when executed as encryptor.lua, with every argument", function()
		with_modules({}, function(written)
			helpers.assert_eq(load_as({ [0] = "/x/apps/encryptor.lua", "a", "--nope" }), 64)
			helpers.assert_eq(table.concat(written), "encryptor.lua: unknown option --nope\n")
		end)
		with_modules({}, function(written)
			helpers.assert_eq(load_as({ [0] = "/x/apps/encryptor.lua" }), 64)
			helpers.assert_eq(table.concat(written), "encryptor.lua: --locales-dir is required\n")
		end)
		helpers.assert_nil(load_as({ [0] = "/x/apps/other.lua" }))
		helpers.assert_nil(load_as({}))
		helpers.assert_nil(load_as(nil))
	end)

	helpers.it("installs the literal module loader only when a literal root is exported", function()
		LoaderProbe.assert_installs_only_when_exported(function(getenv) load_as(nil, getenv) end)
	end)
end)
