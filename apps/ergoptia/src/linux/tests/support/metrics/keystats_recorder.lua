--- tests/support/metrics/keystats_recorder.lua

--- ==============================================================================
--- MODULE: Keystats Recorder Fixture
--- DESCRIPTION:
--- Runs the real Linux collector against a fake writer, for the tests that read
--- the rows a script of focus, title and lock events leaves at the flush.
--- ==============================================================================

local M = {}

local helpers = require("tests.helpers")
local Fakes = helpers.load_module("tests.fakes")

local WRITER, KEYSTATS = "metrics.engine.journal.sqlite_writer", "metrics.engine.keystats"

--- Builds the collector's store: it opens, answers empty and collects the rows.
--- @param own table|nil Members of this store that replace the usual ones.
--- @return table The fake sqlite_writer, its atomic flush attached.
function M.writer(own)
	local members = own or {}
	for _, name in ipairs({ "open_db", "ensure_token_encoding", "ensure_awake_definition", "register_device",
		"upsert_open_walk", "is_available", "bump_rev" }) do
		members[name] = members[name] or function() return true end
	end
	members.read_open_walk = members.read_open_walk or function() return nil, true end
	local writer = setmetatable(members, { __index = Fakes.sqlite_writer() })
	require("tests.support.core.sqlite_flush_fake").attach(writer)
	return writer
end

--- Runs a script on a fresh collector, flushes it, then flushes it again.
--- @param script function Receives the keystats module.
--- @return table { app_switches, window_switches } The rows of the first flush.
function M.record(script)
	local fake_writer = M.writer()
	local previous_writer, previous_keystats = package.loaded[WRITER], package.loaded[KEYSTATS]
	package.loaded[WRITER], package.loaded[KEYSTATS] = fake_writer, nil
	local rows = { app_switches = {}, window_switches = {} }
	local ok, err = pcall(function()
		local keystats = require(KEYSTATS)
		keystats.init({ sqlite_path = "/tmp/ergopti_keystats_recorder_mock.sqlite" })
		require("tests.support.metrics.consent_fixture").enable(keystats)
		script(keystats)
		keystats.flush()
		for kind, list in pairs(rows) do
			for _, entry in ipairs(fake_writer[kind]) do list[#list + 1] = entry.row end
		end
		keystats.flush()
		for kind, list in pairs(rows) do
			helpers.assert_eq(#fake_writer[kind], #list, "a second flush must not replay the " .. kind)
		end
	end)
	package.loaded[WRITER], package.loaded[KEYSTATS] = previous_writer, previous_keystats
	if not ok then error(err, 0) end
	return rows
end

return M
