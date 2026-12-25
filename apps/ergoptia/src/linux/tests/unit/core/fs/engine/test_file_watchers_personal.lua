--- tests/unit/core/fs/engine/test_file_watchers_personal.lua

--- ==============================================================================
--- MODULE: File Watchers Personal Folder Tests (Linux)
--- DESCRIPTION:
--- How core/fs/engine/file_watchers.lua covers the personal hotstrings folder:
--- the whole tree is watched, a changed tree is watched again, and its parent
--- tells when the folder itself is replaced. Trees that cannot be read are in
--- test_file_watchers_personal_refusals.lua.
---
--- FEATURES & RATIONALE:
--- 1. The folder is p/ inside the fixture's root, so the root is the parent
---    whose watch tells when p itself is replaced ("." in the armed lists).
--- 2. A case that repairs its coverage asserts the exact watches that live
---    afterwards, so neither a lost watch nor a leaked one passes.
--- ==============================================================================

local helpers = require("tests.helpers")
local Tree = require("tests.support.core.fs.watched_tree")

local EDIT, MOVE = { change = true }, { rename = true }
local WHOLE = { ".", "p", "p/a.toml", "p/sub", "p/sub/b.toml" }
local with_personal = Tree.run_personal

--- The number of handles ever made.
local function made(world) return #world.handles end

