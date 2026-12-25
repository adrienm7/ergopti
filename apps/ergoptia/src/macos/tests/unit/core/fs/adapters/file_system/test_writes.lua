--- tests/unit/core/fs/adapters/file_system/test_writes.lua

--- ==============================================================================
--- MODULE: FileSystem Atomic Replacement
--- DESCRIPTION:
--- write() and write_reporting(): the native sequence of a replacement, and for
--- each refused call the exact detail, the one diagnostic, the untouched
--- destination and the removed stage. A user's configuration goes through these
--- lines at every change of a setting.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.fs.memory_world")

local returns = World.assert_returns
local pack = table.pack
local refuse, raise = World.refuse, World.raise

local STAGE, PAYLOAD = "/w/a.STAGE1", "/w/a.STAGE1/payload"
local PENDING = "prior staging cleanup remains pending: "
local LOCKED, UNLOCK = "open a+ LOCK\nlock LOCK\n", "unlock LOCK"
local RESERVED = LOCKED .. "mkdir " .. STAGE .. "\n"
local COPIED = RESERVED .. "cp /w/a " .. PAYLOAD .. "\n"
local OPENED = COPIED .. "open w " .. PAYLOAD .. "\n"
local WRITTEN = OPENED .. "write 3 " .. PAYLOAD .. "\n"
local REMOVED, RMDIR = "remove " .. PAYLOAD .. "\n", "rmdir " .. STAGE .. "\n"
local CLEANED = REMOVED .. RMDIR .. UNLOCK

