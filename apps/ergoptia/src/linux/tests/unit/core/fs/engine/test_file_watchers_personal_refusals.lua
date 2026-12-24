--- tests/unit/core/fs/engine/test_file_watchers_personal_refusals.lua

--- ==============================================================================
--- MODULE: File Watchers Personal Refusals Tests (Linux)
--- DESCRIPTION:
--- What core/fs/engine/file_watchers.lua does when the personal folder cannot
--- be read or watched completely: it keeps the watches it had, tries again
--- half a second later, and never forgets a native handle it still owns.
---
--- FEATURES & RATIONALE:
--- 1. Each refusal is injected at one native call; the rest of the tree stays
---    real, so the watches kept are the ones a user's edits still reach.
--- 2. After each refusal the case lets the call succeed and asserts the whole
---    coverage: a refusal that could not be repaired would pass otherwise.
--- ==============================================================================

local helpers = require("tests.helpers")
local luv = require("luv")
local Tree = require("tests.support.core.fs.watched_tree")

local EDIT, MOVE = { change = true }, { rename = true }
local WHOLE = { ".", "p", "p/a.toml", "p/sub", "p/sub/b.toml" }
local SHELL = "core.process.adapters.shell_runner"
local with_personal = Tree.run_personal

--- The number of handles ever made.
local function made(world) return #world.handles end

--- Makes the watchers read the whole folder again and answers the warnings.
--- @param world table
--- @return number
local function read_again(world)
	world.emit("p", nil, EDIT)
	world.settle()
	return #world.logged("warn")
end

