--- tests/unit/core/fs/adapters/file_system/test_conditional_writes.lua

--- ==============================================================================
--- MODULE: FileSystem Conditional Replacement
--- DESCRIPTION:
--- write_if_unchanged(), write_private_if_unchanged() and
--- write_if_unchanged_admitted(): the source checked last before the rename, the
--- no-op that still takes the lock, the admission asked once, and the callback
--- that settles what a refused call still owns. Together they keep an edit made
--- by the user or another program between the read and the write.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.fs.memory_world")

local returns = World.assert_returns
local pack = table.pack
local refuse, raise, hold_lock = World.refuse, World.raise, World.hold_lock
local NOT_RELEASED, STILL_HELD = World.NOT_RELEASED, World.STILL_HELD

local STAGE, PAYLOAD = "/w/a.STAGE1", "/w/a.STAGE1/payload"
local PENDING = "prior staging cleanup remains pending: "
local LOCKED, UNLOCK = "open a+ LOCK\nlock LOCK\n", "unlock LOCK"
local OPENED = LOCKED .. "mkdir " .. STAGE .. "\nopen w " .. PAYLOAD .. "\n"
local WRITTEN = OPENED .. "write 3 " .. PAYLOAD .. "\n"
local RMDIR = "rmdir " .. STAGE .. "\n"
local CLEANED = "remove " .. PAYLOAD .. "\n" .. RMDIR .. UNLOCK
local RENAMED = "rename " .. PAYLOAD .. " /w/a\n"

local function ok(content) return { status = "ok", content = content } end
local ABSENT = { status = "absent" }

local function with_file(content, scenario, options)
	World.with(function(world, fs)
		world.directory(World.LOCK_DIRECTORY)
		if content then world.file("/w/a", content) end
		scenario(world, fs)
	end, options)
end


