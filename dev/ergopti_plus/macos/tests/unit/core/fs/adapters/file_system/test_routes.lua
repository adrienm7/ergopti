--- tests/unit/core/fs/adapters/file_system/test_routes.lua

--- ==============================================================================
--- MODULE: FileSystem Destination Routes
--- DESCRIPTION:
--- Where a write really lands: the resolution of every symlink component, the
--- proof that the observed route still holds, and the creation of the missing
--- parents. A wrong answer writes a user's configuration in another folder or
--- replaces their link, so each spelling and each refusal is stated exactly.
--- The route is read through acquire_write_locks(), which resolves, locks and
--- revalidates it, and through prepare_parent_for_create().
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.fs.memory_world")

local returns = World.assert_returns
local pack = table.pack
local refuse = World.refuse

--- Runs `change` once, the first time a native operation reaches `path`.
local function once(world, stage, operation, path, change)
	local done = false
	world[stage][operation] = function(reached)
		if reached ~= path or done then return end
		done = true
		change(world)
	end
end


local function tree(world)
	world.file("/w/deep/dir/file", "x")
	world.directory("/w/deep/other")
	world.file("/w/cwd/real/file", "x")
	world.directory("/w/up")
	world.directory("/w/cwd/C:/a")
	for path, target in pairs({
		["/w/abs"] = "/w/deep/dir", ["/w/rel"] = "deep/dir", ["/w/deep/up"] = "../deep/./dir//",
		["/w/chain"] = "/w/abs", ["/w/final"] = "deep/dir/file", ["/w/root"] = "/", ["/w/above"] = "/../../w/up",
		["/w/cwd/link"] = "real", ["/w/cwd/here"] = ".", ["/w/cwd/twice"] = "../../w/up", ["/w/cwd/drive"] = "C:/a/../a",
		["/w/cwd/C:/away"] = "/w/up",
	}) do world.link(path, target) end
end


helpers.describe("FileSystem destination resolution", function()
	for _, case in ipairs({
		-- Without a link the caller's own spelling is kept.
		{ "/w/deep/dir/file", "/w/deep/dir/file" }, { "/w/deep/./dir/../other", "/w/deep/./dir/../other" },
		{ "/w/no/deep/file", "/w/no/deep/file" },
		-- `..` applies to the link's target, not to the folder holding the link.
		{ "/w/abs/../new", "/w/deep/new" }, { "/w/rel/new", "/w/deep/dir/new" }, { "/w/deep/up/a/b", "/w/deep/dir/a/b" },
		{ "/w/chain/new", "/w/deep/dir/new" }, { "/w/final", "/w/deep/dir/file" }, { "/w/abs", "/w/deep/dir" },
		{ "/w/root/w/up", "/w/up" }, { "/w/root", "/" }, { "/w/above/new", "/w/up/new" },
		-- Relative requests and the drive spelling stay relative to their root.
		{ "link/file", "real/file" }, { "here/new", "new" }, { "here", "." }, { "twice/new", "../../w/up/new" },
		{ "drive/new", "C:/a/new" }, { "C:/a/new", "C:/a/new" }, { "C:/new", "C:/new" }, { "C:/away/new", "/w/up/new" },
	}) do
		helpers.it("resolves " .. case[1] .. " to " .. case[2], function()
			World.with(function(world, fs)
				tree(world)
				local group, committed, detail = fs.acquire_write_locks({ case[1] })
				helpers.assert_eq({ committed, detail }, { true })
				helpers.assert_eq(group.resolved_paths, { [case[1]] = case[2] })
				returns(pack(fs.release_write_locks(group)), true)
			end)
		end)
	end

	helpers.it("never probes below a component proven missing", function()
		World.with(function(world, fs)
			local probed = {}
			world.before.symlinkAttributes = function(path) probed[path] = true end
			fs.release_write_locks((fs.acquire_write_locks({ "/w/no/deep/file" })))
			helpers.assert_eq({ probed["/w/no"], probed["/w/no/deep"] }, { true })
		end)
	end)

	helpers.it("follows 32 links and refuses the 33rd", function()
		World.with(function(world, fs)
			world.file("/w/end", "x")
			world.link("/w/l1", "/w/end")
			for index = 2, 33 do world.link("/w/l" .. index, "/w/l" .. (index - 1)) end
			local group, committed = fs.acquire_write_locks({ "/w/l32" })
			helpers.assert_eq({ committed, group.resolved_paths["/w/l32"] }, { true, "/w/end" })
			fs.release_write_locks(group)
			returns(pack(fs.acquire_write_locks({ "/w/l33" })), nil, false, "symlink chain exceeds 32 hops")
		end)
	end)

	for _, case in ipairs({
		{ "a cycle", function(world) world.link("/w/a", "/w/b"); world.link("/w/b", "/w/a") end, "/w/a",
			"symlink cycle detected at /w/a" },
		{ "a file used as a folder", function(world) world.file("/w/a", "x") end, "/w/a/b",
			"non-directory path component: /w/a" },
		{ "a link without a target", function(world) world.link("/w/a", nil) end, "/w/a",
			"symlink target is unavailable for /w/a" },
		{ "a link with an empty target", function(world) world.link("/w/a", "") end, "/w/a/b",
			"symlink target is unavailable for /w/a" },
		{ "a link without a target below a drive root", function(world) world.link("/w/cwd/C:/bad", nil) end, "C:/bad",
			"symlink target is unavailable for C:/bad" },
		{ "a component it cannot inspect", function(world)
			world.directory("/w/a")
			world.before.symlinkAttributes = function(path) return path == "/w/a" and world.reply({}, "odd") or nil end
		end, "/w/a/b", "lstat returned attributes and an error for '/w/a': odd" },
	}) do
		helpers.it("refuses " .. case[1] .. " without taking a lock", function()
			World.with(function(world, fs)
				case[2](world)
				returns(pack(fs.acquire_write_locks({ case[3] })), nil, false, case[4])
				helpers.assert_eq(world.take_trace(), "")
			end)
		end)
	end
end)


