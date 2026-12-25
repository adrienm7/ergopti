--- tests/unit/core/fs/engine/test_file_watchers_selected.lua

--- ==============================================================================
--- MODULE: File Watchers Selected File Tests (Linux)
--- DESCRIPTION:
--- How core/fs/engine/file_watchers.lua follows one TOML the user selected
--- (--config FILE.toml): alone among its siblings, through a symbolic link,
--- while it is absent, and when another file takes its name without any event.
---
--- FEATURES & RATIONALE:
--- 1. The kernel says nothing when an ancestor is replaced or a link retargeted
---    from elsewhere, so those cases deliver no event at all: only the path's
---    own identity, read once a second, can tell.
--- ==============================================================================

local helpers = require("tests.helpers")
local luv = require("luv")
local Tree = require("tests.support.core.fs.watched_tree")

local EDIT, MOVE = { change = true }, { rename = true }
local HOSTS = { "luv", "posix", "shell" }

--- Runs a case with q/me.toml selected, beside q/other.toml.
--- @param options table World options, plus `prepare` (runs before the start).
--- @param body function Receives the started world.
local function with_selected(options, body)
	local merged = { backend = "luv" }
	for name, value in pairs(options) do merged[name] = value end
	Tree.run(merged, function(world)
		world.mkdir("q"); world.write("q/me.toml"); world.write("q/other.toml")
		if merged.prepare then merged.prepare(world) end
		world.start({ personal_dir = world.at("q/me.toml") })
		body(world)
	end)
end

--- Pumps the seconds after a silent change and answers the reloads.
local function noticed(world)
	local before = world.reloads
	for _ = 1, 6 do world.pump(500) end
	return world.reloads - before
end

