--- tests/unit/metrics/engine/storage/ledger/test_native_ports.lua

--- ==============================================================================
--- MODULE: Ledger File Ports Tests (Linux)
--- DESCRIPTION:
--- Runs the exporter's file ports on a real folder: an absent file is told from
--- an unreadable one, a folder is never read as a file, and a slice, a size, a
--- listing and a rename answer what is on the disk.
--- ==============================================================================

local helpers = require("tests.helpers")
local Ledger = require("metrics.engine.ledger")
local Real = require("tests.support.metrics.engine.storage.real_store")

--- A folder holding one file, and the ports over it.
local function folder(body)
	local dir = Real.temp_dir()
	local handle = assert(io.open(dir .. "/file", "wb"))
	handle:write("0123456789")
	handle:close()
	local ok, failure = pcall(body, Ledger.native_ports(), dir, dir .. "/file")
	Real.remove(dir)
	if not ok then error(failure, 0) end
end

--- Runs the body with one replacement of io.open.
local function opening(replacement, body)
	local open = io.open
	io.open = replacement
	local results = { pcall(body) }
	io.open = open
	assert(results[1], results[2])
	return unpack(results, 2)
end

helpers.describe("ledger file ports: reading", function()
	helpers.it("answers the bytes of a file, and why there are none otherwise", function()
		folder(function(ports, dir, file)
			helpers.assert_eq({ ports.read_with_status(file) }, { "0123456789", "ok" })
			helpers.assert_eq({ ports.read(file) }, { "0123456789", "ok" })
			helpers.assert_eq({ ports.read_with_status(dir .. "/none") }, { nil, "absent" })
			helpers.assert_eq({ ports.read_with_status(file .. "/below") }, { nil, "error" })
			opening(function() error("only a regular file is ever opened: a pipe would hang the daemon") end, function()
				helpers.assert_eq({ ports.read_with_status(dir) }, { nil, "error" })
			end)
			opening(function() return nil, "denied" end, function()
				helpers.assert_eq({ ports.read_with_status(file) }, { nil, "error" })
			end)
			local closed = 0
			opening(function()
				return { read = function() return nil end, close = function() closed = closed + 1 end }
			end, function()
				helpers.assert_eq({ ports.read_with_status(file) }, { nil, "error" })
			end)
			helpers.assert_eq(closed, 1)
		end)
	end)

	helpers.it("answers a slice from where it was asked", function()
		folder(function(ports, dir, file)
			helpers.assert_eq(ports.read_range(file, 0, 4), "0123")
			helpers.assert_eq(ports.read_range(file, 8, 4), "89")
			helpers.assert_eq(ports.read_range(file, 4, 0), "")
			helpers.assert_eq(ports.read_range(file, 10, 0), "", "nothing asked at the end of the file")
			helpers.assert_eq(ports.read_range(file, 3, 1), "3")
			helpers.assert_eq(ports.read_range(file, 20, 4), nil)
			helpers.assert_eq(ports.read_range(file, -1, 4), nil)
			helpers.assert_eq(ports.read_range(dir .. "/none", 0, 4), nil)
			local closed = 0
			opening(function()
				return { seek = function() return 0 end, read = function() return "xx" end,
					close = function() closed = closed + 1 end }
			end, function()
				helpers.assert_eq(ports.read_range(file, 2, 2), nil, "a seek that went elsewhere reads nothing")
			end)
			helpers.assert_eq(closed, 1)
		end)
	end)
end)

helpers.describe("ledger file ports: the folder", function()
	helpers.it("sizes files only", function()
		folder(function(ports, dir, file)
			helpers.assert_eq(ports.size(file), 10)
			helpers.assert_eq(ports.size(dir), nil)
			helpers.assert_eq(ports.size(dir .. "/none"), nil)
		end)
	end)

	helpers.it("makes folders with their parents, whatever their name", function()
		folder(function(ports, dir, file)
			local path = dir .. "/a b/c'd"
			helpers.assert_eq(ports.mkdir(path), true)
			helpers.assert_eq(ports.mkdir(path), true)
			helpers.assert_eq({ ports.list(path) }, { {} })
			helpers.assert_eq(ports.mkdir(file .. "/sub"), false)
		end)
	end)

	helpers.it("lists a folder, an absent one as empty, and says why a file is none", function()
		folder(function(ports, dir, file)
			local entries = ports.list(dir)
			helpers.assert_eq(#entries, 1)
			helpers.assert_eq({ entries[1].name, entries[1].kind }, { "file", "file" })
			helpers.assert_eq({ ports.list(dir .. "/none") }, { {} })
			local listed, message = ports.list(file)
			helpers.assert_eq(listed, nil)
			helpers.assert_true(type(message) == "string" and message ~= "", tostring(message))
		end)
	end)

	helpers.it("renames, and answers no when nothing moved", function()
		folder(function(ports, dir, file)
			helpers.assert_eq(ports.rename(file, dir .. "/moved"), true)
			helpers.assert_eq(ports.size(dir .. "/moved"), 10)
			helpers.assert_eq(ports.rename(file, dir .. "/moved"), false)
			helpers.assert_eq(ports.rename(nil, nil), false)
		end)
	end)

	helpers.it("answers an error, not absence, for a path that cannot be asked about", function()
		folder(function(ports)
			helpers.assert_eq({ ports.read_with_status({}) }, { nil, "error" })
			helpers.assert_eq(ports.size({}), nil)
		end)
	end)
end)