helpers.describe("FileSystem route revalidation", function()
	-- Each change happens once the native lock is held, after the resolution.
	for _, case in ipairs({
		{ "retargeted", function(world) world.nodes["/w/link"].target = "/w/other" end, "symlink target changed: /w/link" },
		{ "left without a target", function(world) world.nodes["/w/link"].target = nil end, "symlink target changed: /w/link" },
		{ "recreated with the same target", function(world) world.link("/w/link", "/w/dir") end,
			"symlink identity changed: /w/link" },
		{ "moved to another device", function(world) world.nodes["/w/link"].dev = 8 end, "symlink identity changed: /w/link" },
		{ "removed", function(world) world.nodes["/w/link"] = nil end, "symlink disappeared or changed type: /w/link" },
		{ "replaced by a folder", function(world) world.directory("/w/swap"); world.nodes["/w/link"] = world.nodes["/w/swap"] end,
			"symlink disappeared or changed type: /w/link" },
		{ "unreadable", function(world)
			world.before.symlinkAttributes = function(path) return path == "/w/link" and world.reply(5) or nil end
		end, "symlink revalidation failed: lstat returned an unexpected value for '/w/link'" },
		{ "followed by a new link", function(world) world.link("/w/dir/sub", "/w/other") end,
			"resolved target changed before publication" },
		{ "followed by a file in the middle", function(world) world.file("/w/dir/sub", "x") end,
			"non-directory path component: /w/dir/sub" },
	}) do
		helpers.it("refuses a link " .. case[1] .. " and releases what it took", function()
			World.with(function(world, fs)
				world.directory("/w/dir")
				world.directory("/w/other")
				world.link("/w/link", "/w/dir")
				fs.release_write_locks((fs.acquire_write_locks({ "/w/warm" })))
				world.take_trace()
				world.after.lock = function() case[2](world) end
				returns(pack(fs.acquire_write_locks({ "/w/link/sub/file" })), nil, false, case[3])
				helpers.assert_eq(world.take_trace(), "open a+ LOCK\nlock LOCK\nunlock LOCK")
			end)
		end)
	end

	helpers.it("accepts another spelling of the same destination", function()
		World.with(function(world, fs)
			world.directory("/w/a")
			world.directory("/w/b")
			world.after.lock = function() world.link("/w/a", "/w/b") end
			local group, committed, detail = fs.acquire_write_locks({ "/w/a/../file" })
			helpers.assert_eq({ committed, detail }, { true })
			fs.release_write_locks(group)
		end)
	end)

	helpers.it("compares a link's identity only when both parts were observed", function()
		for _, field in ipairs({ "dev", "ino" }) do
			World.with(function(world, fs)
				world.directory("/w/dir")
				world.link("/w/link", "/w/dir")[field] = nil
				world.after.lock = function() world.link("/w/link", "/w/dir") end
				local group, committed = fs.acquire_write_locks({ "/w/link/file" })
				helpers.assert_eq(committed, true, field)
				fs.release_write_locks(group)
			end)
		end
	end)
end)


local ROUTE = "/w/a/b/file"

local function mkdir_reply(...)
	local reply = refuse(...)
	return function(world) world.before.mkdir = reply end
end


