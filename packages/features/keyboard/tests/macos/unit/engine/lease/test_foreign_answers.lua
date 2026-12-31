--- tests/unit/keyboard/engine/lease/test_foreign_answers.lua

--- ==============================================================================
--- MODULE: Karabiner Lease, Foreign Labels And Answers
--- DESCRIPTION:
--- A rule marked by another tool in the same form is a rule of the user, and a host
--- that answers something else than a path or a plain file function gives no lease
--- helper.
--- ==============================================================================

local helpers = require("tests.helpers")
local Contract = require("keyboard.adapters.karabiner.lease_contract")
local Identifiers = require("core.text._generated.identifiers")

local TOKEN = "00112233445566778899aabbccddeeff"
local HELPER_MODULE = "keyboard.adapters.karabiner.lease_helper"
local DEV_SOURCE = "core.lifecycle.engine.dev_source"
local HELPER = "/Applications/" .. Identifiers.app.bundle .. "/Contents/MacOS/" .. Identifiers.app.name
local NOT_THE_LAUNCHER =
	"ERGOPTI_LAUNCHER_EXECUTABLE is not the bundle-owned helper the running launcher identified"
local EXPORTED = {
	ERGOPTI_LAUNCHER_EXECUTABLE = HELPER,
	ERGOPTI_LAUNCHER_DEVICE = "16",
	ERGOPTI_LAUNCHER_INODE = "99",
}

--- Resolves the helper of a developer application.
--- @param bundled any Launcher path its runtime bundle answers.
--- @param wrap function|nil fn(name, file_function) giving what the host offers under that name.
--- @return table results Every value `resolve` returned, with its count.
local function resolve(bundled, wrap)
	return helpers.with_stub_scope({ HELPER_MODULE, DEV_SOURCE }, function()
		local function file() return { mode = "file", permissions = "rwxr-xr-x", dev = 16, ino = 99 } end
		local fs = { attributes = file, symlinkAttributes = file, pathToAbsolute = function(path) return path end }
		for name, file_function in pairs(fs) do fs[name] = wrap and wrap(name, file_function) or file_function end
		_G.hs = { fs = fs }
		package.loaded[DEV_SOURCE] = {
			root = function() return "/clone" end,
			launcher_executable = function() return bundled end,
		}
		package.loaded[HELPER_MODULE] = nil
		local helper = require(HELPER_MODULE)
		local original = os.getenv
		os.getenv = function(name) return EXPORTED[name] end
		local outcome = table.pack(pcall(helper.resolve))
		os.getenv = original
		if not outcome[1] then error(outcome[2], 0) end
		return table.pack(table.unpack(outcome, 2, outcome.n))
	end)
end





-- ================================
-- ================================
-- ======= 1/ Foreign Label =======
-- ================================
-- ================================

helpers.describe("Karabiner lease contract: a marker with another label", function()
	helpers.it("is a rule of the user", function()
		local own = Contract.managed_description_prefix(TOKEN, "normal")
		helpers.assert_eq({ Contract.parse_managed_description(own .. "Tab") }, { TOKEN, "normal" })
		for _, label in ipairs({ "Another tool", Contract.MANAGED_TAG_LABEL .. " ", Contract.MANAGED_TAG_LABEL:lower() }) do
			local foreign = "[" .. label .. ":" .. TOKEN .. ":normal] Tab"
			helpers.assert_eq(table.pack(Contract.parse_managed_description(foreign)), { nil, n = 1 }, label)
		end
	end)
end)





-- ===============================
-- ===============================
-- ======= 2/ Foreign Host =======
-- ===============================
-- ===============================

helpers.describe("karabiner lease helper: a host that answers something else", function()
	helpers.it("accepts the launcher that this world describes", function()
		helpers.assert_eq(resolve(HELPER)[1], HELPER)
	end)

	helpers.it("refuses a runtime launcher that is not a path", function()
		for _, bundled in ipairs({ 7, true, "" }) do
			helpers.assert_eq(resolve(bundled), { nil, NOT_THE_LAUNCHER, n = 2 }, tostring(bundled))
		end
		helpers.assert_eq(resolve({}), { nil, NOT_THE_LAUNCHER, n = 2 })
	end)

	helpers.it("refuses a file function replaced by an object that can be called", function()
		for _, replaced in ipairs({ "attributes", "symlinkAttributes", "pathToAbsolute" }) do
			local results = resolve(HELPER, function(name, file_function)
				if name ~= replaced then return file_function end
				return setmetatable({}, { __call = function(_, path) return file_function(path) end })
			end)
			helpers.assert_eq(results, { nil, NOT_THE_LAUNCHER, n = 2 }, replaced)
		end
	end)
end)
