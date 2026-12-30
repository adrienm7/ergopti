--- tests/unit/core/fs/engine/test_file_watchers_polling.lua

--- ==============================================================================
--- MODULE: File Watchers Polling Tests (Linux)
--- DESCRIPTION:
--- How core/fs/engine/file_watchers.lua notices an edit on a host without
--- inotify: with luaposix, or with the system's own programs. Timestamps are
--- set by the test, so an edit is a new date and nothing waits for a clock.
---
--- FEATURES & RATIONALE:
--- 1. Every case runs on both hosts unless it names the one it is about; the
---    program answers are those of the real `date`, `ls`, `stat` and `test`.
--- 2. A date going back counts as an edit: a restored backup is a change.
--- ==============================================================================

local helpers = require("tests.helpers")
local luv = require("luv")
local Tree = require("tests.support.core.fs.watched_tree")

--- Runs a case once per host without inotify.
--- @param body function Receives the world and the host name.
local function on_each_host(body)
	for _, host in ipairs({ "posix", "shell" }) do
		Tree.run({ backend = host }, function(world) body(world, host) end)
	end
end

--- The reloads one poll and one settle make.
--- @param world table
--- @return number
local function polled(world)
	world.pump(0)
	return world.settle()
end

helpers.describe("file watchers without inotify: hotstrings", function()
	helpers.it("reloads once for a TOML whose date moved either way, and for no other file", function()
		on_each_host(function(world, host)
			world.mkdir("h"); world.write("h/it's a.toml", 100); world.write("h/b.toml", 100); world.write("h/note.txt", 100)
			world.start({ hotstrings_dir = world.at("h") })
			helpers.assert_eq(world.watcher.has_inotify(), false)
			helpers.assert_contains(world.logged("success")[1], "2 handle(s)")
			helpers.assert_eq(polled(world), 0, host)
			world.date("h/note.txt", 200)
			helpers.assert_eq(polled(world), 0, host)
			world.date("h/it's a.toml", 200)
			helpers.assert_eq({ polled(world), polled(world) }, { 1, 0 }, host)
			helpers.assert_contains(world.logged("info")[2], "1 file(s): it's a.toml")
			world.date("h/it's a.toml", 50)
			helpers.assert_eq(polled(world), 1, host .. ": an older date")
			world.date("h/b.toml", 100.5)
			helpers.assert_eq(polled(world), 1, host .. ": a date within the same second")
		end)
	end)

	helpers.it("waits for the bulk window when many files moved in one poll", function()
		on_each_host(function(world, host)
			world.mkdir("h")
			for index = 1, 4 do world.write("h/" .. index .. ".toml") end
			world.start({ hotstrings_dir = world.at("h") })
			for index = 1, 4 do world.date("h/" .. index .. ".toml", 200) end
			world.pump(0)
			helpers.assert_eq({ world.pump(500), world.pump(2500) }, { 0, 1 }, host)
		end)
	end)

	helpers.it("ignores a file that went away, and takes its first readable date as the reference", function()
		on_each_host(function(world, host)
			world.mkdir("h"); world.write("h/a.toml", 100)
			world.start({ hotstrings_dir = world.at("h") })
			world.remove("h/a.toml")
			helpers.assert_eq(polled(world), 0, host)
			world.write("h/a.toml", 100)
			helpers.assert_eq(polled(world), 0, host .. ": the same date again")
			world.date("h/a.toml", 101)
			helpers.assert_eq(polled(world), 1, host)
		end)
		Tree.run({ backend = "shell" }, function(world)
			world.mkdir("h"); world.link("../later", "h/a.toml")
			world.start({ hotstrings_dir = world.at("h") })
			helpers.assert_eq(polled(world), 0)
			world.write("later", 100)
			helpers.assert_eq(polled(world), 0, "a first date is no edit")
			world.date("later", 101)
			helpers.assert_eq(polled(world), 1)
		end)
	end)
end)

