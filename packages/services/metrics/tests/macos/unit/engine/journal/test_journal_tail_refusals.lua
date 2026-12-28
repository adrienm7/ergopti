--- tests/unit/metrics/engine/journal/test_journal_tail_refusals.lua

--- ==============================================================================
--- MODULE: Journal Tail Read Refusals
--- DESCRIPTION:
--- A tail read that cannot prove what it read answers a failure, keeps the
--- cursor, closes its handle and says which step failed: an answer of "read to
--- the end" lets the day's rollover delete the journal.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.metrics.rotation_fixture")
local shell_quote = require("core.text.engine.utils_core").shell_quote

local ROW = fixture.line("k")

--- Reads a journal whose read handle has the given faults, and expects a refusal.
--- @param faults table Method faults of the read handle.
--- @param said string What the warning names.
--- @param options table|nil Fixture options.
local function assert_refused(faults, said, options)
	options = options or {}
	options.bytes = options.bytes or ROW
	local closes = 0
	faults.close = faults.close or function(handle) closes = closes + 1; return handle:close() end
	options.faults = { r = faults }
	fixture(options, function(rotation, world)
		local rows, offset, status = rotation.read_new_entries()
		helpers.assert_eq({ rows, offset, status }, { {}, options.offset or 0, rotation.READ_STATUS_FAILED })
		helpers.assert_eq(rotation.get_offset(), options.offset or 0)
		helpers.assert_true(fixture.said(world, said), table.concat(world.logs, " | "))
		if closes > 0 then helpers.assert_eq(closes, 1) end
		helpers.assert_eq(io.type(world.handles[#world.handles]), "closed file")
	end)
end

--- A seek that answers `...` for one whence.
local function seek_answering(refused, ...)
	local results = table.pack(...)
	return function(handle, whence, offset)
		if whence == refused then return table.unpack(results, 1, results.n) end
		return handle:seek(whence, offset)
	end
end

--- A read that serves `good` real lines, then answers `...` once.
local function read_after(good, ...)
	local results, calls = table.pack(...), 0
	return function(handle, format)
		calls = calls + 1
		if calls == good + 1 then return table.unpack(results, 1, results.n) end
		return handle:read(format)
	end
end

helpers.describe("journal tail read: refused positions", function()
	helpers.it("names a size it cannot ask", function()
		assert_refused({ seek = seek_answering("end", nil, "refused") }, "size query")
	end)

	helpers.it("names a journal shorter than its cursor", function()
		assert_refused({}, "offset validation", { offset = 4096 })
	end)

	helpers.it("names a cursor it cannot move", function()
		assert_refused({ seek = seek_answering("set", nil, "refused") }, "initial seek")
	end)

	helpers.it("names an end position it cannot ask", function()
		assert_refused({ seek = seek_answering("cur", nil, "refused") }, "final seek")
	end)

	helpers.it("refuses a position past the size of a capped batch", function()
		local bytes = ROW:rep(5001)
		assert_refused({ seek = seek_answering("cur", #bytes + 1) }, "snapshot validation", { bytes = bytes })
	end)

	helpers.it("names an end that is not the size it had", function()
		assert_refused({ seek = seek_answering("cur", 1) }, "EOF validation")
	end)
end)

helpers.describe("journal tail read: refused lines", function()
	helpers.it("refuses when a read throws", function()
		assert_refused({ read = function(handle, format)
			if handle:seek("cur") == 0 then
				handle:read(format)
				error("gone")
			end
			return handle:read(format)
		end }, "line read")
	end)

	helpers.it("does not take an error after the last row for the end", function()
		assert_refused({ read = read_after(1, nil, "I/O error") }, "line read")
	end)

	helpers.it("does not take an error number after the last row for the end", function()
		assert_refused({ read = read_after(1, nil, nil, 5) }, "line read")
	end)

	helpers.it("refuses a line that is not text", function()
		assert_refused({ read = read_after(0, 5) }, "line type validation")
	end)

	helpers.it("names a close refused after the rows were read", function()
		assert_refused({ close = function(handle) handle:close(); return nil, "refused" end }, "tail-read close")
	end)

	helpers.it("names a close refused when nothing was new", function()
		assert_refused({ close = function(handle) handle:close(); return nil, "refused" end },
			"EOF close", { offset = #ROW })
	end)
end)

helpers.describe("journal tail read: what it does not do", function()
	helpers.it("reads no line when the cursor is already at the size", function()
		fixture({ bytes = ROW, offset = #ROW, faults = { r = { read = function() return nil, "I/O error" end } } },
			function(rotation)
				local _, _, status = rotation.read_new_entries()
				helpers.assert_eq(status, rotation.READ_STATUS_EOF)
			end)
	end)

	helpers.it("reads on although the set-aside file is unreadable and nothing is sealed", function()
		fixture({ bytes = ROW }, function(rotation, world)
			local blocked = world.path .. ".sealed"
			assert(os.execute("/bin/mkdir " .. shell_quote(blocked)))
			local rows, _, status = rotation.read_new_entries()
			assert(os.execute("/bin/rmdir " .. shell_quote(blocked)))
			helpers.assert_eq({ #rows, status }, { 1, rotation.READ_STATUS_EOF })
		end)
	end)

	helpers.it("sets nothing aside for a line that decodes to nothing", function()
		fixture({ bytes = "null\n" .. ROW }, function(rotation, world)
			helpers.assert_eq(#rotation.read_new_entries(), 1)
			helpers.assert_nil(fixture.read_file(world.path .. ".sealed"))
		end)
	end)

	helpers.it("does not count rows it sets aside against the batch", function()
		local sealed = '{"type":"typing","timestamp":"' .. fixture.STAMP .. '","_sealed":1,"text":"enc1:x"}\n'
		fixture({ bytes = sealed:rep(5000) .. ROW }, function(rotation)
			local cipher = package.loaded["metrics.engine.privacy.text_cipher"]
			cipher.decrypt = function() return "" end
			package.loaded["metrics.engine.privacy.text_crypto"].is_encrypted = function() return true end
			local rows, _, status = rotation.read_new_entries()
			helpers.assert_eq({ #rows, status }, { 1, rotation.READ_STATUS_EOF })
		end)
	end)
end)

helpers.describe("journal tail read: fences", function()
	local function assert_fenced(rotation)
		local rows, _, status = rotation.read_new_entries()
		helpers.assert_eq({ #rows, status }, { 0, rotation.READ_STATUS_FAILED })
	end

	helpers.it("stays failed once a consumed journal vanished, even if a file returns", function()
		fixture({ bytes = ROW }, function(rotation, world)
			local _, offset = rotation.read_new_entries()
			rotation.set_offset(offset, "2026-03-04")
			os.remove(world.path)
			assert_fenced(rotation)
			helpers.assert_true(fixture.said(world,
				"Cannot open today.log; committed offset " .. offset), table.concat(world.logs, " | "))
			local file = assert(io.open(world.path, "wb"))
			assert(file:write(ROW .. ROW))
			assert(file:close())
			assert_fenced(rotation)
		end)
	end)

	helpers.it("reads nothing while a row is still waiting for the disk", function()
		fixture({ bytes = ROW, faults = { ["a+"] = { write = fixture.torn_write(0) } } }, function(rotation)
			helpers.assert_eq(rotation.append_log(fixture.row("a")), false)
			assert_fenced(rotation)
		end)
	end)

	helpers.it("reads nothing while a rollover is waiting", function()
		local owner = { rollover = function() return false end }
		fixture({ bytes = ROW, ledger = owner }, function(rotation)
			helpers.assert_eq(rotation.rollover("/virtual/data.sql", rotation.READ_STATUS_EOF,
				function() return true end), false)
			assert_fenced(rotation)
		end)
	end)

	helpers.it("reads nothing before it was started, and says who was called", function()
		fixture({ bytes = ROW, no_init = true }, function(rotation, world)
			assert_fenced(rotation)
			helpers.assert_true(fixture.said(world, "'read_new_entries' called before"), world.logs[1])
		end)
	end)
end)
