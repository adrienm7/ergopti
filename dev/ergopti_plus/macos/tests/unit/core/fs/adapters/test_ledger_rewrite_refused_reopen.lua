--- tests/unit/core/fs/adapters/test_ledger_rewrite_refused_reopen.lua

--- ==============================================================================
--- MODULE: Ledger Rewrite Refused Reopen
--- DESCRIPTION:
--- Extending the stage of a ledger rewrite opened it with
--- `offset > 0 and io.open(stage, "r+b") or io.open(stage, "w+b")`. A refused
--- "r+b", such as too many open files, therefore fell through to "w+b", which
--- emptied the bytes already copied (ledger-rewrite-refused-reopen).
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "core.fs.adapters.ledger_rewrite_files"
local OWNED = { MODULE, "core.fs.adapters.ledger_append", "core.process.adapters.shell_runner", "core.logger.engine.logger" }

--- Runs a scenario over a real stage file, with the opens of that stage recorded.
--- @param callback function Receives files, the recorded modes and a `refuse` table.
local function with_stage(callback)
	helpers.with_fresh_modules(OWNED, function()
		package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
		package.loaded["core.fs.adapters.ledger_append"] = {}
		package.loaded["core.process.adapters.shell_runner"] = {}
		local ledger = os.tmpname()
		local files = require(MODULE).new(ledger, function() return true end)
		local native, modes, refuse = io.open, {}, {}
		io.open = function(path, mode)
			if path ~= files.stage then return native(path, mode) end
			modes[#modes + 1] = mode
			if refuse[mode] then return nil, "Too many open files", 24 end
			return native(path, mode)
		end
		local function bytes()
			local handle = assert(native(files.stage, "rb"))
			local text = handle:read("a")
			handle:close()
			return text
		end
		local ok, err = xpcall(callback, debug.traceback, files, modes, refuse, bytes)
		io.open = native
		os.remove(files.stage)
		os.remove(ledger)
		if not ok then error(err, 0) end
	end)
end

helpers.describe("ledger rewrite stage (ledger-rewrite-refused-reopen)", function()
	helpers.it("keeps the copied bytes when the reopen is refused, then extends them", function()
		with_stage(function(files, modes, refuse, bytes)
			helpers.assert_eq(files.write(0, "abc"), true)
			refuse["r+b"] = true
			helpers.assert_eq(files.write(3, "def"), false)
			helpers.assert_eq(bytes(), "abc", "a refused extension must not empty the stage")
			refuse["r+b"] = nil
			helpers.assert_eq(files.write(3, "def"), true)
			helpers.assert_eq(bytes(), "abcdef")
			helpers.assert_eq(modes, { "w+b", "r+b", "r+b" })
		end)
	end)

	helpers.it("starts again from nothing only at the first byte", function()
		with_stage(function(files, modes, refuse, bytes)
			helpers.assert_eq(files.write(0, "left by a stopped copy"), true)
			helpers.assert_eq(files.write(0, "abc"), true)
			helpers.assert_eq(bytes(), "abc")
			refuse["w+b"] = true
			helpers.assert_eq(files.write(0, "xyz"), false)
			helpers.assert_eq(bytes(), "abc")
			helpers.assert_eq(modes, { "w+b", "w+b", "w+b" })
		end)
	end)
end)

return true
