--- tests/unit/core/fs/adapters/file_system/test_locks.lua

--- ==============================================================================
--- MODULE: FileSystem Cooperative Writer Locks
--- DESCRIPTION:
--- acquire_write_locks() and release_write_locks(): the exact native sequence,
--- the refusals and the ownership kept after each of them. A lock lost by the
--- adapter lets two writers replace the same configuration; a lock never
--- released blocks every later save until Hammerspoon restarts.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.fs.memory_world")
local WriteLockPath = require("core.fs.adapters.write_lock_path")

local returns = World.assert_returns
local pack = table.pack
local refuse, raise = World.refuse, World.raise

local TAKEN, GIVEN_BACK = "open a+ LOCK\nlock LOCK", "unlock LOCK"

local function lock_path(destination) return assert(WriteLockPath.for_canonical(destination, World.HOME)) end

local function with_locks(scenario, options)
	World.with(function(world, fs)
		world.directory(World.LOCK_DIRECTORY)
		scenario(world, fs)
	end, options)
end

--- Destinations whose lock pathnames sort in the given order.
local function sorted_destinations()
	local paths = { "/w/a", "/w/b", "/w/c", "/w/d" }
	table.sort(paths, function(left, right) return lock_path(left) < lock_path(right) end)
	return paths
end


