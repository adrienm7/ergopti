--- tests/unit/platform/input/synthetic_input/test_system_switcher_runtime.lua

--- ==============================================================================
--- MODULE: System Switcher Runtime Tests
--- DESCRIPTION:
--- Where the packaged switcher helper is looked for, and every incomplete package
--- that leaves the switcher without it.
--- ==============================================================================

local helpers = require("tests.helpers")
local eq = helpers.assert_eq

local RUNTIME = "keyboard.adapters.system_switcher_runtime"
local App = require("core.text._generated.identifiers").app
local CONTENTS = "/Applications/" .. App.bundle .. "/Contents"
local HEX = string.rep("0123456789abcdef", 4)

--- Resolves the helper over one package; `changes` replace parts of a sound one.
--- @return table|nil descriptor, table seen What was asked of the system.
local function resolve(changes)
	local package_state = {
		executable = CONTENTS .. "/MacOS/" .. App.name, attributes = { mode = "file", dev = 5, ino = 77, size = 9 },
		digest = HEX .. "\n", closes = true,
	}
	for name, value in pairs(changes or {}) do package_state[name] = value end
	local seen, descriptor = {}, nil
	helpers.with_fresh_modules({ RUNTIME }, function()
		local previous_hs, getenv, open = rawget(_G, "hs"), os.getenv, io.open
		local module = require(RUNTIME)
		_G.hs = { fs = { symlinkAttributes = function(path) seen.helper = path; return package_state.attributes or nil end } }
		os.getenv = function(name)
			if name == "ERGOPTI_LAUNCHER_EXECUTABLE" then return package_state.executable or nil end
			return "/elsewhere/Contents/MacOS/Other"
		end
		io.open = function(path, mode)
			seen.digest, seen.mode = path, mode
			if not package_state.digest then return nil end
			return {
				read = function(_, count) seen.asked = count; return package_state.digest:sub(1, count):match("^.+$") end,
				close = function() seen.closed = true; return package_state.closes end,
			}
		end
		local ok, answer = xpcall(module.descriptor, debug.traceback)
		_G.hs, os.getenv, io.open = previous_hs, getenv, open
		if not ok then error(answer, 0) end
		descriptor = answer
	end)
	return descriptor, seen
end

helpers.describe("switcher runtime: the packaged helper (system-switcher-runtime)", function()
	helpers.it("describes the helper beside the launcher by its digest and file identity", function()
		local descriptor, seen = resolve()
		eq(descriptor, { path = CONTENTS .. "/MacOS/SystemSwitcherState", sha256 = HEX, dev = 5, ino = 77 })
		eq(seen, {
			helper = CONTENTS .. "/MacOS/SystemSwitcherState",
			digest = CONTENTS .. "/MacOS/../Resources/system-switcher-state.sha256",
			mode = "rb", asked = 66, closed = true,
		})
	end)

	helpers.it("looks for no file when the launcher does not run from an application", function()
		for _, executable in ipairs({
			false, App.bundle .. "/Contents/MacOS/" .. App.name, "/", "/usr/bin/hs",
			CONTENTS .. "/MacOSX/" .. App.name, CONTENTS .. "/Resources/" .. App.name, "/NotContents/MacOS/" .. App.name,
		}) do
			local descriptor, seen = resolve({ executable = executable })
			helpers.assert_nil(descriptor, tostring(executable))
			eq(seen, {}, tostring(executable))
		end
	end)

	helpers.it("refuses a helper that is missing or not a regular file", function()
		for _, attributes in ipairs({ false, { mode = "link", dev = 5, ino = 77 }, { mode = "directory", dev = 5, ino = 77 } }) do
			local descriptor, seen = resolve({ attributes = attributes })
			helpers.assert_nil(descriptor)
			helpers.assert_nil(seen.digest, "its digest is not even read")
		end
	end)

	helpers.it("refuses a digest file that is not 64 lower-case hexadecimal digits and a newline", function()
		local rows = {
			false, "", HEX, HEX .. "a", HEX .. "\n\n", HEX .. "a\n", HEX:sub(2) .. "\n", HEX:upper() .. "\n",
			"g" .. HEX:sub(2) .. "\n", HEX:sub(1, 63) .. "g\n", HEX:sub(1, 32) .. "\n" .. HEX:sub(34) .. "\n",
		}
		for index, digest in ipairs(rows) do helpers.assert_nil(resolve({ digest = digest }), "digest " .. index) end
	end)

	helpers.it("refuses a digest whose file did not close", function()
		helpers.assert_nil(resolve({ closes = false }))
		helpers.assert_nil(resolve({ closes = "yes" }))
	end)
end)
