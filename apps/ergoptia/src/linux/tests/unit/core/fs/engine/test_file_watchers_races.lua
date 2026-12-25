--- tests/unit/core/fs/engine/test_file_watchers_races.lua

--- ==============================================================================
--- MODULE: File Watchers Races Tests (Linux)
--- DESCRIPTION:
--- What core/fs/engine/file_watchers.lua does when a file moves, a watch fails or
--- the driver stops while the personal folder is being read again, and what it
--- must not do: read a tree that did not change, or count one file twice.
---
--- FEATURES & RATIONALE:
--- 1. The event arrives from inside the start of another watch, the only instant
---    at which libuv can deliver one while the tree is read.
--- ==============================================================================

local helpers = require("tests.helpers")
local luv = require("luv")
local Tree = require("tests.support.core.fs.watched_tree")

local EDIT, MOVE = { change = true }, { rename = true }
local WHOLE = { ".", "p", "p/a.toml", "p/sub", "p/sub/b.toml" }
local with_personal = Tree.run_personal

--- Runs a callback once, when a watch starts on a path.
--- @param world table
--- @param name string
--- @param callback function Receives the handle.
local function when_starting(world, name, callback)
	world.on_start = function(path, handle)
		if path ~= world.at(name) then return end
		world.on_start = nil
		return callback(handle)
	end
end

helpers.describe("file watchers: an event while the tree is read", function()
	helpers.it("reads the tree again when a watched folder gains a file meanwhile", function()
		with_personal(nil, function(world)
			world.write("p/c.toml")
			when_starting(world, "p/c.toml", function()
				world.write("p/late.toml")
				world.emit("p", "late.toml", MOVE)
			end)
			world.emit("p", "c.toml", MOVE)
			helpers.assert_eq({ world.settle(), world.armed() }, { 0, WHOLE }, "the edit waits for the folder to be quiet")
			helpers.assert_eq(world.settle(), 1)
			helpers.assert_eq(world.armed(), { ".", "p", "p/a.toml", "p/c.toml", "p/late.toml", "p/sub", "p/sub/b.toml" })
		end)
	end)

	helpers.it("binds the parent again when its watch fails meanwhile", function()
		with_personal(nil, function(world)
			world.write("p/c.toml")
			when_starting(world, "p/c.toml", function() world.handle("").fire("EIO", nil, nil) end)
			world.emit("p", "c.toml", MOVE)
			world.settle()
			world.pump(500)
			helpers.assert_eq(world.armed(), { ".", "p", "p/a.toml", "p/c.toml", "p/sub", "p/sub/b.toml" })
			helpers.assert_eq({ world.settle(), world.settle() }, { 1, 0 })
		end)
	end)

	helpers.it("forgets everything when it is stopped by a watch that then speaks", function()
		with_personal(nil, function(world)
			world.write("p/c.toml")
			when_starting(world, "p/c.toml", function(handle)
				world.watcher.stop()
				handle.fire(nil, nil, EDIT)
			end)
			world.emit("p", "c.toml", MOVE)
			world.settle()
			local warned = #world.logged("warn")
			world.start({ hotstrings_dir = world.at("p/sub") })
			helpers.assert_eq({ world.settle(), warned }, { 0, 0 })
		end)
	end)
end)

