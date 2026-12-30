--- tests/unit/core/fs/adapters/file_system/test_create.lua

--- ==============================================================================
--- MODULE: FileSystem Create-Only Publication
--- DESCRIPTION:
--- create_if_absent() must never replace a file that appears while it works.
--- Each scenario states the complete result, the exact native calls, and the
--- entries left behind, for a success, for every refused native call, and for a
--- link retargeted before each successive proof.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.fs.memory_world")
local WriteLockPath = require("core.fs.adapters.write_lock_path")

local returns = World.assert_returns
local pack = table.pack
local refuse, raise = World.refuse, World.raise

local LOCKED = "open a+ LOCK\nlock LOCK\n"
local STAGED = LOCKED .. "mkdir /w/a.STAGE1\nopen w /w/a.STAGE1/payload\n"
local WRITTEN = STAGED .. "write 3 /w/a.STAGE1/payload\n"
local CLEANED = "remove /w/a.STAGE1/payload\nrmdir /w/a.STAGE1\nunlock LOCK"

--- Runs one creation of /w/a with the lock folder already there.
local function create(arrange, check, options)
	World.with(function(world, fs)
		world.directory(World.LOCK_DIRECTORY)
		arrange(world)
		local result = pack(fs.create_if_absent("/w/a", "abc"))
		check(world, fs, result)
	end, options)
end


helpers.describe("FileSystem.create_if_absent publication", function()
	helpers.it("links a complete private stage at the absent name", function()
		create(function() end, function(world, fs, result)
			returns(result, true, "created", nil)
			helpers.assert_eq(world.take_trace(), WRITTEN .. "link /w/a.STAGE1/payload /w/a\n" .. CLEANED)
			helpers.assert_eq({ world.bytes("/w/a"), world.names("/w") }, { "abc", "a,cwd,home" })
			helpers.assert_eq(world.log, {})
			returns(pack(fs.create_if_absent("/w/a", "other")), false, "exists", nil)
			helpers.assert_eq({ world.bytes("/w/a"), world.take_trace() }, { "abc", "" })
		end)
	end)

	helpers.it("creates its lock folder, then keeps the lock file for later writers", function()
		World.with(function(world, fs)
			returns(pack(fs.create_if_absent("/w/a", 5)), true, "created", nil)
			helpers.assert_eq(world.bytes("/w/a"), "", "content that is no string is an empty file")
			local folder = "mkdir /w/home/Library\nmkdir /w/home/Library/Application Support\n"
				.. "mkdir " .. World.SUPPORT_DIRECTORY .. "\nmkdir " .. World.LOCK_DIRECTORY .. "\n"
			helpers.assert_eq(world.take_trace(), folder .. STAGED .. "write 0 /w/a.STAGE1/payload\n"
				.. "link /w/a.STAGE1/payload /w/a\n" .. CLEANED)
			helpers.assert_eq(world.names(World.LOCK_DIRECTORY), "7894b19c48635a17" .. WriteLockPath.SUFFIX)
		end)
	end)

	helpers.it("resolves the parent links before staging beside the real destination", function()
		World.with(function(world, fs)
			world.directory(World.LOCK_DIRECTORY)
			world.directory("/w/real/dir")
			world.link("/w/link", "/w/real/dir")
			returns(pack(fs.create_if_absent("/w/link/../new", "abc")), true, "created", nil)
			helpers.assert_eq(world.bytes("/w/real/new"), "abc")
			helpers.assert_eq(world.names("/w/real"), "dir,new")
		end)
	end)

	helpers.it("refuses an unusable path and an uncertain one before locking", function()
		World.with(function(world, fs)
			for _, path in ipairs({ "", 5, false }) do
				returns(pack(fs.create_if_absent(path, "abc")), false, "error", "path must be a non-empty string")
			end
			world.link("/w/dangling", "/w/none")
			returns(pack(fs.create_if_absent("/w/dangling", "abc")), false, "error",
				"dangling final symlink resolves to: /w/none")
			returns(pack(fs.create_if_absent("/w/no/file", "abc")), false, "error", "missing path prefix: /w/no")
			-- A present file it cannot read is a failure, not somebody's valid file.
			world.file("/w/locked", "x")
			world.before.read = refuse(nil, "denied")
			returns(pack(fs.create_if_absent("/w/locked", "abc")), false, "error", "denied")
			helpers.assert_eq(world.take_trace(), "")
		end)
	end)

	helpers.it("stages under a new name when the first one is taken", function()
		local first = true
		create(function(world)
			world.before.mkdir = function()
				if first then first = false; return world.reply(nil, "File exists") end
			end
		end, function(world, _, result)
			returns(result, true, "created", nil)
			helpers.assert_contains(world.take_trace(), "mkdir /w/a.STAGE2\nopen w /w/a.STAGE2/payload\n")
		end)
	end)
end)


