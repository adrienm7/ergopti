--- tests/unit/apps/test_encryptor_newline_names.lua

--- ==============================================================================
--- MODULE: Linux Encryptor Names With A Line Break
--- DESCRIPTION:
--- A file name may hold a line break. The stage mktemp answers then spans two
--- lines, and reading only the first one named another file: the user's own,
--- which the conversion overwrote and removed.
--- ==============================================================================

local helpers = require("tests.helpers")
local Core = require("apps.encryptor_core")
local quote = require("core.text.engine.utils_core").shell_quote

local function write(path, bytes) local f = assert(io.open(path, "wb")); f:write(bytes); f:close() end
local function read(path) local f = io.open(path, "rb"); if not f then return nil end local b = f:read("*a"); f:close(); return b end

local function names(dir)
	local pipe = assert(io.popen("ls -A --zero " .. quote(dir)))
	local found = {}
	for name in pipe:read("*a"):gmatch("%Z+") do found[#found + 1] = name end
	pipe:close()
	table.sort(found)
	return found
end

helpers.describe("Linux Encryptor names with a line break (encryptor-newline-name)", function()
	local probe = os.execute("command -v openssl >/dev/null 2>&1")
	if probe ~= true and probe ~= 0 then return end
	local format = {}
	for key, value in pairs(Core.load_format()) do format[key] = value end
	format.iterations = 1000

	helpers.it("(encryptor-newline-name) converts the file and leaves the one its first line names", function()
		local pipe = assert(io.popen("mktemp -d"))
		local dir = pipe:read("*l")
		pipe:close()
		-- « .plain » is what the first line of the stage of « plain\nnotes » spells.
		write(dir .. "/.plain", "the user's own file")
		write(dir .. "/plain\nnotes", "secret")
		local sealed, why = Core.convert(format, "encrypt", dir .. "/plain\nnotes", dir .. "/plain\nnotes.enc", "pw", "openssl")
		local bystander = read(dir .. "/.plain")
		os.remove(dir .. "/plain\nnotes")
		local opened, reason = Core.convert(format, "decrypt", dir .. "/plain\nnotes.enc", dir .. "/plain\nnotes", "pw", "openssl")
		local back, after, listed = read(dir .. "/plain\nnotes"), read(dir .. "/.plain"), names(dir)
		os.execute("rm -rf " .. quote(dir))
		helpers.assert_eq(bystander, "the user's own file")
		helpers.assert_eq(after, "the user's own file")
		helpers.assert_true(sealed, tostring(why))
		helpers.assert_true(opened, tostring(reason))
		helpers.assert_eq(back, "secret")
		helpers.assert_eq(listed, { ".plain", "plain\nnotes", "plain\nnotes.enc" })
	end)
end)
