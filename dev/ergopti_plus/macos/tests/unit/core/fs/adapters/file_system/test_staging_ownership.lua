--- tests/unit/core/fs/adapters/file_system/test_staging_ownership.lua

--- ==============================================================================
--- MODULE: FileSystem Staging Ownership
--- DESCRIPTION:
--- A stage is removed only while its directory and payload are still the inodes
--- this process created. What cannot be removed is owed: the next write settles
--- it first, or refuses. Without that, one refused removal either deletes
--- another process's file or fills the user's folder with stages.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.fs.memory_world")

local returns = World.assert_returns
local pack = table.pack
local refuse, raise = World.refuse, World.raise

local STAGE, PAYLOAD = "/w/a.STAGE1", "/w/a.STAGE1/payload"
local PENDING = "prior staging cleanup remains pending: "
local LOCKED = "open a+ LOCK\nlock LOCK\n"
local RESERVED = LOCKED .. "mkdir " .. STAGE .. "\n"
local WRITTEN = RESERVED .. "open w " .. PAYLOAD .. "\nwrite 3 " .. PAYLOAD .. "\n"
local LINKED = WRITTEN .. "link " .. PAYLOAD .. " /w/a\n"
local REMOVED, RMDIR, UNLOCK = "remove " .. PAYLOAD .. "\n", "rmdir " .. STAGE .. "\n", "unlock LOCK"

local function create(arrange, check, options)
	World.with(function(world, fs)
		world.directory(World.LOCK_DIRECTORY)
		arrange(world)
		check(world, fs, pack(fs.create_if_absent("/w/a", "abc")))
	end, options)
end

--- Answers one lstat with the real attributes of another inode.
local function other_inode(world, path)
	local attributes = {}
	for name, value in pairs(world.nodes[path]) do attributes[name] = value end
	attributes.ino = attributes.ino + 1000
	return world.reply(attributes)
end


--- Alters every lstat answer about one path, from the first one.
local function always(path, field, value)
	return function(world)
		world.after.symlinkAttributes = function(reached, result)
			if world.readable(reached) == path and type(result[1]) == "table" then result[1][field] = value end
		end
	end
end

local function first(path, ...)
	local reply = refuse(...)
	return function(world) world.at_probe(path, 1, reply) end
end

local function odd(path)
	return function(world)
		world.at_probe(path, 1, function(_, reached)
			local node = world.nodes[reached]
			return world.reply({ mode = node.mode, dev = node.dev, ino = node.ino }, "odd")
		end)
	end
end

local function other_mode(path)
	return function(world)
		world.at_probe(path, 1, function(_, reached)
			return world.reply({ mode = "socket", dev = world.nodes[reached].dev, ino = world.nodes[reached].ino })
		end)
	end
end


