--- tests/unit/apps/test_cloner_command_line_mutation.lua

--- ==============================================================================
--- MODULE: Linux App Cloner Command Line Tests
--- DESCRIPTION:
--- Pins the command line of apps/cloner.lua: its refusals, the ports it builds and
--- the program file run as a script.
--- ==============================================================================

local helpers = require("tests.helpers")
local LoaderProbe = require("tests.support.apps.literal_loader_probe")

--- Replaces package.loaded entries and io.stderr around a body.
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

local function command_line_cases()
	helpers.it("refuses a bad command line with status 64 and the reason", function()
		local module = helpers.fresh_module("apps.cloner")
		module.native_ports = function() error("no port is built for a refused line") end
		for _, case in ipairs({
			{ {}, "cloner.lua: --locales-dir is required\n" },
			{ { "--locales-dir", "/l", "file" }, "cloner.lua: App Cloner takes no file\n" },
			{ { "--nope" }, "cloner.lua: unknown option --nope\n" },
		}) do
			with_modules({}, function(written)
				helpers.assert_eq(module.main(case[1]), 64)
				helpers.assert_eq(table.concat(written), case[2])
			end)
		end
	end)

	helpers.it("builds the ports from the command line and runs once", function()
		local module = helpers.fresh_module("apps.cloner")
		local runs, loaded = {}, nil
		local dialogs, strings, catalogue = {}, function() end, {}
		module.native_ports = function() return { home = "/h" } end
		module.run = function(ports) runs[#runs + 1] = ports; return "cancelled" end
		with_modules({
			["apps.dialogs"] = { new = function() return dialogs end },
			["apps.strings"] = { load = function(dir, locale) loaded = { dir, locale }; return strings end },
			["apps.cloner_core"] = { load_families = function() return catalogue end },
		}, function(written)
			helpers.assert_eq(module.main({ "--locales-dir", "/l", "--locale", "de" }), 0)
			helpers.assert_eq(written, {})
		end)
		helpers.assert_eq(loaded, { "/l", "de" })
		helpers.assert_eq(#runs, 1)
		helpers.assert_eq(runs[1].home, "/h")
		helpers.assert_true(runs[1].dialogs == dialogs)
		helpers.assert_true(runs[1].t == strings)
		helpers.assert_true(runs[1].catalogue == catalogue)
	end)
end

--- Runs the program file as a script would, with a given arg table.
--- @return number|nil status The os.exit status, nil when the load returned.
local function load_as(script_arg, getenv)
	local path = assert(package.searchpath("apps.cloner", package.path))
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

helpers.describe("App Cloner program: command line", function()
	command_line_cases()

	helpers.it("runs only when executed as cloner.lua, with every argument", function()
		with_modules({ ["apps.encryptor"] = { parse_arguments = function(argv)
			return nil, table.concat(argv, ",")
		end } }, function(written)
			helpers.assert_eq(load_as({ [0] = "/x/apps/cloner.lua", "--a", "b" }), 64)
			helpers.assert_eq(table.concat(written), "cloner.lua: --a,b\n")
		end)
		helpers.assert_nil(load_as({ [0] = "/x/apps/other.lua" }))
		helpers.assert_nil(load_as({}))
		helpers.assert_nil(load_as(nil))
	end)
	helpers.it("installs the literal module loader only when a literal root is exported", function()
		LoaderProbe.assert_installs_only_when_exported(function(getenv) load_as(nil, getenv) end)
	end)
end)
