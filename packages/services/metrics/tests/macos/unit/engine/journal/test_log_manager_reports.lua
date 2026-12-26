--- tests/unit/metrics/engine/journal/test_log_manager_reports.lua

--- ==============================================================================
--- MODULE: Start, Stop And Ingest Report Tests
--- DESCRIPTION:
--- The lines a user's log carries when starting, stopping or ingesting goes
--- wrong: they are the only evidence a maintainer receives.
---
--- FEATURES & RATIONALE:
--- 1. Each refusal names its own step, so two causes never read the same.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.log_manager_recovery_world")

local logged = World.logged
local HOST = "HOST-UUID-1234"
local DOUBT = "/virtual/metrics/by_device/doubt/device.json"

local function fs_with(dir)
	return { fs = { attributes = function() return { mode = "file", size = 1 } end, dir = dir } }
end





-- ====================================
-- ====================================
-- ======= 1/ Identity Refusals =======
-- ====================================
-- ====================================

helpers.describe("the reason a start refuses a device identity", function()
	local function adopted(world, content)
		world.create = function(path)
			if not path:match("/device%.json$") then return true, "created" end
			world.files[path] = content
			return false, "exists"
		end
	end
	for _, case in ipairs({
		{ "Cannot enumerate existing device identities",
			function(world) world.hs = fs_with(function() error("denied") end) end },
		{ "Existing device identity scan failed",
			function(world) world.hs = fs_with(function() return function() error("io") end end) end },
		{ "An existing device identity could not be owned", function(world)
			world.devices, world.files[DOUBT] = { "doubt" }, false
		end },
		{ "Device identity publication did not commit", function(world)
			world.create = function() error("disk") end
		end },
		{ "Device identity publication did not commit", function(world)
			world.create = function() return false, "error" end
		end },
		{ "Concurrent device identity could not be owned", function(world) adopted(world, false) end },
		{ "Concurrent device identity was inconsistent",
			function(world) adopted(world, '{"device_id":"other","host_signature":"' .. HOST .. '"}') end },
		{ "Cannot encode device identity", function(world)
			local json = require("hs.json")
			world.hs = { json = { decode = json.decode, encode = function() error("bad") end } }
		end },
	}) do
		helpers.it("is logged: " .. case[1], function()
			World.with(case[2], function(_, world)
				helpers.assert_eq(world.initialised, false)
				helpers.assert_true(logged(world, "error " .. case[1]) ~= nil, case[1])
			end)
		end)
	end

	helpers.it("disables the log manager out loud", function()
		World.with(function(world) world.devices, world.files[DOUBT] = { "doubt" }, "{" end, function(_, world)
			helpers.assert_true(logged(world, "error M.init(): device identity could not be resolved") ~= nil)
		end)
	end)

	helpers.it("says when it adopts an identity published at the same time", function()
		World.with(function(world)
			world.create = function(path, body)
				if not path:match("/device%.json$") then return true, "created" end
				world.files[path] = body
				return false, "exists"
			end
		end, function(_, world)
			helpers.assert_true(logged(world, "info Adopted the concurrently published device identity.") ~= nil)
		end)
	end)

	helpers.it("draws every byte of each new identity and keeps the version 4 shape", function()
		local identities = {}
		for run = 1, 24 do
			World.with(function(world) world.clock = 1000000 * run end, function(manager)
				local id = manager.kept_cache_copies()[1]:match("^/virtual/cache/([^/]+)/")
				helpers.assert_true(#id == 36 and id:match("^%x+%-%x+%-4%x+%-[89ab]%x+%-%x+$") ~= nil, id)
				identities[run] = id:gsub("%-", "")
			end)
		end
		for first = 1, 31, 2 do
			for second = first + 2, 31, 2 do
				local differs = false
				for _, id in ipairs(identities) do
					differs = differs or id:sub(first, first + 1) ~= id:sub(second, second + 1)
				end
				helpers.assert_true(differs, "bytes " .. first .. " and " .. second .. " are always equal")
			end
		end
	end)
end)





-- ========================
-- ========================
-- ======= 2/ Start =======
-- ========================
-- ========================

--- Makes an earlier version's cache the only one present.
local function legacy_cache(world, refused)
	world.renames = {}
	world.attributes = function(path)
		if path:find("/legacy/", 1, true) then return { mode = "file", size = 1 } end
		if path:find("db.sqlite", 1, true) then return world.fresh_cache == false and {} or nil end
		return { mode = "file", size = 1 }
	end
	local getenv, rename = os.getenv, os.rename
	os.getenv = function(name) if name == "TMPDIR" then return "/legacy/" end return getenv(name) end
	os.rename = function(from, to)
		world.renames[#world.renames + 1] = from:match("[^/]+$") .. ">" .. to:match("^/virtual/cache")
		if refused and from:match(refused) then return nil, "cross-device" end
		return true
	end
	world.restore = function() os.getenv, os.rename = getenv, rename end
end

helpers.describe("the cache an earlier version left in TMPDIR", function()
	for _, case in ipairs({
		{ "moves with its journal first", nil, 2, "info Moved the metrics cache out of TMPDIR" },
		{ "stays when the database cannot move", "db%.sqlite$", 2, "warn The TMPDIR metrics cache could not be moved" },
		{ "stays when its journal cannot move", "journal$", 1, "warn The TMPDIR metrics cache could not be moved" },
	}) do
		helpers.it(case[1], function()
			local restore
			local ok, failure = pcall(World.with, function(world)
				legacy_cache(world, case[2])
				restore = world.restore
			end, function(_, world)
				helpers.assert_eq({ #world.renames, world.renames[1] }, { case[3], "db.sqlite-journal>/virtual/cache" })
				helpers.assert_true(logged(world, case[4]) ~= nil, case[4])
			end)
			if restore then restore() end
			helpers.assert_true(ok, tostring(failure))
		end)
	end
end)

helpers.describe("start reports", function()
	helpers.it("names an invalid core state and a duplicate start", function()
		World.with(nil, function(manager, world, state)
			helpers.assert_eq(manager.init(state), true)
			helpers.assert_true(logged(world, "warn M.init() called twice") ~= nil)
		end)
		World.with(function(_, state) state.CACHE_DIR = nil end, function(_, world)
			helpers.assert_eq(world.initialised, false)
			helpers.assert_true(logged(world, "error M.init(): invalid core_state") ~= nil)
		end)
	end)

	helpers.it("says when a saved Studio read cannot be removed", function()
		World.with(function(world)
			world.attributes = function(path) if not path:find("db.sqlite", 1, true) then return { size = 1 } end end
			package.loaded["metrics.engine.studio_snapshot"].retire = function() return false end
		end, function(_, world)
			helpers.assert_true(logged(world, "Studio read of the previous SQLite cache could not be removed.") ~= nil)
		end)
	end)

	for _, case in ipairs({
		{ "the cache is open", "pending canonical ledger recovery was refused", false },
		{ "the cache cannot open", "pending canonical ledger recovery requires the SQLite cache", true },
	}) do
		helpers.it("refuses when the ledger tail cannot be recovered and " .. case[1], function()
			World.with(function(world)
				package.loaded["core.fs.adapters.ledger_append"].recover = function() return false end
				if case[3] then package.loaded["metrics.engine.journal.sqlite_writer"].open_db = function() end end
			end, function(_, world)
				helpers.assert_eq(world.initialised, false)
				helpers.assert_true(logged(world, case[2]) ~= nil, case[2])
			end)
		end)
	end

	helpers.it("says the journal alone is written without a cache, and when it cannot reopen", function()
		World.with(function()
			package.loaded["metrics.engine.journal.sqlite_writer"].open_db = function() end
			package.loaded["metrics.engine.journal.sqlite_writer"].get_db = function() end
		end, function(manager, world)
			helpers.assert_true(logged(world, "error Cannot open db.sqlite") ~= nil)
			manager.ensure_ingest_running()
			helpers.assert_true(logged(world, "error Cannot re-open the SQLite cache after a stop/start cycle") ~= nil)
		end)
	end)

	helpers.it("restores the journal cursor and typing context the cache stored", function()
		for _, case in ipairs({ { "2026-03-04", "2026-03-04" }, { "" } }) do
			World.with(function(world)
				world.rows.today_log_offset = { { value = "41" } }
				world.rows.today_log_date = { { value = case[1] } }
				world.rows.ngram_ctx_json = { { value = '{"word":"w"}' } }
			end, function(_, world)
				helpers.assert_eq({ world.rotation_init.today_log_offset, world.rotation_init.today_log_date,
					world.ctx }, { 41, case[2], { word = "w" } })
			end)
		end
	end)
end)