helpers.describe("FileSystem.prepare_parent_for_create", function()
	helpers.it("creates exactly the missing parents, on the resolved route", function()
		World.with(function(world, fs)
			world.directory("/w/real")
			world.link("/w/link", "/w/real")
			returns(pack(fs.prepare_parent_for_create("/w/link/a/b/file")), true)
			helpers.assert_eq(world.take_trace(), "mkdir /w/real/a\nmkdir /w/real/a/b")
			for _, path in ipairs({ "/w/link/a/b/file", "/top", "name", "/w/link/a", "C:" }) do
				returns(pack(fs.prepare_parent_for_create(path)), true)
			end
			returns(pack(fs.prepare_parent_for_create("new/file")), true)
			helpers.assert_eq(world.take_trace(), "mkdir new")
			helpers.assert_eq(world.names("/w/cwd"), "new")
			helpers.assert_eq(world.log, {})
		end)
	end)

	for _, case in ipairs({
		{ "a refused mkdir", mkdir_reply(nil, "denied"), "cannot create parent directory '/w/a': denied" },
		{ "a false mkdir", mkdir_reply(false), "cannot create parent directory '/w/a': false" },
		{ "a mkdir answering another value", mkdir_reply("yes"), "cannot create parent directory '/w/a': yes" },
		{ "a mkdir with a reason beside its success", mkdir_reply(true, "odd"), "cannot create parent directory '/w/a': odd" },
		{ "a raised mkdir", function(world) world.before.mkdir = function() error("boom", 0) end end,
			"cannot create parent directory '/w/a': boom" },
		{ "a mkdir that created nothing", mkdir_reply(true), "mkdir reported success but the directory is absent: /w/a" },
		{ "a file created meanwhile", function(world)
			world.before.mkdir = function() world.file("/w/a", "x"); return world.reply(nil, "File exists") end
		end, "parent route component is not a directory: /w/a" },
		{ "a parent unreadable after mkdir", function(world)
			world.after.mkdir = function() world.before.symlinkAttributes = refuse(5) end
		end, "lstat returned an unexpected value for '/w/a'" },
		{ "a route that cannot be resolved", function(world) world.file("/w/a", "x") end, "non-directory path component: /w/a" },
		{ "a missing mkdir port", function(world) world.hs.fs.mkdir = nil end, "hs.fs.mkdir is unavailable" },
		{ "a raising directory port", function()
			require("core.fs.engine.dir").try_entries = function() error("listing raised", 0) end
		end, "listing raised" },
	}) do
		helpers.it("refuses " .. case[1] .. " with one diagnostic", function()
			World.with(function(world, fs)
				case[2](world)
				returns(pack(fs.prepare_parent_for_create(ROUTE)), false, case[3])
				helpers.assert_eq(world.levels(), "error")
				helpers.assert_eq(world.bytes(ROUTE), nil)
			end)
		end)
	end

	helpers.it("accepts a directory another process created first", function()
		for _, answer in ipairs({ refuse(nil, "File exists"), refuse(false), refuse(true, "odd") }) do
			World.with(function(world, fs)
				world.before.mkdir = function(path) world.directory(path); return answer() end
				returns(pack(fs.prepare_parent_for_create(ROUTE)), true)
			end)
		end
	end)

	helpers.it("refuses a parent that changes between its two inspections", function()
		World.with(function(world, fs)
			world.directory("/w/a/b")
			local probes = 0
			world.before.symlinkAttributes = function(path)
				if path ~= "/w/a" then return end
				probes = probes + 1
				if probes == 3 then return world.reply(5) end
			end
			returns(pack(fs.prepare_parent_for_create(ROUTE)), false, "lstat returned an unexpected value for '/w/a'")
		end)
	end)
end)


helpers.describe("FileSystem.prepare_parent_for_create races", function()
	helpers.it("refuses a link retargeted before or during the creation", function()
		for _, change in ipairs({
			function(world) once(world, "after", "symlinkAttributes", "/w/link", function()
				world.nodes["/w/link"].target = "/w/other"
			end) end,
			function(world) once(world, "after", "mkdir", "/w/real/new", function()
				world.nodes["/w/link"].target = "/w/other"
			end) end,
		}) do
			World.with(function(world, fs)
				world.directory("/w/real")
				world.directory("/w/other")
				world.link("/w/link", "/w/real")
				change(world)
				returns(pack(fs.prepare_parent_for_create("/w/link/new/file")), false, "symlink target changed: /w/link")
				helpers.assert_eq(world.names("/w/other"), "")
			end)
		end
	end)

	helpers.it("creates nothing once the route changed before the creation", function()
		World.with(function(world, fs)
			world.directory("/w/real")
			world.link("/w/link", "/w/real")
			once(world, "after", "symlinkAttributes", "/w/link", function() world.nodes["/w/link"] = nil end)
			returns(pack(fs.prepare_parent_for_create("/w/link/new/file")), false,
				"symlink disappeared or changed type: /w/link")
			helpers.assert_eq(world.take_trace(), "")
		end)
	end)

	helpers.it("requires the root itself to be a readable directory", function()
		for _, case in ipairs({
			{ { mode = "file" }, "parent route is not a directory: /" },
			{ 5, "lstat returned an unexpected value for '/'" },
		}) do
			World.with(function(world, fs)
				world.before.symlinkAttributes = function(path) return path == "/" and world.reply(case[1]) or nil end
				returns(pack(fs.prepare_parent_for_create("/top")), false, case[2])
			end)
		end
	end)

	helpers.it("refuses an unusable path and a missing host", function()
		World.with(function(world, fs)
			for _, path in ipairs({ "", 5, false }) do
				returns(pack(fs.prepare_parent_for_create(path)), false, "path must be a non-empty string")
			end
			helpers.assert_eq(world.log, {})
			-- The route resolves, then the host disappears before the creation.
			local probes = 0
			world.after.symlinkAttributes = function()
				probes = probes + 1
				if probes == 2 then world.hs.fs = nil end
			end
			returns(pack(fs.prepare_parent_for_create("/w")), false, "hs.fs.mkdir is unavailable")
		end)
	end)
end)

return true
