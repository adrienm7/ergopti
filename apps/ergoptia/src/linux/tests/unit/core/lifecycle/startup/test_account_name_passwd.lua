--- tests/unit/core/lifecycle/startup/test_account_name_passwd.lua

--- ==============================================================================
--- MODULE: Account Name From The Passwd Entry
--- DESCRIPTION:
--- The native lookup answers a name or nothing: an account without an entry, an
--- entry without a name and a host without FFI all read as unknown, so the
--- caller refuses instead of redacting a wrong name. The order of the sources is
--- covered by tests/unit/core/logger/test_account_name.lua.
--- ==============================================================================

local helpers = require("tests.helpers")
local AccountName = helpers.fresh_module("core.lifecycle.engine.account_name")

--- Resolves with an empty environment while `ffi` is replaced.
--- @param replacement table|nil nil makes the FFI module fail to load.
--- @return string|nil name
local function resolve_with(replacement)
	local restore, preload = helpers.keep_loaded({ "ffi" }), package.preload.ffi
	package.loaded.ffi = replacement
	-- A failed load answers whatever its loader raised, even nothing.
	package.preload.ffi = function() error() end
	local ok, name = pcall(AccountName.resolve, function() return nil end)
	restore()
	package.preload.ffi = preload
	if not ok then error(name, 0) end
	return name
end

--- An FFI double over the real declarations whose passwd lookup is fixed.
--- @param entry function uid -> entry
--- @return table ffi
local function native_with(entry)
	local ffi = require("ffi")
	return { cdef = ffi.cdef, string = ffi.string, C = {
		geteuid = function() return 1234 end,
		ergopti_account_getpwuid = entry,
	} }
end

helpers.describe("account name: passwd entry", function()
	helpers.it("answers the name of the effective user's entry", function()
		local ffi, asked = require("ffi"), nil
		local text = ffi.new("char[8]", "marie")
		local name = resolve_with(native_with(function(uid) asked = uid; return { pw_name = text } end))
		helpers.assert_eq({ name, asked }, { "marie", 1234 })
	end)

	helpers.it("knows no name without an entry, a name or an answer", function()
		local ffi = require("ffi")
		local null = ffi.new("char *")
		for label, entry in pairs({
			["no entry"] = function() return ffi.new("char *") end,
			["no name"] = function() return { pw_name = null } end,
			["an empty name"] = function() return { pw_name = ffi.new("char[1]", "") } end,
			["a failing lookup"] = function() error("lookup refused") end,
		}) do
			helpers.assert_nil(resolve_with(native_with(entry)), label)
		end
		helpers.assert_nil(resolve_with(nil), "no FFI")
	end)
end)