helpers.describe("FileSystem.acquire_write_locks", function()
	helpers.it("locks every path in one order, whatever the order asked", function()
		local ordered = sorted_destinations()
		with_locks(function(world, fs)
			local opened, closed = {}, {}
			world.before.open = function(path) opened[#opened + 1] = path end
			world.before.close = function(path) closed[#closed + 1] = path end
			local group, committed, detail = fs.acquire_write_locks({ ordered[3], ordered[4], ordered[1], ordered[2] })
			helpers.assert_eq({ committed, detail }, { true })
			local locks = {}
			for index, path in ipairs(ordered) do locks[index] = lock_path(path) end
			helpers.assert_eq(opened, locks)
			helpers.assert_eq(world.take_trace(), table.concat({ TAKEN, TAKEN, TAKEN, TAKEN }, "\n"))
			helpers.assert_eq(group.resolved_paths, { ["/w/a"] = "/w/a", ["/w/b"] = "/w/b",
				["/w/c"] = "/w/c", ["/w/d"] = "/w/d" })
			helpers.assert_eq({ group.committed, group.released }, { true, false })
			returns(pack(fs.release_write_locks(group)), true)
			helpers.assert_eq({ group.committed, group.released }, { false, true })
			helpers.assert_eq(closed, { locks[4], locks[3], locks[2], locks[1] })
			helpers.assert_eq(world.take_trace(), table.concat({ GIVEN_BACK, GIVEN_BACK, GIVEN_BACK, GIVEN_BACK }, "\n"))
			returns(pack(fs.release_write_locks(group)), true)
			helpers.assert_eq(world.take_trace(), "", "a released group is released once")
			helpers.assert_eq(world.log, {})
		end)
	end)

	helpers.it("refuses an unusable list before any lock", function()
		with_locks(function(world, fs)
			for _, paths in ipairs({ {}, "/w/a", false }) do
				returns(pack(fs.acquire_write_locks(paths)), nil, false, "paths must be a non-empty array")
			end
			returns(pack(fs.acquire_write_locks({ "/w/a", "" })), nil, false, "path 2 is invalid")
			returns(pack(fs.acquire_write_locks({ 5 })), nil, false, "path 1 is invalid")
			returns(pack(fs.acquire_write_locks({ "/w/a", "/w/./a" })), nil, false,
				"multiple requested paths share cooperative write lock '" .. lock_path("/w/a") .. "'")
			world.home = false
			returns(pack(fs.acquire_write_locks({ "/w/a" })), nil, false,
				"HOME is not an absolute path; the cooperative write-lock directory is unknown")
			helpers.assert_eq(world.take_trace(), "")
		end)
	end)

	helpers.it("refuses a path this process already holds, then takes it once released", function()
		with_locks(function(world, fs)
			local held = fs.acquire_write_locks({ "/w/a" })
			world.take_trace()
			returns(pack(fs.acquire_write_locks({ "/w/./a" })), nil, false,
				"cooperative write lock is already held by this Hammerspoon process")
			returns(pack(fs.write("/w/a", "x")), false,
				"cooperative write lock is already held by this Hammerspoon process")
			helpers.assert_eq({ world.take_trace(), world.levels() }, { "", "error" })
			fs.release_write_locks(held)
			local again, committed = fs.acquire_write_locks({ "/w/a" })
			helpers.assert_eq(committed, true)
			fs.release_write_locks(again)
		end)
	end)

	helpers.it("gives back the first locks when a later one is refused", function()
		local ordered = sorted_destinations()
		with_locks(function(world, fs)
			local second = lock_path(ordered[2])
			world.before.lock = function(path) if path == second then return world.reply(nil, "busy") end end
			returns(pack(fs.acquire_write_locks(ordered)), nil, false, "busy")
			helpers.assert_eq(world.take_trace(), TAKEN .. "\nopen a+ LOCK\n" .. GIVEN_BACK)
		end)
	end)
end)


helpers.describe("FileSystem.acquire_write_locks lock file", function()
	for _, case in ipairs({
		{ "a refused open", "open", refuse(nil, "denied"), "denied", "" },
		{ "an open without a reason", "open", refuse(nil), "lock open failed", "" },
		{ "a raised open", "open", raise("boom"), "boom", "" },
		{ "a refused lock", "lock", refuse(nil, "busy"), "busy", "open a+ LOCK" },
		{ "a false lock", "lock", refuse(false), "write lock refused", "open a+ LOCK" },
		{ "a lock answering another value", "lock", refuse("yes"), "yes", "open a+ LOCK" },
		{ "a raised lock", "lock", raise("boom"), "boom", "open a+ LOCK" },
	}) do
		helpers.it("reports " .. case[1] .. " and closes what it opened", function()
			with_locks(function(world, fs)
				world.before[case[2]] = case[3]
				returns(pack(fs.acquire_write_locks({ "/w/a" })), nil, false, case[4])
				helpers.assert_eq(world.take_trace(), case[5])
				world.before = {}
				local group, committed = fs.acquire_write_locks({ "/w/a" })
				helpers.assert_eq(committed, true, "a refusal keeps no ownership")
				fs.release_write_locks(group)
			end)
		end)
	end

	helpers.it("accepts a handle without a close method when the lock is refused", function()
		with_locks(function(world, fs)
			world.before.open = refuse({})
			world.before.lock = refuse(nil, "busy")
			returns(pack(fs.acquire_write_locks({ "/w/a" })), nil, false, "busy")
		end)
	end)

	helpers.it("opens only a regular lock file", function()
		with_locks(function(world, fs)
			local path = lock_path("/w/a")
			world.link(path, "/w/victim")
			returns(pack(fs.acquire_write_locks({ "/w/a" })), nil, false,
				"cooperative write lock pathname is not a regular file: " .. path)
			world.at_probe("LOCK", 1, refuse(5))
			returns(pack(fs.acquire_write_locks({ "/w/a" })), nil, false,
				"lstat returned an unexpected value for '" .. path .. "'")
			helpers.assert_eq({ world.take_trace(), world.bytes("/w/victim") }, { "" })
		end)
	end)

	helpers.it("creates the lock folder through a linked home, or says why it cannot", function()
		World.with(function(world, fs)
			world.directory("/w/disk/home")
			world.link("/w/home", "/w/disk/home")
			fs.release_write_locks((fs.acquire_write_locks({ "/w/a" })))
			helpers.assert_eq(world.names((World.LOCK_DIRECTORY:gsub("^/w/home", "/w/disk/home"))),
				lock_path("/w/a"):match("[^/]+$"))
		end)
		World.with(function(world, fs)
			world.before.mkdir = refuse(nil, "denied")
			returns(pack(fs.acquire_write_locks({ "/w/a" })), nil, false, "cooperative write-lock directory unavailable: "
				.. "cannot create parent directory '/w/home/Library': denied")
		end)
	end)
end)


helpers.describe("FileSystem.acquire_write_locks host", function()
	helpers.it("needs both native lock ports", function()
		for _, withdraw in ipairs({
			function(world) world.hs.fs.lock = nil end,
			function(world) world.hs.fs.unlock = nil end,
		}) do
			with_locks(function(world, fs)
				withdraw(world)
				returns(pack(fs.acquire_write_locks({ "/w/a" })), nil, false,
					"hs.fs.lock/unlock are unavailable; cooperative publication is unsupported")
			end)
		end
		with_locks(function(world, fs)
			world.at_probe("/w/a", 1, function() world.hs.fs = nil end)
			world.file("/w/a", "x")
			returns(pack(fs.acquire_write_locks({ "/w/a" })), nil, false,
				"hs.fs.lock/unlock are unavailable; cooperative publication is unsupported")
		end)
	end)

	helpers.it("contains an error raised while locking", function()
		with_locks(function(world, fs)
			world.after.lock = function()
				require("core.fs.engine.dir").try_entries = function() error("listing raised", 0) end
			end
			local group, committed, detail = fs.acquire_write_locks({ "/w/a" })
			helpers.assert_eq({ group, committed }, { nil, false })
			helpers.assert_eq(detail:match("^[^\n]+"), "listing raised")
			helpers.assert_eq(world.take_trace(), TAKEN .. "\n" .. GIVEN_BACK)
		end)
	end)
end)


helpers.describe("FileSystem.release_write_locks", function()
	-- Either receipt proves the kernel lock is gone; both missing keeps the owner.
	for _, case in ipairs({
		{ "the unlock alone", { unlock = refuse(nil, "unlock refused") }, true },
		{ "a raised unlock alone", { unlock = raise("boom") }, true },
		{ "an unlock answering another value", { unlock = refuse("yes") }, true },
		{ "the close alone", { close = refuse(nil, "close refused") }, true },
		{ "a raised close alone", { close = raise("boom") }, true },
		{ "a close answering another value", { close = refuse("yes") }, true },
	}) do
		helpers.it("settles when " .. case[1] .. " fails", function()
			with_locks(function(world, fs)
				local group = fs.acquire_write_locks({ "/w/a" })
				world.before = case[2]
				returns(pack(fs.release_write_locks(group)), true)
				world.before = {}
				local again, committed = fs.acquire_write_locks({ "/w/a" })
				helpers.assert_eq(committed, true)
				fs.release_write_locks(again)
			end)
		end)
	end

	for _, case in ipairs({
		{ refuse(nil, "unlock refused"), refuse(nil, "close refused"), "unlock failed (unlock refused); close failed (close refused)" },
		{ refuse(false), refuse(false), "unlock failed (false); close failed (false)" },
		{ raise("boom"), raise("bang"), "unlock failed (boom); close failed (bang)" },
	}) do
		helpers.it("keeps the lock after: " .. case[3], function()
			with_locks(function(world, fs)
				local group = fs.acquire_write_locks({ "/w/a" })
				world.before.unlock, world.before.close = case[1], case[2]
				returns(pack(fs.release_write_locks(group)), false, case[3])
				helpers.assert_eq({ group.committed, group.released }, { true, false })
				returns(pack(fs.acquire_write_locks({ "/w/a" })), nil, false,
					"cooperative write lock is already held by this Hammerspoon process")
				-- The stream is gone, so only the native unlock can still settle it.
				world.before.unlock = refuse(true)
				returns(pack(fs.release_write_locks(group)), true)
				helpers.assert_eq({ group.committed, group.released }, { false, true })
			end, { held = true })
		end)
	end

	helpers.it("retries only the member that is still held, and reports the first refusal", function()
		local ordered = sorted_destinations()
		with_locks(function(world, fs)
			local group = fs.acquire_write_locks({ ordered[1], ordered[2], ordered[3] })
			world.take_trace()
			local stuck = { [lock_path(ordered[1])] = "one", [lock_path(ordered[3])] = "three" }
			world.before.unlock = function(path) if stuck[path] then return world.reply(nil, stuck[path]) end end
			world.before.close = function(path) if stuck[path] then return world.reply(nil, "closed") end end
			returns(pack(fs.release_write_locks(group)), false, "unlock failed (three); close failed (closed)")
			helpers.assert_eq(world.take_trace(), GIVEN_BACK)
			stuck[lock_path(ordered[3])] = nil
			local asked = {}
			world.before.unlock = function(path)
				asked[#asked + 1] = path
				return world.reply(true)
			end
			returns(pack(fs.release_write_locks(group)), true)
			helpers.assert_eq(asked, { lock_path(ordered[3]), lock_path(ordered[1]) })
		end, { held = true })
	end)
end)


helpers.describe("FileSystem.release_write_locks ownership", function()
	helpers.it("returns the group when a partial acquisition cannot be undone", function()
		local ordered = sorted_destinations()
		with_locks(function(world, fs)
			local first, second = lock_path(ordered[1]), lock_path(ordered[2])
			world.before.lock = function(path) if path == second then return world.reply(nil, "busy") end end
			world.before.unlock = refuse(nil, "unlock refused")
			world.before.close = function(path) if path == first then return world.reply(nil, "close refused") end end
			local group, committed, detail = fs.acquire_write_locks({ ordered[1], ordered[2] })
			helpers.assert_eq({ committed, detail }, { false,
				"busy; cleanup retained: unlock failed (unlock refused); close failed (close refused)" })
			helpers.assert_eq({ group.committed, group.released, #group.locks }, { false, false, 1 })
			world.before.unlock = refuse(true)
			returns(pack(fs.release_write_locks(group)), true)
		end, { held = true })
	end)

	helpers.it("needs a real group and its own unchanged owners", function()
		with_locks(function(world, fs)
			returns(pack(fs.release_write_locks(nil)), true)
			for _, group in ipairs({ 5, {}, { locks = 5 } }) do
				returns(pack(fs.release_write_locks(group)), false, "invalid cooperative write-lock group")
			end
			returns(pack(fs.release_write_locks({ locks = { 5, {} } })), true)
			for _, owner in ipairs({ 5, { handle = {} }, { path = 5, handle = {} }, { path = "/w/lock" } }) do
				returns(pack(fs.release_write_locks({ locks = { { owner = owner } } })), false,
					"invalid cooperative write-lock owner")
			end
			local group = fs.acquire_write_locks({ "/w/a" })
			local copy = { path = group.locks[1].owner.path, handle = group.locks[1].owner.handle }
			world.take_trace()
			returns(pack(fs.release_write_locks({ locks = { { owner = copy } } })), false,
				"cooperative write-lock ownership changed before release")
			helpers.assert_eq(world.take_trace(), "", "a copied owner cannot unlock")
			fs.release_write_locks(group)
		end)
	end)

	helpers.it("settles a handle that lost its close method through the unlock", function()
		with_locks(function(world, fs)
			local group = fs.acquire_write_locks({ "/w/a" })
			local handle = group.locks[1].owner.handle
			local close = handle.close
			handle.close = nil
			world.before.unlock = refuse(nil, "unlock refused")
			returns(pack(fs.release_write_locks(group)), false, "unlock failed (unlock refused); close failed (nil)")
			world.before.unlock = nil
			returns(pack(fs.release_write_locks(group)), true)
			close(handle)
		end)
	end)
end)

return true
