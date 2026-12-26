--- _shared/tests/lua/metrics/transfer/ledger_check_contract.lua

--- ==============================================================================
--- MODULE: Ledger Check Contract
--- DESCRIPTION:
--- A rewritten copy of the statistics ledger may replace the ledger only when a
--- read from its first byte finds everything the original holds. These cases
--- drive the check over in-memory files on both Lua drivers: a lost, changed or
--- added statement refuses the copy, a long ledger is checked in bounded steps,
--- and the bytes after the last statement are written and read back.
--- ==============================================================================

local M = {}

--- A statement ends at its semicolon.
local function statement_end(sql, at) return (sql:find(";", at, true)) end

--- The two files of one rewrite, held in memory.
local function files(source, stage)
	local disk = { source = source, stage = stage, writes = {}, reads = {} }
	disk.port = {
		read = function(offset, count)
			disk.reads[#disk.reads + 1] = { offset = offset, count = count }
			return disk.source:sub(offset + 1, offset + count)
		end,
		read_stage = function(offset, count) return disk.stage:sub(offset + 1, offset + count) end,
		write = function(at, text)
			disk.writes[#disk.writes + 1] = { at = at, text = text }
			if disk.refuse_write then return disk.refuse_write end
			disk.stage = disk.stage:sub(1, at) .. text .. disk.stage:sub(at + #text + 1)
			return true
		end,
	}
	return disk
end

--- Starts a check reading `block` bytes at once.
local function check_of(disk, block, same)
	local Check = require("metrics.engine.journal.ledger_check")
	return Check.new({ files = disk.port, statement_end = statement_end, block_bytes = block or 4096,
		same = same or function() return false end })
end

local function never() return false end

local REFUSED = "the new ledger does not hold what the old one does"

--- Runs one whole check, each size and port defaulting to the files' own.
local function outcome(disk, options)
	options = options or {}
	local check = check_of(disk, options.block, options.same)
	return check.finish(options.source_size or #disk.source, options.stage_size or #disk.stage,
		options.rest or "", options.late or never)
end

--- The statements: what is compared, and in how many steps.
local function statement_cases(helpers)
	helpers.describe("metrics.engine.journal.ledger_check: what may replace the ledger", function()
		helpers.it("accepts a stage holding the same statements, whatever the block read at once", function()
			local ledger = "INSERT a;INSERT bb;INSERT cccccccccccc;"
			for _, block in ipairs({ 1, 3, 9, 10, 4096 }) do
				local status, reason = outcome(files(ledger, ledger), { block = block })
				helpers.assert_eq(status, "done", "block " .. block)
				helpers.assert_eq(reason, nil, "block " .. block)
			end
		end)

		helpers.it("refuses a stage with a changed, lost, cut or added statement", function()
			local ledger = "A;B;C;"
			for name, stage in pairs({ changed = "A;X;C;", lost = "A;C;", cut = "A;B;C",
				added = "A;B;C;D;", empty = "" }) do
				local status, reason = outcome(files(ledger, stage))
				helpers.assert_eq(status, "failed", name)
				helpers.assert_eq(reason, REFUSED, name)
			end
			-- A ledger shorter than the size the stage was made from lost bytes itself.
			helpers.assert_eq((outcome(files("A;B;", "A;B;"), { source_size = 6 })), "failed")
		end)

		helpers.it("takes a converted statement only when the caller answers true for it", function()
			local seen = {}
			local function same(original, staged)
				seen[#seen + 1] = original .. ">" .. staged
				return true
			end
			helpers.assert_eq((outcome(files("A;name;C;", "A;hash;C;"), { same = same })), "done")
			helpers.assert_eq(seen, { "name;>hash;" })
			helpers.assert_eq((outcome(files("name;", "hash;"), { same = function() return 1 end })), "failed")
		end)

		helpers.it("checks a long ledger in steps and goes on where it stood", function()
			local compared = {}
			local disk = files("a;b;c;", "x;y;z;")
			local check = check_of(disk, 2, function(original)
				compared[#compared + 1] = original
				return true
			end)
			local function step() return check.finish(6, 6, "", function() return true end) end
			helpers.assert_eq({ step(), step(), (step()) }, { "more", "more", "done" })
			helpers.assert_eq(compared, { "a;", "b;", "c;" })
		end)

		helpers.it("goes on over the statements the ledger gained meanwhile", function()
			local disk = files("a;b;NEW;", "a;b;")
			local check = check_of(disk)
			helpers.assert_eq((check.finish(4, 4, "", never)), "done")
			disk.stage = "a;b;NEW;"
			helpers.assert_eq((check.finish(8, 8, "", never)), "done")
		end)

		helpers.it("reads no byte of the ledger beyond the size the stage was made from", function()
			local disk = files("a;b;later;", "a;b;")
			helpers.assert_eq((check_of(disk, 3).finish(4, 4, "", never)), "done")
			for _, read in ipairs(disk.reads) do
				helpers.assert_true(read.count > 0 and read.offset + read.count <= 4,
					read.offset .. "+" .. read.count)
			end
		end)

		helpers.it("fails rather than waits when a file cannot be read", function()
			for name, answer in pairs({ missing = function() return nil end,
				wrong = function() return false end, over = function() return "" end }) do
				local disk = files("a;", "a;")
				disk.port.read = answer
				helpers.assert_eq((outcome(disk)), "failed", name)
			end
		end)

	end)
end

--- What the caller's comparison is given, and ports that answer as Lua's io does.
local function port_cases(helpers)
	helpers.describe("metrics.engine.journal.ledger_check: what it hands on", function()
		helpers.it("never asks the caller to compare a statement one file lacks", function()
			for name, pair in pairs({ source = { "a;", "a;b;" }, stage = { "a;b;", "a;" } }) do
				local asked = 0
				local status = outcome(files(pair[1], pair[2]),
					{ source_size = 4, same = function() asked = asked + 1; return true end })
				helpers.assert_eq({ status, asked }, { "failed", 0 }, name .. " is short")
			end
		end)

		helpers.it("reads nothing back when there are no trailing bytes", function()
			local disk = files("a;", "a;")
			local read_stage = disk.port.read_stage
			disk.port.read_stage = function(offset, count)
				local bytes = read_stage(offset, count)
				if bytes == "" then return nil end
				return bytes
			end
			helpers.assert_eq((outcome(disk)), "done")
		end)
	end)
end

--- The bytes after the last statement: written here, then read back.
local function trailer_cases(helpers)
	helpers.describe("metrics.engine.journal.ledger_check: the bytes after the last statement", function()
		helpers.it("ends the stage with the ledger's trailing bytes, written once", function()
			local disk = files("a;b;-- tail", "a;b;")
			local check = check_of(disk)
			local function finish() return check.finish(4, 4, "-- tail", function() return true end) end
			helpers.assert_eq({ finish(), (finish()) }, { "more", "done" })
			helpers.assert_eq(disk.stage, "a;b;-- tail")
			helpers.assert_eq(#disk.writes, 1)
		end)

		helpers.it("writes the trailing bytes again when they or their place changed", function()
			local disk = files("a;b;", "a;")
			local check = check_of(disk)
			check.finish(2, 2, "t1", never)
			check.finish(2, 2, "t2", never)
			disk.stage = "a;b;"
			check.finish(4, 4, "t2", never)
			helpers.assert_eq(disk.writes,
				{ { at = 2, text = "t1" }, { at = 2, text = "t2" }, { at = 4, text = "t2" } })
		end)

		helpers.it("writes nothing for a ledger that ends on its last statement", function()
			local disk = files("a;", "a;")
			helpers.assert_eq((outcome(disk)), "done")
			helpers.assert_eq(#disk.writes, 0)
		end)

		helpers.it("says the stage could not be written, and tries again next time", function()
			local disk = files("a;t", "a;")
			local check = check_of(disk)
			for _, refusal in ipairs({ 1, "no space" }) do
				disk.refuse_write = refusal
				local status, reason = check.finish(2, 2, "t", never)
				helpers.assert_eq(status, "failed")
				helpers.assert_eq(reason, "the stage could not be written")
			end
			disk.refuse_write = nil
			helpers.assert_eq((check.finish(2, 2, "t", never)), "done")
			helpers.assert_eq(#disk.writes, 3)
		end)

		helpers.it("refuses a stage whose trailing bytes the disk did not keep", function()
			local disk = files("a;tail", "a;")
			disk.port.write = function() return true end
			local status, reason = outcome(disk, { source_size = 2, stage_size = 2, rest = "tail" })
			helpers.assert_eq(status, "failed")
			helpers.assert_eq(reason, REFUSED)
		end)
	end)
end

--- Registers the contract cases.
--- @param helpers table The driver's test helpers.
function M.register(helpers)
	statement_cases(helpers)
	port_cases(helpers)
	trailer_cases(helpers)
end

return M