helpers.describe("file watchers: personal folder events", function()
	helpers.it("watches every folder and TOML below it, and its parent", function()
		with_personal({ suffix = "//" }, function(world)
			helpers.assert_eq(world.armed(), WHOLE)
			helpers.assert_contains(world.logged("success")[1], "5 handle(s)")
			helpers.assert_eq({ world.pump(10000), made(world) }, { 0, 5 }, "nothing changed, nothing is read again")
			helpers.assert_eq(world.watcher.stop(), true)
			helpers.assert_eq(world.armed(), {})
			for _, handle in ipairs(world.handles) do helpers.assert_eq({ handle.stops, handle.closes }, { 1, 1 }) end
		end)
	end)

	helpers.it("reloads for a TOML edit, and watches again only what a move changed", function()
		local cases = {
			{ "an edit seen by the folder", "p", "a.toml", EDIT, 1, false },
			{ "an edit seen by the file", "p/a.toml", nil, EDIT, 1, false },
			{ "an edit without details", "p/a.toml", nil, nil, 1, false },
			{ "a file moved in", "p", "c.toml", MOVE, 1, true },
			{ "a move named in a list", "p", "c.toml", { "change", "rename" }, 1, true },
			{ "an edit named in a list", "p", "c.toml", { "change" }, 1, false },
			{ "a watched file moved", "p/a.toml", nil, MOVE, 1, true },
			{ "a known folder", "p", "sub", EDIT, 1, true },
			{ "a new folder", "p", "new", EDIT, 1, true },
			{ "an unnamed event", "p", nil, EDIT, 1, true },
			{ "an event with an empty name", "p", "", { "change" }, 1, true },
			{ "an event that says nothing", "p", nil, {}, 0, false },
			{ "no event at all", "p", nil, nil, 0, false },
			{ "another file", "p", "note.txt", MOVE, 0, false },
			{ "a file that is gone", "p", "gone.txt", MOVE, 0, false },
		}
		for _, case in ipairs(cases) do
			with_personal(nil, function(world)
				world.write("p/c.toml"); world.mkdir("p/new")
				world.emit(case[2], case[3], case[4])
				helpers.assert_eq({ world.settle(), world.settle() }, { case[5], 0 }, case[1])
				local expected = case[6] and { ".", "p", "p/a.toml", "p/c.toml", "p/new", "p/sub", "p/sub/b.toml" } or WHOLE
				helpers.assert_eq(world.armed(), expected, case[1])
				helpers.assert_eq(made(world), case[6] and 7 or 5, case[1] .. ": a watch that still holds is kept")
				if case[5] == 1 then
					local records = world.logged("info")
					local folder_name = case[3] and case[3] ~= "" and case[3] or "p"
					helpers.assert_contains(records[#records], "1 file(s): " .. (case[2] == "p" and folder_name or "a.toml"))
				end
			end)
		end
	end)
end)

helpers.describe("file watchers: files and folders that left", function()
	helpers.it("knows a folder it watches even when that folder is gone", function()
		with_personal(nil, function(world)
			local old = world.handle("p/sub/b.toml")
			world.remove("p/sub")
			world.emit("p", "sub", MOVE)
			helpers.assert_eq(world.settle(), 1)
			helpers.assert_eq(world.armed(), { ".", "p", "p/a.toml" })
			old.fire(nil, nil, EDIT)
			helpers.assert_eq(world.settle(), 0)
		end)
	end)

	helpers.it("watches the file that replaced another under the same name", function()
		with_personal(nil, function(world)
			local old = world.handle("p/a.toml")
			world.write("p/next"); world.rename("p/next", "p/a.toml")
			world.emit("p", "a.toml", MOVE)
			helpers.assert_eq(world.settle(), 1)
			helpers.assert_eq({ world.armed(), old.closes, made(world) }, { WHOLE, 1, 6 })
			old.fire(nil, nil, EDIT)
			helpers.assert_eq(world.settle(), 0)
		end)
	end)

	helpers.it("reports a watch error without reloading", function()
		with_personal(nil, function(world)
			world.emit("p", "a.toml", MOVE, "EIO")
			world.emit("p/a.toml", nil, MOVE, "EIO")
			helpers.assert_eq({ world.settle(), #world.logged("warn"), made(world) }, { 0, 2, 5 })
			helpers.assert_contains(world.logged("warn")[1], "EIO")
		end)
	end)
end)

helpers.describe("file watchers: limits of the personal folder", function()
	helpers.it("stops descending below sixteen levels", function()
		local deep = "p"
		with_personal({ prepare = function(world)
			world.remove("p"); world.mkdir("p")
			for _ = 2, 17 do deep = deep .. "/d"; world.mkdir(deep) end
			world.write(deep .. "/below.toml"); world.write(deep:sub(1, -3) .. "/last.toml")
		end }, function(world)
			local armed = world.armed()
			helpers.assert_eq(#armed, 18, "the parent, sixteen folders and the last one's file")
			helpers.assert_eq(armed[18], deep:sub(1, -3) .. "/last.toml")
			helpers.assert_eq(#world.logged("warn"), 1)
			helpers.assert_contains(world.logged("warn")[1], "max depth 16")
			world.pump(500)
			helpers.assert_eq(made(world), 18, "a tree cut at its depth is complete")
		end)
	end)

	helpers.it("never follows a linked folder", function()
		for _, host in ipairs({ "luv", "posix", "shell" }) do
			Tree.run({ backend = host }, function(world)
				world.mkdir("real"); world.write("real/a.toml"); world.link("real", "p")
				world.start({ personal_dir = world.at("p") })
				helpers.assert_contains(world.logged("success")[1], "0 handle(s)", host)
				world.pump(500)
				helpers.assert_eq({ world.armed(), world.reloads }, { {}, 0 }, host)
			end)
			with_personal({ backend = host, prepare = function(world)
				world.mkdir("real"); world.write("real/x.toml"); world.link("../real", "p/linked")
			end }, function(world)
				-- With inotify the parent's watch counts too.
				helpers.assert_contains(world.logged("success")[1], host == "luv" and "5 handle(s)" or "4 handle(s)", host)
			end)
		end
	end)

	helpers.it("refuses a second personal folder until it is stopped", function()
		with_personal(nil, function(world)
			local ok, err = pcall(world.start, { personal_dir = world.at("p") })
			helpers.assert_eq(ok, false)
			helpers.assert_contains(err, "already armed")
			world.start({ hotstrings_dir = world.at("p/sub") })
			helpers.assert_eq(made(world), 7, "another source may be added")
		end)
	end)
end)

helpers.describe("file watchers: replacement of the personal folder", function()
	helpers.it("watches a replaced folder again when its parent tells", function()
		local cases = {
			{ "its name moved", "p", MOVE, true, true }, { "its name moved, in a list", "p", { "rename" }, true, true },
			{ "its name changed", "p", EDIT, true, false }, { "its parent moved", "PARENT", MOVE, true, true },
			{ "its parent changed", "PARENT", EDIT, false, false }, { "an unnamed move", nil, MOVE, true, true },
			{ "an unnamed move with an empty name", "", MOVE, true, true }, { "an unnamed change", nil, EDIT, false, false },
			{ "a sibling moved", "other", MOVE, false, false },
		}
		for _, case in ipairs(cases) do
			with_personal(nil, function(world)
				world.write("p/c.toml")
				world.emit("", case[2] == "PARENT" and world.root:match("[^/]+$") or case[2], case[3])
				helpers.assert_eq({ world.settle(), world.settle() }, { case[4] and 1 or 0, 0 }, case[1])
				-- A move rebinds every watch: a new folder may reuse the old one's inode.
				helpers.assert_eq(made(world), 5 + (case[5] and 5 or case[4] and 1 or 0), case[1])
				helpers.assert_eq(#world.armed(), case[4] and 6 or 5, case[1])
				if case[4] then helpers.assert_contains(world.logged("info")[2], "1 file(s): p") end
				-- The rebinding is over: the next move of one file keeps the others.
				if case[5] then
					local before = made(world)
					world.write("p/d.toml"); world.emit("p", "d.toml", MOVE); world.settle()
					helpers.assert_eq(made(world), before + 1, case[1])
				end
			end)
		end
	end)

	helpers.it("waits for a folder that is absent, but not for a file of that name", function()
		for _, host in ipairs({ "luv", "posix", "shell" }) do
			Tree.run({ backend = host }, function(world)
				world.start({ personal_dir = world.at("p") })
				helpers.assert_eq(#world.logged("warn"), 1, host)
				world.pump(500); world.pump(500)
				helpers.assert_eq(#world.logged("warn"), 1, host .. ": one refusal is said once")
				helpers.assert_contains(table.concat(world.logged("debug"), "\n"), "still refused", host)
				world.mkdir("p"); world.write("p/a.toml", 100)
				local handles = made(world)
				world.pump(499)
				helpers.assert_eq({ world.reloads, made(world) }, { 0, handles }, host)
				world.pump(1)
				helpers.assert_eq({ world.settle(), world.settle() }, { 1, 0 }, host .. ": what it holds is read once")
				if host == "luv" then helpers.assert_eq(world.armed(), { ".", "p", "p/a.toml" }) end
				world.date("p/a.toml", 200)
				if host == "luv" then world.emit("p/a.toml", nil, EDIT) end
				world.pump(0)
				helpers.assert_eq(world.settle(), 1, host)
			end)
			Tree.run({ backend = host }, function(world)
				world.write("p")
				world.start({ personal_dir = world.at("p") })
				world.remove("p"); world.mkdir("p"); world.write("p/a.toml")
				for _ = 1, 4 do world.pump(500) end
				helpers.assert_eq({ world.reloads, world.armed() }, { 0, {} }, host)
			end)
		end
	end)

	helpers.it("needs no parent watch at the root of the file system", function()
		for _, spelling in ipairs({ "/", "///" }) do
			Tree.run({ backend = "luv", posix = { dir = function() return { ".", ".." } end } }, function(world)
				world.start({ personal_dir = spelling })
				helpers.assert_eq({ world.armed(), world.logged("warn") }, { { "/" }, {} })
			end)
		end
	end)

	helpers.it("names the parent of a path with one component", function()
		for name, parent in pairs({ ["/ergopti-absent.toml"] = "/", ["ergopti-absent.toml"] = "." }) do
			Tree.run({ backend = "luv" }, function(world)
				world.start({ personal_dir = name })
				helpers.assert_eq({ #world.handles, world.handles[1].path }, { 1, parent }, name)
				local records = #world.logged("debug")
				world.handles[1].fire(nil, "ergopti-absent.toml", EDIT)
				helpers.assert_eq(#world.logged("debug"), records + 1, name)
			end)
		end
	end)
end)

helpers.describe("file watchers: personal folder without inotify", function()
	helpers.it("polls the whole tree, and reads it again when a folder changed", function()
		for _, host in ipairs({ "posix", "shell" }) do
			with_personal({ backend = host, prepare = function(world)
				for _, name in ipairs({ "p", "p/sub" }) do world.date(name, 100) end
			end }, function(world)
				local function polled() world.pump(0); return world.settle() end
				helpers.assert_eq(polled(), 0, host)
				world.date("p/note.txt", 200)
				helpers.assert_eq(polled(), 0, host)
				world.date("p/sub/b.toml", 200)
				helpers.assert_eq({ polled(), polled() }, { 1, 0 }, host)
				-- Written with its date kept, the new file is found by its folder's.
				world.write("p/sub/new.toml", 100); world.date("p/sub", 200)
				helpers.assert_eq({ polled(), polled() }, { 1, 0 }, host)
				world.date("p/sub/new.toml", 300)
				helpers.assert_eq({ polled(), polled() }, { 1, 0 }, host .. ": the new file is polled")
				world.remove("p/a.toml"); world.date("p", 100)
				helpers.assert_eq({ polled(), polled() }, { 1, 0 }, host .. ": a file that left")
				world.quiet = false
				world.date("p/sub/new.toml", 400)
				helpers.assert_eq(polled(), 0, host)
			end)
		end
	end)
end)