helpers.describe("file watchers: one selected file", function()
	helpers.it("watches the file and its folder's name for it, not its siblings", function()
		with_selected({}, function(world)
			helpers.assert_eq(world.armed(), { "q", "q/me.toml" })
			world.emit("q", "other.toml", MOVE)
			helpers.assert_eq(world.settle(), 0)
			world.emit("q/me.toml", nil, EDIT)
			helpers.assert_eq({ world.settle(), world.settle() }, { 1, 0 })
			helpers.assert_contains(world.logged("info")[2], "1 file(s): me.toml")
			helpers.assert_eq(#world.handles, 2)
			world.write("q/next"); world.rename("q/next", "q/me.toml")
			world.emit("q", "me.toml", MOVE)
			helpers.assert_eq({ world.settle(), world.settle() }, { 1, 0 })
			helpers.assert_eq({ world.armed(), #world.handles }, { { "q", "q/me.toml" }, 3 })
		end)
	end)

	helpers.it("polls the date of the file alone without inotify", function()
		for _, host in ipairs({ "posix", "shell" }) do
			with_selected({ backend = host }, function(world)
				helpers.assert_contains(world.logged("success")[1], "1 handle(s)")
				world.date("q/other.toml", 200)
				helpers.assert_eq(noticed(world), 0, host)
				world.date("q/me.toml", 200)
				helpers.assert_eq(noticed(world), 1, host)
			end)
		end
	end)

	helpers.it("waits for an absent file, and reads it once it is there", function()
		for _, host in ipairs(HOSTS) do
			with_selected({ backend = host, prepare = function(world) world.remove("q/me.toml") end }, function(world)
				if host == "luv" then
					helpers.assert_eq(#world.logged("info"), 2, "absence is said, not warned")
					helpers.assert_eq(world.armed(), { "q" })
				end
				helpers.assert_eq(noticed(world), 0, host)
				world.write("q/me.toml")
				helpers.assert_eq(noticed(world), 1, host)
				world.remove("q/me.toml")
				noticed(world)
				local reloads = world.reloads
				world.write("q/me.toml", 300)
				noticed(world)
				helpers.assert_true(world.reloads > reloads, host .. ": back after a removal")
			end)
		end
	end)

	helpers.it("follows a link to a file, not to a folder", function()
		for _, host in ipairs(HOSTS) do
			with_selected({ backend = host, prepare = function(world)
				world.write("target"); world.remove("q/me.toml"); world.link("../target", "q/me.toml")
			end }, function(world)
				helpers.assert_eq(#world.logged("warn"), 0, host)
				helpers.assert_contains(world.logged("success")[1], host == "luv" and "2 handle(s)" or "1 handle(s)", host)
				-- The link is untouched: only what it names changed.
				world.write("elsewhere", 300); world.remove("target"); world.rename("elsewhere", "target")
				helpers.assert_eq(noticed(world), 1, host)
			end)
			with_selected({ backend = host, prepare = function(world)
				world.mkdir("folder"); world.remove("q/me.toml"); world.link("../folder", "q/me.toml")
			end }, function(world)
				helpers.assert_eq(#world.logged("warn"), 1, host)
				helpers.assert_contains(world.logged("success")[1], "0 handle(s)", host)
				helpers.assert_eq(world.armed(), {}, host)
			end)
		end
	end)
end)

helpers.describe("file watchers: a selected file it cannot admit", function()
	helpers.it("keeps trying a file whose metadata is refused, and says why", function()
		for index, refusal in ipairs({ { nil, "EACCES: denied", "EACCES" }, { "raise" }, { { ino = 1, type = "file" } }, { { dev = 1, type = "file" } } }) do
			local refused = true
			with_selected({ luv = { fs_stat = function(path)
				if refused and path:find("me.toml", 1, true) then
					if refusal[1] == "raise" then error("EIO") end
					return refusal[1], refusal[2], refusal[3]
				end
				return luv.fs_stat(path)
			end } }, function(world)
				helpers.assert_eq({ #world.logged("info"), #world.logged("warn"), world.armed() }, { 1, 2, { "q" } }, "refusal " .. index)
				refused = false
				world.pump(500)
				helpers.assert_eq({ world.armed(), world.settle() }, { { "q", "q/me.toml" }, 1 }, "refusal " .. index)
			end)
		end
	end)

	helpers.it("refuses a folder that takes the file's name, until the file is back", function()
		for _, host in ipairs(HOSTS) do
			with_selected({ backend = host }, function(world)
				world.remove("q/me.toml"); world.mkdir("q/me.toml"); world.write("q/me.toml/inside.toml")
				noticed(world)
				helpers.assert_eq(#world.logged("warn"), 1, host)
				if host == "luv" then helpers.assert_eq(#world.handles, 2, "nothing below it is watched") end
				world.remove("q/me.toml"); world.write("q/me.toml", 300)
				local before = world.reloads
				noticed(world)
				helpers.assert_true(world.reloads > before, host)
				if host == "luv" then helpers.assert_eq(world.armed(), { "q", "q/me.toml" }) end
			end)
		end
	end)

	helpers.it("admits the file only if it is still the one it began to watch", function()
		for _, field in ipairs({ "dev", "ino", "type", "gone" }) do
			local reads = nil
			with_selected({ luv = { fs_stat = function(path)
				local stat, detail, code = luv.fs_stat(path)
				if reads and path:find("me.toml", 1, true) then
					reads = reads + 1
					if reads == 2 then
						if field == "gone" then return nil, "ENOENT", "ENOENT" end
						stat[field] = field == "type" and "fifo" or stat[field] + 1
					end
				end
				return stat, detail, code
			end } }, function(world)
				reads = 0
				world.emit("q/me.toml", nil, MOVE)
				helpers.assert_eq({ world.settle(), #world.logged("warn") }, { 1, 1 }, field)
				world.pump(500)
				helpers.assert_eq({ world.armed(), #world.logged("warn") }, { { "q", "q/me.toml" }, 1 }, field)
			end)
		end
	end)
end)

helpers.describe("file watchers: another file under the selected name", function()
	helpers.it("notices within a second that an ancestor was replaced, without any event", function()
		for _, host in ipairs(HOSTS) do
			with_selected({ backend = host }, function(world)
				helpers.assert_eq({ world.pump(1000), world.settle() }, { 0, 0 }, host)
				world.rename("q", "old"); world.mkdir("q"); world.write("q/me.toml")
				-- The check at 1000 ms is over; the next is due at 2000.
				world.pump(499)
				helpers.assert_eq(world.settle(), 0, host)
				helpers.assert_eq({ world.settle(), world.settle() }, { 1, 0 }, host)
				if host == "luv" then
					helpers.assert_eq({ world.armed(), #world.handles }, { { "q", "q/me.toml" }, 4 })
					helpers.assert_contains(world.logged("info")[2], "1 file(s): me.toml")
				end
			end)
		end
	end)

	helpers.it("checks the name from a second after the start, never while keys arrive", function()
		with_selected({}, function(world)
			world.write("q/next"); world.rename("q/next", "q/me.toml")
			world.pump(999)
			helpers.assert_eq(world.settle(), 0)
			with_selected({}, function(other)
				other.write("q/next"); other.rename("q/next", "q/me.toml")
				other.quiet = false
				other.pump(1000)
				helpers.assert_eq(other.settle(), 0)
				other.quiet = true
				other.pump(0)
				helpers.assert_eq(other.settle(), 1)
			end)
			with_selected({}, function(other)
				other.write("q/next"); other.rename("q/next", "q/me.toml")
				other.pump(1000)
				helpers.assert_eq(other.settle(), 1, "one second is enough")
			end)
			helpers.assert_eq(world.settle(), 1)
		end)
	end)

	helpers.it("rebinds a file that went away and one that came back unannounced", function()
		with_selected({}, function(world)
			world.rename("q/me.toml", "q/away")
			helpers.assert_eq(noticed(world), 1)
			world.rename("q/away", "q/me.toml")
			world.pump(500); world.settle()
			helpers.assert_eq(world.armed(), { "q", "q/me.toml" })
			helpers.assert_eq(noticed(world), 0)
		end)
	end)

	helpers.it("polls a name another file took with the same date", function()
		for _, host in ipairs({ "posix", "shell" }) do
			with_selected({ backend = host }, function(world)
				world.write("q/next", 100); world.rename("q/next", "q/me.toml")
				helpers.assert_eq({ noticed(world), noticed(world) }, { 1, 0 }, host)
			end)
		end
	end)

	helpers.it("does not check a personal folder this way", function()
		local reads = 0
		Tree.run_personal({ luv = { fs_lstat = function(path) reads = reads + 1; return luv.fs_lstat(path) end } }, function(world)
			local before = reads
			world.pump(5000); world.pump(5000)
			helpers.assert_eq(reads, before)
		end)
	end)
end)
