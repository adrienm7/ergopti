--- tests/unit/settings/scope/test_program_parameter_values.lua

--- ==============================================================================
--- MODULE: Program Parameter Values
--- DESCRIPTION:
--- Which saved values name a program to run: a private absolute executable and
--- literal arguments in the path syntax of the caller, and nothing else.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local ProgramParameter = require("settings.engine.program_parameter")

--- One saved value, as the binding stores it.
local function value(executable, arguments, extra)
	local data = { version = 1, executable = executable, arguments = arguments or Json.decode_lossless("[]") }
	for key, field in pairs(extra or {}) do data[key] = field end
	return Json.encode(data)
end

local function document(executable, arguments)
	return '{"version":1,"executable":"' .. executable .. '","arguments":' .. arguments .. "}"
end

helpers.describe("program parameter: accepted values", function()
	helpers.it("keeps the executable and the arguments as written", function()
		helpers.assert_eq(ProgramParameter.parse(document("/usr/bin/env", '["a b","$HOME","é",""]'), "posix"),
			{ executable = "/usr/bin/env", arguments = { "a b", "$HOME", "é", "" } })
		helpers.assert_eq(ProgramParameter.parse(document("/bin/true", "[]"), "posix"),
			{ executable = "/bin/true", arguments = {} })
	end)

	helpers.it("accepts a drive path and a network share on Windows", function()
		for _, executable in ipairs({ "C:\\tool.exe", "d:/tool.exe", "\\\\server\\share\\tool.exe" }) do
			local program = ProgramParameter.parse(value(executable), "windows")
			helpers.assert_eq(program and program.executable, executable, executable)
		end
	end)
end)

helpers.describe("program parameter: refused values", function()
	local function refused(saved, syntax, label)
		helpers.assert_eq(ProgramParameter.parse(saved, syntax), nil, label or tostring(saved))
	end

	helpers.it("refuses a path that is not absolute in the syntax asked", function()
		refused(value("bin/tool"), "posix")
		refused(value("C:\\tool.exe"), "posix")
		for _, executable in ipairs({ "tool.exe", "C:tool.exe", "/usr/bin/env", "\\\\server", "\\\\server\\share",
			"xC:\\tool.exe" }) do
			refused(value(executable), "windows", executable)
		end
	end)

	helpers.it("refuses a Windows device or verbatim path", function()
		for _, executable in ipairs({ "\\\\?\\C:\\tool.exe", "\\\\.\\pipe\\tool" }) do
			refused(value(executable), "windows", executable)
		end
	end)

	helpers.it("refuses an unknown path syntax and a value that is not text", function()
		refused(value("/bin/true"), "amiga")
		refused(value("/bin/true"), nil, "no syntax")
		refused(nil, "posix", "no value")
		refused(12, "posix")
		refused({ executable = "/bin/true" }, "posix", "a table")
	end)

	helpers.it("refuses text that is not one object of the three fields", function()
		for _, saved in ipairs({ "", "{", "5", '"text"', "true", "null", "[]" }) do refused(saved, "posix") end
		refused(value("/bin/true", nil, { cwd = "/tmp" }), "posix")
		refused(value("/bin/true", nil, { version = 2 }), "posix")
		refused('{"version":1,"executable":"/bin/true"}', "posix")
		refused('{"executable":"/bin/true","arguments":[],"other":1}', "posix")
	end)

	helpers.it("refuses arguments that are not an array of clean text", function()
		for _, arguments in ipairs({ "{}", '{"a":"b"}', '"a b"', "3", "null", "[1]", '["a",null]', '[["a"]]',
			'["a\\u0000b"]', '["\255"]' }) do
			refused(document("/bin/true", arguments), "posix", arguments)
		end
	end)

	helpers.it("refuses an executable that is not clean text", function()
		for _, executable in ipairs({ "/bin/tr\\u0000ue", "/bin/\255" }) do
			refused(document(executable, "[]"), "posix", executable)
		end
		refused('{"version":1,"executable":7,"arguments":[]}', "posix")
	end)
end)