helpers.describe("FileSystem.write_if_unchanged", function()
	helpers.it("needs a classified source", function()
		with_file("old", function(world, fs)
			for _, name in ipairs({ "write_if_unchanged", "write_private_if_unchanged" }) do
				for _, source in ipairs({ "old", 5, false }) do
					returns(pack(fs[name]("/w/a", "new", source)), false, "expected_source must be a table")
				end
			end
			helpers.assert_eq({ world.take_trace(), world.log }, { "", {} })
		end)
	end)

	helpers.it("replaces the expected bytes, and carries metadata only for a user's file", function()
		for name, commands in pairs({ write_if_unchanged = 2, write_private_if_unchanged = 0 }) do
			with_file("old", function(world, fs)
				returns(pack(fs[name]("/w/a", "new", ok("old"))), true, nil)
				helpers.assert_eq({ world.bytes("/w/a"), #world.commands }, { "new", commands })
				if commands == 0 then helpers.assert_eq(world.take_trace(), WRITTEN .. RENAMED .. RMDIR .. UNLOCK) end
			end)
		end
	end)

	for _, case in ipairs({
		-- { bytes there, expected source, bytes after, detail }
		{ nil, ABSENT, "new" }, { "old", ABSENT, "old", "ok" }, { "old", ok("other"), "old", "ok" }, { nil, ok("old"), nil, "absent" },
		-- An unclassified expectation matches nothing.
		{ "old", {}, "old", "ok" }, { "old", { status = "ok" }, "old", "ok" },
	}) do
		helpers.it("compares " .. tostring(case[1]) .. " with " .. tostring(case[2].status) .. " " .. tostring(case[2].content),
			function()
				with_file(case[1], function(world, fs)
					local result = pack(fs.write_private_if_unchanged("/w/a", "new", case[2]))
					if case[4] then returns(result, false, case[4]) else returns(result, true, nil) end
					helpers.assert_eq(world.bytes("/w/a"), case[3])
					helpers.assert_eq(world.take_trace(), WRITTEN .. (case[4] and CLEANED or RENAMED .. RMDIR .. UNLOCK))
					helpers.assert_eq(world.levels(), case[4] and "error" or "")
				end)
			end)
	end

	helpers.it("names the refusal that left a stage owed", function()
		for _, case in ipairs({
			{ "source precondition failure", ok("other"), true, "ok" },
			{ "publication admission refusal", ok("old"), false, "publication admission refused" },
		}) do
			with_file("old", function(world, fs)
				world.before.rmdir = refuse(nil, "denied")
				local written, detail = fs.write_if_unchanged_admitted("/w/a", "new", case[2], nil, function() return case[3] end)
				helpers.assert_eq({ written, detail }, { false, case[4] .. "; " .. PENDING .. "denied" })
				helpers.assert_contains(world.log[#world.log].text, "after " .. case[1] .. " — denied")
			end)
		end
	end)

	helpers.it("reads the source after the stage is complete, and keeps its read refusal", function()
		with_file("old", function(world, fs)
			world.after.close = function(path)
				if world.readable(path) == PAYLOAD then
					world.before.read = refuse(nil, "read refused")
				end
			end
			local categories = {}
			local result = pack(fs.write_private_if_unchanged("/w/a", "new", ok("old"), function(category)
				categories[#categories + 1] = category
			end))
			returns(result, false, "read refused")
			helpers.assert_eq(categories, { "read", "publication" })
			helpers.assert_eq({ world.bytes("/w/a"), world.log }, { "old", {} })
		end)
	end)
end)


helpers.describe("FileSystem unchanged write", function()
	helpers.it("takes the lock, proves the bytes and touches nothing", function()
		with_file("old", function(world, fs)
			local inode = world.nodes["/w/a"].ino
			returns(pack(fs.write_if_unchanged("/w/a", "old", ok("old"))), true, nil)
			helpers.assert_eq(world.take_trace(), LOCKED .. UNLOCK)
			helpers.assert_eq({ world.nodes["/w/a"].ino, world.commands }, { inode, {} })
		end)
	end)

	helpers.it("does not shortcut an expected absence", function()
		with_file(nil, function(world, fs)
			returns(pack(fs.write_if_unchanged("/w/a", "", { status = "absent", content = "" })), true, nil)
			helpers.assert_eq(world.bytes("/w/a"), "")
		end)
	end)

	for _, case in ipairs({
		{ "changed", function(world) world.edit("/w/a", "other") end, "source changed before unchanged acknowledgement: ok" },
		{ "removed", function(world) world.nodes["/w/a"] = nil end, "source changed before unchanged acknowledgement: absent" },
		{ "unreadable", function(world) world.before.read = refuse(nil, "denied") end,
			"source changed before unchanged acknowledgement: denied" },
	}) do
		helpers.it("refuses bytes " .. case[1] .. " while the lock was taken", function()
			with_file("old", function(world, fs)
				world.after.lock = function() case[2](world) end
				returns(pack(fs.write_if_unchanged("/w/a", "old", ok("old"))), false, case[3])
				helpers.assert_eq(world.take_trace(), LOCKED .. UNLOCK)
				helpers.assert_contains(world.levels(), "error")
				helpers.assert_contains(world.log[#world.log].text, case[3])
			end)
		end)
	end

	helpers.it("refuses a link retargeted after the bytes were read", function()
		with_file(nil, function(world, fs)
			world.file("/w/real", "old")
			world.file("/w/other", "old")
			world.link("/w/link", "/w/real")
			-- Route 1 to 3, read 4 to 6, then the last proof of the no-op.
			world.at_probe("/w/link", 7, function() world.nodes["/w/link"].target = "/w/other" end)
			returns(pack(fs.write_if_unchanged("/w/link", "old", ok("old"))), false, "symlink target changed: /w/link")
			helpers.assert_eq(world.levels(), "error")
		end)
	end)
end)


helpers.describe("FileSystem.write_if_unchanged_admitted", function()
	local function yes() return true end

	helpers.it("needs a plain classified source and an admission", function()
		with_file("old", function(world, fs)
			local both = "classified source and publication admission required"
			for _, case in ipairs({
				{ "old", yes, both }, { nil, yes, both }, { ok("old"), nil, both }, { ok("old"), true, both },
				{ setmetatable(ok("old"), {}), yes, both },
				{ { status = "ok" }, yes, "invalid classified publication source" },
				{ { status = "ok", content = 5 }, yes, "invalid classified publication source" },
				{ { status = "absent", content = "old" }, yes, "invalid classified publication source" },
				{ { content = "old" }, yes, "invalid classified publication source" }, { {}, yes, "invalid classified publication source" },
			}) do
				returns(pack(fs.write_if_unchanged_admitted("/w/a", "new", case[1], nil, case[2])), false, case[3])
			end
			helpers.assert_eq({ world.take_trace(), world.log }, { "", {} })
		end)
	end)

	for _, case in ipairs({
		{ nil, ABSENT, "new" }, { "old", ok("old"), "new" }, { "old", ok("old"), "old" },
	}) do
		helpers.it("asks once, last, before publishing " .. case[3] .. " over " .. tostring(case[1]), function()
			with_file(case[1], function(world, fs)
				local asked = {}
				returns(pack(fs.write_if_unchanged_admitted("/w/a", case[3], case[2], nil, function(...)
					asked[#asked + 1] = select("#", ...)
					helpers.assert_eq(world.bytes("/w/a"), case[1])
					return true
				end)), true, nil)
				helpers.assert_eq({ asked, world.bytes("/w/a") }, { { 0 }, case[3] })
			end)
			for _, refusal in ipairs({ refuse(nil), function() return false end, function() return "yes" end, raise("boom") }) do
				with_file(case[1], function(world, fs)
					returns(pack(fs.write_if_unchanged_admitted("/w/a", case[3], case[2], nil, refusal)), false,
						"publication admission refused")
					helpers.assert_eq({ world.bytes("/w/a"), world.levels() }, { case[1], "error" })
					helpers.assert_eq(world.names("/w"), case[1] and "a,cwd,home" or "cwd,home")
				end)
			end
		end)
	end
end)


--- Leaves an unpublished stage owed by one refused write.
local function owing(scenario, options)
	with_file("old", function(world, fs)
		world.before.rmdir = refuse(nil, "denied")
		local written, detail, retry = fs.write_private_if_unchanged("/w/a", "new", ok("other"))
		helpers.assert_eq({ written, detail, type(retry) }, { false, "ok; " .. PENDING .. "denied", "function" })
		world.take_trace()
		scenario(world, fs, retry)
	end, options)
end


helpers.describe("FileSystem publication retry callback", function()
	helpers.it("is not given when nothing is owed", function()
		with_file("old", function(world, fs)
			returns(pack(fs.write_private_if_unchanged("/w/a", "new", ok("other"))), false, "ok")
			world.before.lock = refuse(nil, "busy")
			returns(pack(fs.write_private_if_unchanged("/w/a", "new", ok("old"))), false, "busy")
		end)
	end)

	for _, published in ipairs({ true, false }) do
		helpers.it("releases the exact lock once, published=" .. tostring(published), function()
			with_file("old", function(world, fs)
				hold_lock(world)
				local written, detail, retry = fs.write_private_if_unchanged("/w/a", "new", ok(published and "old" or "other"))
				helpers.assert_eq({ written, detail, type(retry) }, { false, NOT_RELEASED, "function" })
				returns(pack(retry()), false, STILL_HELD)
				world.take_trace()
				world.before.unlock = refuse(true)
				returns(pack(retry()), true, nil, published)
				world.before.unlock = raise("a settled callback must not unlock again")
				returns(pack(retry()), true, nil, published)
				helpers.assert_eq(world.take_trace(), "", "a retry never publishes again")
				helpers.assert_eq(world.bytes("/w/a"), published and "new" or "old")
				world.before = {}
				returns(pack(fs.write("/w/a", "next")), true, nil)
			end, { held = true })
		end)
	end

	helpers.it("settles its owed stage under the lock", function()
		owing(function(world, _, retry)
			returns(pack(retry()), false, PENDING .. "denied")
			helpers.assert_eq(world.take_trace(), LOCKED .. UNLOCK)
			helpers.assert_contains(world.log[#world.log].text, "after publication retry — denied")
			world.before.rmdir = nil
			returns(pack(retry()), true, nil, false)
			helpers.assert_eq(world.take_trace(), LOCKED .. RMDIR .. UNLOCK)
			returns(pack(retry()), true, nil, false)
			helpers.assert_eq({ world.take_trace(), world.bytes("/w/a") }, { "", "old" })
		end)
	end)

	helpers.it("does nothing once another write settled its stage", function()
		owing(function(world, fs, retry)
			world.before.rmdir = nil
			returns(pack(fs.write("/w/b", "x")), true, nil)
			world.take_trace()
			returns(pack(retry()), true, nil, false)
			helpers.assert_eq(world.take_trace(), "")
		end)
	end)

	helpers.it("reports a lock refused to the retry", function()
		owing(function(world, _, retry)
			world.before.rmdir, world.before.lock = nil, refuse(nil, "busy")
			returns(pack(retry()), false, "busy")
			world.before.lock = nil
			returns(pack(retry()), true, nil, false)
		end)
	end)
end)


helpers.describe("FileSystem publication retry callback under failure", function()
	helpers.it("contains an error raised by the retry and still releases its lock", function()
		owing(function(world, _, retry)
			world.before.rmdir = nil
			local Dir, listed = require("core.fs.engine.dir"), nil
			listed = Dir.try_entries
			-- The locks are taken over a listable tree; the removal is not.
			world.after.lock = function()
				world.at_probe("/w/a", 2, function()
					world.nodes["/w/a"] = nil
					Dir.try_entries = raise("listing raised")
				end)
			end
			returns(pack(retry()), false, "listing raised")
			helpers.assert_eq(world.take_trace(), LOCKED .. UNLOCK)
			Dir.try_entries, world.after.lock, world.before.symlinkAttributes = listed, nil, nil
			returns(pack(retry()), true, nil, false)
		end)
	end)

	for _, step in ipairs({ "after the stage was settled", "before the stage was settled" }) do
		helpers.it("keeps the retry's own lock when its release fails " .. step, function()
			local settled = step:find("^after") ~= nil
			owing(function(world, _, retry)
				if settled then world.before.rmdir = nil end
				hold_lock(world)
				returns(pack(retry()), false, settled and NOT_RELEASED or PENDING .. "denied")
				returns(pack(retry()), false, STILL_HELD)
				world.take_trace()
				world.before = {}
				world.before.unlock = refuse(true)
				returns(pack(retry()), true, nil, false)
				helpers.assert_eq(world.take_trace(), settled and "" or LOCKED .. "rmdir " .. STAGE)
			end, { held = true })
		end)
	end

	helpers.it("settles a stage left behind by a published file whose route changed", function()
		with_file(nil, function(world, fs)
			world.directory("/w/old")
			world.directory("/w/new")
			world.link("/w/link", "/w/old")
			-- Before the publication 4 proofs and the source read's 3, then 1 here.
			world.after.rename = function() world.nodes["/w/link"].target = "/w/new" end
			local written, detail, retry = fs.write_if_unchanged("/w/link/file", "abc", ABSENT)
			local reason = "symlink target changed: /w/link"
			helpers.assert_eq({ written, detail, type(retry) }, { false, reason .. "; " .. PENDING .. reason, "function" })
			returns(pack(retry()), false, PENDING .. reason)
			world.nodes["/w/link"].target = "/w/old"
			returns(pack(retry()), true, nil, true)
			helpers.assert_eq({ world.names("/w/old"), world.bytes("/w/old/file") }, { "file", "abc" })
		end)
	end)

	helpers.it("is given for a published file whose transaction then raised", function()
		with_file("old", function(world, fs)
			world.after.rename = function()
				world.nodes["/w/a"] = nil
				local Dir = require("core.fs.engine.dir")
				local listed = Dir.try_entries
				Dir.try_entries = function() Dir.try_entries = listed; error("listing raised", 0) end
			end
			local written, detail, retry = fs.write_private_if_unchanged("/w/a", "new", ok("old"))
			helpers.assert_eq({ written, detail, type(retry) }, { false, "listing raised", "function" })
			returns(pack(retry()), true, nil, true)
		end)
	end)
end)


helpers.describe("FileSystem publication retry callback absence", function()
	helpers.it("is not given for a success that owes its stage", function()
		with_file("old", function(world, fs)
			world.before.rmdir = refuse(nil, "denied")
			returns(pack(fs.write_private_if_unchanged("/w/a", "new", ok("old"))), true, PENDING .. "denied")
		end)
	end)
end)

return true
