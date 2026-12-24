--- tests/unit/core/fs/engine/test_file_watchers_sources.lua

--- ==============================================================================
--- MODULE: File Watchers Sources and Settling Tests (Linux)
--- DESCRIPTION:
--- Which saved files make core/fs/engine/file_watchers.lua reload, when the
--- reload fires, and what happens to the native watch handles, on a host with
--- inotify. Covers the hotstrings folder, the project folder and the developer
--- source trees; the personal folder has its own file.
---
--- FEATURES & RATIONALE:
--- 1. Each case states the last instant without a reload and the first with
---    one, so the edit, bulk and Git windows are pinned at their bounds.
--- 2. The tree is real and the events are scripted
---    (tests/support/core/fs/watched_tree.lua).
--- ==============================================================================

local helpers = require("tests.helpers")
local Tree = require("tests.support.core.fs.watched_tree")

local EDIT = { change = true }

--- Runs a case on a hotstrings folder holding one TOML and one other file.
--- @param options table|nil Extra world options.
--- @param body function Receives the started world.
local function with_hotstrings(options, body)
	local merged = { backend = "luv" }
	for name, value in pairs(options or {}) do merged[name] = value end
	Tree.run(merged, function(world)
		world.mkdir("h"); world.write("h/a.toml"); world.write("h/note.txt")
		world.start({ hotstrings_dir = world.at("h") })
		body(world)
	end)
end

--- Asserts that a call raises an error holding a text.
local function assert_refuses(text, callback)
	local ok, err = pcall(callback)
	helpers.assert_eq(ok, false, text)
	helpers.assert_contains(err, text)
end

