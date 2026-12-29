--- tests/unit/core/fs/adapters/ledger/test_rewrite_files_read_error.lua

--- ==============================================================================
--- MODULE: Regression - a failing read is not the end of a ledger
--- DESCRIPTION:
--- A file opens and its bytes then cannot be read: a disk error, or a synced
--- folder whose file is not on this Mac while it is offline. The read answered
--- an empty text, as at the end, and a ledger's purges were taken for absent.
--- ==============================================================================

local helpers = require("tests.helpers")

local FILES = "core.fs.adapters.ledger_rewrite_files"
--- Reading asks nothing of the modules that publish a stage.
local PUBLISHING = { "core.fs.adapters.ledger_append", "core.process.adapters.shell_runner" }

helpers.describe("a ledger that opens but cannot be read", function()
	helpers.it("answers nothing, and an empty text only at its end", function()
		helpers.with_fresh_modules({ FILES, PUBLISHING[1], PUBLISHING[2] }, function()
			for _, name in ipairs(PUBLISHING) do package.loaded[name] = {} end
			local Files = require(FILES)
			local path = os.tmpname()
			local function idle() return true end
			helpers.assert_eq(Files.new(path, idle).read(0, 8), "", "an empty file ends at once")
			os.remove(path)
			-- A folder opens for reading and refuses each read, like such a file
			assert(os.execute("mkdir '" .. path .. "'"))
			local answer = Files.new(path, idle).read(0, 8)
			os.remove(path)
			helpers.assert_nil(answer)
		end)
	end)
end)
