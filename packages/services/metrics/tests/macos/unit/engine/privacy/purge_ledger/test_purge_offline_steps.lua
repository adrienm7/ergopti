--- tests/unit/metrics/engine/privacy/purge_ledger/test_purge_offline_steps.lua

--- ==============================================================================
--- MODULE: The Recorded Purges Of Every Device, With The Metrics Off
--- DESCRIPTION:
--- Which files are read for purges, what is handed to the rewrite, and when the
--- pass is recorded as done: recorded too early, a purge is never applied; never
--- recorded, every start reads every ledger again.
--- ==============================================================================

local helpers = require("tests.helpers")

local OFFLINE = "metrics.engine.journal.purge_offline"
local STUBS = { "core.logger.engine.logger", "core.events.timer_scheduler", "core.fs.engine.dir",
	"core.fs.adapters.file_system", "core.fs.adapters.ledger_scrub", "core.fs.adapters.file_head",
	"core.fs.adapters.ledger_append", "core.fs.adapters.ledger_rewrite_files", "metrics.adapters.private_copies",
	"metrics.engine.journal.purge_copy", "metrics.engine.journal.purge_ledger", "metrics.engine.journal.purge_rewrite",
	"metrics.engine.journal.ledger_version", "metrics.engine.journal.purge_sources" }

local MINE, THEIRS = "/m/by_device/mine/", "/m/by_device/theirs/"
local PATHS = { data_sql_path = MINE .. "data.sql", today_log_path = MINE .. "today.log", sqlite_path = "/cache/mine/db" }
local COVERED = "/cache/metrics_purge_covered"
local OLD_PURGE, NEW_PURGE = { utc = "2026-12-01 10:00:00" }, { utc = "2026-12-02 10:00:00" }
local TOMBSTONE = '{"action":"metrics_purge","timestamp":"2026-12-03 10:00:00.000","utc":"2026-12-03 09:00:00.000"}'

--- More slices than any case needs.
local MOST_SLICES = 60

--- The files, timers and log of one case.
local function new_world()
	return { files = { [MINE .. "data.sql"] = "a", [MINE .. "today.log"] = "{}\n", [THEIRS .. "data.sql"] = "b" },
		names = { ".", "..", "theirs", "mine" }, ledgers = { [THEIRS .. "data.sql"] = { { "more" }, { "done", { OLD_PURGE } } } },
		unread = {}, timers = {}, errors = {}, read = {}, followed = 0, asked = 0, removed = {}, edits = 0 }
end