helpers.describe("file watchers without inotify: when it polls", function()
	helpers.it("reads no date while keys arrive, and fires a reload already due", function()
		on_each_host(function(world, host)
			world.mkdir("h"); world.write("h/a.toml"); world.write("h/b.toml")
			world.start({ hotstrings_dir = world.at("h") })
			world.date("h/a.toml", 200)
			world.pump(0)
			world.quiet = false
			world.date("h/b.toml", 200)
			helpers.assert_eq({ world.pump(500), world.pump(500), world.pump(500) }, { 1, 1, 1 }, host)
			world.quiet = true
			helpers.assert_eq(polled(world), 1, host)
		end)
	end)

	helpers.it("asks the keyboard by default, again after a stop", function()
		local Activity = require("core.events.input_activity")
		local Monotonic = require("core.logger.engine.monotonic")
		Tree.run({ backend = "posix" }, function(world)
			world.mkdir("h"); world.write("h/a.toml")
			world.start({ hotstrings_dir = world.at("h") })
			world.watcher.stop()
			world.watcher.start({ hotstrings_dir = world.at("h"), on_reload = function() world.reloads = world.reloads + 1 end })
			world.date("h/a.toml", 200)
			-- A press dated ahead of the clock keeps the keyboard busy for the case.
			Activity.note_press(Monotonic.now_ms() + 1e6)
			local ok, busy = pcall(polled, world)
			Activity._reset()
			assert(ok, busy)
			helpers.assert_eq({ busy, polled(world) }, { 0, 1 })
		end)
	end)

	helpers.it("polls nothing once stopped", function()
		on_each_host(function(world, host)
			world.mkdir("h"); world.write("h/a.toml"); world.mkdir("b")
			world.start({ hotstrings_dir = world.at("h") })
			helpers.assert_eq(world.watcher.stop(), true)
			world.start({ base_dir = world.at("b") })
			world.date("h/a.toml", 200)
			helpers.assert_eq(polled(world), 0, host)
		end)
	end)
end)

helpers.describe("file watchers without inotify: project and developer sources", function()
	helpers.it("notices an edited .lua and a changed folder, and no edit of another file", function()
		on_each_host(function(world, host)
			world.mkdir("b"); world.write("b/init.lua"); world.write("b/a.toml"); world.date("b", 100)
			world.start({ base_dir = world.at("b") })
			helpers.assert_contains(world.logged("success")[1], "2 handle(s)")
			world.date("b/a.toml", 200)
			helpers.assert_eq(polled(world), 0, host)
			world.date("b/init.lua", 200)
			helpers.assert_eq({ polled(world), polled(world) }, { 1, 0 }, host)
			world.date("b", 200)
			helpers.assert_eq({ polled(world), polled(world) }, { 1, 0 }, host)
		end)
	end)

	helpers.it("restarts for an edited source at any depth", function()
		on_each_host(function(world, host)
			world.mkdir("code"); world.mkdir("code/deep"); world.write("code/deep/b.lua"); world.write("code/deep/c.txt")
			world.date("code/deep", 100); world.date("code", 100)
			world.start({ source_dirs = { world.at("code") }, base_dir = world.at("absent"),
				on_source_change = function() world.sources = world.sources + 1 end })
			helpers.assert_contains(world.logged("success")[1], "3 handle(s)")
			helpers.assert_eq(polled(world), 0, host)
			world.date("code/deep/b.lua", 200)
			helpers.assert_eq({ polled(world), world.sources }, { 0, 1 }, host)
			world.date("code/deep/c.txt", 200)
			helpers.assert_eq({ polled(world), world.sources }, { 0, 1 }, host)
			world.date("code/deep", 200)
			helpers.assert_eq({ polled(world), world.sources }, { 1, 1 }, host .. ": a folder is no source file")
		end)
	end)
end)

--- Starts on a hotstrings folder with replaced luaposix calls.
--- @param posix table Calls to replace; false removes one.
--- @param body function Receives the started world.
local function with_posix(posix, body)
	Tree.run({ backend = "posix", posix = posix }, function(world)
		world.mkdir("h"); world.write("h/a.toml", 100)
		world.start({ hotstrings_dir = world.at("h") })
		body(world)
	end)
end

