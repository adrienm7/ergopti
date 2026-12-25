--- tests/unit/menu/ui/transactions/test_recoverable_move_capability_mut.lua

--- ==============================================================================
--- MODULE: Recoverable Move Capability Capture
--- DESCRIPTION:
--- Captures a file through the hard-link capability: its dependencies, its
--- locks, and each probe that refuses it. Each case asserts the complete native
--- call sequence, the retained entry and the log line it leaves.
--- ==============================================================================

local helpers = require("tests.helpers")
local Move = require("tests.support.menu.ui.recoverable_move_world_mut")

local SOURCE, BACKUP, NATIVE, NATIVE_BACKUP = Move.SOURCE, Move.BACKUP, Move.NATIVE, Move.NATIVE_BACKUP
local ERROR, PAIR, file, build = Move.ERROR, Move.PAIR, Move.file, Move.build
local sequence, with = Move.sequence, Move.with

--- Asserts that scripted probes refuse the capture with one detail.
local function assert_refused(expected, probe_count, world)
	world = build(world)
	local entry, detail = world.mover.capture(SOURCE)
	helpers.assert_eq(detail, expected)
	helpers.assert_eq({ entry.capture_valid, entry.failure_detail, entry.moved }, { false, expected, false })
	helpers.assert_eq({ entry.identity, entry.content, entry.existed }, {})
	helpers.assert_true(rawequal(entry.locks, world.locks), "the locks stay owned")
	helpers.assert_eq(#world.journal, 2 + probe_count, expected)
	helpers.assert_eq(world.logs, { ERROR .. "Recoverable move capture for '" .. SOURCE
		.. "' is retained only for cleanup: " .. expected .. "." })
end

local ABSENT, REGULAR = { nil, "absent" }, { file(101), "ok" }

helpers.describe("recoverable move capability creation", function()
	helpers.it("refuses each missing capability of the production mode", function()
		for _, port in ipairs({ "read_with_status", "classify_no_follow", "acquire_write_locks",
			"release_write_locks", "hard_link_create_only", "remove_exact", "backup_path" }) do
			local world = build()
			helpers.assert_eq(world.module.create({ [port] = 12 }), nil, port)
			helpers.assert_eq(world.logs, { ERROR .. "Recoverable file-move dependencies are invalid." }, port)
		end
	end)

	helpers.it("uses the file-system adapter for each port not replaced", function()
		for _, port in ipairs({ "read_with_status", "classify_no_follow", "acquire_write_locks",
			"release_write_locks", "hard_link_create_only", "remove_exact" }) do
			local world = build()
			local adapter, calls = world.fs[port], 0
			local mover = world.module.create({ backup_path = function() return BACKUP end,
				[port] = function(...) calls = calls + 1; return adapter(...) end })
			local entry = mover.capture(SOURCE)
			helpers.assert_eq(mover.move(entry), true, port)
			helpers.assert_eq(mover.restore(entry), true, port)
			helpers.assert_true(calls > 0, port .. " is replaceable")
		end
	end)

	helpers.it("names recovery paths by time and session rank", function()
		local world = build({ resolved = {} })
		world.nodes = {}
		local original = os.time
		local clocks = { function() return 1700 end, function() return "1700" end, function() error(5) end }
		local ok, message = pcall(function()
			local mover = world.module.create(12)
			for index, expected in ipairs({ "1700-1", "0-2", "0-3" }) do
				os.time = clocks[index]
				helpers.assert_eq(mover.capture("/a").backup, "/a.ergopti-reset-backup-" .. expected)
			end
		end)
		os.time = original
		assert(ok, message)
	end)
end)

helpers.describe("recoverable move capability capture", function()
	helpers.it("captures the inode, the bytes and both locks", function()
		local world = build()
		local entry, detail = world.mover.capture(SOURCE)
		helpers.assert_eq(entry, { path = SOURCE, backup = BACKUP, native_path = NATIVE,
			native_backup = NATIVE_BACKUP, locks = { resolved_paths = world.resolved }, moved = false,
			capture_valid = true, existed = true, content = "bytes", identity = { dev = 7, ino = 101 } })
		helpers.assert_eq(detail, nil)
		helpers.assert_eq(world.journal, sequence("reserve:" .. SOURCE, "lock:" .. SOURCE .. "," .. BACKUP,
			"stat:" .. SOURCE, "stat:" .. BACKUP, PAIR, "read:" .. NATIVE, PAIR))
		helpers.assert_eq(world.logs, {})
	end)

	helpers.it("captures an absent file without reading it", function()
		local world = build({ nodes = {} })
		local entry = world.mover.capture(SOURCE)
		helpers.assert_eq(entry, { path = SOURCE, backup = BACKUP, native_path = NATIVE,
			native_backup = NATIVE_BACKUP, locks = { resolved_paths = world.resolved }, moved = false,
			capture_valid = true, existed = false })
		helpers.assert_eq(#world.journal, 6)
	end)

	helpers.it("falls back to the requested paths the locks did not resolve", function()
		for _, locks in ipairs({ {}, { resolved_paths = {} } }) do
			local world = build({ nodes = { [SOURCE] = file(101) }, resolved = {} })
			world.acquire = function() return locks, true end
			local entry = world.mover.capture(SOURCE)
			helpers.assert_eq({ entry.native_path, entry.native_backup, entry.capture_valid }, { SOURCE, BACKUP, true })
		end
	end)

	helpers.it("refuses an empty path before reserving anything", function()
		local world = build()
		for _, path in ipairs({ "", 12 }) do
			local entry, detail = world.mover.capture(path)
			helpers.assert_eq({ entry, detail }, { nil, "invalid-path" })
		end
		helpers.assert_eq(world.journal, {})
		helpers.assert_eq(world.logs[1], ERROR .. "Cannot capture an empty configuration path.")
	end)

	helpers.it("refuses an unusable recovery path", function()
		for _, case in ipairs({
			{ function() error("no clock", 0) end, "no clock <traceback>" },
			{ function() return "" end, "." },
			{ function() return 12 end, "12." },
			{ function(path) return path end, SOURCE .. "." },
		}) do
			local world = build()
			local mover = world.module.create({ backup_path = case[1] })
			local entry, detail = mover.capture(SOURCE)
			helpers.assert_eq({ entry, detail }, { nil, "invalid-backup-path" })
			helpers.assert_eq(world.journal, {})
			helpers.assert_eq(world.logs, { ERROR .. "Cannot reserve a recovery path for '" .. SOURCE .. "': " .. case[2] })
		end
	end)
end)

helpers.describe("recoverable move capability capture locks", function()
	helpers.it("returns no entry when no lock was obtained", function()
		for _, case in ipairs({
			{ function() error("lock raise", 0) end, "write-lock acquisition raised: lock raise" },
			{ function() return nil, false, "held" end, "held" },
			{ function() return nil, false end, "write locks refused" },
			{ function() return nil, true end, "write-lock acquisition returned no owner" },
		}) do
			local world = build({ acquire = case[1] })
			local entry, detail = world.mover.capture(SOURCE)
			helpers.assert_eq(entry, nil)
			helpers.assert_eq((detail:gsub("\nstack traceback:.*", "")), case[2])
			helpers.assert_eq(#world.logs, 1)
			helpers.assert_contains(world.logs[1], ERROR .. "Cannot acquire recoverable move capability for '"
				.. SOURCE .. "': " .. case[2])
			helpers.assert_eq(#world.journal, 2, "no path is probed")
		end
	end)

	helpers.it("retains a partial lock group only for its cleanup", function()
		for _, case in ipairs({ { "stuck", "stuck", "stuck" }, { nil, "write locks remain unsettled", "nil" } }) do
			local world = build()
			world.locks = { partial = true }
			world.acquire = function() return world.locks, false, case[1] end
			local entry, detail = world.mover.capture(SOURCE)
			helpers.assert_eq(entry, { path = SOURCE, backup = BACKUP, locks = { partial = true },
				capture_valid = false, failure_detail = case[2] })
			helpers.assert_eq(detail, case[3])
			helpers.assert_eq(world.logs, { ERROR .. "Recoverable move capture for '" .. SOURCE
				.. "' is retained only for cleanup: " .. case[3] .. "." })
			world.clear()
			helpers.assert_eq(world.mover.restore(entry), true)
			helpers.assert_eq(world.journal, { "unlock:true" })
			helpers.assert_eq({ entry.locks, entry.locks_released }, { nil, true })
			helpers.assert_eq(world.mover.restore(entry), true)
			helpers.assert_eq(world.journal, { "unlock:true" }, "released locks are released once")
		end
	end)
end)

helpers.describe("recoverable move capability capture probes", function()
	helpers.it("refuses a requested path it cannot classify", function()
		assert_refused("no access", 2, { probes = { { nil, "error", "no access" } } })
		assert_refused("no backup access", 2, { probes = { REGULAR, { nil, "error", "no backup access" } } })
		assert_refused("unclassified pathname", 2, { probes = { { nil, nil } } })
		assert_refused("absent", 2, { probes = { { file(101), "absent" } } })
		assert_refused("ok", 2, { probes = { { 12, "ok" } } })
	end)

	helpers.it("reports the traceback of a probe that raises", function()
		local world = build({ probes = { function() error("stat raise", 0) end } })
		local entry, detail = world.mover.capture(SOURCE)
		helpers.assert_contains(detail, "stat raise\nstack traceback:")
		helpers.assert_eq(entry.failure_detail, detail)
	end)

	helpers.it("refuses a link or a folder as the source, and an occupied destination", function()
		assert_refused("source is not a regular file", 2, { probes = { { file(1, "", "link"), "ok" } } })
		assert_refused("recovery destination is not absent", 2,
			{ nodes = { [NATIVE] = file(101), [NATIVE_BACKUP] = file(102) } })
	end)

	helpers.it("refuses a resolved path it cannot classify or that is occupied", function()
		assert_refused("native access", 4, { probes = { REGULAR, ABSENT, { nil, "error", "native access" } } })
		assert_refused("native backup", 4, { probes = { REGULAR, ABSENT, REGULAR, { nil, "error", "native backup" } } })
		assert_refused("resolved recovery destination is not absent", 4,
			{ probes = { REGULAR, ABSENT, REGULAR, { file(102), "ok" } } })
	end)

	helpers.it("refuses a source route that changed between both probes", function()
		assert_refused("source route changed while acquiring locks", 4, { probes = { REGULAR, ABSENT, ABSENT } })
		assert_refused("source route changed while acquiring locks", 4, { probes = { ABSENT, ABSENT, REGULAR } })
		assert_refused("source route changed while acquiring locks", 4,
			{ probes = { { file(102), "ok" }, ABSENT, REGULAR } })
		assert_refused("source route changed while acquiring locks", 4,
			{ probes = { { file(101, "", "file", 8), "ok" }, ABSENT, REGULAR } })
	end)

	helpers.it("refuses a resolved source without a regular inode identity", function()
		for _, attributes in ipairs({ { mode = "directory", dev = 7, ino = 101 }, { mode = "file", ino = 101 },
			{ mode = "file", dev = 7 } }) do
			assert_refused("source has no regular-file inode identity", 4,
				{ probes = { REGULAR, ABSENT, { attributes, "ok" } } })
		end
	end)

	helpers.it("refuses bytes it cannot read", function()
		assert_refused("no read", 5, { read = function() return nil, "error", "no read" end })
		assert_refused("absent", 5, { read = function() return nil, "absent" end })
		assert_refused("ok", 5, { read = function() return 12, "ok" end })
		assert_refused("unclassified path", 5, { read = function() return nil end })
		local world = build({ read = function() error("read raise", 0) end })
		local _, detail = world.mover.capture(SOURCE)
		helpers.assert_contains(detail, "read raise\nstack traceback:")
	end)

	helpers.it("refuses paths that changed while their bytes were read", function()
		for _, probes in ipairs({
			{ [5] = ABSENT },
			{ [5] = { file(102), "ok" } },
			{ [5] = { file(101, "", "file", 8), "ok" } },
			{ [5] = { file(101, "", "link"), "ok" } },
			{ [6] = { file(102), "ok" } },
		}) do
			assert_refused("move paths changed during capture", 7, { probes = probes })
		end
	end)
end)

return true
