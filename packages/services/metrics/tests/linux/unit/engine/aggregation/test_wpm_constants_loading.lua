--- tests/unit/metrics/engine/aggregation/test_wpm_constants_loading.lua

--- ==============================================================================
--- MODULE: Reading The Readout Canon
--- DESCRIPTION:
--- The floating readout and the panel readout draw from one checked table, read
--- once. A file that cannot be used turns them off with a reason in the log, and
--- is read again the next time they ask.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.module_world")

local MODULE = "metrics.engine.wpm.constants"

--- Runs a body over a file system whose reads are counted and can be spoiled.
local function with_canon(body)
	local FileSystem = require("core.fs.adapters.file_system")
	local read = FileSystem.read
	local state = { reads = 0, spoiled = false }
	FileSystem.read = function(path, ...)
		state.reads = state.reads + 1
		if state.spoiled then return nil, "spoiled" end
		return read(path, ...)
	end
	local ok, failure = pcall(World.with, {}, { MODULE }, function(lines)
		body(require(MODULE), state, lines)
	end)
	FileSystem.read = read
	assert(ok, failure)
end

helpers.describe("WPM readout canon: loading", function()
	helpers.it("wpm-canon: read once, told once, and read again after a reset", function()
		with_canon(function(Constants, state, lines)
			Constants._reset()
			local canon = Constants.load()
			helpers.assert_not_nil(canon)
			local reads = state.reads
			helpers.assert_true(Constants.load() == canon)
			helpers.assert_eq(state.reads, reads)
			helpers.assert_contains(World.said(lines, "info"), "canon loaded")
			World.assert_tag(lines, MODULE)
			Constants._reset()
			helpers.assert_not_nil(Constants.load())
			helpers.assert_true(state.reads > reads)
		end)
	end)

	helpers.it("wpm-canon: an unusable file is an error, not a cached absence", function()
		with_canon(function(Constants, state, lines)
			state.spoiled = true
			helpers.assert_nil(Constants.load())
			helpers.assert_contains(World.said(lines, "error"), "cannot open")
			helpers.assert_eq(World.said(lines, "info"), "")
			state.spoiled = false
			helpers.assert_not_nil(Constants.load())
		end)
	end)

	helpers.it("wpm-canon: a reset also forgets the dictionary's ledger", function()
		with_canon(function(Constants, state)
			Constants._reset()
			local first = Constants.ledger()
			helpers.assert_not_nil(first)
			local reads = state.reads
			helpers.assert_true(Constants.ledger() == first)
			Constants._reset()
			helpers.assert_not_nil(Constants.ledger())
			helpers.assert_true(state.reads > reads, "the ledger is read again")
		end)
	end)
end)