helpers.describe("file watchers: a watch that is refused", function()
	helpers.it("keeps the watches it had until the whole tree can be watched", function()
		for _, refusal in ipairs({ "nil", "false", "raise" }) do
			with_personal(nil, function(world)
				world.mkdir("p/new"); world.write("p/new/c.toml"); world.write("p/new/d.toml")
				local refused = true
				world.on_start = function(path)
					if not refused or path ~= world.at("p/new/d.toml") then return end
					if refusal == "raise" then error("ENOSPC") end
					return "refuse", refusal == "false" and false or nil, "ENOSPC"
				end
				world.emit("p", "new", MOVE)
				helpers.assert_eq(world.settle(), 1, "an edit still reloads")
				helpers.assert_eq(world.armed(), WHOLE, refusal)
				helpers.assert_contains(world.logged("warn")[1], "ENOSPC")
				world.emit("p/a.toml", nil, EDIT)
				helpers.assert_eq(world.settle(), 1)
				refused = false
				local attempts = made(world)
				world.pump(499)
				helpers.assert_eq(made(world), attempts, "the next attempt waits half a second")
				world.quiet = false
				world.pump(1)
				helpers.assert_eq(made(world), attempts, "and for the keyboard")
				world.quiet = true
				world.pump(0)
				helpers.assert_eq(#world.armed(), 8, refusal)
				helpers.assert_eq({ world.settle(), world.settle() }, { 1, 0 })
				attempts = made(world)
				world.pump(5000)
				helpers.assert_eq(made(world), attempts, "a repaired tree is not read again")
			end)
		end
	end)

	helpers.it("covers the tree while only its parent is refused, and asks for the parent again", function()
		local refused = true
		with_personal({ prepare = function(world)
			world.on_start = function(path) if refused and path == world.root then return "refuse", nil, "ENOSPC" end end
		end }, function(world)
			helpers.assert_eq(world.armed(), { "p", "p/a.toml", "p/sub", "p/sub/b.toml" })
			helpers.assert_eq(world.handles[1].closes, 1)
			helpers.assert_contains(world.logged("warn")[1], "ENOSPC")
			helpers.assert_contains(world.logged("success")[1], "4 handle(s)")
			world.emit("p/a.toml", nil, EDIT)
			helpers.assert_eq(world.settle(), 1)
			refused = false
			world.pump(500)
			helpers.assert_eq(world.armed(), WHOLE)
			helpers.assert_eq({ world.settle(), world.settle() }, { 0, 0 }, "the sources were covered all along")
		end)
	end)
end)

helpers.describe("file watchers: a parent watch that is refused", function()
	helpers.it("treats a handle libuv cannot make as a refusal", function()
		for index, allocate in ipairs({ function() return nil end, function() error("ENOMEM") end }) do
			with_personal({ luv = { new_fs_event = allocate } }, function(world)
				helpers.assert_eq({ made(world), #world.logged("warn") }, { 0, 2 }, "allocation " .. index)
				helpers.assert_contains(world.logged("success")[1], "0 handle(s)")
				helpers.assert_contains(world.logged("warn")[2], world.at("p"))
			end)
		end
	end)

	helpers.it("replaces a parent watch that failed", function()
		with_personal(nil, function(world)
			local first = world.handle("")
			first.fire("EIO", nil, nil)
			helpers.assert_eq({ first.closes, #world.logged("warn") }, { 1, 1 })
			world.pump(499)
			helpers.assert_eq(made(world), 5)
			world.pump(1)
			helpers.assert_eq({ world.armed(), made(world) }, { WHOLE, 10 }, "everything is bound again")
			helpers.assert_eq({ world.settle(), world.settle() }, { 1, 0 }, "what changed meanwhile is read")
			first.fire("EIO", nil, nil)
			helpers.assert_eq(#world.logged("warn"), 1, "the closed watch no longer speaks")
		end)
	end)

	helpers.it("drops a parent watch that fails while it starts", function()
		with_personal({ prepare = function(world)
			world.on_start = function(path, handle) if path == world.root then handle.fire("EIO", nil, nil) end end
		end }, function(world)
			helpers.assert_eq({ world.armed(), world.handles[1].closes }, { { "p", "p/a.toml", "p/sub", "p/sub/b.toml" }, 1 })
			world.on_start = nil
			world.pump(500)
			helpers.assert_eq(world.armed(), WHOLE)
		end)
	end)

	helpers.it("watches the new parent when the old one was replaced", function()
		Tree.run({ backend = "luv" }, function(world)
			world.mkdir("q"); world.mkdir("q/p"); world.write("q/p/a.toml")
			world.start({ personal_dir = world.at("q/p") })
			local old = world.handle("q")
			world.rename("q", "old"); world.mkdir("q"); world.mkdir("q/p"); world.write("q/p/b.toml")
			world.emit("q", "q", MOVE)
			helpers.assert_eq(world.settle(), 1)
			helpers.assert_eq(world.armed(), { "q", "q/p", "q/p/b.toml" })
			helpers.assert_eq(old.closes, 1)
			-- Without its parent the folder is unreadable, and both come back later.
			world.remove("q")
			world.emit("q", "q", MOVE)
			world.settle()
			world.mkdir("q"); world.mkdir("q/p"); world.write("q/p/c.toml")
			world.pump(500)
			helpers.assert_eq(world.armed(), { "q", "q/p", "q/p/c.toml" })
		end)
	end)
end)

helpers.describe("file watchers: a tree that moves while it is read", function()
	helpers.it("reads the tree again when it changed while its watches started", function()
		for _, case in ipairs({ { "p", "late.toml", "late.toml" }, { "p/a.toml", nil, "a.toml" }, { "p", nil, "p" }, { "p", "", "p" },
			{ "p/a.toml", "a.toml", "a.toml" } }) do
			with_personal({ prepare = function(world)
				local pending = true
				world.on_start = function(path, handle)
					if pending and path == world.at(case[1]) then pending = false; handle.fire(nil, case[2], EDIT) end
				end
			end }, function(world)
				helpers.assert_eq(world.armed(), { "." }, "a tree that moved is not admitted")
				helpers.assert_eq(world.settle(), 1)
				helpers.assert_contains(world.logged("info")[2], "1 file(s): " .. case[3])
				helpers.assert_eq(world.armed(), WHOLE)
			end)
		end
	end)

	helpers.it("does not trust a reading during which a watch reported an error", function()
		with_personal({ prepare = function(world)
			local pending = true
			world.on_start = function(path, handle)
				if pending and path == world.at("p/a.toml") then pending = false; handle.fire("EIO", nil, nil) end
			end
		end }, function(world)
			helpers.assert_eq({ world.armed(), #world.logged("info") }, { { "." }, 1 })
			world.pump(500)
			helpers.assert_eq({ world.armed(), world.settle() }, { WHOLE, 1 })
		end)
	end)

	helpers.it("admits a file or a folder only if it is still the one it began to watch", function()
		-- The reading that follows the start of each watch: the second of the
		-- folder, the third of what is inside it.
		for name, checked in pairs({ p = 2, ["p/sub"] = 3, ["p/a.toml"] = 2 }) do
			for _, field in ipairs({ "dev", "ino", "type", "gone" }) do
				local reads = nil
				local label = name .. " " .. field
				with_personal({ luv = { fs_lstat = function(path)
					local stat, detail, code = luv.fs_lstat(path)
					if reads and path:sub(-#name - 1) == "/" .. name then
						reads = reads + 1
						if reads == checked then
							if field == "gone" then return nil, "ENOENT", "ENOENT" end
							stat[field] = field == "type" and "fifo" or stat[field] + 1
						end
					end
					return stat, detail, code
				end } }, function(world)
					reads = 0
					helpers.assert_eq(read_again(world), 1, label)
					helpers.assert_eq(world.armed(), WHOLE, label)
					world.pump(500)
					helpers.assert_eq({ world.armed(), #world.logged("warn") }, { WHOLE, 1 }, label)
				end)
			end
		end
	end)
end)

--- The names luaposix would list.
local function listing_of(path)
	local names, request = { ".", ".." }, assert(luv.fs_scandir(path))
	for name in luv.fs_scandir_next, request do names[#names + 1] = name end
	return names
end

--- Reads once with a refusal, then once without, and asserts both coverages.
local function assert_repairs(options, refuse, label)
	with_personal(options, function(world)
		helpers.assert_eq(world.armed(), WHOLE, label)
		refuse(true)
		helpers.assert_eq(read_again(world), 1, label)
		helpers.assert_eq({ world.armed(), made(world) }, { WHOLE, 5 }, label)
		refuse(false)
		world.write("p/z.toml")
		world.pump(500)
		helpers.assert_eq(#world.armed(), 6, label)
	end)
end

helpers.describe("file watchers: a tree that cannot be read", function()
	helpers.it("refuses a luaposix listing that failed or holds an impossible name", function()
		for index, listing in ipairs({ { "a.toml", "a.toml" }, { "" }, { "x/a.toml" }, { 7 }, "text", "raise" }) do
			local refused = false
			assert_repairs({ posix = { dir = function(path)
				if not refused then return listing_of(path) end
				if listing == "raise" then error("EACCES") end
				return listing
			end } }, function(value) refused = value end, "listing " .. index)
		end
	end)

	helpers.it("refuses a program's listing that failed or was cut", function()
		local Shell = require(SHELL)
		local answers = {
			{ false, "", "status 2" }, { nil, "p\0" }, { true, "a.toml\0sub" }, { true, nil }, { true, "a.toml\0\0" }, "raise",
		}
		for index, answer in ipairs(answers) do
			local refused = false
			assert_repairs({ modules = { [SHELL] = { quote = Shell.quote, exec_checked = function(command)
				if not refused then return Shell.exec_checked(command) end
				if answer == "raise" then error("EMFILE") end
				return answer[1], answer[2], answer[3]
			end } } }, function(value) refused = value end, "answer " .. index)
		end
	end)

	helpers.it("lists hidden folders and accepts an empty one", function()
		with_personal({ prepare = function(world)
			world.mkdir("p/.hidden"); world.write("p/.hidden/it's\nx.toml"); world.mkdir("p/empty")
		end }, function(world)
			helpers.assert_eq(world.armed(), { ".", "p", "p/.hidden", "p/.hidden/it's\nx.toml", "p/a.toml", "p/empty", "p/sub", "p/sub/b.toml" })
		end)
	end)
end)

helpers.describe("file watchers: metadata that cannot be read", function()
	helpers.it("refuses metadata without an identity, whichever binding gives it", function()
		local function replaced(stat, path, answer)
			if not path:find("/p/sub$") then return stat(path) end
			if answer == "raise" then error("EIO") end
			return answer
		end
		for index, answer in ipairs({ "raise", "text", { ino = 1, type = "directory" }, { dev = 1, type = "directory" } }) do
			for _, binding in ipairs({ "luv", "posix" }) do
				local refused = false
				local function stat(path)
					if refused then return replaced(luv.fs_lstat, path, answer) end
					return luv.fs_lstat(path)
				end
				local options = binding == "luv" and { luv = { fs_lstat = stat } } or { posix = { stat = stat } }
				assert_repairs(options, function(value) refused = value end, binding .. " " .. index)
			end
		end
		-- luaposix builds that name the kind "mode" are read the same way.
		with_personal({ posix = { stat = function(path)
			local stat = luv.fs_lstat(path)
			return stat and { dev = stat.dev, ino = stat.ino, mode = stat.type }
		end } }, function(world) helpers.assert_eq(world.armed(), WHOLE) end)
	end)

	helpers.it("reads metadata with stat when no binding has it, and refuses a malformed answer", function()
		local Shell = require(SHELL)
		for index, answer in ipairs({ "", "1:2:directory", "1:directory\n", "x:2:directory\n", "1:2:\n", "1:2:directory\n\n" }) do
			local refused = false
			assert_repairs({ luv = { fs_lstat = false }, modules = { [SHELL] = { quote = Shell.quote, exec_checked = function(command)
				if refused and command:find("/p/sub'", 1, true) and command:find("stat ", 1, true) then return true, answer end
				return Shell.exec_checked(command)
			end } } }, function(value) refused = value end, "answer " .. index)
		end
	end)
end)

helpers.describe("file watchers: native handles of the personal folder", function()
	helpers.it("keeps a handle whose stop or close was refused, and asks again at each step", function()
		for _, call in ipairs({ "on_stop", "on_close" }) do
			for _, refusal in ipairs({ "nil", "false", "raise" }) do
				with_personal(nil, function(world)
					local label = call .. " " .. refusal
					local handle = world.handle("p/a.toml")
					world[call] = function()
						if refusal == "raise" then error("EBUSY") end
						if refusal == "false" then return false, "EBUSY" end
						return nil, "EBUSY"
					end
					world.write("p/next"); world.rename("p/next", "p/a.toml")
					world.emit("p", "a.toml", MOVE)
					helpers.assert_eq(world.settle(), 1, label)
					helpers.assert_eq(#world.logged("warn"), 1, label)
					helpers.assert_contains(world.logged("warn")[1], refusal == "false" and call == "on_close" and "EBUSY" or "EBUSY")
					helpers.assert_eq(handle.closes, call == "on_close" and 1 or 0, label)
					world.pump(0)
					helpers.assert_eq(#world.logged("warn"), 2, label)
					world[call] = nil
					world.pump(0)
					helpers.assert_eq({ handle.closed, handle.closes, handle.stops },
						{ true, call == "on_close" and 3 or 1, call == "on_stop" and 3 or 1 }, label)
					world.pump(0)
					helpers.assert_eq(handle.closes, call == "on_close" and 3 or 1, "a closed handle is forgotten")
					helpers.assert_eq(world.watcher.stop(), true)
				end)
			end
		end
	end)
end)

helpers.describe("file watchers: a personal session that stops", function()
	helpers.it("answers false until libuv confirms every close", function()
		with_personal(nil, function(world)
			local confirm = {}
			world.on_close = function(_, callback) confirm[#confirm + 1] = callback end
			helpers.assert_eq({ world.watcher.stop(), #confirm, world.watcher.stop(), #confirm }, { false, 5, false, 5 })
			for index = 1, 4 do confirm[index]() end
			helpers.assert_eq(world.watcher.stop(), false)
			confirm[5]()
			helpers.assert_eq({ world.watcher.stop(), #confirm, #world.logged("warn") }, { true, 5, 0 })
		end)
	end)

	helpers.it("hears nothing from a stopped session, even one that starts again", function()
		with_personal(nil, function(world)
			local old = {}
			for _, handle in ipairs(world.handles) do old[#old + 1] = handle end
			world.on_close = function() end
			world.watcher.stop()
			world.start({ personal_dir = world.at("p") })
			helpers.assert_eq(made(world), 10)
			local records = #world.records
			for _, handle in ipairs(old) do handle.fire(nil, "p", MOVE); handle.fire("EIO", nil, nil) end
			helpers.assert_eq({ #world.records, world.settle() }, { records, 0 })
		end)
	end)

	helpers.it("leaves nothing armed when it is stopped while it starts", function()
		for _, name in ipairs({ "", "p/a.toml" }) do
			with_personal({ prepare = function(world)
				world.mkdir("b")
				world.on_start = function(path) if path == world.at(name) then world.on_start = nil; world.watcher.stop() end end
			end }, function(world)
				helpers.assert_eq({ world.started, world.armed() }, { false, {} }, name)
				helpers.assert_eq(world.logged("success"), {}, "a start that was stopped did not succeed")
				world.pump(1000)
				helpers.assert_eq(world.armed(), {}, name)
				world.start({ personal_dir = world.at("p") })
				helpers.assert_eq(world.armed(), WHOLE, name)
			end)
		end
	end)

	helpers.it("gives up a reload when it is stopped while it reads the tree again", function()
		for _, moment in ipairs({ "reload", "retry" }) do
			with_personal(nil, function(world)
				world.write("p/c.toml")
				local refused = moment == "retry"
				world.on_start = function(path)
					if path ~= world.at("p/c.toml") then return end
					if refused then refused = false; return "refuse", nil, "ENOSPC" end
					world.on_start = nil; world.watcher.stop()
				end
				world.emit("p", "c.toml", MOVE)
				world.settle()
				if moment == "retry" then world.pump(500) end
				helpers.assert_eq({ world.reloads, world.armed() }, { moment == "retry" and 1 or 0, {} }, moment)
				world.pump(5000)
				helpers.assert_eq({ world.reloads, world.armed() }, { moment == "retry" and 1 or 0, {} }, moment)
			end)
		end
	end)
end)
