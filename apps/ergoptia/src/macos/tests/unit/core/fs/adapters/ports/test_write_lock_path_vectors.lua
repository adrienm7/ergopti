--- tests/unit/core/fs/adapters/ports/test_write_lock_path_vectors.lua

--- ==============================================================================
--- MODULE: Write Lock Name Vectors
--- DESCRIPTION:
--- Two processes, or two versions of the driver running side by side, exclude
--- each other only when they derive the same lock name. The digests below come
--- from an independent FNV-1a 64 computation, so a change of the constants, the
--- byte order or the padding is a visible break of that agreement.
--- ==============================================================================

local helpers = require("tests.helpers")
local AppDirs = require("core.fs._generated.app_dirs")
local World = require("tests.support.core.fs.memory_world")
local WriteLockPath = require("core.fs.adapters.write_lock_path")

local returns = World.assert_returns
local pack = table.pack
local FOLDER = "/Users/me/" .. AppDirs.macos.support_relative .. "/write-locks/"


helpers.describe("WriteLockPath.for_canonical", function()
	for _, case in ipairs({
		{ "a", "af63dc4c8601ec8c" }, { "/", "af63a24c860189fe" }, { "/w/a", "7894b19c48635a17" },
		{ "/Users/x/Library/Préférences.json", "47f336abfdb4a4c4" },
		{ "/w/6800", "047685c70cbcbf92" }, -- A leading zero stays: every name has 16 digits.
	}) do
		helpers.it("names the lock of " .. case[1], function()
			returns(pack(WriteLockPath.for_canonical(case[1], "/Users/me")), FOLDER .. case[2] .. WriteLockPath.SUFFIX)
		end)
	end

	helpers.it("ignores trailing separators of the home folder", function()
		returns(pack(WriteLockPath.for_canonical("a", "/Users/me//")), FOLDER .. "af63dc4c8601ec8c" .. WriteLockPath.SUFFIX)
	end)

	helpers.it("refuses an empty destination and an unknown home", function()
		for _, path in ipairs({ "", 5, false }) do
			returns(pack(WriteLockPath.for_canonical(path, "/Users/me")), nil, "the destination spelling is empty")
		end
		for _, home in ipairs({ "", "Users/me", 5, false }) do
			returns(pack(WriteLockPath.for_canonical("a", home)), nil,
				"HOME is not an absolute path; the cooperative write-lock directory is unknown")
		end
	end)
end)

return true