local function install_files(world, set)
	set("core.fs.engine.dir", { try_entries_quiet = function(root)
		world.root = root
		return world.names
	end })
	set("core.fs.adapters.file_system", {
		read_with_status = function(path)
			if world.unread[path] then return nil, "error" end
			if world.vanished == path then return nil, "absent" end
			return world.files[path], world.files[path] and "ok" or "absent"
		end,
		write = function(path, text)
			if world.refuse_record then return false end
			world.files[path] = text
			return true
		end,
	})
	set("core.fs.adapters.ledger_scrub", {
		signature = function(path) return world.files[path] and "size " .. #world.files[path] end,
		with_database = function(path, change)
			world.database = path
			if world.closed then return false end
			change("cache")
			return true
		end,
	})
	set("core.fs.adapters.file_head", { read = function(path) return "head of " .. path end })
	set("core.fs.adapters.ledger_append", { recover = function(...)
		world.recovered = { ... }
		return not world.refuse_recover
	end })
	set("core.fs.adapters.ledger_rewrite_files", { new = function(path) return { path = path } end })
	set("metrics.adapters.private_copies", { remove_interrupted_write = function(path)
		world.removed[#world.removed + 1] = path
		return path ~= world.refuse_removal
	end })
end

local function install_purge(world, set)
	set("metrics.engine.journal.purge_copy", { stop = function() world.stopped = (world.stopped or 0) + 1 end,
		follow = function(paths_of) world.followed, world.paths_of = world.followed + 1, paths_of end,
		set_closed_cache = function(paths) world.closed_cache = paths end })
	set("metrics.engine.journal.purge_ledger", {
		covers = function(_, purges) world.compared = purges return world.is_covered == true end,
		cancel = function() world.canceled = (world.canceled or 0) + 1 end,
		rewrite = function(owner, purges) world.owner, world.purges = owner, purges end,
	})
	set("metrics.engine.journal.purge_sources", { rewritten_files = function() return { "/one", "/two" } end })
	set("metrics.engine.journal.ledger_version", { HEAD_BYTES = 8, refusal = function(head)
		world.head = head
		return world.newer
	end })
	set("metrics.engine.journal.purge_rewrite", { tombstones = function(options)
		local path, clock = options.files.path, options.now_ms
		world.read[#world.read + 1], world.clock, world.budget_ms = path, clock, options.budget_ms
		local answers = world.ledgers[path] or { { "done", {} } }
		-- The last answer stands: a ledger that failed keeps failing
		return { step = function()
			return table.unpack(#answers > 1 and table.remove(answers, 1) or answers[1])
		end }
	end })
end

--- @param body function fn(offline, world)
local function with_offline(body)
	helpers.with_fresh_modules({ OFFLINE, table.unpack(STUBS) }, function()
		local world = new_world()
		local function set(name, module) package.loaded[name] = module end
		local logger = helpers.make_logger_stub()
		logger.error = function(source, template, ...)
			world.errors[#world.errors + 1] = source .. ": " .. string.format(template, ...)
		end
		logger.debug = function(_, template) world.debugged = template end
		set("core.logger.engine.logger", logger)
		set("core.events.timer_scheduler", { now_ns = function() return 3e9 end,
			after = function(delay, fire)
				world.timers[#world.timers + 1] = { delay = delay, fire = fire }
				return world.timers[#world.timers], not world.refuse_timer
			end,
			cancel = function(handle) handle.canceled = true return true end })
		install_files(world, set)
		install_purge(world, set)
		local offline = require(OFFLINE)
		--- Runs one start to its end.
		function world.start()
			local from = #world.timers + 1
			offline.start("/m", "/cache", function(metrics_dir, cache_dir)
				world.asked = world.asked + 1
				helpers.assert_eq({ metrics_dir, cache_dir }, { "/m", "/cache" })
				return not world.no_paths and PATHS or nil
			end)
			while world.timers[from] do
				if #world.timers > MOST_SLICES then error("the pass never ends") end
				if not world.timers[from].canceled then world.timers[from].fire() end
				from = from + 1
			end
		end
		body(offline, world)
	end)
end

--- Whether the only error of the case names a thing.
local function assert_one_error(world, words)
	helpers.assert_eq(#world.errors, 1)
	helpers.assert_true(world.errors[1]:find("^keystats%.purge_offline: ") ~= nil and world.errors[1]:find(words, 1, true) ~= nil,
		world.errors[1])
end

helpers.describe("the purges read with the metrics off", function()
	helpers.it("are those of every ledger and journal, handed over together", function()
		with_offline(function(_, world)
			world.files[THEIRS .. "today.log"] = "{}\n" .. TOMBSTONE .. "\n"
			world.ledgers[MINE .. "data.sql"] = { { "done", { NEW_PURGE } } }
			world.start()
			helpers.assert_eq({ world.root, world.read }, { "/m/by_device/", { MINE .. "data.sql", THEIRS .. "data.sql" } })
			helpers.assert_eq({ #world.purges, world.purges[1], world.purges[2], world.purges[3].utc },
				{ 3, NEW_PURGE, OLD_PURGE, "2026-12-03 09:00:00.000" })
			helpers.assert_eq({ world.compared, world.database }, { world.purges, PATHS.sqlite_path })
			helpers.assert_eq({ world.clock(), world.budget_ms > 0, world.timers[1].delay > 0 }, { 3000.0, true, true })
			helpers.assert_eq({ world.errors, world.files[COVERED] }, { {}, nil }, "recorded before the rewrite ended")
		end)
	end)

	helpers.it("prepare this Mac's files, then give the rewrite their owner", function()
		with_offline(function(_, world)
			world.start()
			helpers.assert_eq(world.recovered, { PATHS.data_sql_path, "", PATHS.today_log_path })
			helpers.assert_eq({ world.removed, world.closed_cache, world.head }, { { "/one", "/two" }, PATHS, "head of " .. PATHS.data_sql_path })
			local owner = world.owner
			helpers.assert_eq({ owner.paths, owner.is_idle() }, { PATHS, true })
			helpers.assert_eq({ owner.cache(function(db) world.changed = db end), world.changed }, { true, "cache" })
			owner.settled()
			-- The rewrite changed this Mac's file, and another device's changed meanwhile
			world.files[PATHS.data_sql_path], world.files[THEIRS .. "data.sql"] = "rewritten", "arrived since"
			owner.record("off")
			helpers.assert_eq(world.files[COVERED],
				"mine/data.sql=size 9\nmine/today.log=size 3\ntheirs/data.sql=size 1")
			helpers.assert_eq({ world.followed, world.paths_of(), world.asked }, { 1, PATHS, 1 })
		end)
	end)

end)

helpers.describe("the pass with the metrics off", function()
	helpers.it("is not made again until a file changes", function()
		with_offline(function(_, world)
			world.ledgers = {}
			world.start()
			helpers.assert_eq({ #world.read, world.asked, world.owner, world.followed }, { 2, 0, nil, 1 }, "no purge: nothing is asked")
			helpers.assert_nil(world.debugged, "the pass was recorded")
			world.timers[#world.timers].fire()
			helpers.assert_eq({ #world.read, world.followed }, { 2, 1 }, "a late timer does nothing")
			world.start()
			helpers.assert_eq({ #world.read, world.followed }, { 2, 2 }, "the safety copy is still followed")
			helpers.assert_eq({ world.paths_of(), world.paths_of(), world.asked }, { PATHS, PATHS, 1 })
			world.files[THEIRS .. "data.sql"] = "longer"
			world.start()
			helpers.assert_eq(#world.read, 4)
		end)
	end)

	helpers.it("erases nothing a second time when the cache covers it", function()
		with_offline(function(_, world)
			world.is_covered = true
			world.start()
			helpers.assert_eq({ world.owner, world.recovered, world.followed }, { nil, nil, 1 })
			helpers.assert_true(world.files[COVERED] ~= nil)
		end)
	end)

	helpers.it("erases when the cache cannot say whether it did", function()
		with_offline(function(_, world)
			world.is_covered, world.closed = true, true
			world.start()
			helpers.assert_eq(world.purges, { OLD_PURGE })
		end)
	end)

	helpers.it("reads the folders of the devices only", function()
		with_offline(function(_, world)
			world.files["/m/by_device/./data.sql"], world.files["/m/by_device/../data.sql"] = "not one", "not one"
			world.start()
			helpers.assert_eq(world.read, { MINE .. "data.sql", THEIRS .. "data.sql" })
		end)
	end)

	helpers.it("goes on when a journal is removed meanwhile", function()
		with_offline(function(_, world)
			world.vanished = MINE .. "today.log"
			world.start()
			helpers.assert_eq({ world.purges, world.errors }, { { OLD_PURGE }, {} })
		end)
	end)

	helpers.it("does nothing without a file", function()
		with_offline(function(_, world)
			world.files = {}
			world.start()
			helpers.assert_eq({ world.files, #world.timers, world.followed }, { {}, 0, 0 })
		end)
	end)

	helpers.it("is made again at the next start when its record is refused", function()
		with_offline(function(_, world)
			world.ledgers, world.refuse_record = {}, true
			world.start()
			world.start()
			helpers.assert_eq({ #world.read, world.followed, world.errors }, { 4, 2, {} })
			helpers.assert_true(world.debugged:find("could not be recorded", 1, true) ~= nil, world.debugged)
		end)
	end)
end)

helpers.describe("a pass with the metrics off that cannot go on", function()
	for name, case in pairs({
		["a journal cannot be read"] = { function(world) world.unread[MINE .. "today.log"] = true end, "could not be read" },
		["a ledger cannot be read"] = { function(world) world.ledgers[THEIRS .. "data.sql"] = { { "failed" } } end, "could not be read" },
		["the ledger is of a newer version"] = { function(world) world.newer = "schema 9" end, "schema 9" },
		["an append stays pending"] = { function(world) world.refuse_recover = true end, "pending append" },
		["a half-written copy stays"] = { function(world) world.refuse_removal = "/two" end, "half-written copy" },
	}) do
		helpers.it("records nothing, says why and tries at the next start: " .. name, function()
			with_offline(function(offline, world)
				case[1](world)
				world.start()
				helpers.assert_eq({ world.owner, world.files[COVERED], world.followed }, { nil, nil, 0 })
				assert_one_error(world, case[2])
				world.timers[#world.timers].fire()
				helpers.assert_eq(#world.errors, 1, "a late timer tries nothing")
				world.unread, world.newer, world.refuse_recover, world.refuse_removal = {}, nil, nil, nil
				world.ledgers[THEIRS .. "data.sql"] = { { "done", { OLD_PURGE } } }
				world.start()
				helpers.assert_eq(world.purges, { OLD_PURGE })
				offline.cancel()
			end)
		end)
	end

	helpers.it("records nothing when this Mac has no folder of its own yet", function()
		with_offline(function(_, world)
			world.no_paths = true
			world.start()
			helpers.assert_eq({ world.owner, world.files[COVERED], world.errors }, { nil, nil, {} })
		end)
	end)

	helpers.it("gives a refused timer back and starts again later", function()
		with_offline(function(_, world)
			world.refuse_timer = true
			world.start()
			world.timers[1].fire()
			helpers.assert_eq({ world.timers[1].canceled, #world.timers, world.owner }, { true, 1, nil })
			world.refuse_timer, world.ledgers = false, { [MINE .. "data.sql"] = { { "done", { OLD_PURGE } } } }
			world.start()
			helpers.assert_eq(world.purges, { OLD_PURGE })
		end)
	end)

	helpers.it("stops at once, and stops its rewrite, before a writer takes the files", function()
		with_offline(function(offline, world)
			offline.start("/m/", "/cache/", function() error("asked") end)
			local before, stopped = world.canceled, world.stopped
			offline.cancel()
			helpers.assert_eq({ world.timers[1].canceled, world.canceled, world.stopped }, { true, before + 1, stopped + 1 })
			local read = #world.read
			world.timers[1].fire()
			helpers.assert_eq({ #world.read, #world.timers, world.errors }, { read, 1, {} }, "a late timer does nothing")
			offline.cancel()
			package.loaded["metrics.engine.journal.purge_ledger"] = nil
			offline.cancel()
			helpers.assert_nil(package.loaded["metrics.engine.journal.purge_ledger"], "nothing is loaded only to stop it")
		end)
	end)
end)
