--- tests/unit/core/text/test_shared_core_sums.lua

--- ==============================================================================
--- MODULE: Shared Core Sums Through LuaJIT
--- DESCRIPTION:
--- The Linux adapter passes bytes to the shared core and reads its answer back. A
--- scripted core stands for the library, over the real FFI, so each answer of the
--- C interface is one line of a case; run-bindings.sh replays the real library.
--- ==============================================================================

-- The suite also loads every module under Lua 5.4, which has no FFI.
if not pcall(require, "ffi") then return true end

local ffi = require("ffi")
local helpers = require("tests.helpers")
local RepoPaths = require("core.text.engine.repo_paths")
local Spawned = require("tests.lua.platform.spawned_script")

local ADAPTER = Spawned.checkout(helpers.driver_root(), "ergoptia.linux") .. "/" .. RepoPaths.ids["packages"]
	.. "/core/ergopti-core/src/linux/index.lua"

--- Opens the adapter over a scripted core.
--- @param core table { version, answer = the status, or the text it writes }
--- @return boolean ok
--- @return any handle The adapter's handle, or its error.
local function open(core)
	local native = ffi.load
	ffi.load = function(path)
		core.path = path
		return {
			ergopti_core_abi_version = function() return core.version or 1 end,
			ergopti_sum = function(text, length, separator, out, capacity)
				core.asked = { ffi.string(text, length), length, separator, capacity }
				if type(core.answer) == "number" then return core.answer end
				ffi.copy(out, core.answer, #core.answer)
				return #core.answer
			end,
		}
	end
	local ok, handle = pcall(function() return assert(loadfile(ADAPTER))().open("/lib/libergopti_core.so") end)
	ffi.load = native
	return ok, handle
end

helpers.describe("the shared core's sums on Linux", function()
	helpers.it("hands the text over byte for byte and reads the result back", function()
		local core = { answer = "62,5" }
		local ok, sums = open(core)
		helpers.assert_eq(ok, true, tostring(sums))
		helpers.assert_eq(core.path, "/lib/libergopti_core.so")
		helpers.assert_eq(sums.sum("é\000100 - 37,5 =", ","), "62,5")
		helpers.assert_eq(core.asked, { "é\000100 - 37,5 =", 15, 44, 64 })
		core.answer = "3"
		helpers.assert_eq(sums.sum("1 + 2 =", "."), "3", "nothing of the longer answer before stays")
		helpers.assert_eq(core.asked[3], 46)
	end)

	helpers.it("answers nothing where the text ends with no sum", function()
		local _, sums = open({ answer = -1 })
		helpers.assert_nil(sums.sum("no sum", "."))
	end)

	helpers.it("raises on a refused call, which is not « no sum »", function()
		for _, status in ipairs({ -2, -3 }) do
			local _, sums = open({ answer = status })
			local ok, err = pcall(sums.sum, "1 + 1 =", ".")
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(err), "the shared core refused the call: " .. status)
		end
		local _, sums = open({ answer = 0 })
		helpers.assert_eq(sums.sum("1 + 1 =", "."), "", "no byte written is an answer")
	end)

	helpers.it("refuses a core of another interface version when it opens", function()
		for _, version in ipairs({ 0, 2 }) do
			local ok, err = open({ version = version, answer = "2" })
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(err), "the shared core speaks interface " .. version .. ", this adapter 1")
		end
	end)

	helpers.it("declares both functions of the C interface to the FFI", function()
		open({ answer = "2" })
		for _, name in ipairs({ "ergopti_core_abi_version", "ergopti_sum" }) do
			local ok, err = pcall(function() return ffi.C[name] end)
			helpers.assert_true(ok or not tostring(err):find("missing declaration", 1, true), tostring(err))
		end
	end)
end)

return true