local PAYLOAD = "/payload"

--- Refuses one stream operation on the stage only.
local function on_payload(operation, answer)
	return function(world)
		world.before[operation] = function(path, ...)
			if path:sub(-#PAYLOAD) == PAYLOAD then return answer(path, ...) end
		end
	end
end

local function stage_mkdir(answer)
	return function(world) world.before.mkdir = answer end
end

local nothing_reserved = "cannot reserve a private staging path after 64 attempts: "

local REFUSED_CALLS = {
	{ "a refused lock", function(world) world.before.lock = refuse(nil, "busy") end, "busy", "open a+ LOCK" },
	{ "a refused reservation", stage_mkdir(refuse(nil, "denied")), nothing_reserved .. "denied", LOCKED .. "unlock LOCK" },
	{ "a raised reservation", stage_mkdir(raise("boom")), nothing_reserved .. "boom", LOCKED .. "unlock LOCK" },
	{ "a false reservation", stage_mkdir(refuse(false)), nothing_reserved .. "false", LOCKED .. "unlock LOCK" },
	{ "a reservation answering another value", stage_mkdir(refuse("yes")), nothing_reserved .. "yes", LOCKED .. "unlock LOCK" },
	{ "a missing mkdir port", function(world) world.hs.fs.mkdir = nil end,
		"hs.fs.mkdir is unavailable; exclusive staging is unsupported", LOCKED .. "unlock LOCK" },
	{ "a refused open", on_payload("open", refuse(nil, "denied")), "denied",
		LOCKED .. "mkdir /w/a.STAGE1\nrmdir /w/a.STAGE1\nunlock LOCK" },
	{ "an open without a reason", on_payload("open", refuse(nil)), "open failed",
		LOCKED .. "mkdir /w/a.STAGE1\nrmdir /w/a.STAGE1\nunlock LOCK" },
	{ "a raised open", on_payload("open", raise("boom")), "boom",
		LOCKED .. "mkdir /w/a.STAGE1\nrmdir /w/a.STAGE1\nunlock LOCK" },
	{ "a refused write", on_payload("write", refuse(nil, "full")), "full", STAGED .. CLEANED },
	{ "a false write", on_payload("write", refuse(false)), "write failed", STAGED .. CLEANED },
	{ "a raised write", on_payload("write", raise("boom")), "boom", STAGED .. CLEANED },
	{ "a refused close", on_payload("close", refuse(nil, "full")), "full", WRITTEN .. CLEANED },
	{ "a false close", on_payload("close", refuse(false)), "close failed", WRITTEN .. CLEANED },
	{ "a close answering another value", on_payload("close", refuse("closed")), "closed", WRITTEN .. CLEANED },
	{ "a raised close", on_payload("close", raise("boom")), "boom", WRITTEN .. CLEANED },
	{ "a missing link port", function(world) world.hs.fs.link = nil end,
		"hs.fs.link is unavailable; create-only publication is unsupported", WRITTEN .. CLEANED },
	{ "a refused link", function(world) world.before.link = refuse(nil, "denied") end, "denied", WRITTEN .. CLEANED },
	{ "a false link", function(world) world.before.link = refuse(false) end, "false", WRITTEN .. CLEANED },
	{ "a link answering another value", function(world) world.before.link = refuse("yes") end, "yes", WRITTEN .. CLEANED },
	{ "a raised link", function(world) world.before.link = raise("boom") end, "boom", WRITTEN .. CLEANED },
}


helpers.describe("FileSystem.create_if_absent refusals", function()
	for _, case in ipairs(REFUSED_CALLS) do
		helpers.it("reports " .. case[1] .. " and leaves nothing behind", function()
			create(case[2], function(world, _, result)
				returns(result, false, "error", case[3])
				helpers.assert_eq(world.take_trace(), case[4])
				helpers.assert_eq(world.names("/w"), "cwd,home")
				helpers.assert_eq(world.log, {}, "a clean refusal leaves its diagnostic to the caller")
			end)
		end)
	end

	helpers.it("tries exactly 64 stage names", function()
		local counter
		create(function(world)
			world.before.mkdir = refuse(nil, "denied")
			counter = world.count_calls("mkdir")
		end, function() helpers.assert_eq(counter.calls, 64) end)
	end)

	helpers.it("reports the host withdrawn before staging or before linking", function()
		for _, case in ipairs({
			{ "lock", "after", "hs.fs.mkdir" }, { "close", "after", "hs.fs.link" },
		}) do
			create(function(world)
				world[case[2]][case[1]] = function(path)
					if world.readable(path) == "LOCK" and case[1] == "close" then return end
					local fs = world.hs.fs
					world.hs.fs = setmetatable({}, { __index = function(_, name)
						if "hs.fs." .. name ~= case[3] then return fs[name] end
					end })
				end
			end, function(_, _, result)
				helpers.assert_eq({ result[1], result[2] }, { false, "error" })
				helpers.assert_contains(result[3], case[3] .. " is unavailable; ")
			end)
		end
	end)
end)


helpers.describe("FileSystem.create_if_absent races", function()
	local function appear(world) world.file("/w/a", "winner") end
	local function become_folder(world) world.directory("/w/a") end

	-- The moments a concurrent process can act, in order.
	local MOMENTS = {
		{ "after the first read", function(world, act) world.at_probe("/w/a", 2, act) end, "" },
		{ "while the lock was taken", function(world, act) world.after.lock = function() act(world) end end,
			LOCKED .. "unlock LOCK" },
		{ "while the stage was written", function(world, act)
			world.after.close = function(path) if world.readable(path) ~= "LOCK" then act(world) end end
		end, WRITTEN .. CLEANED },
		{ "just before the link", function(world, act) world.before.link = function() act(world) end end,
			WRITTEN .. "link /w/a.STAGE1/payload /w/a\n" .. CLEANED },
	}
	for _, moment in ipairs(MOMENTS) do
		helpers.it("keeps a file created " .. moment[1], function()
			create(function(world) moment[2](world, appear) end, function(world, _, result)
				returns(result, false, "exists", nil)
				helpers.assert_eq({ world.bytes("/w/a"), world.names("/w") }, { "winner", "a,cwd,home" })
				helpers.assert_eq(world.take_trace(), moment[3])
			end)
		end)
		helpers.it("keeps a folder created " .. moment[1], function()
			create(function(world) moment[2](world, become_folder) end, function(world, _, result)
				returns(result, false, "error", "pathname is not a regular file: /w/a")
				helpers.assert_eq(world.nodes["/w/a"].mode, "directory")
				helpers.assert_eq(world.take_trace(), moment[3])
			end)
		end)
	end

	local TARGET = "symlink target changed: /w/link"
	local PENDING = "prior staging cleanup remains pending: "
	-- The nth proof that reads the link: the whole transaction must notice a
	-- retarget made before any of them. From the seventh on a stage exists, and
	-- a changed route forbids removing it now, so it stays owed.
	for nth, detail in ipairs({
		false, false, TARGET, "resolved target changed before publication",
		"destination changed while acquiring write lock", TARGET, "resolved target changed before publication",
		PENDING .. TARGET, PENDING .. TARGET, PENDING .. TARGET, PENDING .. TARGET, PENDING .. TARGET,
	}) do
		helpers.it("notices a parent link retargeted before proof " .. nth, function()
			World.with(function(world, fs)
				world.directory(World.LOCK_DIRECTORY)
				world.directory("/w/old")
				world.directory("/w/new")
				world.link("/w/link", "/w/old")
				world.at_probe("/w/link", nth, function() world.nodes["/w/link"].target = "/w/new" end)
				local result = pack(fs.create_if_absent("/w/link/file", "abc"))
				if detail == false then
					returns(result, true, "created", nil)
					helpers.assert_eq({ world.names("/w/old"), world.names("/w/new") }, { "", "file" })
				else
					returns(result, false, "error", detail)
					helpers.assert_eq(world.names("/w/new"), "")
					helpers.assert_eq(world.bytes("/w/old/file"), nil)
					helpers.assert_eq(world.names("/w/old") ~= "", nth >= 8)
				end
			end)
		end)
	end

	helpers.it("reports an entry it can no longer inspect at each classification", function()
		for _, case in ipairs({ { 2, "" }, { 4, LOCKED .. "unlock LOCK" }, { 6, WRITTEN .. CLEANED } }) do
			create(function(world) world.at_probe("/w/a", case[1], refuse(5)) end, function(world, _, result)
				returns(result, false, "error", "lstat returned an unexpected value for '/w/a'")
				helpers.assert_eq(world.take_trace(), case[2])
			end)
		end
	end)
end)

return true