helpers.describe("file watchers without inotify: partial native bindings", function()
	helpers.it("reads the whole date elsewhere when luaposix gives none, a scalar or half of it", function()
		for index, mtime in ipairs({ 100, { sec = 100 }, { nsec = 5 }, { sec = "x", nsec = 0 }, false }) do
			with_posix({ stat = function(path)
				local stat = luv.fs_lstat(path)
				return stat and { type = stat.type, mtime = mtime or nil }
			end }, function(world)
				world.date("h/a.toml", 100.5)
				helpers.assert_eq({ polled(world), polled(world) }, { 1, 0 }, "date " .. index)
			end)
		end
		for index, stat in ipairs({ false, function() error("refused") end, function() return nil, "refused" end }) do
			with_posix({ stat = stat }, function(world)
				world.date("h/a.toml", 100.5)
				helpers.assert_eq({ polled(world), polled(world) }, { 1, 0 }, "stat " .. index)
			end)
		end
	end)

	helpers.it("adds the nanoseconds to the seconds", function()
		local date = { sec = 100, nsec = 0 }
		with_posix({ stat = function() return { type = "directory", mtime = date } end }, function(world)
			-- The same instant spelled otherwise is no edit; another one is.
			date = { sec = 99, nsec = 1000000000 }
			helpers.assert_eq(polled(world), 0)
			date = { sec = 101, nsec = 0 }
			helpers.assert_eq(polled(world), 1)
		end)
	end)

	helpers.it("recognizes a folder by its type, else its mode, else the test program", function()
		local kinds = {
			{ function() return { type = "directory" } end, true },
			{ function() return { type = "regular", mode = "directory" } end, false },
			{ function() return { mode = "directory" } end, true }, { function() return { mode = "regular" } end, false },
			{ function() return {} end, true }, { function() return nil end, true },
			{ function() error("refused") end, true }, { false, true },
		}
		for index, case in ipairs(kinds) do
			with_posix({ stat = case[1] }, function(world)
				helpers.assert_contains(world.logged("success")[1], case[2] and "1 handle(s)" or "0 handle(s)", "case " .. index)
			end)
		end
		with_posix({ stat = false }, function(world)
			world.watcher.stop()
			world.start({ hotstrings_dir = world.at("h/a.toml") })
			helpers.assert_contains(world.logged("success")[2], "0 handle(s)", "a file is no folder")
		end)
	end)
end)

helpers.describe("file watchers without inotify: which binding answers", function()
	helpers.it("lists the folder with ls when luaposix cannot", function()
		for index, dir in ipairs({ false, function() error("refused") end, function() return nil, "refused" end }) do
			with_posix({ dir = dir }, function(world)
				helpers.assert_contains(world.logged("success")[1], "1 handle(s)", "listing " .. index)
			end)
		end
	end)

	helpers.it("takes the listing luaposix gives, else libuv's own, else ls", function()
		local listed = {}
		with_posix({ dir = function(path) listed[#listed + 1] = path; return { ".", "..", "x.toml", "y.toml", "z" } end }, function(world)
			helpers.assert_eq(listed, { world.at("h") })
			helpers.assert_contains(world.logged("success")[1], "2 handle(s)")
		end)
		for _, opendir in ipairs({ true, false }) do
			local asked = {}
			Tree.run({ backend = "luv", luv = { fs_opendir = opendir }, modules = { ["core.fs.engine.native_directory"] = {
				visible_names = function(path) asked[#asked + 1] = path; return { "native.toml", "note.txt" } end,
			} } }, function(world)
				world.mkdir("h"); world.write("h/a.toml")
				world.start({ hotstrings_dir = world.at("h") })
				helpers.assert_eq(asked, opendir and { world.at("h") } or {})
				helpers.assert_eq(world.armed(), { "h", opendir and "h/native.toml" or "h/a.toml" })
			end)
		end
	end)

	helpers.it("asks the test program when libuv has no stat, and refuses a stat that is not a folder's", function()
		for index, case in ipairs({
			{ false, { "h" } }, { function() error("refused") end, {} }, { function() return nil end, {} },
			{ function() return { type = "file" } end, {} }, { function() return { type = "directory" } end, { "h" } },
		}) do
			Tree.run({ backend = "luv", luv = { fs_stat = case[1] } }, function(world)
				world.mkdir("h")
				world.start({ hotstrings_dir = world.at("h") })
				helpers.assert_eq(world.armed(), case[2], "stat " .. index)
			end)
		end
	end)
end)