--- Replaces the "old" bytes of /w/a, once per diagnostic owner.
local function replace(arrange, check, options)
	for _, owner in ipairs({ true, false }) do
		World.with(function(world, fs)
			world.directory(World.LOCK_DIRECTORY)
			local node = world.file("/w/a", "old")
			arrange(world, node)
			local categories, result = {}, nil
			if owner then
				result = pack(fs.write_reporting("/w/a", "new", function(category) categories[#categories + 1] = category end))
			else result = pack(fs.write("/w/a", "new")) end
			check(world, fs, result, owner and table.concat(categories, ",") or world.levels(), owner)
			if owner then helpers.assert_eq(world.log, {}, "an owned diagnostic is never logged") end
		end, options)
	end
end

local function on_payload(operation, answer)
	return function(world)
		world.before[operation] = function(path, ...)
			if world.readable(path) == PAYLOAD then return answer(path, ...) end
		end
	end
end


helpers.describe("FileSystem.write publication", function()
	helpers.it("replaces the destination by one rename of a complete stage", function()
		replace(function() end, function(world, _, result, reports)
			returns(result, true, nil)
			helpers.assert_eq(world.take_trace(), WRITTEN .. "rename " .. PAYLOAD .. " /w/a\n" .. RMDIR .. UNLOCK)
			helpers.assert_eq({ world.bytes("/w/a"), world.names("/w"), reports }, { "new", "a,cwd,home", "" })
		end)
	end)

	helpers.it("creates an absent file and its parents without a copy", function()
		World.with(function(world, fs)
			world.directory(World.LOCK_DIRECTORY)
			returns(pack(fs.write("/w/x/y/a", 5)), true, nil)
			local stage = "/w/x/y/a.STAGE1"
			helpers.assert_eq(world.take_trace(), "mkdir /w/x\nmkdir /w/x/y\n" .. LOCKED .. "mkdir " .. stage
				.. "\nopen w " .. stage .. "/payload\nwrite 0 " .. stage .. "/payload\nrename " .. stage
				.. "/payload /w/x/y/a\nrmdir " .. stage .. "\n" .. UNLOCK)
			helpers.assert_eq({ world.bytes("/w/x/y/a"), world.commands }, { "", {} })
			returns(pack(fs.write("local", "abc")), true, nil)
			helpers.assert_eq(world.bytes("/w/cwd/local"), "abc")
			-- Each reservation takes the next number: two stages never share a name.
			helpers.assert_contains(world.take_trace(), "mkdir local.STAGE2\n")
		end)
	end)

	helpers.it("names its stage after the destination with a plain tag", function()
		World.with(function(world, fs)
			local reserved
			world.before.mkdir = function(path) reserved = path end
			returns(pack(fs.write("/w/a", "abc")), true, nil)
			helpers.assert_eq(reserved:match("^/w/a%.tmp%.%w+%.1%.%w+%-stage%-lock$"), reserved)
		end)
	end)

	helpers.it("accepts the native receipts that are neither nil nor false", function()
		replace(function(world)
			on_payload("write", refuse(true))(world)
			world.before.close = function(path) if world.readable(path) == PAYLOAD then return world.reply(0) end end
		end, function(world, _, result, reports)
			returns(result, true, nil)
			helpers.assert_eq({ world.bytes("/w/a"), reports }, { "", "" })
		end)
	end)

	helpers.it("writes through a final link and keeps the link", function()
		World.with(function(world, fs)
			world.file("/w/real", "old")
			world.link("/w/link", "/w/real")
			returns(pack(fs.write("/w/link", "new")), true, nil)
			helpers.assert_eq({ world.nodes["/w/link"].mode, world.bytes("/w/real") }, { "link", "new" })
		end)
	end)
end)


local reservation = "cannot reserve a private staging path after 64 attempts: "

local REFUSED_CALLS = {
	{ "a destination it cannot resolve", function(world) world.at_probe("/w/a", 1, refuse(5)) end,
		"lstat returned an unexpected value for '/w/a'", "" },
	{ "a refused lock", function(world) world.before.lock = refuse(nil, "busy") end, "busy", "open a+ LOCK" },
	{ "a destination unreadable under the lock", function(world) world.at_probe("/w/a", 3, refuse(5)) end,
		"lstat returned an unexpected value for '/w/a'", LOCKED .. UNLOCK },
	{ "a folder in its place", function(_, node) node.mode = "directory" end, "destination is not a regular file",
		LOCKED .. UNLOCK },
	{ "a refused reservation", function(world) world.before.mkdir = refuse(nil, "denied") end, reservation .. "denied",
		LOCKED .. UNLOCK },
	{ "a refused open", on_payload("open", refuse(nil, "denied")), "denied", COPIED .. CLEANED },
	{ "an open without a reason", on_payload("open", refuse(nil)), "open failed", COPIED .. CLEANED },
	{ "a refused write", on_payload("write", refuse(nil, "full")), "full", OPENED .. CLEANED },
	{ "a false write", on_payload("write", refuse(false)), "write failed", OPENED .. CLEANED },
	{ "a raised write", on_payload("write", raise("boom")), "boom", OPENED .. CLEANED },
	{ "a refused close", on_payload("close", refuse(nil, "full")), "full", WRITTEN .. CLEANED },
	{ "a false close", on_payload("close", refuse(false)), "close failed", WRITTEN .. CLEANED },
	{ "a raised close", on_payload("close", raise("boom")), "boom", WRITTEN .. CLEANED },
	{ "a refused rename", function(world) world.before.rename = refuse(nil, "denied") end, "denied", WRITTEN .. CLEANED },
	{ "a rename without a reason", function(world) world.before.rename = refuse(nil) end, "rename failed", WRITTEN .. CLEANED },
	-- Calls outside a local pcall reach the transaction's own.
	{ "a raised open", on_payload("open", raise("boom")), "boom", COPIED .. CLEANED },
	{ "a raised rename", function(world) world.before.rename = raise("boom") end, "boom", WRITTEN .. CLEANED },
}


helpers.describe("FileSystem.write refusals", function()
	helpers.it("rejects an unusable path with one diagnostic", function()
		World.with(function(world, fs)
			for index, path in ipairs({ "", 5, false }) do
				returns(pack(fs.write(path, "x")), false, "path must be a non-empty string")
				helpers.assert_eq(#world.log, index)
				helpers.assert_eq(world.log[index].level, "error")
			end
			helpers.assert_eq(world.take_trace(), "")
		end)
	end)

	for _, case in ipairs(REFUSED_CALLS) do
		helpers.it("keeps the old bytes after " .. case[1], function()
			replace(case[2], function(world, _, result, reports, owner)
				returns(result, false, case[3])
				helpers.assert_eq(world.take_trace(), case[4])
				helpers.assert_eq({ world.bytes("/w/a"), world.names("/w") }, { "old", "a,cwd,home" })
				helpers.assert_eq(reports, owner and "publication" or "error")
				if not owner then helpers.assert_contains(world.log[1].text, case[3]) end
			end)
		end)
	end

	helpers.it("refuses to write unlocked when the home folder is unknown", function()
		World.with(function(world, fs)
			world.file("/w/a", "old")
			world.home = false
			returns(pack(fs.write("/w/a", "new")), false,
				"HOME is not an absolute path; the cooperative write-lock directory is unknown")
			helpers.assert_eq({ world.bytes("/w/a"), world.take_trace(), world.levels() }, { "old", "", "error" })
		end)
	end)

	helpers.it("names the parent it could not create", function()
		World.with(function(world, fs)
			world.before.mkdir = refuse(nil, "denied")
			returns(pack(fs.write("/w/no/a", "x")), false,
				"cannot prepare parent directory '/w/no': cannot create parent directory '/w/no': denied")
			helpers.assert_eq(world.levels(), "error")
		end)
	end)

	helpers.it("reports a host that lost hs.fs right before the reservation", function()
		World.with(function(world, fs)
			world.file("/w/a", "old")
			local proofs, reports = 0, {}
			world.after.symlinkAttributes = function(path)
				if path == "/w/a" then proofs = proofs + 1 end
				if proofs == 3 then world.hs.fs = nil end
			end
			returns(pack(fs.write_reporting("/w/a", "new", function(category)
				reports[#reports + 1] = category
				world.hs.fs = world.fs
			end)), false, "hs.fs.mkdir is unavailable; exclusive staging is unsupported")
			helpers.assert_eq({ world.bytes("/w/a"), reports }, { "old", { "publication" } })
		end)
	end)
end)


helpers.describe("FileSystem.write staging identity", function()
	local function other_inode(world, path)
		local attributes = {}
		for name, value in pairs(world.nodes[path]) do attributes[name] = value end
		attributes.ino = attributes.ino + 1000
		return world.reply(attributes)
	end

	-- S2 before the copy, S3 and P2 when the copied payload is claimed, S4 and P3
	-- before the open, S5 and P4 after it, S6 and P5 before the rename. These
	-- refusals are not reported: the returned detail is the only witness.
	for _, case in ipairs({
		{ STAGE, 2, "staging directory identity changed", RESERVED .. RMDIR .. UNLOCK },
		{ STAGE, 3, "staging directory identity changed; " .. PENDING .. "staging payload identity is unavailable", COPIED .. UNLOCK },
		{ STAGE, 4, "staging identity changed before open", COPIED .. CLEANED },
		{ STAGE, 5, "staging directory identity changed", OPENED .. CLEANED },
		{ STAGE, 6, "staging identity changed before publication", WRITTEN .. CLEANED },
		{ PAYLOAD, 3, "staging identity changed before open", COPIED .. CLEANED },
		{ PAYLOAD, 4, "staging payload identity changed", OPENED .. CLEANED },
		{ PAYLOAD, 5, "staging identity changed before publication", WRITTEN .. CLEANED },
	}) do
		helpers.it("stops at proof " .. case[2] .. " of " .. case[1], function()
			World.with(function(world, fs)
				world.directory(World.LOCK_DIRECTORY)
				world.file("/w/a", "old")
				world.at_probe(case[1], case[2], other_inode)
				returns(pack(fs.write("/w/a", "new")), false, case[3])
				helpers.assert_eq(world.take_trace(), case[4])
				helpers.assert_eq(world.bytes("/w/a"), "old")
			end)
			-- The same refusal with a folder that cannot go: the log names the phase.
			World.with(function(world, fs)
				world.file("/w/a", "old")
				world.at_probe(case[1], case[2], other_inode)
				world.before.rmdir = refuse(nil, "denied")
				fs.write("/w/a", "new")
				helpers.assert_eq(world.levels(), "warn")
				helpers.assert_contains(world.log[1].text, "after staging identity failure — ")
			end)
		end)
	end

	helpers.it("needs an identity for a payload it created itself", function()
		World.with(function(world, fs)
			world.directory(World.LOCK_DIRECTORY)
			world.at_probe(PAYLOAD, 1, refuse(nil, "gone"))
			returns(pack(fs.write("/w/a", "new")), false, "staging payload identity is unavailable; "
				.. PENDING .. "staging payload identity is unavailable")
			helpers.assert_eq(world.take_trace(), RESERVED .. "open w " .. PAYLOAD .. "\n" .. UNLOCK)
		end)
	end)
end)


helpers.describe("FileSystem.write route proofs", function()
	local TARGET, MOVED = "symlink target changed: /w/link", "resolved target changed before publication"
	local function twice(reason) return reason .. "; " .. PENDING .. reason end
	-- The nth read of a parent link: { written, detail, bytes published, stage owed }.
	for nth, expected in ipairs({
		{ true, nil, "new", false }, { false, TARGET, nil, false }, { false, MOVED, nil, false },
		{ false, twice(TARGET), nil, true }, { false, twice(MOVED), nil, true },
		{ false, twice(TARGET), "old", true }, { false, twice(MOVED), "old", true },
		{ true, PENDING .. TARGET, "old", true }, { true, PENDING .. MOVED, "old", true },
	}) do
		helpers.it("notices a parent link retargeted before proof " .. nth, function()
			World.with(function(world, fs)
				world.directory("/w/old")
				world.directory("/w/new")
				world.link("/w/link", "/w/old")
				world.at_probe("/w/link", nth, function() world.nodes["/w/link"].target = "/w/new" end)
				returns(pack(fs.write("/w/link/file", "abc")), expected[1], expected[2])
				helpers.assert_eq(world.bytes("/w/new/file"), expected[3] == "new" and "abc" or nil)
				helpers.assert_eq(world.bytes("/w/old/file"), expected[3] == "old" and "abc" or nil)
				helpers.assert_eq(world.names("/w/old"):find("stage", 1, true) ~= nil, expected[4])
				-- One error for the refusal, one warning for the owed stage.
				local levels = (expected[1] and "" or "error") .. (expected[4] and (expected[1] and "warn" or ",warn") or "")
				helpers.assert_eq(world.levels(), levels)
				if expected[4] then
					world.nodes["/w/link"].target = "/w/old"
					returns(pack(fs.write("/w/link/file", "next")), true, nil)
					helpers.assert_eq(world.names("/w/old"), "file", "the owed stage is settled by the next write")
				end
			end)
		end)
	end

	helpers.it("names the phase in which a stage became owed", function()
		for nth, phase in pairs({
			[4] = "pre-publication revalidation failure", [6] = "post-publication revalidation failure",
			[8] = "successful publication",
		}) do
			World.with(function(world, fs)
				world.directory("/w/old")
				world.directory("/w/new")
				world.link("/w/link", "/w/old")
				world.at_probe("/w/link", nth, function() world.nodes["/w/link"].target = "/w/new" end)
				fs.write("/w/link/file", "abc")
				helpers.assert_contains(world.log[#world.log].text, "write(): ")
				helpers.assert_contains(world.log[#world.log].text, "after " .. phase .. " — ")
			end)
		end
	end)
end)


helpers.describe("FileSystem.write cleanup", function()
	for _, case in ipairs({
		{ "metadata seed failure", "cp", refuse("", 1), "metadata-preserving copy failed (status=nil, type=exit, rc=1)" },
		{ "metadata verification failure", "xattr_list", function(path)
			if World.readable(path) == PAYLOAD then return pack(nil) end
		end, "xattr list failed" },
		{ "metadata verification failure", "xattr_list", function(path)
			if World.readable(path) == PAYLOAD then return pack({ "extra" }) end
		end, "unexpected extended attribute appeared: extra" },
		{ "open failure", "open", function(path)
			if World.readable(path) == PAYLOAD then return pack(nil, "full") end
		end, "full" },
		{ "write failure", "write", refuse(nil, "full"), "full" }, { "close failure", "close", refuse(nil, "full"), "full" },
		{ "rename failure", "rename", refuse(nil, "full"), "full" }, { "unexpected error", "rename", raise("boom"), "boom" },
	}) do
		helpers.it("adds the owed stage to a " .. case[1], function()
			replace(function(world)
				world.before.xattr_get = refuse("value")
				world.before[case[2]] = function(path, ...)
					if world.readable(path) ~= "LOCK" then return case[3](path, ...) end
				end
				world.before.rmdir = refuse(nil, "denied")
			end, function(world, _, result, reports, owner)
				returns(result, false, case[4] .. "; " .. PENDING .. "denied")
				local late = case[1] == "unexpected error"
				helpers.assert_eq(reports, owner and (late and "cleanup,publication" or "publication,cleanup")
					or (late and "warn,error" or "error,warn"))
				if not owner then
					helpers.assert_contains(world.log[late and 1 or 2].text, "write(): ")
					helpers.assert_contains(world.log[late and 1 or 2].text, "after " .. case[1] .. " — denied")
				end
				helpers.assert_eq(world.bytes("/w/a"), "old")
			end)
		end)
	end

	helpers.it("keeps a published file and never unlinks the payload it consumed", function()
		replace(function(world)
			world.after.rename = function(path) world.file(path, "foreign") end
		end, function(world, _, result, reports, owner)
			returns(result, true, PENDING .. "Directory not empty")
			helpers.assert_eq({ world.bytes("/w/a"), world.bytes(world.stage("/w/a", 1) .. "/payload") }, { "new", "foreign" })
			helpers.assert_eq(reports, owner and "cleanup" or "warn")
		end)
	end)

	helpers.it("owes the stage when the cleanup itself raises", function()
		replace(function(world)
			world.before.rename = function()
				world.nodes["/w/a"] = nil
				require("core.fs.engine.dir").try_entries = raise("listing raised")
				error("boom", 0)
			end
		end, function(world, _, result, reports, owner)
			returns(result, false, "boom; " .. PENDING .. "listing raised")
			if not owner then
				helpers.assert_contains(world.log[1].text, "write(): ")
				helpers.assert_contains(world.log[1].text, "after unexpected cleanup error — listing raised")
			end
			helpers.assert_eq(reports, owner and "cleanup,publication,publication" or "warn,error,error")
		end)
	end)
end)


helpers.describe("FileSystem.write lock release", function()
	helpers.it("names the resolved destination whose lock it could not settle", function()
		for _, case in ipairs({ { "write", refuse(nil, "close refused"), "error", true }, { "write", nil, "warn" },
			{ "create_if_absent", refuse(nil, "close refused"), "error", true }, { "create_if_absent", nil, "warn" } }) do
			World.with(function(world, fs)
				world.directory("/w/real")
				world.link("/w/link", "/w/real")
				world.before.unlock = refuse(nil, "unlock refused")
				world.before.close = function(path)
					if case[2] and world.readable(path) == "LOCK" then return case[2]() end
				end
				fs[case[1]]("/w/link/a", "new")
				helpers.assert_eq(world.levels(), case[3])
				helpers.assert_contains(world.log[1].text, "'/w/real/a'")
			end, { held = case[4] })
		end
	end)

	helpers.it("reports a lock it could not release, and only warns about a partial release", function()
		replace(function(world)
			world.before.unlock = refuse(nil, "unlock refused")
			world.before.close = function(path)
				if world.readable(path) == "LOCK" then return world.reply(nil, "close refused") end
			end
		end, function(world, _, result, reports, owner)
			returns(result, false, "unlock failed (unlock refused); close failed (close refused)")
			helpers.assert_eq({ world.bytes("/w/a"), reports }, { "new", owner and "publication" or "error" })
		end, { held = true })
		replace(function(world) world.before.unlock = refuse(nil, "unlock refused") end, function(world, _, result, reports, owner)
			returns(result, true, nil)
			helpers.assert_eq({ world.bytes("/w/a"), reports }, { "new", owner and "cleanup" or "warn" })
		end)
	end)
end)

return true
