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
local World = require("tests.support.apps.encryptor_fixture")

local write, read = World.write, World.read

local function names(dir)
	local found = {}
	local printed = World.output_of(helpers.program("ls") .. " -A --zero " .. World.quote(dir))
	for name in printed:gmatch("%Z+") do found[#found + 1] = name end
	table.sort(found)
	return found
end

helpers.describe("Linux Encryptor names with a line break (encryptor-newline-name)", function()
	local probe = os.execute("command -v openssl >/dev/null 2>&1")
	if probe ~= true and probe ~= 0 then return end
	local format = World.cheap_format()

	helpers.it("(encryptor-newline-name) converts the file and leaves the one its first line names", function()
		World.scratch(function(dir)
			os.remove(dir .. "/plain")
			-- « .plain » is what the first line of the stage of « plain\nnotes » spells.
			write(dir .. "/.plain", "the user's own file")
			write(dir .. "/plain\nnotes", "secret")
			local sealed, why = Core.convert(format, "encrypt", dir .. "/plain\nnotes", dir .. "/plain\nnotes.enc", "pw", "openssl")
			local bystander = read(dir .. "/.plain")
			os.remove(dir .. "/plain\nnotes")
			local opened, reason = Core.convert(format, "decrypt", dir .. "/plain\nnotes.enc", dir .. "/plain\nnotes", "pw", "openssl")
			local back, after, listed = read(dir .. "/plain\nnotes"), read(dir .. "/.plain"), names(dir)
			helpers.assert_eq(bystander, "the user's own file")
			helpers.assert_eq(after, "the user's own file")
			helpers.assert_true(sealed, tostring(why))
			helpers.assert_true(opened, tostring(reason))
			helpers.assert_eq(back, "secret")
			helpers.assert_eq(listed, { ".plain", "plain\nnotes", "plain\nnotes.enc" })
		end)
	end)
end)