helpers.describe("FileSystem staging identity", function()
	-- The nth proof of the stage folder (S) or of its payload (P), in order:
	-- S2 before the open, S3 and P1 at the capture, S4 and P2 before the link,
	-- S5 and P3 before the unlink, S6 before the rmdir.
	for _, case in ipairs({
		{ STAGE, 2, false, "staging directory identity changed", RESERVED .. RMDIR .. UNLOCK },
		{ STAGE, 3, false, PENDING .. "staging payload identity is unavailable",
			RESERVED .. "open w " .. PAYLOAD .. "\n" .. UNLOCK },
		{ STAGE, 4, false, "staging identity changed before publication", WRITTEN .. REMOVED .. RMDIR .. UNLOCK },
		{ PAYLOAD, 2, false, "staging identity changed before publication", WRITTEN .. REMOVED .. RMDIR .. UNLOCK },
		{ STAGE, 5, true, PENDING .. "staging directory identity changed", LINKED .. UNLOCK },
		{ PAYLOAD, 3, true, PENDING .. "staging payload identity changed", LINKED .. UNLOCK },
		{ STAGE, 6, true, PENDING .. "staging directory identity changed", LINKED .. REMOVED .. UNLOCK },
	}) do
		helpers.it("stops at proof " .. case[2] .. " of " .. case[1], function()
			create(function(world) world.at_probe(case[1], case[2], other_inode) end, function(world, _, result)
				returns(result, case[3], case[3] and "created" or "error", case[4])
				helpers.assert_eq(world.take_trace(), case[5])
				local owed = case[4]:sub(1, #PENDING) == PENDING
				helpers.assert_eq(world.levels(), owed and "warn" or "")
				helpers.assert_eq(world.nodes["/w/a"] ~= nil, case[3])
			end)
		end)
	end

	for _, target in ipairs({
		{ STAGE, "staging directory identity changed", RESERVED .. UNLOCK },
		{ PAYLOAD, "staging payload identity is unavailable", RESERVED .. "open w " .. PAYLOAD .. "\n" .. UNLOCK },
	}) do
		for label, arrange in pairs({
			["no attributes"] = first(target[1], nil), ["attributes with an error"] = odd(target[1]),
			["another type"] = other_mode(target[1]),
			["no device"] = always(target[1], "dev", nil), ["no inode"] = always(target[1], "ino", nil),
			["a text device"] = always(target[1], "dev", "7"), ["a text inode"] = always(target[1], "ino", "8"),
			["a fractional device"] = always(target[1], "dev", 7.5), ["a fractional inode"] = always(target[1], "ino", 8.5),
		}) do
			helpers.it("owns nothing at " .. target[1] .. " with " .. label, function()
				create(arrange, function(world, _, result)
					returns(result, false, "error", PENDING .. target[2])
					helpers.assert_eq(world.take_trace(), target[3])
				end)
			end)
		end
	end

	helpers.it("never takes a second inode, a second device or another type for its own", function()
		for _, change in ipairs({ { "ino", 1 }, { "dev", 1 }, { "mode", "socket" } }) do
			for _, path in ipairs({ STAGE, PAYLOAD }) do
				create(function(world)
					world.after.link = function()
						local node = world.nodes[path == STAGE and world.stage("/w/a", 1) or world.stage("/w/a", 1) .. "/payload"]
						node[change[1]] = change[2]
					end
				end, function(world, _, result)
					helpers.assert_eq({ result[1], result[2] }, { true, "created" })
					helpers.assert_eq(result[3], PENDING .. "staging "
						.. (path == STAGE and "directory" or "payload") .. " identity changed")
					helpers.assert_eq(world.take_trace(), LINKED .. UNLOCK)
				end)
			end
		end
	end)
end)


helpers.describe("FileSystem staging of an unopened payload", function()
	helpers.it("leaves a payload it never opened", function()
		for _, arrange in ipairs({
			function(world)
				world.before.open = function(path)
					if world.readable(path) == PAYLOAD then world.file(path, "foreign"); return world.reply(nil, "denied") end
				end
			end,
			function(world)
				world.before.open = function(path)
					if world.readable(path) == PAYLOAD then return world.reply(nil, "denied") end
				end
				world.at_probe(PAYLOAD, 1, refuse(5))
			end,
		}) do
			create(arrange, function(world, _, result)
				returns(result, false, "error", PENDING .. "unowned staging payload remains")
				helpers.assert_eq(world.take_trace(), RESERVED .. UNLOCK)
			end)
		end
	end)
end)


local function deny(operation, answer)
	return function(world)
		world.before[operation] = function(path)
			if world.readable(path) ~= "LOCK" then return answer(path) end
		end
	end
end

--- Leaves one owed stage, then lets a scenario refuse its settlement.
local function owing(scenario, options)
	create(deny("remove", refuse(nil, "denied")), function(world, fs)
		world.before = {}
		world.take_trace()
		world.log = {}
		scenario(world, fs)
	end, options)
end


helpers.describe("FileSystem staging debt", function()
	for _, case in ipairs({
		{ "remove", refuse(nil, "denied"), "denied", LINKED .. UNLOCK },
		{ "remove", refuse(false), "false", LINKED .. UNLOCK },
		{ "remove", refuse("yes"), "yes", LINKED .. UNLOCK },
		{ "remove", raise("boom"), "boom", LINKED .. UNLOCK },
		{ "rmdir", refuse(nil, "denied"), "denied", LINKED .. REMOVED .. UNLOCK },
		{ "rmdir", refuse(false), "false", LINKED .. REMOVED .. UNLOCK },
		{ "rmdir", refuse("yes"), "yes", LINKED .. REMOVED .. UNLOCK },
		{ "rmdir", raise("boom"), "boom", LINKED .. REMOVED .. UNLOCK },
	}) do
		helpers.it("keeps the creation and owes the stage after a " .. case[1] .. " answering " .. case[3], function()
			create(deny(case[1], case[2]), function(world, fs, result)
				returns(result, true, "created", PENDING .. case[3])
				helpers.assert_eq(world.take_trace(), case[4])
				helpers.assert_eq(world.levels(), "warn")
				helpers.assert_contains(world.log[1].text, "create_if_absent(): ")
				helpers.assert_contains(world.log[1].text, "after transaction cleanup — " .. case[3])
				-- The next creation settles it first, and only once.
				world.before = {}
				returns(pack(fs.create_if_absent("/w/b", "abc")), true, "created", nil)
				local settled = LOCKED .. (case[1] == "remove" and REMOVED or "") .. RMDIR .. UNLOCK .. "\n"
				helpers.assert_eq(world.take_trace():sub(1, #settled + #LOCKED + 6), settled .. LOCKED .. "mkdir ")
				returns(pack(fs.create_if_absent("/w/c", "abc")), true, "created", nil)
				helpers.assert_eq(world.levels(), "warn,info")
				helpers.assert_contains(world.log[2].text, "create_if_absent(): ")
				helpers.assert_eq(world.names("/w"), "a,b,c,cwd,home")
			end)
		end)
	end

	helpers.it("names the stage it keeps when the rmdir port is missing", function()
		create(function(world) world.hs.fs.rmdir = nil end, function(world, _, result)
			helpers.assert_eq({ result[1], world.readable(result[3]) }, { true,
				PENDING .. "hs.fs.rmdir is unavailable; staging lock retained at " .. STAGE })
		end)
	end)

	helpers.it("turns an unclean refusal into an error", function()
		create(function(world)
			deny("remove", refuse(nil, "denied"))(world)
			world.before.link = function() world.file("/w/a", "winner") end
		end, function(world, _, result)
			returns(result, false, "error", PENDING .. "denied")
			helpers.assert_eq(world.bytes("/w/a"), "winner")
		end)
	end)

	helpers.it("refuses every later write while the stage is still owed", function()
		owing(function(world, fs)
			world.before.lock = refuse(nil, "busy")
			returns(pack(fs.create_if_absent("/w/b", "abc")), false, "error", PENDING .. "busy")
			returns(pack(fs.write("/w/b", "abc")), false, PENDING .. "busy")
			helpers.assert_eq(world.levels(), "error,error")
			helpers.assert_contains(world.log[1].text, "create_if_absent(): " .. PENDING .. "busy")
			helpers.assert_eq(world.take_trace(), "open a+ LOCK\nopen a+ LOCK")
			world.before.lock = nil
			world.before.remove = refuse(nil, "denied again")
			returns(pack(fs.write("/w/b", "abc")), false, PENDING .. "denied again")
			helpers.assert_eq(world.take_trace(), LOCKED .. UNLOCK)
			helpers.assert_eq(world.levels(), "error,error,warn")
			helpers.assert_contains(world.log[3].text, "after retry — denied again")
			world.before.remove = nil
			returns(pack(fs.write("/w/b", "abc")), true, nil)
			helpers.assert_eq(world.names("/w"), "a,b,cwd,home")
		end)
	end)
end)


helpers.describe("FileSystem staging debt lock", function()
	helpers.it("continues after a partial release of the settled lock, and says so", function()
		owing(function(world, fs)
			world.before.unlock = function() world.before.unlock = nil; return world.reply(nil, "unlock refused") end
			returns(pack(fs.create_if_absent("/w/b", "abc")), true, "created", nil)
			helpers.assert_eq(world.levels(), "warn,info")
			helpers.assert_contains(world.log[1].text, "unlock refused")
			helpers.assert_contains(world.log[1].text, "create_if_absent(): ")
		end)
	end)

	for _, case in ipairs({
		{ false, "prior staging cleanup settled but its cooperative lock release failed: ", "error" },
		{ true, PENDING, "warn,error" },
	}) do
		helpers.it("stops when the settlement cannot release its lock, stage still owed=" .. tostring(case[1]), function()
			owing(function(world, fs)
				world.before.unlock, world.before.close = refuse(nil, "unlock refused"), refuse(nil, "close refused")
				if case[1] then world.before.remove = refuse(nil, "denied") end
				local detail = case[2] .. "unlock failed (unlock refused); close failed (close refused)"
				returns(pack(fs.create_if_absent("/w/b", "abc")), false, "error", detail)
				helpers.assert_eq(world.levels(), case[3])
				helpers.assert_contains(world.log[#world.log].text, "create_if_absent(): " .. detail)
				helpers.assert_eq(world.bytes("/w/b"), nil)
			end, { held = true })
		end)
	end
end)


helpers.describe("FileSystem.create_if_absent unexpected endings", function()
	local function listing_raises()
		require("core.fs.engine.dir").try_entries = function() error("listing raised", 0) end
	end

	helpers.it("reports an error raised before any stage", function()
		create(listing_raises, function(world, _, result)
			returns(result, false, "error", "listing raised")
			helpers.assert_eq({ world.levels(), world.take_trace() }, { "error", "" })
		end)
	end)

	helpers.it("cleans the stage after an error raised with one", function()
		create(function(world)
			world.after.close = function(path)
				if world.readable(path) == "LOCK" then return end
				local Dir = require("core.fs.engine.dir")
				local listed = Dir.try_entries
				Dir.try_entries = function() Dir.try_entries = listed; error("listing raised", 0) end
			end
		end, function(world, _, result)
			returns(result, false, "error", "listing raised")
			helpers.assert_eq(world.take_trace(), WRITTEN .. REMOVED .. RMDIR .. UNLOCK)
		end)
	end)

	helpers.it("keeps the raised error beside the stage it could not clean", function()
		create(function(world)
			world.after.close = function(path) if world.readable(path) ~= "LOCK" then listing_raises() end end
		end, function(world, _, result)
			returns(result, false, "error", "listing raised; " .. PENDING .. "listing raised")
			helpers.assert_eq(world.levels(), "warn,error,error")
			helpers.assert_eq(world.take_trace(), WRITTEN .. UNLOCK)
		end)
	end)

	helpers.it("owes the stage when the cleanup itself raises", function()
		create(function(world)
			world.after.link = function() world.nodes["/w/a"] = nil; listing_raises() end
		end, function(world, _, result)
			returns(result, true, "created", PENDING .. "listing raised")
			helpers.assert_eq(world.levels(), "warn,error")
			helpers.assert_contains(world.log[1].text, "after unexpected cleanup error — listing raised")
			helpers.assert_contains(world.log[1].text, "create_if_absent(): ")
		end)
	end)

	helpers.it("keeps the first owner of a stage when the log itself raises", function()
		create(function(world)
			world.before.rmdir = refuse(nil, "denied")
			require("core.logger.engine.logger").warn = raise("log full")
		end, function(world, _, result)
			returns(result, true, "created", PENDING .. "another cleanup owner is retained")
			helpers.assert_eq(world.levels(), "error")
		end)
	end)

	helpers.it("reports a lock it could not release, and only warns about a partial release", function()
		create(function(world)
			world.before.unlock = refuse(nil, "unlock refused")
			world.before.close = function(path)
				if world.readable(path) == "LOCK" then return world.reply(nil, "close refused") end
			end
		end, function(world, _, result)
			returns(result, false, "error", "unlock failed (unlock refused); close failed (close refused)")
			helpers.assert_eq({ world.levels(), world.bytes("/w/a") }, { "error", "abc" })
			helpers.assert_contains(world.log[1].text, "/w/a")
		end, { held = true })
		create(function(world) world.before.unlock = refuse(nil, "unlock refused") end, function(world, _, result)
			returns(result, true, "created", nil)
			helpers.assert_eq(world.levels(), "warn")
			helpers.assert_contains(world.log[1].text, "/w/a")
		end)
	end)
end)

return true
