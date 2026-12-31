--- tests/unit/metrics/engine/collector/test_purge_settlement.lua

--- ==============================================================================
--- MODULE: Purge and Write Settlement (Linux)
--- DESCRIPTION:
--- What a purge asked here or on another computer leaves behind, what it answers
--- when its write cannot start, and in which order requests made from an answer
--- or from inside a write are served.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.keystats_world")
local Home = require("tests.support.metrics.home_fixture")
local with = require("tests.support.metrics.replaced")

local APP = "editor"
local WRITER, SWEEP = "metrics.engine.journal.sqlite_writer", "metrics.engine.left_files"
local CONTEXT = { app_id = APP, native_identity = 7, title = "notes" }

--- Asks for a purge and waits for its answer.
local function purge(w)
	local answer
	assert(w.kl.request_metrics_maintenance("purge", function(success) answer = success end))
	World.await(w, function() return answer ~= nil end)
	return answer
end

--- Starts the collector again, and returns what the ledger calls when a purge
--- asked on another computer arrives, with the record of open sessions it wrote.
local function purged_elsewhere(w, accepts)
	local arrived
	local written = {}
	with("metrics.engine.journal.device_ledger", "reset", function(_, on_purge) arrived = on_purge end,
		function() w.kl.init(Home.options()) end)
	require("tests.support.metrics.consent_fixture").enable(w.kl)
	require(WRITER).upsert_open_walk = function(device, text)
		written[#written + 1] = { device, text }
		return accepts
	end
	return arrived, written
end

helpers.describe("a purge asked on another computer", function()
	World.it("clears the record of open sessions once, and counts as one purge", function(w)
		w.type(APP, "a")
		w.kl.flush()
		local arrived, written = purged_elsewhere(w, true)
		local generation, records = w.kl.purge_generation(), #w.upserts("open_walk")
		helpers.assert_eq(arrived(), true)
		helpers.assert_eq(written, { { w.device, "[]" } })
		helpers.assert_eq(w.kl.purge_generation(), generation + 1)
		w.kl.flush()
		helpers.assert_eq(#w.upserts("open_walk"), records, "the cleared record is not written again")
	end)

	World.it("is tried again when the store refuses to forget the open sessions", function(w)
		local arrived = purged_elsewhere(w, false)
		local generation = w.kl.purge_generation()
		helpers.assert_eq(arrived(), false)
		helpers.assert_eq(w.kl.purge_generation(), generation)
	end)

	World.it("is tried again while a file of the deleted text stays", function(w)
		local arrived = purged_elsewhere(w, true)
		with(SWEEP, "sweep", function() return false end, function() helpers.assert_eq(arrived(), false) end)
	end)

	World.it("drops the repeated word that waited for the next write", function(w)
		local arrived = purged_elsewhere(w, true)
		local function repeat_word()
			for _ = 1, 5 do w.kl.record_roi_text("zorglub ", CONTEXT, function() return false end) end
		end
		repeat_word()
		helpers.assert_eq(arrived(), true)
		w.kl.flush()
		helpers.assert_eq(#w.raw("roi"), 0)
		repeat_word()
		w.kl.flush()
		helpers.assert_eq(#w.raw("roi"), 1, "a word repeated since is suggested")
	end)
end)

helpers.describe("a purge asked here", function()
	World.it("is refused when its write cannot start, whatever the last write did", function(w)
		w.type(APP, "a")
		helpers.assert_eq(w.kl.flush(), true)
		with("metrics.engine.privacy.text_cipher", "is_waiting", function() return true end,
			function() helpers.assert_eq(purge(w), false) end)
		w.type(APP, "b")
		w.kl.flush()
		helpers.assert_eq(#w.raw("system"), 0, "and is not written later")
	end)

	World.it("makes the dashboard read the store again, also after a read made as it was written", function(w)
		local function read() return assert(w.kl.get_dashboard_payload({ include_prefetch = false })) end
		w.on_start = function()
			w.on_start = nil
			w.kl.when_flush_settled(read)
		end
		helpers.assert_eq(purge(w), true)
		helpers.assert_eq(w.reads.manifest, 1, "the page read between the write and the clean-up")
		read()
		helpers.assert_eq(w.reads.manifest, 2)
	end)

	World.it("serves what its answer asks for on the next turn, not inside the answer", function(w)
		local getenv, exported = os.getenv, 0
		with(os, "getenv", function(name)
			if name == "XDG_DOWNLOAD_DIR" then return Home.path() end
			return getenv(name)
		end, function()
			w.mode = "refuse"
			assert(w.kl.request_metrics_maintenance("purge", function(success)
				helpers.assert_eq(success, false)
				assert(w.kl.request_metrics_maintenance("export", function() exported = exported + 1 end))
			end))
			helpers.assert_eq({ exported, #w.statements }, { 0, 0 })
			w.kl.pump_flush()
			helpers.assert_eq({ exported, #w.statements }, { 1, 1 })
		end)
	end)
end)

helpers.describe("a window change reported while a write is prepared", function()
	World.it("neither stops the write nor loses the open row", function(w)
		w.type(APP, "a")
		w.kl.record_media_press(APP, 164, "1")
		require(WRITER).media_available = function()
			w.kl.end_typing_burst()
			return true
		end
		helpers.assert_eq(w.kl.flush_periodic(), true)
		w.kl.flush()
		helpers.assert_eq(w.texts(), { "a" })
	end)
end)
