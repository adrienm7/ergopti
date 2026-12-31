--- tests/meta/harness/test_fifo_writer.lua

--- ==============================================================================
--- MODULE: The FIFO Writer Knows Whether It Was Needed
--- DESCRIPTION:
--- A dozen tests judge that a reader refuses a FIFO by what this writer reports.
--- One that said « never opened » after freeing a stuck reader would pass them all.
--- ==============================================================================

local helpers = require("tests.helpers")
local uv = require("luv")
local FifoWriter = require("tests.support.core.fs.fifo_writer")

--- Runs `body` with a FIFO and the file its writer sends.
local function with_fifo(body)
	local dir = assert(uv.fs_mkdtemp(uv.os_tmpdir() .. "/ergopti-fifo-writer-XXXXXX"))
	local path, source, patience = dir .. "/fifo", dir .. "/source", FifoWriter.PATIENCE_S
	local handle = assert(io.open(source, "wb"))
	assert(handle:write("sent") and handle:close())
	local made = os.execute(helpers.program("mkfifo") .. " '" .. path .. "'")
	assert(made == true or made == 0)
	local ok, failure = xpcall(function() body(path, source) end, debug.traceback)
	FifoWriter.PATIENCE_S = patience
	os.remove(path); os.remove(source); os.remove(dir)
	if not ok then error(failure, 0) end
end

helpers.describe("the writer that frees a reader stuck on a FIFO (fifo-writer)", function()
	helpers.it("frees a reader that opened the FIFO, and says so", function()
		with_fifo(function(path, source)
			FifoWriter.PATIENCE_S = 0.05
			local writer = FifoWriter.start(path, source)
			local reader = assert(io.open(path, "rb"))
			local text = reader:read("*a")
			reader:close()
			helpers.assert_eq(writer.stop(), true, "the reader was stuck until the writer came")
			helpers.assert_eq(text, "sent")
		end)
	end)

	helpers.it("ends at once when nobody opened the FIFO", function()
		with_fifo(function(path, source)
			FifoWriter.PATIENCE_S = 3600
			helpers.assert_eq(FifoWriter.start(path, source).stop(), false)
		end)
	end)
end)