helpers.describe("file watchers: which edits reload", function()
	helpers.it("watches the hotstrings folder and each of its TOML files", function()
		with_hotstrings(nil, function(world)
			helpers.assert_eq(world.armed(), { "h", "h/a.toml" })
			helpers.assert_contains(world.logged("success")[1], "2 handle(s)")
			helpers.assert_eq(world.watcher.has_inotify(), true)
			helpers.assert_eq(world.handle("h").flags, { watch_entry = 1 })
		end)
		with_hotstrings({ luv = { constants = { FS_EVENT_WATCH_ENTRY = 8 } } }, function(world)
			helpers.assert_eq(world.handle("h").flags, { watch_entry = 8 }, "the binding's own flag value wins")
		end)
		with_hotstrings({ luv = { constants = false } }, function(world)
			helpers.assert_eq(world.handle("h").flags, {})
		end)
	end)

	helpers.it("reloads for a TOML of the folder or an event on a watched file, and for nothing else", function()
		local cases = {
			{ "h", "a.toml", EDIT, 1 }, { "h", "new.toml", { rename = true }, 1 }, { "h", "a.toml", nil, 1 },
			{ "h", "note.txt", EDIT, 0 }, { "h", "a.toml.swp", EDIT, 0 }, { "h", "toml", EDIT, 0 },
			{ "h/a.toml", nil, EDIT, 1 }, { "h/a.toml", nil, { rename = true }, 1 }, { "h/a.toml", nil, { "change" }, 1 },
			{ "h/a.toml", "", EDIT, 1 }, { "h/a.toml", nil, {}, 0 }, { "h/a.toml", nil, nil, 0 },
			{ "h/a.toml", nil, "change", 0 }, { "h", "", nil, 0 },
		}
		for index, case in ipairs(cases) do
			with_hotstrings(nil, function(world)
				world.emit(case[1], case[2], case[3])
				helpers.assert_eq(world.settle(), case[4], "case " .. index)
				helpers.assert_eq(world.settle(), 0, "one edit reloads once, case " .. index)
				local named = case[2] and case[2] ~= "" and case[2] or "a.toml"
				if case[4] == 1 then helpers.assert_contains(world.logged("info")[2], "1 file(s): " .. named) end
			end)
		end
	end)

	helpers.it("names the native events of a file in its record", function()
		with_hotstrings(nil, function(world)
			for _, case in ipairs({ { { change = true, rename = true }, "change,rename" }, { { "rename", "other" }, "rename,other" } }) do
				world.emit("h/a.toml", nil, case[1])
				local records = world.logged("debug")
				helpers.assert_contains(records[#records], "a.toml (" .. case[2] .. ")")
			end
			world.emit("h", "a.toml", EDIT)
			local records = world.logged("debug")
			helpers.assert_contains(records[#records], "h/a.toml")
		end)
	end)

	helpers.it("reports a watch error without reloading", function()
		with_hotstrings(nil, function(world)
			world.emit("h", "a.toml", EDIT, "EMFILE")
			helpers.assert_eq(world.settle(), 0)
			helpers.assert_eq(#world.logged("warn"), 1)
			helpers.assert_contains(world.logged("warn")[1], "EMFILE")
		end)
	end)
end)

helpers.describe("file watchers: which folders are watched", function()
	helpers.it("watches the project folder for .lua files that are not temporary", function()
		for _, case in ipairs({ { "init.lua", 1 }, { "a.toml", 0 }, { "a.luac", 0 }, { "hs_hf_token_1.lua", 0 }, { "hs_hf_login_1.lua", 0 } }) do
			Tree.run({ backend = "luv" }, function(world)
				world.start({ base_dir = world.root })
				helpers.assert_eq(world.armed(), { "." })
				world.emit("", case[1], EDIT)
				helpers.assert_eq(world.settle(), case[2], case[1])
			end)
		end
		Tree.run({ backend = "luv", tmp = true }, function(world)
			world.start({ base_dir = world.root })
			world.emit("", "init.lua", EDIT)
			helpers.assert_eq(world.settle(), 0, "a file under /tmp is system noise")
		end)
		Tree.run({ backend = "luv" }, function(world)
			world.start({ base_dir = "/dev" })
			world.handles[1].fire(nil, "init.lua", EDIT)
			helpers.assert_eq(world.settle(), 0, "a file under /dev is system noise")
		end)
	end)

	helpers.it("arms nothing for a missing folder, a file or no folder at all", function()
		Tree.run({ backend = "luv" }, function(world)
			world.write("plain")
			world.start({ hotstrings_dir = world.at("absent"), base_dir = world.at("plain") })
			helpers.assert_eq(world.handles, {})
			helpers.assert_contains(world.logged("success")[1], "0 handle(s)")
			world.watcher.stop()
			world.start({ hotstrings_dir = world.at("plain"), base_dir = world.at("absent") })
			helpers.assert_eq({ #world.handles, #world.logged("warn") }, { 0, 0 })
			world.start({})
			world.watcher.start(nil)
			helpers.assert_eq({ #world.logged("warn"), #world.logged("success") }, { 2, 2 }, "nothing to watch is said")
		end)
	end)

	helpers.it("refuses a keyboard-quiet predicate that cannot be called", function()
		Tree.run({ backend = "luv" }, function(world)
			assert_refuses("input_quiet must be a function", function()
				world.watcher.start({ hotstrings_dir = world.root, input_quiet = true })
			end)
		end)
	end)
end)

helpers.describe("file watchers: when a reload fires", function()
	helpers.it("waits half a second after the last edit, whatever the keyboard does", function()
		with_hotstrings(nil, function(world)
			world.quiet = false
			world.emit("h", "a.toml", EDIT)
			helpers.assert_eq({ world.pump(499), world.pump(0) }, { 0, 0 })
			world.emit("h", "a.toml", EDIT)
			helpers.assert_eq({ world.pump(499), world.pump(1), world.pump(5000) }, { 0, 1, 1 })
		end)
	end)

	helpers.it("waits for a long quiet after more than three files changed", function()
		with_hotstrings(nil, function(world)
			for _, name in ipairs({ "a.toml", "b.toml", "c.toml", "a.toml", "a.toml" }) do world.emit("h", name, EDIT) end
			helpers.assert_eq(world.pump(500), 1, "three files are still an edit")
			for _, name in ipairs({ "a.toml", "b.toml", "c.toml", "d.toml" }) do world.emit("h", name, EDIT) end
			-- Held at 500 and 2800 ms; each hold asks again half a second later.
			helpers.assert_eq({ world.pump(500), world.pump(2300), world.pump(150) }, { 1, 1, 1 })
			helpers.assert_eq(world.pump(350), 2)
			world.emit("h", "a.toml", EDIT)
			helpers.assert_eq(world.pump(500), 3, "the next lone edit is quick again")
		end)
	end)

	helpers.it("holds while Git writes the tree, reports a long hold once, then waits for a new quiet", function()
		Tree.run({ backend = "luv" }, function(world)
			world.mkdir(".git"); world.write(".git/HEAD"); world.write(".git/index.lock")
			world.mkdir("h")
			world.start({ hotstrings_dir = world.at("h"), base_dir = world.root })
			for _, name in ipairs({ "a.toml", "b.toml", "c.toml", "d.toml" }) do world.emit("h", name, EDIT) end
			world.pump(3000)
			helpers.assert_eq({ #world.logged("start"), #world.logged("warn") }, { 1, 0 })
			helpers.assert_contains(world.logged("start")[1], world.root)
			world.pump(59900)
			helpers.assert_eq(#world.logged("warn"), 0)
			-- The hold asks again half a second after each answer, never sooner.
			world.pump(499)
			helpers.assert_eq(#world.logged("warn"), 0)
			world.pump(1); world.pump(500)
			helpers.assert_eq(#world.logged("warn"), 1)
			helpers.assert_contains(world.logged("warn")[1], "60 s")
			world.remove(".git/index.lock")
			helpers.assert_eq({ world.pump(500), world.pump(500), world.pump(2300) }, { 0, 0, 0 },
				"Git may have written its last files as it finished")
			helpers.assert_eq(world.pump(500), 1)
		end)
	end)
end)

helpers.describe("file watchers: what a stop or a failure leaves", function()
	helpers.it("says when it stops during a Git hold, and forgets that hold and its tree", function()
		Tree.run({ backend = "luv" }, function(world)
			world.mkdir(".git"); world.write(".git/HEAD"); world.write(".git/index.lock")
			world.mkdir("h")
			world.start({ hotstrings_dir = world.at("h"), base_dir = world.root })
			world.emit("h", "a.toml", EDIT)
			world.pump(500)
			helpers.assert_eq(#world.logged("warn"), 0)
			world.watcher.stop()
			helpers.assert_eq(#world.logged("warn"), 1)
			world.watcher.stop()
			helpers.assert_eq(#world.logged("warn"), 1)
			world.start({ hotstrings_dir = world.at("h") })
			world.emit("h", "a.toml", EDIT)
			helpers.assert_eq(world.settle(), 1, "no project folder, no Git to wait for")
			world.watcher.stop()
			world.start({ hotstrings_dir = world.at("h"), base_dir = world.root })
			world.emit("h", "a.toml", EDIT)
			helpers.assert_eq(world.settle(), 0)
			helpers.assert_eq(#world.logged("start"), 2, "a new hold, not the rest of the old one")
		end)
	end)

	helpers.it("contains a failing callback and does without a missing one", function()
		with_hotstrings(nil, function(world)
			world.watcher.stop()
			world.start({ hotstrings_dir = world.at("h"), on_reload = function() error("reload failure") end })
			world.emit("h", "a.toml", EDIT)
			world.pump(500)
			helpers.assert_eq(#world.logged("error"), 1)
			helpers.assert_contains(world.logged("error")[1], "reload failure")
			world.watcher.stop()
			world.watcher.start({ hotstrings_dir = world.at("h"), now_ms = "not a clock", input_quiet = function() return true end })
			world.emit("h", "a.toml", EDIT)
			world.pump(500)
			helpers.assert_eq(#world.logged("error"), 1)
			helpers.assert_eq(#world.logged("info"), 5, "three starts and two reloads")
		end)
	end)
end)

--- Starts a developer run over code/ (with a deep folder and tests) beside codex/.
local function with_sources(body)
	Tree.run({ backend = "luv" }, function(world)
		for _, name in ipairs({ "code", "code/deep", "code/tests", "codex", "h" }) do world.mkdir(name) end
		world.write("code/deep/b.lua")
		world.start({ hotstrings_dir = world.at("h"), base_dir = world.at("codex"), source_dirs = { world.at("code") },
			on_source_change = function() world.sources = world.sources + 1 end })
		body(world)
	end)
end

helpers.describe("file watchers: developer source trees", function()
	helpers.it("restarts for a saved source file, and reloads for anything else", function()
		for _, case in ipairs({
			{ "code/deep", "b.lua", 1, 0 }, { "code", "a.lua", 1, 0 }, { "code", "a.txt", 0, 0 },
			{ "codex", "a.lua", 0, 1 }, { "h", "a.toml", 0, 1 },
		}) do
			with_sources(function(world)
				helpers.assert_eq(world.armed(), { "code", "code/deep", "codex", "h" })
				world.emit(case[1], case[2], EDIT)
				world.pump(500)
				helpers.assert_eq({ world.sources, world.reloads }, { case[3], case[4] }, case[1] .. "/" .. case[2])
				world.pump(500)
				helpers.assert_eq({ world.sources, world.reloads }, { case[3], case[4] })
			end)
		end
	end)

	helpers.it("restarts once when a burst holds a source file, and not for a file in a tests folder", function()
		with_sources(function(world)
			world.emit("h", "a.toml", EDIT); world.emit("code", "a.lua", EDIT)
			world.pump(500)
			helpers.assert_eq({ world.sources, world.reloads }, { 1, 0 })
			world.emit("code", "tests/a.lua", EDIT)
			world.pump(500)
			helpers.assert_eq({ world.sources, world.reloads }, { 1, 1 })
		end)
	end)
end)

helpers.describe("file watchers: end and refusal of a developer run", function()
	helpers.it("contains a failing restart, and forgets the trees when it stops", function()
		with_sources(function(world)
			world.watcher.stop()
			world.start({ hotstrings_dir = world.at("h"), source_dirs = { world.at("code") },
				on_source_change = function() error("restart failure") end })
			world.emit("code", "a.lua", EDIT)
			world.pump(500)
			helpers.assert_eq({ world.reloads, #world.logged("error") }, { 0, 1 })
			helpers.assert_contains(world.logged("error")[1], "restart failure")
			world.watcher.stop()
			world.start({ base_dir = world.at("code") })
			world.emit("code", "a.lua", EDIT)
			helpers.assert_eq(world.settle(), 1)
		end)
	end)

	helpers.it("refuses trees without a callback, a path that is no folder and a second developer run", function()
		with_sources(function(world)
			local callback = function() end
			assert_refuses("already armed", function() world.start({ base_dir = world.at("h"), source_dirs = {}, on_source_change = callback }) end)
			world.watcher.stop()
			assert_refuses("needs a list", function() world.start({ base_dir = world.at("h"), source_dirs = { world.at("code") } }) end)
			world.watcher.stop()
			assert_refuses("needs a list", function() world.start({ base_dir = world.at("h"), source_dirs = "code", on_source_change = callback }) end)
			world.watcher.stop()
			assert_refuses("is not a folder: " .. world.at("gone"), function()
				world.start({ base_dir = world.at("h"), source_dirs = { world.at("gone") }, on_source_change = callback })
			end)
			world.watcher.stop()
			assert_refuses("is not a folder: 7", function()
				world.start({ base_dir = world.at("h"), source_dirs = { 7 }, on_source_change = callback })
			end)
		end)
	end)
end)

helpers.describe("file watchers: native watch handles", function()
	helpers.it("keeps the other watches when one is refused, and closes the refused handle", function()
		for _, refusal in ipairs({ "nil", "false", "raise" }) do
			Tree.run({ backend = "luv" }, function(world)
				world.mkdir("h"); world.write("h/a.toml")
				world.on_start = function(path)
					if path ~= world.at("h") then return end
					if refusal == "raise" then error("ENOSPC") end
					return "refuse", refusal == "false" and false or nil, "ENOSPC"
				end
				world.start({ hotstrings_dir = world.at("h") })
				helpers.assert_eq(world.armed(), { "h/a.toml" }, refusal)
				helpers.assert_eq({ world.handles[1].closes, world.handles[1].stops }, { 1, 0 }, "a watch never started has nothing to stop")
				helpers.assert_eq(#world.logged("warn"), 1)
				helpers.assert_contains(world.logged("warn")[1], "ENOSPC")
				helpers.assert_contains(world.logged("success")[1], "1 handle(s)")
				world.handles[1].fire(nil, "a.toml", EDIT)
				helpers.assert_eq(world.settle(), 0, "a refused handle no longer speaks")
				helpers.assert_eq(world.watcher.stop(), true)
				helpers.assert_eq({ world.handles[1].closes, world.handles[2].closes }, { 1, 1 })
			end)
		end
		with_hotstrings({ luv = { new_fs_event = function() return nil end } }, function(world)
			helpers.assert_eq(#world.logged("warn"), 2)
			helpers.assert_contains(world.logged("success")[1], "0 handle(s)")
		end)
	end)

	helpers.it("stops and closes each handle once, and silences it", function()
		with_hotstrings(nil, function(world)
			world.emit("h", "a.toml", EDIT)
			local first, second = world.handles[1], world.handles[2]
			world.on_stop = function(handle)
				-- libuv may still deliver what it had queued for the other handle.
				(handle == first and second or first).fire(nil, "a.toml", EDIT)
				return 0
			end
			local changes = #world.logged("debug")
			helpers.assert_eq(world.watcher.stop(), true)
			helpers.assert_eq(#world.logged("debug"), changes + 1, "only the stop itself is recorded")
			helpers.assert_eq({ first.stops, first.closes, second.stops, second.closes }, { 1, 1, 1, 1 })
			helpers.assert_eq(world.settle(), 0, "a stop forgets the pending reload")
			world.on_stop = nil
			world.start({ hotstrings_dir = world.at("h") })
			first.fire(nil, "a.toml", EDIT)
			helpers.assert_eq(world.settle(), 0, "an old handle cannot reload the new session")
			world.emit("h", "a.toml", EDIT)
			helpers.assert_eq(world.settle(), 1)
			helpers.assert_eq(world.watcher.stop(), true)
			helpers.assert_eq({ first.closes, #world.handles }, { 1, 4 })
		end)
	end)
end)

helpers.describe("file watchers: closes libuv has not confirmed", function()
	helpers.it("answers false until libuv confirms each close, and asks a refused close again", function()
		with_hotstrings(nil, function(world)
			local confirm = {}
			world.on_close = function(_, callback) confirm[#confirm + 1] = callback end
			helpers.assert_eq({ world.watcher.stop(), world.watcher.stop() }, { false, false })
			helpers.assert_eq(#confirm, 2, "an accepted close is not repeated")
			confirm[1]()
			helpers.assert_eq(world.watcher.stop(), false)
			confirm[2]()
			helpers.assert_eq({ world.watcher.stop(), world.logged("warn") }, { true, {} })
		end)
		for _, refusal in ipairs({ "false", "detail", "raise" }) do
			with_hotstrings(nil, function(world)
				world.on_stop = function() error("EBADF") end
				world.on_close = function()
					if refusal == "raise" then error("EBUSY") end
					if refusal == "false" then return false end
					return nil, "EBUSY"
				end
				helpers.assert_eq(world.watcher.stop(), false, refusal)
				helpers.assert_eq({ world.handles[1].closes, world.handles[2].closes, #world.logged("warn") }, { 1, 1, 2 })
				if refusal ~= "false" then helpers.assert_contains(world.logged("warn")[1], "EBUSY") end
				world.on_stop, world.on_close = nil, nil
				helpers.assert_eq(world.watcher.stop(), true)
				helpers.assert_eq({ world.handles[1].closes, world.handles[2].closes }, { 2, 2 })
			end)
		end
	end)
end)