helpers.describe("file watchers: coverage that comes back", function()
	helpers.it("reads the folder once more when a file left while it was refused", function()
		with_personal(nil, function(world)
			world.write("p/c.toml")
			when_starting(world, "p/c.toml", function() return "refuse", nil, "ENOSPC" end)
			world.emit("p", "c.toml", MOVE)
			helpers.assert_eq({ world.settle(), #world.logged("warn") }, { 1, 1 })
			world.remove("p/c.toml"); world.remove("p/a.toml")
			world.pump(500)
			helpers.assert_eq({ world.armed(), world.settle(), world.settle() }, { { ".", "p", "p/sub", "p/sub/b.toml" }, 1, 0 })
		end)
	end)

	helpers.it("asks again for a parent it could not read, and keeps the folder meanwhile", function()
		local refused = true
		with_personal({ luv = { fs_lstat = function(path)
			if refused and not path:find("/p", 1, true) then return nil, "EACCES", "EACCES" end
			return luv.fs_lstat(path)
		end } }, function(world)
			helpers.assert_eq(world.armed(), { "p", "p/a.toml", "p/sub", "p/sub/b.toml" })
			refused = false
			world.pump(500)
			helpers.assert_eq({ world.armed(), world.settle() }, { WHOLE, 0 })
		end)
	end)

	helpers.it("says the same refusal again in a new session", function()
		Tree.run({ backend = "luv" }, function(world)
			for session = 1, 2 do
				world.start({ personal_dir = world.at("absent") })
				world.pump(500)
				helpers.assert_eq(#world.logged("warn"), session)
				world.watcher.stop()
			end
		end)
	end)

	helpers.it("asks a refused close again when it stops a second time", function()
		with_personal(nil, function(world)
			world.on_close = function() return false end
			helpers.assert_eq(world.watcher.stop(), false)
			world.on_close = nil
			helpers.assert_eq({ world.watcher.stop(), world.armed() }, { true, {} })
		end)
	end)
end)

helpers.describe("file watchers: one edit seen twice", function()
	helpers.it("is one file, whether its folder or its own watch tells", function()
		Tree.run({ backend = "luv" }, function(world)
			world.mkdir("h")
			for _, name in ipairs({ "a", "b", "c" }) do world.write("h/" .. name .. ".toml") end
			world.start({ hotstrings_dir = world.at("h") })
			-- libuv names a watched file by its own basename.
			for _, name in ipairs({ "a.toml", "b.toml", "c.toml" }) do
				world.emit("h", name, EDIT); world.emit("h/" .. name, name, EDIT)
			end
			helpers.assert_eq(world.settle(), 1, "three files are still an edit, not a synchronisation")
			helpers.assert_contains(world.logged("info")[2], "3 file(s)")
		end)
	end)
end)

helpers.describe("file watchers: what polling does not repeat", function()
	--- Counts the folders luaposix lists.
	local function counting(world, listed)
		return function(path)
			listed[#listed + 1] = path
			local names, request = { ".", ".." }, luv.fs_scandir(path)
			if not request then return nil, "ENOENT" end
			for name in luv.fs_scandir_next, request do names[#names + 1] = name end
			return names, world
		end
	end

	helpers.it("reads the tree once, and again only when a folder changed", function()
		local listed = {}
		with_personal({ backend = "posix", posix = { dir = counting(nil, listed) }, prepare = function(world)
			for _, name in ipairs({ "p", "p/sub" }) do world.date(name, 100) end
		end }, function(world)
			helpers.assert_eq(#listed, 2)
			for _ = 1, 4 do world.pump(500) end
			helpers.assert_eq(#listed, 2, "nothing changed")
			world.date("p/a.toml", 200)
			world.pump(0)
			helpers.assert_eq({ world.settle(), #listed }, { 1, 2 }, "an edited file is still the same file")
			world.date("p", 200)
			world.pump(0)
			helpers.assert_eq({ world.settle(), #listed }, { 1, 4 })
		end)
	end)

	helpers.it("takes the first date it can read as the starting point", function()
		local refused = true
		Tree.run({ backend = "posix", posix = { stat = function(path)
			local stat = luv.fs_lstat(path)
			if not stat then return nil end
			if refused and path:find("a.toml", 1, true) then return nil end
			return { type = stat.type, mtime = stat.mtime }
		end } }, function(world)
			world.mkdir("h"); world.write("h/a.toml")
			local popen = io.popen
			io.popen = function(command, ...)
				if refused and command:find("a.toml", 1, true) then return nil end
				return popen(command, ...)
			end
			local ok, err = pcall(function()
				world.start({ hotstrings_dir = world.at("h") })
				world.pump(0); refused = false; world.pump(0); world.pump(0)
				helpers.assert_eq(world.settle(), 0)
				world.date("h/a.toml", 200)
				world.pump(0)
				helpers.assert_eq(world.settle(), 1)
			end)
			io.popen = popen
			if not ok then error(err, 0) end
		end)
	end)
end)

helpers.describe("file watchers: the programs it asks", function()
	helpers.it("are closed each time, and never write on the driver's own output", function()
		Tree.run({ backend = "shell" }, function(world)
			world.mkdir("h"); world.write("h/a.toml")
			local popen, opened, closed, noise = io.popen, 0, 0, ""
			io.popen = function(command, ...)
				opened = opened + 1
				local pipe = popen("{ " .. command .. "; } 2>&1", ...)
				return { read = function(_, ...)
					local answer = pipe:read(...)
					if answer and answer:find("No such file", 1, true) then noise = noise .. answer end
					return answer
				end, close = function() closed = closed + 1; return pipe:close() end }
			end
			local ok, err = pcall(function()
				world.start({ hotstrings_dir = world.at("h") })
				world.remove("h/a.toml")
				world.pump(0)
			end)
			io.popen = popen
			if not ok then error(err, 0) end
			helpers.assert_eq({ closed, noise }, { opened, "" })
			helpers.assert_true(opened >= 3, "a folder, its listing and a date")
		end)
	end)
	helpers.it("keep to themselves why a personal folder cannot be read", function()
		Tree.run({ backend = "shell" }, function(world)
			local Shell = require("core.process.adapters.shell_runner")
			local checked, noise, asked = Shell.exec_checked, "", 0
			Shell.exec_checked = function(command, ...)
				local errors = os.tmpname()
				asked = asked + 1
				local results = { checked("{ " .. command .. "; } 2>" .. errors, ...) }
				local file = assert(io.open(errors, "rb"))
				noise = noise .. file:read("*a")
				file:close()
				os.remove(errors)
				return unpack(results, 1, 5)
			end
			local ok, err = pcall(world.start, { personal_dir = world.at("gone") })
			Shell.exec_checked = checked
			if not ok then error(err, 0) end
			helpers.assert_true(asked > 0, "the missing folder was asked for")
			helpers.assert_eq(noise, "")
		end)
	end)

	helpers.it("prove nothing when they cannot run", function()
		Tree.run({ backend = "shell" }, function(world)
			world.mkdir("dev")
			local popen = io.popen
			io.popen = function() return nil end
			local ok, err = pcall(world.start, { base_dir = world.root, source_dirs = { world.at("dev") }, on_source_change = function() end })
			io.popen = popen
			helpers.assert_eq(ok, false)
			helpers.assert_contains(err, "Developer source tree is not a folder")
		end)
	end)
end)
